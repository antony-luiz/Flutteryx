import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import 'font_codec.dart';

/// Icon packages on pub.dev offered first in Tema › Ícones (any other
/// package name can be typed in the search).
const popularIconPackages = [
  ('phosphor_flutter', 'Phosphor'),
  ('lucide_icons_flutter', 'Lucide'),
  ('flutter_tabler_icons', 'Tabler'),
  ('material_symbols_icons', 'Material Symbols'),
  ('fluentui_system_icons', 'Fluent UI'),
  ('eva_icons_flutter', 'Eva Icons'),
  ('ionicons', 'Ionicons'),
  ('line_icons', 'Line Icons'),
  ('remixicon', 'Remix Icon'),
  ('bootstrap_icons', 'Bootstrap Icons'),
  ('iconsax_flutter', 'Iconsax'),
  ('feather_icons', 'Feather'),
  ('unicons', 'Unicons'),
  ('boxicons', 'Boxicons'),
];

/// Packages that are not icon packs here (Font Awesome has its own tab).
const _notIconPacks = {'font_awesome_flutter', 'cupertino_icons', 'google_fonts'};

/// Folder of the icon font classes Flutteryx generates.
String iconFontsDir({required bool flutterFlow}) =>
    flutterFlow ? 'lib/flutter_flow/icons' : 'lib/theme/icons';

/// FlutterFlow's own custom icon font class (`FFIcons`).
const flutterFlowCustomIconsFile = 'lib/flutter_flow/custom_icons.dart';

/// A class of icon constants (`TablerIcons`, `MyIcons`).
class IconClass {
  const IconClass(this.name, this.icons);
  final String name;

  /// Constant name → glyph (`home` → 0xe800 in its font).
  final Map<String, PackGlyph> icons;
}

enum IconPackKind { package, font }

/// A font family the canvas has to load to draw a pack's icons: [family]
/// as Flutter looks it up (`packages/<package>/<family>` for packages).
class IconFontAsset {
  const IconFontAsset(this.family, this.files);
  final String family;
  final List<String> files;
}

/// Icons the project can use besides Material and Font Awesome: a pub.dev
/// package, or an icon font (.ttf) with a generated class.
class IconPack {
  const IconPack({
    required this.kind,
    required this.id,
    required this.import,
    required this.classes,
    this.fonts = const [],
    this.file,
  });

  final IconPackKind kind;

  /// Package name, or the generated class name for fonts.
  final String id;

  /// Import that brings the classes in (`package:x/x.dart`).
  final String import;
  final List<IconClass> classes;
  final List<IconFontAsset> fonts;

  /// The generated Dart file (fonts), absolute.
  final String? file;

  int get count => classes.fold(0, (n, c) => n + c.icons.length);

  /// Font families the pack's glyphs use (as written in IconData).
  Set<String> get fontFamilies => {
    for (final c in classes)
      for (final i in c.icons.values)
        if (i.fontFamily != null) i.fontFamily!,
  };
}

// ------------------------------------------------------------------ parsing

/// A glyph read from a pack at run time. Not an `IconData`: Flutteryx's
/// own release build tree-shakes its icon fonts and rejects non-constant
/// `IconData(...)` calls. Drawn by [PackIcon].
@immutable
class PackGlyph {
  const PackGlyph(this.codePoint, {this.fontFamily, this.fontPackage});
  final int codePoint;
  final String? fontFamily;
  final String? fontPackage;

  @override
  bool operator ==(Object other) =>
      other is PackGlyph &&
      other.codePoint == codePoint &&
      other.fontFamily == fontFamily &&
      other.fontPackage == fontPackage;

  @override
  int get hashCode => Object.hash(codePoint, fontFamily, fontPackage);

  @override
  String toString() => 'PackGlyph(0x${codePoint.toRadixString(16)}, $fontFamily, $fontPackage)';
}

