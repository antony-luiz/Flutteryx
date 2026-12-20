import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../edits/widget_ops.dart' show ensureImport;
import 'font_codec.dart' show setDarkThemeFontFamily, themeFontFamily;

/// Light / dark mode of a project, like FlutterFlow's "Dark Mode" setting.
///
/// FlutterFlow projects: a `DarkModeTheme` class next to `LightModeTheme` in
/// `flutter_flow_theme.dart`, `FlutterFlowTheme.of` picking by brightness,
/// the chosen mode saved in SharedPreferences, and `darkTheme` in main.dart.
/// Flutteryx projects: `lib/theme/app_theme_mode.dart` (a ThemeMode
/// notifier) and `darkTheme` / `themeMode` on the MaterialApp.

// FlutterFlow ----------------------------------------------------------------

bool ffHasDarkMode(String themeSource) => themeSource.contains('class DarkModeTheme ');

/// FlutterFlow's default dark colors for the utility colors.
const _ffDarkDefaults = {
  'accent4': 0xB2262D34,
  'alternate': 0xFF262D34,
  'primaryText': 0xFFFFFFFF,
  'secondaryText': 0xFF95A1AC,
  'primaryBackground': 0xFF1D2428,
  'secondaryBackground': 0xFF14181B,
};

ClassDeclaration? _class(CompilationUnit unit, String name) {
  for (final d in unit.declarations) {
    if (d is ClassDeclaration && d.namePart.typeName.lexeme == name) return d;
  }
  return null;
}

String _hex(int v) => '0x${v.toRadixString(16).padLeft(8, '0').toUpperCase()}';

const _ffOfLight = 'return LightModeTheme();';
const _ffOfBoth =
    'return Theme.of(context).brightness == Brightness.dark\n'
    '        ? DarkModeTheme()\n'
    '        : LightModeTheme();';

const _ffPrefs =
    "const kThemeModeKey = '__theme_mode__';\n"
    '\n'
    'SharedPreferences? _prefs;\n'
    '\n';

const _ffStatics =
    '  static Future initialize() async =>\n'
    '      _prefs = await SharedPreferences.getInstance();\n'
    '\n'
    '  static ThemeMode get themeMode {\n'
    '    final darkMode = _prefs?.getBool(kThemeModeKey);\n'
    '    return darkMode == null\n'
    '        ? ThemeMode.system\n'
    '        : darkMode\n'
    '            ? ThemeMode.dark\n'
    '            : ThemeMode.light;\n'
    '  }\n'
    '\n'
    '  static void saveThemeMode(ThemeMode mode) => mode == ThemeMode.system\n'
    '      ? _prefs?.remove(kThemeModeKey)\n'
    '      : _prefs?.setBool(kThemeModeKey, mode == ThemeMode.dark);\n'
    '\n';

/// Adds the dark theme to `flutter_flow_theme.dart` (a copy of the light
/// one with FlutterFlow's dark utility colors). [base] `AppTheme` is the
/// Flutteryx theme file, without FlutterFlow's saved mode ([persist]).
String ffEnableDarkMode(
  String themeSource, {
  String base = 'FlutterFlowTheme',
  bool persist = true,
}) {
  if (ffHasDarkMode(themeSource)) return themeSource;
  final unit = parseString(content: themeSource, throwIfDiagnostics: false).unit;
  final light = _class(unit, 'LightModeTheme');
  final baseClass = _class(unit, base);
  if (light == null || baseClass == null) return themeSource;
  var dark = themeSource
      .substring(light.offset, light.end)
      .replaceFirst('class LightModeTheme', 'class DarkModeTheme');
  for (final e in _ffDarkDefaults.entries) {
    dark = dark.replaceFirstMapped(
      RegExp('(late Color ${e.key} = (?:const )?Color\\()0x[0-9A-Fa-f]{6,8}'),
      (m) => '${m[1]}${_hex(e.value)}',
    );
  }
  final baseBody = baseClass.body;
  if (baseBody is! BlockClassBody) return themeSource;
  var out = themeSource.replaceRange(light.end, light.end, '\n\n$dark');
  if (!persist) return out.replaceFirst(_ffOfLight, _ffOfBoth);
  // Statics go right after `abstract class FlutterFlowTheme {`.
  if (!out.contains('static Future initialize()')) {
    out = out.replaceRange(baseBody.leftBracket.end, baseBody.leftBracket.end, '\n$_ffStatics');
  }
  out = out.replaceFirst(_ffOfLight, _ffOfBoth);
  if (!out.contains('kThemeModeKey =')) {
    out = out.replaceRange(baseClass.offset, baseClass.offset, _ffPrefs);
  }
  return ensureImport(out, 'package:shared_preferences/shared_preferences.dart');
}

