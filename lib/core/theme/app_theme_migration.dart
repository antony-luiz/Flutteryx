import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:path/path.dart' as p;

import '../edits/rename.dart' show relativeImport;
import '../edits/source_edit.dart';
import '../edits/widget_ops.dart' show ensureImport;
import 'dark_mode.dart';
import 'theme_codec.dart';

/// Moves a Flutteryx app from `AppColors` (static colors) to the theme
/// colors of `lib/theme/app_theme.dart` (`AppTheme.of(context)`, light and
/// dark), the one color system Flutteryx uses.

/// AppColors names that are a theme color under another name.
const appColorsToTheme = {
  'background': 'primaryBackground',
  'surface': 'secondaryBackground',
  'text': 'primaryText',
  'textMuted': 'secondaryText',
  'danger': 'error',
};

class AppColorsMigration {
  const AppColorsMigration(this.files, this.converted, this.kept);

  /// Changed files (path → new source), the theme file included.
  final Map<String, String> files;

  /// Uses rewritten to AppTheme; uses left as AppColors (no `context` there).
  final int converted;
  final int kept;
}

/// Rewrites every `AppColors.x` of [sources] (path → source) it can, puts the
/// colors into the theme ([themeSource], new when null, at [themePath]) and
/// returns the changes. With [setValues] the theme takes AppColors' values
/// (a new theme keeps the app's look).
AppColorsMigration migrateAppColors({
  required Map<String, String> sources,
  required String appColorsSource,
  required String themePath,
  String? themeSource,
}) {
  final colors = AppColorsFile.parse(appColorsSource)?.colors ?? const <ThemeColorEntry>[];
  final fresh = themeSource == null;
  var theme = themeSource ?? appThemeSource();
  for (final c in colors) {
    final name = appColorsToTheme[c.name] ?? c.name;
    final file = FlutterFlowThemeFile.parse(theme)!;
    if (!file.has(name)) {
      theme = file.addColor(name, c.value);
    } else if (fresh) {
      theme = file.setColor('Tema claro', name, c.value);
    }
  }
  final dark = ffHasDarkMode(theme);
  final files = <String, String>{if (theme != themeSource) themePath: theme};
  var converted = 0, kept = 0;
  for (final e in sources.entries) {
    if (!e.value.contains('AppColors.')) continue;
    final r = _rewrite(e.value, dark);
    converted += r.converted;
    kept += r.kept;
    if (r.converted == 0) continue;
    var out = r.source;
    out = ensureImport(out, relativeImport(from: e.key, to: themePath));
    if (r.kept == 0) out = _dropImport(out, 'app_colors.dart');
    files[e.key] = out;
  }
  return AppColorsMigration(files, converted, kept);
}

String _dropImport(String source, String file) =>
    source.replaceAll(RegExp("^import '[^']*${RegExp.escape(file)}';\\r?\\n", multiLine: true), '');

({String source, int converted, int kept}) _rewrite(String source, bool dark) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final uses = <Expression>[];
  unit.accept(_Uses(uses));
  final edits = <int, SourceEdit>{};
  var converted = 0, kept = 0;
  for (final u in uses) {
    final name = u is PrefixedIdentifier
        ? u.identifier.name
        : (u as PropertyAccess).propertyName.name;
    final target = appColorsToTheme[name] ?? name;
    final themeArg = _themeArg(u);
    String? code;
    if (themeArg != null) {
      // MaterialApp(theme: …) sits above the theme: read the mode's class.
      code = '${themeArg == 'darkTheme' && dark ? 'DarkModeTheme' : 'LightModeTheme'}().$target';
    } else if (_hasContext(u)) {
      code = 'AppTheme.of(context).$target';
    }
    if (code == null) {
      kept++;
      continue;
    }
    converted++;
    edits[u.offset] = SourceEdit(u.offset, u.length, code);
    for (final (k, isVar) in _constKeywords(u)) {
      var end = k.end;
      while (end < source.length && (source[end] == ' ' || source[end] == '\t')) {
        end++;
      }
      edits[k.offset] = SourceEdit(k.offset, end - k.offset, isVar ? 'final ' : '');
    }
  }
  if (edits.isEmpty) return (source: source, converted: 0, kept: kept);
  return (source: applyEdits(source, edits.values.toList()).$1, converted: converted, kept: kept);
}

class _Uses extends RecursiveAstVisitor<void> {
  _Uses(this.out);
  final List<Expression> out;

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (node.prefix.name == 'AppColors') out.add(node);
    super.visitPrefixedIdentifier(node);
  }
}

/// `theme` / `darkTheme` when [e] is inside that argument of a MaterialApp.
String? _themeArg(AstNode e) {
  for (AstNode? n = e.parent; n != null; n = n.parent) {
    if (n is NamedArgument && const {'theme', 'darkTheme'}.contains(n.name.lexeme)) {
      final call = n.parent?.parent;
      final type = switch (call) {
        InstanceCreationExpression() => call.constructorName.type.name.lexeme,
        MethodInvocation() => call.methodName.name,
        _ => null,
      };
      if (type == 'MaterialApp') return n.name.lexeme;
    }
  }
  return null;
}

bool _hasParam(FormalParameterList? l) =>
    l?.parameters.any((x) => x.name?.lexeme == 'context') ?? false;

/// `context` can be read where [e] is (a parameter, or a State member).
bool _hasContext(AstNode e) {
  for (AstNode? n = e.parent; n != null; n = n.parent) {
    switch (n) {
      case FunctionExpression() when _hasParam(n.parameters):
        return true;
      case MethodDeclaration():
        if (_hasParam(n.parameters)) return true;
        if (n.isStatic) return false;
        final cls = n.parent?.parent;
        return cls is ClassDeclaration && (cls.extendsClause?.superclass.name.lexeme == 'State');
      case FunctionDeclaration() when n.parent is CompilationUnit:
        return _hasParam(n.functionExpression.parameters);
      case FieldDeclaration() || ConstructorDeclaration() || TopLevelVariableDeclaration():
        return false;
      case FormalParameter():
        return false; // default values are constant
    }
  }
  return false;
}

/// `const` keywords above [e] that would no longer compile.
Iterable<(Token, bool)> _constKeywords(AstNode e) sync* {
  for (AstNode? n = e.parent; n != null; n = n.parent) {
    switch (n) {
      case InstanceCreationExpression(:final keyword?) when keyword.lexeme == 'const':
        yield (keyword, false);
      case TypedLiteral(:final constKeyword?):
        yield (constKeyword, false);
      case VariableDeclarationList(:final keyword?) when keyword.lexeme == 'const':
        yield (keyword, true);
      case MethodDeclaration() || FunctionDeclaration():
        return;
    }
  }
}

/// `lib/theme/app_theme.dart` of the project at [root].
String appThemePathIn(String root) => p.normalize(p.join(root, appThemeFile));
