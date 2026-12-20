import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/codec/expr_eval.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/theme/dark_mode.dart';

const _theme = '''
// ignore_for_file: overridden_fields, annotate_overrides

import 'package:flutter/material.dart';

abstract class FlutterFlowTheme {
  static FlutterFlowTheme of(BuildContext context) {
    return LightModeTheme();
  }

  late Color primary;
  late Color primaryText;
  late Color primaryBackground;
}

class LightModeTheme extends FlutterFlowTheme {
  late Color primary = const Color(0xFF4B39EF);
  late Color primaryText = const Color(0xFF14181B);
  late Color primaryBackground = const Color(0xFFF1F4F8);
}

abstract class Typography {}
''';

const _main = '''
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MyApp());
}

class _MyAppState extends State<MyApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void setThemeMode(ThemeMode mode) => safeSetState(() {
        _themeMode = mode;
      });

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      theme: ThemeData(brightness: Brightness.light),
      themeMode: _themeMode,
    );
  }
}
''';

bool _parses(String src) => parseString(content: src, throwIfDiagnostics: false).errors.isEmpty;

void main() {
  test('FlutterFlow dark mode: DarkModeTheme, of() by brightness, saved mode', () {
    expect(ffHasDarkMode(_theme), isFalse);
    final on = ffEnableDarkMode(_theme);
    expect(_parses(on), isTrue, reason: on);
    expect(ffHasDarkMode(on), isTrue);
    expect(on, contains('class DarkModeTheme extends FlutterFlowTheme'));
    expect(on, contains('Brightness.dark'));
    expect(on, contains('? DarkModeTheme()'));
    expect(on, contains("import 'package:shared_preferences/shared_preferences.dart';"));
    expect(on, contains('static Future initialize() async'));
    // Dark utility colors like FlutterFlow; the brand color stays.
    final dark = FlutterFlowPalette.fromSource(on, dark: true)!;
    expect(dark.colors['primaryText'], const Color(0xFFFFFFFF));
    expect(dark.colors['primaryBackground'], const Color(0xFF1D2428));
    expect(dark.colors['primary'], const Color(0xFF4B39EF));
    expect(FlutterFlowPalette.fromSource(on)!.colors['primaryText'], const Color(0xFF14181B));
    expect(ffEnableDarkMode(on), on);

    final off = ffDisableDarkMode(on);
    expect(_parses(off), isTrue, reason: off);
    expect(ffHasDarkMode(off), isFalse);
    expect(off, contains('return LightModeTheme();'));

    final main = ffMainDarkMode(_main);
    expect(_parses(main), isTrue, reason: main);
    expect(main, contains('ThemeMode _themeMode = FlutterFlowTheme.themeMode;'));
    expect(main, contains('await FlutterFlowTheme.initialize();'));
    expect(main, contains('FlutterFlowTheme.saveThemeMode(mode);'));
    expect(main, contains('darkTheme: ThemeData('));
    expect(ffMainDarkMode(main), main);
  });

  test('Flutteryx dark mode: runApp rebuilds, dark theme from the seed', () {
    const m = 'void main() {\n  runApp(const NavApp());\n}\n';
    final on = flutteryxRunAppDarkMode(m);
    expect(on, contains('ListenableBuilder(listenable: AppThemeMode.mode'));
    expect(flutteryxRunAppLightOnly(on), m);
    expect(
      flutteryxDarkTheme('ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true)'),
      'ThemeData(colorSchemeSeed: Colors.teal, brightness: Brightness.dark, useMaterial3: true)',
    );
    expect(flutteryxDarkTheme(null), 'ThemeData.dark(useMaterial3: true)');
  });

  test('Flutteryx darkTheme keeps the light theme font', () {
    expect(
      flutteryxDarkTheme("ThemeData(fontFamily: 'Poppins', colorSchemeSeed: Colors.teal)"),
      "ThemeData(fontFamily: 'Poppins', colorSchemeSeed: Colors.teal, "
      'brightness: Brightness.dark, useMaterial3: true)',
    );
    expect(
      flutteryxDarkTheme("ThemeData(fontFamily: 'Poppins')"),
      "ThemeData(fontFamily: 'Poppins', brightness: Brightness.dark, useMaterial3: true)",
    );
  });

  test('the light/dark action reads and writes both styles', () {
    final flow = parseFlow(
      parseExpression('''() {
        setDarkModeSetting(context, ThemeMode.dark);
        AppThemeMode.set(ThemeMode.light);
      }''')!
          as ExprFunction,
    );
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.map((s) => (s.kind, s.title, s.named)), [
      (StepKind.themeMode, 'dark', true),
      (StepKind.themeMode, 'light', false),
    ]);
    expect(steps[0].toDart(), 'setDarkModeSetting(context, ThemeMode.dark);');
    expect(steps[1].toDart(), 'AppThemeMode.set(ThemeMode.light);');
  });

  test('Flutteryx theme colors: light and dark presets; follow the device', () {
    final light = appThemeSource();
    expect(_parses(light), isTrue);
    expect(light, contains('abstract class AppTheme'));
    expect(light, contains('late Color primary = const Color(0xFF4B39EF);'));
    expect(ffHasDarkMode(light), isFalse);
    final both = appThemeSource(dark: true);
    expect(_parses(both), isTrue, reason: both);
    expect(both, contains('class DarkModeTheme extends AppTheme'));
    expect(both, isNot(contains('SharedPreferences')));
    final dark = FlutterFlowPalette.fromSource(both, dark: true)!;
    expect(dark.colors['primaryBackground'], const Color(0xFF1D2428));
    expect(dark.colors['accent4'], const Color(0xB2262D34));

    final ff = ffEnableDarkMode(_theme);
    expect(followsDeviceMode(ff), isTrue);
    final ffOff = setFollowDeviceMode(ff, false);
    expect(followsDeviceMode(ffOff), isFalse);
    expect(ffOff, contains('? ThemeMode.light'));
    expect(setFollowDeviceMode(ffOff, true), ff);
    expect(followsDeviceMode(appThemeModeSource), isTrue);
    expect(
      setFollowDeviceMode(appThemeModeSource, false),
      contains('ValueNotifier<ThemeMode>(ThemeMode.light)'),
    );
  });

  test('runApp with the app under other widgets is gated too, and undone', () {
    const plain = 'void main() {\n  runApp(const MyApp());\n}\n';
    const scoped = 'void main() {\n  runApp(AppStateScope(child: const MyApp()));\n}\n';
    final a = flutteryxRunAppDarkMode(plain);
    expect(a, contains('runApp(ListenableBuilder(listenable: AppThemeMode.mode, '));
    expect(a, contains('builder: (context, _) => MyApp()));'));
    final b = flutteryxRunAppDarkMode(scoped);
    expect(
      b,
      contains(
        'runApp(AppStateScope(child: ListenableBuilder(listenable: AppThemeMode.mode, '
        'builder: (context, _) => MyApp())));',
      ),
    );
    // Already gated: untouched. And back to the light-only form.
    expect(flutteryxRunAppDarkMode(b), b);
    expect(flutteryxRunAppLightOnly(a), plain);
    expect(flutteryxRunAppLightOnly(b), scoped);
  });

  test('darkTheme keeps a seed written as a member (LightModeTheme().primary)', () {
    expect(
      flutteryxDarkTheme('ThemeData(colorSchemeSeed: LightModeTheme().primary, x: 1)'),
      contains('colorSchemeSeed: LightModeTheme().primary,'),
    );
    expect(
      flutteryxDarkTheme('ThemeData(colorSchemeSeed: Colors.indigo)'),
      contains('colorSchemeSeed: Colors.indigo,'),
    );
    expect(
      flutteryxDarkTheme(
        'ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Color(0xFF112233)))',
      ),
      contains('colorSchemeSeed: Color(0xFF112233),'),
    );
  });
}