/// Draws a [PackGlyph] the way `Icon` draws an IconData.
class PackIcon extends StatelessWidget {
  const PackIcon(this.glyph, {super.key, this.size, this.color});
  final PackGlyph glyph;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final s = size ?? theme.size ?? 24;
    return SizedBox.square(
      dimension: s,
      child: Center(
        child: Text(
          String.fromCharCode(glyph.codePoint),
          textDirection: TextDirection.ltr,
          style: TextStyle(
            inherit: false,
            fontFamily: glyph.fontFamily,
            package: glyph.fontPackage,
            fontSize: s,
            height: 1,
            leadingDistribution: TextLeadingDistribution.even,
            color: color ?? theme.color,
          ),
        ),
      ),
    );
  }
}

class _CtorDef {
  _CtorDef(this.params, this.named);
  final List<String> params;
  final Map<String, Expression> named;
}

/// The icon constants (`static const IconData x = IconData(0x…)`, or a
/// subclass of IconData) declared in [sources] (path → text). Classes
/// without icons are left out. [package] is used when a glyph names no
/// fontPackage; [defaultFamily] when it names no family.
List<IconClass> parseIconClasses(
  Map<String, String> sources, {
  String? package,
  String? defaultFamily,
}) {
  final units = [
    for (final s in sources.values) parseString(content: s, throwIfDiagnostics: false).unit,
  ];
  // Subclasses of IconData: their constructor parameters and super(...) args.
  final ctors = <String, _CtorDef>{};
  // Top-level and per-class String constants (`_kFontFam = 'X'`).
  final topStrings = <String, String?>{};
  for (final u in units) {
    for (final d in u.declarations) {
      if (d is TopLevelVariableDeclaration && d.variables.isConst) {
        for (final v in d.variables.variables) {
          final s = _literal(v.initializer, const {});
          if (s != null || v.initializer is NullLiteral) topStrings[v.name.lexeme] = s;
        }
      }
      if (d is! ClassDeclaration) continue;
      final ext = d.extendsClause?.superclass.toSource();
      if (ext != 'IconData') continue;
      for (final m in d.body.members) {
        if (m is! ConstructorDeclaration || m.name != null) continue;
        final params = [
          for (final prm in m.parameters.parameters)
            if (prm.isPositional) prm.name?.lexeme ?? '',
        ];
        final named = <String, Expression>{};
        for (final i in m.initializers) {
          if (i is! SuperConstructorInvocation) continue;
          for (final a in i.argumentList.arguments) {
            if (a is NamedArgument) named[a.name.lexeme] = a.argumentExpression;
          }
        }
        ctors[d.namePart.typeName.lexeme] = _CtorDef(params, named);
      }
    }
  }
  final out = <IconClass>[];
  for (final u in units) {
    for (final d in u.declarations) {
      if (d is! ClassDeclaration) continue;
      final strings = <String, String?>{...topStrings};
      for (final m in d.body.members) {
        if (m is! FieldDeclaration || !m.isStatic) continue;
        for (final v in m.fields.variables) {
          final s = _literal(v.initializer, const {});
          if (s != null || v.initializer is NullLiteral) strings[v.name.lexeme] = s;
        }
      }
      final icons = <String, PackGlyph>{};
      for (final m in d.body.members) {
        if (m is! FieldDeclaration || !m.isStatic || !m.fields.isConst) continue;
        for (final v in m.fields.variables) {
          final call = _call(v.initializer);
          if (call == null) continue;
          final (ctor, args) = call;
          final positional = [
            for (final a in args.arguments)
              if (a is! NamedArgument) a.argumentExpression,
          ];
          if (positional.isEmpty) continue;
          final code = _int(positional.first);
          if (code == null) continue;
          String? family, pkg;
          if (ctor == 'IconData') {
            for (final a in args.arguments) {
              if (a is! NamedArgument) continue;
              if (a.name.lexeme == 'fontFamily') family = _literal(a.argumentExpression, strings);
              if (a.name.lexeme == 'fontPackage') pkg = _literal(a.argumentExpression, strings);
            }
          } else {
            final def = ctors[ctor];
            if (def == null) continue;
            // `PhosphorIconData(0xe…, 'Bold')` → `fontFamily: 'Phosphor$style'`.
            final bound = <String, String?>{...strings};
            for (var i = 0; i < def.params.length && i < positional.length; i++) {
              bound[def.params[i]] = _literal(positional[i], strings);
            }
            final f = def.named['fontFamily'], k = def.named['fontPackage'];
            family = f == null ? null : _literal(f, bound);
            pkg = k == null ? null : _literal(k, bound);
          }
          family ??= defaultFamily;
          if (family == null) continue;
          icons[v.name.lexeme] = PackGlyph(code, fontFamily: family, fontPackage: pkg ?? package);
        }
      }
      if (icons.isNotEmpty) out.add(IconClass(d.namePart.typeName.lexeme, icons));
    }
  }
  return out;
}

