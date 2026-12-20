import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../edits/source_edit.dart';
import '../model/loom_node.dart';

import '../../app/i18n.dart';

/// One named color of the project theme.
class ThemeColorEntry {
  const ThemeColorEntry(this.name, this.value, this.literalSpan);
  final String name;

  /// ARGB value.
  final int value;

  /// Span of the `0xFF......` literal inside `Color(...)`.
  final SourceSpan literalSpan;
}

/// Groups shown like FlutterFlow's Theme Settings.
const flutterFlowColorGroups = <String, List<String>>{
  'Cores da marca': ['primary', 'secondary', 'tertiary', 'alternate'],
  'Cores utilitárias': ['primaryText', 'secondaryText', 'primaryBackground', 'secondaryBackground'],
  'Cores de destaque': ['accent1', 'accent2', 'accent3', 'accent4'],
  'Cores semânticas': ['success', 'warning', 'error', 'info'],
};

/// Theme color names in the user's language (`primary` → "Primária"); a
/// name of the project's own stays as it is.
String themeColorLabel(String name) {
  final n = name.split('.').last;
  final accent = RegExp(r'^accent(\d+)$').firstMatch(n);
  if (accent != null) return trf('Destaque {0}', [accent[1]]);
  return switch (n) {
    'primary' => tr('Primária'),
    'secondary' => tr('Secundária'),
    'tertiary' => tr('Terciária'),
    'alternate' => tr('Alternativa'),
    'primaryText' => tr('Texto principal'),
    'secondaryText' => tr('Texto secundário'),
    'primaryBackground' => tr('Fundo principal'),
    'secondaryBackground' => tr('Fundo secundário'),
    'success' => tr('Sucesso'),
    'warning' => tr('Aviso'),
    'error' => tr('Erro'),
    'info' => tr('Informação'),
    'surface' => tr('Superfície'),
    'background' => tr('Fundo'),
    'text' => tr('Texto'),
    'onPrimary' => tr('Sobre a primária'),
    'onSecondary' => tr('Sobre a secundária'),
    'onSurface' => tr('Sobre a superfície'),
    'onError' => tr('Sobre o erro'),
    'outline' => tr('Contorno'),
    'transparent' => tr('Transparente'),
    'white' => tr('Branco'),
    'black' => tr('Preto'),
    _ => n,
  };
}

String hex(int argb) => '0x${argb.toRadixString(16).padLeft(8, '0').toUpperCase()}';

/// FlutterFlow theme file (`lib/flutter_flow/flutter_flow_theme.dart`):
/// `late Color x = const Color(0xFF...)` per mode class.
class FlutterFlowThemeFile {
  FlutterFlowThemeFile._(this.source, this.modes, this._abstractLastColor, this._modeLastColor);

  final String source;

  /// 'Tema claro' / 'Tema escuro' → colors.
  final Map<String, List<ThemeColorEntry>> modes;
  final int? _abstractLastColor;
  final Map<String, int> _modeLastColor;

  static final _modeClasses = {
    'LightModeTheme': tr('Tema claro'),
    'DarkModeTheme': tr('Tema escuro'),
  };

  static FlutterFlowThemeFile? parse(String source) {
    final unit = parseString(content: source, throwIfDiagnostics: false).unit;
    final modes = <String, List<ThemeColorEntry>>{};
    final lastByMode = <String, int>{};
    int? abstractLast;
    for (final d in unit.declarations) {
      if (d is! ClassDeclaration) continue;
      final name = d.namePart.typeName.lexeme;
      for (final m in d.body.members) {
        if (m is! FieldDeclaration || m.fields.type?.toSource() != 'Color') continue;
        if (name == 'FlutterFlowTheme' || name == 'AppTheme') abstractLast = m.end;
        final mode = _modeClasses[name];
        if (mode == null) continue;
        lastByMode[mode] = m.end;
        for (final v in m.fields.variables) {
          final init = v.initializer;
          final lit = _colorLiteral(init);
          if (lit == null) continue;
          (modes[mode] ??= []).add(
            ThemeColorEntry(v.name.lexeme, lit.value!, SourceSpan(lit.offset, lit.length)),
          );
        }
      }
    }
    if (modes.isEmpty) return null;
    return FlutterFlowThemeFile._(source, modes, abstractLast, lastByMode);
  }

  /// Sets [name] in [mode] to [argb].
  String setColor(String mode, String name, int argb) {
    final e = modes[mode]?.where((c) => c.name == name).firstOrNull;
    if (e == null) return source;
    return applyEdits(source, [
      SourceEdit(e.literalSpan.offset, e.literalSpan.length, hex(argb)),
    ]).$1;
  }

  bool has(String name) => modes.values.any((l) => l.any((c) => c.name == name));

