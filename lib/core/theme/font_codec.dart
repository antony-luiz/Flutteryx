import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

import '../../app/i18n.dart';

/// Google Fonts offered first in Tema › Fonte (any other family can be
/// typed in the search).
const popularFonts = [
  'Roboto',
  'Inter',
  'Poppins',
  'Montserrat',
  'Open Sans',
  'Lato',
  'Nunito',
  'Raleway',
  'Rubik',
  'Work Sans',
  'DM Sans',
  'Manrope',
  'Urbanist',
  'Plus Jakarta Sans',
  'Outfit',
  'Ubuntu',
  'Quicksand',
  'Mulish',
  'Barlow',
  'Oswald',
  'Playfair Display',
  'Merriweather',
  'Lora',
  'Source Code Pro',
];

/// One file of a font family in pubspec.yaml.
class FontFile {
  const FontFile(this.asset, {this.weight = 400, this.italic = false});
  final String asset;
  final int weight;
  final bool italic;
}

/// A font family declared under `flutter: fonts:` in pubspec.yaml.
class ProjectFont {
  const ProjectFont(this.family, this.files);
  final String family;
  final List<FontFile> files;
}

/// Font families declared in [pubspec].
List<ProjectFont> readPubspecFonts(String pubspec) {
  final Object? doc;
  try {
    doc = loadYaml(pubspec);
  } on YamlException {
    return const [];
  }
  final fonts = doc is YamlMap && doc['flutter'] is YamlMap ? doc['flutter']['fonts'] : null;
  if (fonts is! YamlList) return const [];
  return [
    for (final f in fonts)
      if (f is YamlMap && f['family'] != null)
        ProjectFont('${f['family']}', [
          for (final a in (f['fonts'] as YamlList?) ?? YamlList())
            if (a is YamlMap && a['asset'] != null)
              FontFile(
                '${a['asset']}',
                weight: int.tryParse('${a['weight'] ?? 400}') ?? 400,
                italic: a['style'] == 'italic',
              ),
        ]),
  ];
}

/// [pubspec] with [family] declared (replacing an older entry of it).
String setPubspecFont(String pubspec, String family, List<FontFile> files) {
  final e = YamlEditor(pubspec);
  final entry = {
    'family': family,
    'fonts': [
      for (final f in files)
        {
          'asset': f.asset,
          if (f.weight != 400) 'weight': f.weight,
          if (f.italic) 'style': 'italic',
        },
    ],
  };
  final doc = loadYaml(pubspec);
  final flutter = doc is YamlMap ? doc['flutter'] : null;
  if (flutter is! YamlMap) {
    e.update(
      ['flutter'],
      {
        'fonts': [entry],
      },
    );
    return e.toString();
  }
  final fonts = flutter['fonts'];
  if (fonts is! YamlList) {
    e.update(['flutter', 'fonts'], [entry]);
    return e.toString();
  }
  final i = fonts.indexWhere((f) => f is YamlMap && f['family'] == family);
  if (i >= 0) {
    e.update(['flutter', 'fonts', i], entry);
  } else {
    e.appendToList(['flutter', 'fonts'], entry);
  }
  return e.toString();
}

/// [pubspec] without [family].
String removePubspecFont(String pubspec, String family) {
  final doc = loadYaml(pubspec);
  final fonts = doc is YamlMap && doc['flutter'] is YamlMap ? doc['flutter']['fonts'] : null;
  if (fonts is! YamlList) return pubspec;
  final i = fonts.indexWhere((f) => f is YamlMap && f['family'] == family);
  if (i < 0) return pubspec;
  final e = YamlEditor(pubspec);
  if (fonts.length == 1) {
    e.remove(['flutter', 'fonts']);
  } else {
    e.remove(['flutter', 'fonts', i]);
  }
  return e.toString();
}

/// Weight from a font file name (`Poppins-SemiBold.ttf` → 600).
int weightFromFileName(String name) {
  final n = name.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  const words = {
    'extralight': 200,
    'ultralight': 200,
    'semibold': 600,
    'demibold': 600,
    'extrabold': 800,
    'ultrabold': 800,
    'thin': 100,
    'hairline': 100,
    'light': 300,
    'medium': 500,
    'bold': 700,
    'black': 900,
    'heavy': 900,
  };
  for (final w in words.entries) {
    if (n.contains(w.key)) return w.value;
  }
  final m = RegExp(r'(?<!\d)([1-9]00)(?!\d)').firstMatch(name);
  return m == null ? 400 : int.parse(m.group(1)!);
}