(String, ArgumentList)? _call(Expression? e) {
  if (e is MethodInvocation && e.target == null) return (e.methodName.name, e.argumentList);
  if (e is InstanceCreationExpression) {
    return (e.constructorName.type.toSource(), e.argumentList);
  }
  return null;
}

int? _int(Expression e) => e is IntegerLiteral ? e.value : null;

/// A string literal (with `$name` / `${name}` from [vars]), or a const name.
String? _literal(Expression? e, Map<String, String?> vars) {
  if (e is SimpleStringLiteral) return e.value;
  if (e is SimpleIdentifier) return vars[e.name];
  if (e is StringInterpolation) {
    final b = StringBuffer();
    for (final el in e.elements) {
      if (el is InterpolationString) {
        b.write(el.value);
      } else if (el is InterpolationExpression) {
        final v = _literal(el.expression, vars);
        if (v == null) return null;
        b.write(v);
      }
    }
    return b.toString();
  }
  if (e is AdjacentStrings) {
    final parts = e.strings.map((s) => _literal(s, vars)).toList();
    return parts.contains(null) ? null : parts.join();
  }
  return null;
}

// ---------------------------------------------------------------- packages

/// Package name → root folder, from `.dart_tool/package_config.json`.
Map<String, String> readPackageRoots(String projectRoot) {
  final f = File(p.join(projectRoot, '.dart_tool', 'package_config.json'));
  if (!f.existsSync()) return const {};
  try {
    final j = jsonDecode(f.readAsStringSync());
    final out = <String, String>{};
    for (final pkg in (j['packages'] as List? ?? const [])) {
      final name = pkg['name'], uri = pkg['rootUri'];
      if (name is! String || uri is! String) continue;
      final u = Uri.parse(uri);
      out[name] = u.hasScheme
          ? u.toFilePath()
          : p.normalize(p.join(projectRoot, '.dart_tool', u.toFilePath()));
    }
    return out;
  } catch (_) {
    return const {};
  }
}