/// Removes the dark theme: every page is light again.
String ffDisableDarkMode(String themeSource) {
  final unit = parseString(content: themeSource, throwIfDiagnostics: false).unit;
  final dark = _class(unit, 'DarkModeTheme');
  var out = themeSource;
  if (dark != null) {
    var start = dark.offset;
    while (start > 0 && (out[start - 1] == '\n' || out[start - 1] == '\r')) {
      start--;
    }
    out = out.replaceRange(start, dark.end, '');
  }
  return out.replaceFirst(
    RegExp(
      r'return Theme\.of\(context\)\.brightness == Brightness\.dark\s*\?\s*DarkModeTheme\(\)\s*:\s*LightModeTheme\(\);',
    ),
    _ffOfLight,
  );
}

/// main.dart of a FlutterFlow app: reads the saved mode, saves it on change
/// and gives the MaterialApp a dark theme.
String ffMainDarkMode(String main) {
  var out = main.replaceFirst(
    'ThemeMode _themeMode = ThemeMode.system;',
    'ThemeMode _themeMode = FlutterFlowTheme.themeMode;',
  );
  if (!out.contains('FlutterFlowTheme.initialize()')) {
    out = out.replaceFirstMapped(
      RegExp(r'([ \t]*)WidgetsFlutterBinding\.ensureInitialized\(\);'),
      (m) => '${m[0]}\n${m[1]}\n${m[1]}await FlutterFlowTheme.initialize();',
    );
  }
  if (!out.contains('FlutterFlowTheme.saveThemeMode(mode)')) {
    out = out.replaceFirstMapped(
      RegExp(r'([ \t]*)_themeMode = mode;'),
      (m) => '${m[0]}\n${m[1]}FlutterFlowTheme.saveThemeMode(mode);',
    );
  }
  if (!out.contains('darkTheme:')) {
    out = out.replaceFirstMapped(
      RegExp(r'([ \t]*)themeMode: _themeMode,'),
      (m) =>
          '${m[1]}darkTheme: ThemeData(\n${m[1]}  brightness: Brightness.dark,\n'
          '${m[1]}  useMaterial3: false,\n${m[1]}),\n${m[0]}',
    );
  }
  return out;
}

// Flutteryx ------------------------------------------------------------------

const appThemeModeFile = 'lib/theme/app_theme_mode.dart';

const appThemeModeSource =
    "import 'package:flutter/material.dart';\n"
    '\n'
    '/// Light / dark mode of the app (written by Flutteryx). Change it with\n'
    '/// `AppThemeMode.set(ThemeMode.dark)`; the app is rebuilt with it.\n'
    'class AppThemeMode {\n'
    '  AppThemeMode._();\n'
    '\n'
    '  static final mode = ValueNotifier<ThemeMode>(ThemeMode.system);\n'
    '\n'
    '  static void set(ThemeMode m) => mode.value = m;\n'
    '}\n';

final _gateInRunApp = RegExp(
  r'(?:const\s+)?ListenableBuilder\(\s*listenable:\s*AppThemeMode\.mode,\s*builder:\s*\(context,\s*_\)\s*=>\s*(\w+)\(\s*\),?\s*\)',
);

/// Rebuilds the app when the mode changes: the app widget inside `runApp`,
/// bare (`runApp(const App())`) or under other widgets
/// (`runApp(AppStateScope(child: const App()))`), goes under
/// `ListenableBuilder(listenable: AppThemeMode.mode, builder: …)`.
String flutteryxRunAppDarkMode(String main) {
  if (main.contains('AppThemeMode.mode,')) return main;
  final start = main.indexOf('runApp(');
  final end = start < 0 ? -1 : main.indexOf(';', start);
  if (end < 0) return main;
  final call = main.substring(start, end);
  // The innermost widget created with no arguments is the app.
  final app = RegExp(r'(?:const\s+)?([A-Z]\w*)\(\s*\)').allMatches(call).lastOrNull;
  if (app == null) return main;
  final gated = call.replaceRange(
    app.start,
    app.end,
    'ListenableBuilder(listenable: AppThemeMode.mode, builder: (context, _) => ${app[1]}())',
  );
  return main.replaceRange(start, end, gated);
}

