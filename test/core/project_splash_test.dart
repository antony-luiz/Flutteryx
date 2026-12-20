import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/app_splash_codec.dart';
import 'package:flutterloom/core/project/project_splash.dart';
import 'package:path/path.dart' as p;

/// The launch screen a project shows, read for the start screen's
/// miniatures: FlutterFlow's, the app's (AppSplash) or the native one.
void main() {
  late Directory root;

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  setUp(() => root = Directory.systemTemp.createTempSync('loom_splash_'));

  const theme = '''
class LightModeTheme extends AppTheme {
  late Color primary = const Color(0xFF121212);
  late Color primaryBackground = const Color(0xFFFAF7F2);
}

class DarkModeTheme extends AppTheme {
  late Color primary = const Color(0xFFFFFFFF);
}
''';

  test('none', () {
    write('pubspec.yaml', 'name: a\n');
    expect(readProjectSplash(root.path), isNull);
  });

  test("FlutterFlow's launch image: a theme color and the image", () {
    write('lib/flutter_flow/flutter_flow_theme.dart', theme);
    write('assets/images/logo.png', 'png');
    write('lib/main.dart', '''
Future.delayed(Duration(milliseconds: 1000), () => _appStateNotifier.stopShowingSplashImage());
''');
    write('lib/flutter_flow/nav/nav.dart', '''
          final child = appStateNotifier.loading
              ? Container(
                  color: FlutterFlowTheme.of(context).primary,
                  child: Center(
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: MediaQuery.sizeOf(context).width * 0.6,
                      height: MediaQuery.sizeOf(context).height * 0.6,
                      fit: BoxFit.contain,
                    ),
                  ),
                )
              : page;
''');
    // A native splash too: FlutterFlow's is the one seen last.
    write('flutter_native_splash.yaml', 'flutter_native_splash:\n  color: "#000000"\n');
    final s = readProjectSplash(root.path)!;
    expect(s.color, const Color(0xFF121212));
    expect(s.image, p.normalize(p.join(root.path, 'assets/images/logo.png')));
    expect(s.size, 0.6);
  });

  test("the app's launch screen wins over the native one; the theme background resolved", () {
    write('lib/theme/app_theme.dart', theme);
    write('lib/main.dart', '''
MaterialApp(theme: ThemeData(scaffoldBackgroundColor: LightModeTheme().primaryBackground));
''');
    write(
      appSplashFile,
      setAppSplashSettings(
        appSplashSource,
        const AppSplashSettings(image: 'assets/images/missing.png', size: 0.3),
      ),
    );
    write('flutter_native_splash.yaml', 'flutter_native_splash:\n  color: "#000000"\n');
    final s = readProjectSplash(root.path)!;
    expect(s.color, const Color(0xFFFAF7F2));
    expect(s.image, isNull); // the file isn't there
    expect(s.size, 0.3);
  });

  test('only the native splash', () {
    write('flutter_native_splash.yaml', 'flutter_native_splash:\n  color: "#0e7490"\n');
    final s = readProjectSplash(root.path)!;
    expect(s.color, const Color(0xFF0E7490));
    expect(s.image, isNull);
  });

  test('colors written in other ways', () {
    write(
      appSplashFile,
      setAppSplashSettings(appSplashSource, const AppSplashSettings(color: 'Colors.black')),
    );
    expect(readProjectSplash(root.path)!.color, const Color(0xFF000000));
    write(
      appSplashFile,
      setAppSplashSettings(appSplashSource, const AppSplashSettings(color: 'AppState().cor')),
    );
    expect(readProjectSplash(root.path)!.color, isNull); // a variable: unknown
  });

  test('a launch screen color that would vanish in the miniature keeps the gray outline', () {
    const dark = Color(0xFF0B0B0C);
    const light = Color(0xFFFFFFFF);
    expect(splashTint(const Color(0xFF0E7490), dark), const Color(0xFF0E7490));
    expect(splashTint(const Color(0xFF000000), dark), isNull);
    expect(splashTint(const Color(0xFFFFFFFF), light), isNull);
    expect(splashTint(const Color(0xFF000000), light), const Color(0xFF000000));
    expect(splashTint(null, dark), isNull);
  });
}