/// The icon pack in the package at [root] (null when it has no icon font
/// or no IconData constants).
IconPack? readPackageIconPack(String package, String root) {
  if (_notIconPacks.contains(package)) return null;
  final pubspec = File(p.join(root, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return null;
  final fonts = readPubspecFonts(pubspec.readAsStringSync());
  if (fonts.isEmpty) return null;
  final lib = Directory(p.join(root, 'lib'));
  if (!lib.existsSync()) return null;
  final sources = <String, String>{};
  for (final f in lib.listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    final text = f.readAsStringSync();
    // Only files that can hold glyphs or IconData subclasses.
    if (text.contains('IconData')) sources[f.path] = text;
  }
  final classes = parseIconClasses(
    sources,
    package: package,
    defaultFamily: fonts.length == 1 ? fonts.single.family : null,
  );
  if (classes.isEmpty) return null;
  // The import: the library named after the package, else the first file
  // that declares a class.
  var import = 'package:$package/$package.dart';
  if (!File(p.join(lib.path, '$package.dart')).existsSync()) {
    for (final e in sources.entries) {
      if (classes.any((c) => e.value.contains('class ${c.name}'))) {
        import = 'package:$package/${p.relative(e.key, from: lib.path).replaceAll(r'\', '/')}';
        break;
      }
    }
  }
  return IconPack(
    kind: IconPackKind.package,
    id: package,
    import: import,
    classes: classes,
    fonts: [
      for (final f in fonts)
        IconFontAsset('packages/$package/${f.family}', [
          for (final file in f.files) p.join(root, file.asset.replaceAll('/', p.separator)),
        ]),
    ],
  );
}

// -------------------------------------------------------------- icon fonts

/// Glyphs of an icon font config: FlutterIcon / Fontello `config.json`
/// (`glyphs[].css`, `code`) or IcoMoon `selection.json`
/// (`icons[].properties.name`, `code`). Returns the font name it gives and
/// name → code point; null when [json] is neither.
({String? name, Map<String, int> glyphs})? parseIconFontConfig(String json) {
  final Object? j;
  try {
    j = jsonDecode(json);
  } catch (_) {
    return null;
  }
  if (j is! Map) return null;
  final glyphs = <String, int>{};
  final fontello = j['glyphs'];
  if (fontello is List) {
    for (final g in fontello) {
      if (g is! Map || g['selected'] == false) continue;
      final name = g['css'], code = g['code'];
      if (name is String && code is int) glyphs[name] = code;
    }
    final name = j['name'];
    return (name: name is String && name.isNotEmpty ? name : null, glyphs: glyphs);
  }
  final icomoon = j['icons'];
  if (icomoon is List) {
    for (final i in icomoon) {
      final props = i is Map ? i['properties'] : null;
      if (props is! Map) continue;
      final name = props['name'], code = props['code'];
      if (name is String && code is int) glyphs[name.split(',').first.trim()] = code;
    }
    final meta = j['preferences']?['fontPref']?['metadata'];
    final name = meta is Map ? meta['fontFamily'] : null;
    return (name: name is String ? name : null, glyphs: glyphs);
  }
  return null;
}

const _reserved = {
  'abstract', 'as', 'assert', 'async', 'await', 'base', 'break', 'case', 'catch', 'class', //
  'const', 'continue', 'covariant', 'default', 'deferred', 'do', 'dynamic', 'else', 'enum',
  'export', 'extends', 'extension', 'external', 'factory', 'false', 'final', 'finally', 'for',
  'function', 'get', 'hide', 'if', 'implements', 'import', 'in', 'interface', 'is', 'late',
  'library', 'mixin', 'new', 'null', 'of', 'on', 'operator', 'part', 'required', 'rethrow',
  'return', 'sealed', 'set', 'show', 'static', 'super', 'switch', 'sync', 'this', 'throw',
  'true', 'try', 'type', 'typedef', 'var', 'void', 'when', 'while', 'with', 'yield', 'hashCode',
  'runtimeType', 'toString', 'noSuchMethod',
};

/// `arrow-left 2` → `arrowLeft2` (a valid, lowerCamelCase Dart name).
String iconConstName(String raw) {
  final words = raw
      .replaceAll(RegExp('[^A-Za-z0-9]+'), ' ')
      .replaceAllMapped(RegExp('([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .trim()
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => w.toLowerCase())
      .toList();
  if (words.isEmpty) return 'icon';
  var out = words.first + words.skip(1).map((w) => w[0].toUpperCase() + w.substring(1)).join();
  if (RegExp('^[0-9]').hasMatch(out)) out = 'i$out';
  if (_reserved.contains(out)) out = '${out}Icon';
  return out;
}

/// `minha fonte` → `MinhaFonte` (a class name).
String iconClassName(String raw) {
  final c = iconConstName(raw);
  final name = c[0].toUpperCase() + c.substring(1);
  return name.endsWith('Icons') ? name : '${name}Icons';
}

/// `MyIcons` → `my_icons` (the generated file's name).
String iconFontFileName(String className) =>
    className.replaceAllMapped(RegExp('([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}').toLowerCase();

/// Dart file with the [glyphs] of an icon font as `IconData` constants.
String iconFontClassSource(String className, String family, Map<String, int> glyphs) {
  final b = StringBuffer()
    ..writeln("import 'package:flutter/widgets.dart';")
    ..writeln()
    ..writeln('/// Icons of the "$family" icon font (pubspec.yaml › fonts).')
    ..writeln('/// Use them like any icon: `Icon($className.name)`.')
    ..writeln('class $className {')
    ..writeln('  $className._();')
    ..writeln()
    ..writeln("  static const _fontFamily = '${family.replaceAll("'", r"\'")}';")
    ..writeln();
  final used = <String>{'_fontFamily'};
  final entries = glyphs.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
  for (final e in entries) {
    var name = iconConstName(e.key);
    final base = name;
    for (var i = 2; used.contains(name); i++) {
      name = '$base$i';
    }
    used.add(name);
    final hex = e.value.toRadixString(16);
    b.writeln('  static const IconData $name = IconData(0x$hex, fontFamily: _fontFamily);');
  }
  b.writeln('}');
  return b.toString();
}

/// The icon font pack declared in a generated (or FlutterFlow `FFIcons`)
/// class file; [fonts] are the project's pubspec fonts, [root] its folder.
IconPack? readIconFontPack(
  String file,
  String source, {
  required String root,
  required String packageName,
  required List<ProjectFont> fonts,
}) {
  final classes = parseIconClasses({file: source});
  if (classes.isEmpty) return null;
  final families = {
    for (final c in classes)
      for (final i in c.icons.values) i.fontFamily,
  };
  final rel = p.relative(file, from: p.join(root, 'lib')).replaceAll(r'\', '/');
  return IconPack(
    kind: IconPackKind.font,
    id: classes.first.name,
    import: 'package:$packageName/$rel',
    classes: classes,
    file: file,
    fonts: [
      for (final f in fonts)
        if (families.contains(f.family))
          IconFontAsset(f.family, [
            for (final file in f.files) p.join(root, file.asset.replaceAll('/', p.separator)),
          ]),
    ],
  );
}

// ----------------------------------------------------------------- imports

RegExp _importOf(String uri) =>
    RegExp('^import\\s+[\'"]${RegExp.escape(uri)}[\'"]\\s*;[ \\t]*\\r?\\n?', multiLine: true);

/// Whether [source] (imports left out) names one of [pack]'s classes.
bool usesIconPack(String source, IconPack pack) {
  final code = source.replaceAll(RegExp(r'^import .*$', multiLine: true), '');
  return pack.classes.any((c) => RegExp('\\b${RegExp.escape(c.name)}\\.').hasMatch(code));
}

/// [source] without the imports of [packs] it no longer uses. With
/// [before], only those [before] still used (an edit took the last icon
/// away); imports that were already unused stay as the person left them.
String dropUnusedIconImports(String source, List<IconPack> packs, {String? before}) {
  var out = source;
  for (final pack in packs) {
    final import = _importOf(pack.import);
    if (!import.hasMatch(out) || usesIconPack(out, pack)) continue;
    if (before != null && !usesIconPack(before, pack)) continue;
    out = out.replaceAll(import, '');
  }
  return out;
}

// ------------------------------------------------------- canvas lookup

/// Icon classes of the open project's packs (`TablerIcons` → name →
/// glyph), read by the canvas to draw `Icon(TablerIcons.home)`.
final projectIconClasses = <String, Map<String, PackGlyph>>{};

/// Fills [projectIconClasses] from [packs].
void registerIconPacks(List<IconPack> packs) {
  projectIconClasses
    ..clear()
    ..addAll({
      for (final pk in packs)
        for (final c in pk.classes) c.name: c.icons,
    });
}

/// `Class.name` of a glyph from a project pack (for labels).
String? projectIconName(PackGlyph v) {
  for (final c in projectIconClasses.entries) {
    for (final i in c.value.entries) {
      if (i.value == v) return '${c.key}.${i.key}';
    }
  }
  return null;
}