String flutteryxRunAppLightOnly(String main) => main
    .replaceFirstMapped(_gateInRunApp, (m) => 'const ${m[1]}()')
    // The app alone in runApp goes back to one line (no trailing comma left
    // by the formatter).
    .replaceFirstMapped(
      RegExp(r'runApp\(\s*const\s+(\w+)\(\s*\),?\s*\)'),
      (m) => 'runApp(const ${m[1]}())',
    );

/// `darkTheme:` for a Flutteryx MaterialApp: the light theme's seed color
/// and font with a dark brightness.
String flutteryxDarkTheme(String? themeSource) {
  final seed = RegExp(r'(?:colorSchemeSeed|seedColor)\s*:\s*([^,()]+(?:\([^()]*\))?(?:\.\w+)*)')
      .firstMatch(themeSource ?? '')?[1]
      ?.trim();
  final dark = seed == null
      ? 'ThemeData.dark(useMaterial3: true)'
      : 'ThemeData(colorSchemeSeed: $seed, brightness: Brightness.dark, useMaterial3: true)';
  final font = themeSource == null ? null : themeFontFamily(themeSource);
  return font == null ? dark : setDarkThemeFontFamily(dark, font) ?? dark;
}

// Theme colors of a Flutteryx app (same shape as FlutterFlow's) ---------------

const appThemeFile = 'lib/theme/app_theme.dart';

/// FlutterFlow's default colors (light; the dark ones come from
/// [ffEnableDarkMode]).
const appThemeLightColors = {
  'primary': 0xFF4B39EF,
  'secondary': 0xFF39D2C0,
  'tertiary': 0xFFEE8B60,
  'alternate': 0xFFE0E3E7,
  'primaryText': 0xFF14181B,
  'secondaryText': 0xFF57636C,
  'primaryBackground': 0xFFF1F4F8,
  'secondaryBackground': 0xFFFFFFFF,
  'accent1': 0x4C4B39EF,
  'accent2': 0x4D39D2C0,
  'accent3': 0x4DEE8B60,
  'accent4': 0xCCFFFFFF,
  'success': 0xFF249689,
  'warning': 0xFFF9CF58,
  'error': 0xFFFF5963,
  'info': 0xFFFFFFFF,
};

/// `lib/theme/app_theme.dart`: `AppTheme.of(context).primary`, with a light
/// theme (and the dark one when [dark]).
String appThemeSource({bool dark = false}) {
  final b = StringBuffer()
    ..writeln('// ignore_for_file: overridden_fields, annotate_overrides')
    ..writeln()
    ..writeln("import 'package:flutter/material.dart';")
    ..writeln()
    ..writeln('/// Colors of the app theme, light and dark (edited in Flutteryx › Tema).')
    ..writeln('/// Use them as `AppTheme.of(context).primary`.')
    ..writeln('abstract class AppTheme {')
    ..writeln('  static AppTheme of(BuildContext context) {')
    ..writeln('    $_ffOfLight')
    ..writeln('  }')
    ..writeln();
  for (final n in appThemeLightColors.keys) {
    b.writeln('  late Color $n;');
  }
  b
    ..writeln('}')
    ..writeln()
    ..writeln('class LightModeTheme extends AppTheme {');
  for (final e in appThemeLightColors.entries) {
    b.writeln('  late Color ${e.key} = const Color(${_hex(e.value)});');
  }
  b.writeln('}');
  final light = b.toString();
  return dark ? ffEnableDarkMode(light, base: 'AppTheme', persist: false) : light;
}

// Follow the device's light/dark setting ---------------------------------------

final _ffSystem = RegExp(r'(darkMode == null\s*\?\s*)ThemeMode\.(system|light)');
final _fxSystem = RegExp(r'ValueNotifier<ThemeMode>\(ThemeMode\.(system|light)\)');

/// The app starts in the device's mode (else light until changed), read
/// from FlutterFlow's theme file or the Flutteryx AppThemeMode helper.
bool followsDeviceMode(String source) {
  final ff = _ffSystem.firstMatch(source);
  if (ff != null) return ff[2] == 'system';
  return _fxSystem.firstMatch(source)?[1] == 'system';
}

String setFollowDeviceMode(String source, bool on) {
  final mode = on ? 'system' : 'light';
  if (_ffSystem.hasMatch(source)) {
    return source.replaceFirstMapped(_ffSystem, (m) => '${m[1]}ThemeMode.$mode');
  }
  return source.replaceFirstMapped(_fxSystem, (_) => 'ValueNotifier<ThemeMode>(ThemeMode.$mode)');
}