bool italicFromFileName(String name) => name.toLowerCase().contains('italic');

/// `Plus Jakarta Sans` → `plus_jakarta_sans` (asset folder and file names).
String fontSlug(String family) => family
    .trim()
    .toLowerCase()
    .replaceAll(RegExp('[^a-z0-9]+'), '_')
    .replaceAll(RegExp('^_|_\$'), '');

// ---------------------------------------------------------------- download

/// Downloads the static TTF files of a Google Fonts [family] (the weights it
/// has among [weights]). Throws [FontDownloadException] on failure.
Future<List<(int weight, Uint8List bytes)>> downloadGoogleFont(
  String family, {
  List<int> weights = const [400, 500, 600, 700],
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  // An old User-Agent makes the CSS API answer with TrueType files.
  client.userAgent = 'Mozilla/4.0';
  try {
    final uri = Uri.parse(
      'https://fonts.googleapis.com/css?family='
      '${Uri.encodeQueryComponent(family.trim()).replaceAll('%20', '+')}:${weights.join(',')}',
    );
    final res = await (await client.getUrl(uri)).close();
    final css = await res.transform(utf8.decoder).join();
    if (res.statusCode == 400) {
      throw FontDownloadException(trf('A fonte "{0}" não existe no Google Fonts.', [family]));
    }
    if (res.statusCode != 200) {
      throw FontDownloadException(trf('O Google Fonts respondeu {0}.', [res.statusCode]));
    }
    final out = <(int, Uint8List)>[];
    final faces = RegExp(r'@font-face\s*\{([^}]*)\}').allMatches(css);
    for (final f in faces) {
      final body = f.group(1)!;
      final w = int.tryParse(RegExp(r'font-weight:\s*(\d+)').firstMatch(body)?.group(1) ?? '');
      final url = RegExp(r'url\((https://[^)]+\.ttf)\)').firstMatch(body)?.group(1);
      if (w == null || url == null || body.contains('italic')) continue;
      final r = await (await client.getUrl(Uri.parse(url))).close();
      final bytes = await r.fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d));
      if (r.statusCode == 200) out.add((w, bytes.takeBytes()));
    }
    if (out.isEmpty) {
      throw FontDownloadException(trf('Nenhum arquivo da fonte "{0}" foi baixado.', [family]));
    }
    return out;
  } on SocketException {
    throw FontDownloadException(tr('Sem conexão com o Google Fonts (verifique a internet).'));
  } on HandshakeException {
    throw FontDownloadException(tr('Falha de conexão segura com o Google Fonts.'));
  } finally {
    client.close(force: true);
  }
}

class FontDownloadException implements Exception {
  const FontDownloadException(this.message);
  final String message;

  @override
  String toString() => message;
}

// ------------------------------------------------- Flutteryx (ThemeData)

ArgumentList? _themeDataArgs(Expression e) {
  // ThemeData(...), or ThemeData(...).copyWith(...) → the ThemeData call.
  if (e is MethodInvocation) {
    if (e.target == null && e.methodName.name == 'ThemeData') return e.argumentList;
    final t = e.target;
    if (t != null) return _themeDataArgs(t);
  }
  if (e is InstanceCreationExpression && e.constructorName.toSource() == 'ThemeData') {
    return e.argumentList;
  }
  return null;
}

Expression? _parseExpr(String source) {
  final unit = parseString(content: 'final x = $source;', throwIfDiagnostics: false).unit;
  final d = unit.declarations.firstOrNull;
  if (d is! TopLevelVariableDeclaration) return null;
  return d.variables.variables.first.initializer;
}

/// `fontFamily: '…'` of a `ThemeData(...)` source.
String? themeFontFamily(String themeSource) {
  final e = _parseExpr(themeSource);
  final args = e == null ? null : _themeDataArgs(e);
  for (final a in args?.arguments ?? const <Argument>[]) {
    if (a is NamedArgument && a.name.lexeme == 'fontFamily') {
      final v = a.argumentExpression;
      return v is SimpleStringLiteral ? v.value : null;
    }
  }
  return null;
}