  /// Adds a custom color to the abstract class and every mode.
  String addColor(String name, int argb) {
    if (has(name)) throw ArgumentError(trf('Já existe a cor "{0}".', [name]));
    final eol = source.contains('\r\n') ? '\r\n' : '\n';
    final edits = <SourceEdit>[
      if (_abstractLastColor != null)
        SourceEdit.insert(_abstractLastColor, '$eol  late Color $name;'),
      for (final at in _modeLastColor.values)
        SourceEdit.insert(at, '$eol  late Color $name = const Color(${hex(argb)});'),
    ];
    return applyEdits(source, edits).$1;
  }

  /// Removes a custom color declaration everywhere (lines `late Color name`).
  String removeColor(String name) {
    final re = RegExp(
      '^[ \\t]*late Color ${RegExp.escape(name)}\\b[^;]*;[ \\t]*\\r?\\n',
      multiLine: true,
    );
    return source.replaceAll(re, '');
  }
}

/// `lib/theme/app_colors.dart` for plain Flutter projects:
/// `static const Color name = Color(0xFF...);` inside `class AppColors`.
class AppColorsFile {
  AppColorsFile._(this.source, this.colors, this._insertAt);

  final String source;
  final List<ThemeColorEntry> colors;
  final int _insertAt;

  static const template =
      "import 'package:flutter/material.dart';\n"
      '\n'
      '/// Cores personalizadas do projeto (editadas pelo Flutteryx).\n'
      'class AppColors {\n'
      '  AppColors._();\n'
      '}\n';

  static AppColorsFile? parse(String source) {
    final unit = parseString(content: source, throwIfDiagnostics: false).unit;
    for (final d in unit.declarations) {
      if (d is! ClassDeclaration || d.namePart.typeName.lexeme != 'AppColors') continue;
      final colors = <ThemeColorEntry>[];
      for (final m in d.body.members) {
        if (m is! FieldDeclaration || !m.isStatic) continue;
        for (final v in m.fields.variables) {
          final lit = _colorLiteral(v.initializer);
          if (lit != null) {
            colors.add(
              ThemeColorEntry(v.name.lexeme, lit.value!, SourceSpan(lit.offset, lit.length)),
            );
          }
        }
      }
      final body = d.body;
      if (body is! BlockClassBody) return null;
      return AppColorsFile._(source, colors, body.rightBracket.offset);
    }
    return null;
  }

  String setColor(String name, int argb) {
    final e = colors.where((c) => c.name == name).firstOrNull;
    if (e == null) return source;
    return applyEdits(source, [
      SourceEdit(e.literalSpan.offset, e.literalSpan.length, hex(argb)),
    ]).$1;
  }

  String addColor(String name, int argb) {
    if (colors.any((c) => c.name == name)) {
      throw ArgumentError(trf('Já existe a cor "{0}".', [name]));
    }
    final eol = source.contains('\r\n') ? '\r\n' : '\n';
    return applyEdits(source, [
      SourceEdit.insert(_insertAt, '  static const Color $name = Color(${hex(argb)});$eol'),
    ]).$1;
  }

  String removeColor(String name) {
    final re = RegExp(
      '^[ \\t]*static const Color ${RegExp.escape(name)}\\b[^;]*;[ \\t]*\\r?\\n',
      multiLine: true,
    );
    return source.replaceAll(re, '');
  }
}

/// `0xFF112233` literal of `Color(...)` / `const Color(...)`.
IntegerLiteral? _colorLiteral(Expression? e) {
  ArgumentList? args;
  if (e is InstanceCreationExpression && e.constructorName.type.name.lexeme == 'Color') {
    args = e.argumentList;
  } else if (e is MethodInvocation && e.target == null && e.methodName.name == 'Color') {
    args = e.argumentList;
  }
  final a = args?.arguments.firstOrNull;
  if (a is IntegerLiteral && a.value != null) return a;
  return null;
}

/// Seed color of a plain Flutter `MaterialApp(theme: ...)` source, as the
/// span of its expression (`Colors.deepPurple`, `Color(0x...)`).
SourceSpan? seedColorSpan(String themeSource, int themeOffset) {
  final m = RegExp(r'(colorSchemeSeed|seedColor)\s*:\s*').firstMatch(themeSource);
  if (m == null) return null;
  final start = m.end;
  var depth = 0, i = start;
  for (; i < themeSource.length; i++) {
    final ch = themeSource[i];
    if (ch == '(' || ch == '[') depth++;
    if (ch == ')' || ch == ']') {
      if (depth == 0) break;
      depth--;
    }
    if (ch == ',' && depth == 0) break;
  }
  final text = themeSource.substring(start, i).trimRight();
  return SourceSpan(themeOffset + start, text.length);
}