/// [themeSource] with `fontFamily` set to [family] (null removes it). Null
/// when the theme is not a `ThemeData(...)` call.
String? setThemeFontFamily(String themeSource, String? family) {
  const shift = 'final x = '.length;
  final e = _parseExpr(themeSource);
  final args = e == null ? null : _themeDataArgs(e);
  if (args == null) return null;
  final value = family == null ? null : "'${family.replaceAll("'", r"\'")}'";
  for (final a in args.arguments) {
    if (a is NamedArgument && a.name.lexeme == 'fontFamily') {
      final start = a.offset - shift;
      if (value != null) {
        return themeSource.replaceRange(a.argumentExpression.offset - shift, a.end - shift, value);
      }
      // Remove the argument and its comma.
      var end = a.end - shift;
      final rest = themeSource.substring(end);
      final comma = RegExp(r'^\s*,[ \t]*').firstMatch(rest);
      if (comma != null) end += comma.end;
      return themeSource.replaceRange(start, end, '').replaceAll(RegExp(r'\(\s*\)'), '()');
    }
  }
  if (value == null) return themeSource;
  final at = args.leftParenthesis.end - shift;
  final sep = args.arguments.isEmpty ? '' : ', ';
  return themeSource.replaceRange(at, at, 'fontFamily: $value$sep');
}

/// [setThemeFontFamily] for the MaterialApp's `darkTheme:`. A bare
/// `ThemeData.dark(...)` (which takes no font) becomes the equivalent
/// `ThemeData(brightness: Brightness.dark, ...)` first. Null when the theme
/// is neither.
String? setDarkThemeFontFamily(String themeSource, String? family) {
  final direct = setThemeFontFamily(themeSource, family);
  if (direct != null) return direct;
  final e = _parseExpr(themeSource);
  if (e is! MethodInvocation ||
      e.methodName.name != 'dark' ||
      e.target is! SimpleIdentifier ||
      (e.target! as SimpleIdentifier).name != 'ThemeData') {
    return null;
  }
  if (family == null) return themeSource;
  final args = e.argumentList.arguments.map((a) => a.toSource()).join(', ');
  return setThemeFontFamily(
    'ThemeData(brightness: Brightness.dark${args.isEmpty ? '' : ', $args'})',
    family,
  );
}

// ---------------------------------------- FlutterFlow (flutter_flow_theme)

/// Text styles of FlutterFlow's typography, in two groups like its Theme
/// Settings › Typography (primary font for titles, secondary for texts).
const flutterFlowTitleStyles = [
  'displayLarge',
  'displayMedium',
  'displaySmall',
  'headlineLarge',
  'headlineMedium',
  'headlineSmall',
  'titleLarge',
  'titleMedium',
  'titleSmall',
];
const flutterFlowTextStyles = [
  'labelLarge',
  'labelMedium',
  'labelSmall',
  'bodyLarge',
  'bodyMedium',
  'bodySmall',
];

/// Font of a group of FlutterFlow text styles (null when not found).
String? flutterFlowFont(String themeSource, {required bool titles}) {
  for (final s in titles ? flutterFlowTitleStyles : flutterFlowTextStyles) {
    final m = RegExp("String get ${s}Family => '([^']+)';").firstMatch(themeSource);
    if (m != null) return m.group(1);
  }
  return null;
}

/// Sets the font of a group of FlutterFlow text styles. [custom] fonts are
/// bundled in pubspec.yaml (`TextStyle(fontFamily: …)`); the others come
/// from Google Fonts (`GoogleFonts.getFont(…)`).
String setFlutterFlowFont(
  String themeSource, {
  required bool titles,
  required String family,
  required bool custom,
}) {
  final f = family.replaceAll("'", r"\'");
  var out = themeSource;
  for (final s in titles ? flutterFlowTitleStyles : flutterFlowTextStyles) {
    out = out
        .replaceAll(RegExp("String get ${s}Family => '[^']*';"), "String get ${s}Family => '$f';")
        .replaceAll(
          RegExp('bool get ${s}IsCustom => (true|false);'),
          'bool get ${s}IsCustom => $custom;',
        )
        .replaceAllMapped(
          RegExp(
            'TextStyle get $s => '
            r"(GoogleFonts\.getFont\(\s*'[^']*',|GoogleFonts\.\w+\(|TextStyle\(\s*fontFamily:\s*'[^']*',)",
          ),
          (_) => custom
              ? "TextStyle get $s => TextStyle(fontFamily: '$f',"
              : "TextStyle get $s => GoogleFonts.getFont('$f',",
        );
  }
  return out;
}

/// `bodyMedium` → family, for the FlutterFlow preview.
Map<String, String> flutterFlowFontsByStyle(String themeSource) => {
  for (final m in RegExp("String get (\\w+)Family => '([^']+)';").allMatches(themeSource))
    m.group(1)!: m.group(2)!,
};
