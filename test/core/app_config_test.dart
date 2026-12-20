import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/app_config.dart';
import 'package:flutterloom/core/project/app_icons.dart';
import 'package:path/path.dart' as p;

/// A FlutterFlow-like project with android, ios, web and windows folders.
Directory makeProject() {
  final d = Directory.systemTemp.createTempSync('loom_appcfg_');
  void w(String rel, String text) {
    final f = File(p.join(d.path, rel));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(text);
  }

  w('pubspec.yaml', '''
name: devicedoc
description: A new Flutter project.

publish_to: 'none'

version: 2.3.0+8

dependencies:
  flutter:
    sdk: flutter
''');
  w('lib/main.dart', '''
import 'package:devicedoc/flutter_flow/nav/nav.dart';
import 'package:devicedoc_extra/x.dart';

void init() {
    Future.delayed(
      Duration(milliseconds: 2000),
      () => _appStateNotifier.stopShowingSplashImage(),
    );
}
''');
  w('lib/flutter_flow/nav/nav.dart', '''
final child = appStateNotifier.loading
    ? Container(
        color: FlutterFlowTheme.of(context).primary,
        child: Center(
          child: Image.asset(
            'assets/images/EXE_FLUTTERFLOW.png',
            width: 100,
          ),
        ),
      )
    : page;
''');
  w('test/a_test.dart', "import 'package:devicedoc/main.dart';\n");
  w('android/app/build.gradle', '''
android {
    namespace "com.devicedoc"
    defaultConfig {
        applicationId "com.devicedoc"
    }
}
''');
  w('android/app/src/main/AndroidManifest.xml', '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="devicedoc"
        android:icon="@mipmap/ic_launcher">
    </application>
</manifest>
''');
  w('android/app/src/main/kotlin/com/devicedoc/MainActivity.kt', '''
package com.devicedoc

import io.flutter.embedding.android.FlutterActivity

class MainActivity: FlutterActivity()
''');
  w('ios/Runner/Info.plist', '''
	<key>CFBundleDisplayName</key>
	<string>devicedoc</string>
	<key>CFBundleName</key>
	<string>devicedoc</string>
''');
  w('ios/Runner.xcodeproj/project.pbxproj', '''
				PRODUCT_BUNDLE_IDENTIFIER = com.devicedoc;
				PRODUCT_BUNDLE_IDENTIFIER = com.devicedoc.RunnerTests;
''');
  w('web/index.html', '''
  <meta name="apple-mobile-web-app-title" content="devicedoc">
  <title> Device Doc </title>
''');
  w('web/manifest.json', '{\n    "name": "devicedoc",\n    "short_name": "devicedoc"\n}\n');
  w('windows/CMakeLists.txt', 'project(devicedoc LANGUAGES CXX)\nset(BINARY_NAME "devicedoc")\n');
  w('windows/runner/main.cpp', '  if (!window.CreateAndShow(L"devicedoc", origin, size)) {\n');
  w('windows/runner/Runner.rc', '''
            VALUE "FileDescription", "devicedoc" "\\0"
            VALUE "InternalName", "devicedoc" "\\0"
            VALUE "OriginalFilename", "devicedoc.exe" "\\0"
            VALUE "ProductName", "devicedoc" "\\0"
''');
  return d;
}

void main() {
  late Directory dir;
  String root() => dir.path;
  String? read(String rel) {
    final f = File(p.join(root(), rel));
    return f.existsSync() ? f.readAsStringSync() : null;
  }

  setUp(() => dir = makeProject());
  tearDown(() => dir.deleteSync(recursive: true));

  test('reads name, version, display name, package and platforms', () {
    final c = AppConfig.read(root());
    expect(c.name, 'devicedoc');
    expect(c.version, '2.3.0');
    expect(c.build, '8');
    expect(c.displayName, 'devicedoc');
    expect(c.packageId, 'com.devicedoc');
    expect(c.platforms, {'android', 'ios', 'web', 'windows'});
  });

  test('rename updates pubspec, imports and platform files', () {
    final plan = AppConfigPlan(read)
      ..renameProject('devicedoc', 'device_doc', ['lib/main.dart', 'test/a_test.dart']);
    applyPlan(root(), plan);
    expect(read('pubspec.yaml'), contains('name: device_doc\n'));
    expect(read('pubspec.yaml'), contains('version: 2.3.0+8'));
    expect(
      read('lib/main.dart'),
      contains("import 'package:device_doc/flutter_flow/nav/nav.dart';"),
    );
    // Another package that only starts with the same name is untouched.
    expect(read('lib/main.dart'), contains('package:devicedoc_extra/x.dart'));
    expect(read('test/a_test.dart'), contains('package:device_doc/main.dart'));
    expect(read('windows/CMakeLists.txt'), contains('project(device_doc LANGUAGES CXX)'));
    expect(read('windows/CMakeLists.txt'), contains('set(BINARY_NAME "device_doc")'));
    expect(read('windows/runner/Runner.rc'), contains('"OriginalFilename", "device_doc.exe"'));
    expect(
      read('android/app/src/main/AndroidManifest.xml'),
      contains('android:label="device_doc"'),
    );
    expect(read('web/manifest.json'), contains('"short_name": "device_doc"'));
    // A display name the user customised stays.
    expect(read('web/index.html'), contains('<title> Device Doc </title>'));
    expect(AppConfig.read(root()).name, 'device_doc');
  });

  test('display name, description and version', () {
    final plan = AppConfigPlan(read)
      ..setDisplayName('Device & Doc')
      ..setDescription('Ordens de serviço')
      ..setVersion('2.4.0', '9');
    applyPlan(root(), plan);
    expect(
      read('android/app/src/main/AndroidManifest.xml'),
      contains('android:label="Device &amp; Doc"'),
    );
    expect(read('ios/Runner/Info.plist'), contains('<string>Device &amp; Doc</string>'));
    // CFBundleName is the bundle name, not the display one.
    expect(read('ios/Runner/Info.plist'), contains('<string>devicedoc</string>'));
    expect(read('web/index.html'), contains('<title>Device &amp; Doc</title>'));
    expect(read('windows/runner/main.cpp'), contains('L"Device & Doc"'));
    expect(read('pubspec.yaml'), contains('version: 2.4.0+9'));
    expect(read('pubspec.yaml'), contains('description: Ordens de serviço'));
    expect(read('windows/CMakeLists.txt'), contains('BINARY_NAME "devicedoc"'));
  });

  test('package id: gradle, iOS and MainActivity moved to the new folder', () {
    final main = findMainActivity(root());
    expect(main, 'android/app/src/main/kotlin/com/devicedoc/MainActivity.kt');
    final plan = AppConfigPlan(read)
      ..setPackageId('com.devicedoc', 'br.com.antony.os', mainActivity: main);
    applyPlan(root(), plan);
    expect(read('android/app/build.gradle'), contains('namespace "br.com.antony.os"'));
    expect(read('android/app/build.gradle'), contains('applicationId "br.com.antony.os"'));
    expect(
      read('ios/Runner.xcodeproj/project.pbxproj'),
      contains('= br.com.antony.os.RunnerTests;'),
    );
    final moved = read('android/app/src/main/kotlin/br/com/antony/os/MainActivity.kt');
    expect(moved, startsWith('package br.com.antony.os\n'));
    expect(Directory(p.join(root(), 'android/app/src/main/kotlin/com')).existsSync(), isFalse);
  });

  test('validation', () {
    expect(validatePackageName('device_doc'), isNull);
    expect(validatePackageName('Device'), isNotNull);
    expect(validatePackageName('class'), isNotNull);
    expect(validatePackageId('com.a.b'), isNull);
    expect(validatePackageId('app'), isNotNull);
    expect(validateVersion('1.2.3', '4'), isNull);
    expect(validateVersion('1.2', '4'), isNotNull);
    expect(platformOfDevice('android-arm64'), 'android');
    expect(platformOfDevice('web-javascript'), 'web');
    expect(platformOfBuild('apk'), 'android');
  });

  test('FlutterFlow splash: image, color and duration', () {
    final s = FfSplash.read(read('lib/main.dart'), read('lib/flutter_flow/nav/nav.dart'))!;
    expect(s.image, 'assets/images/EXE_FLUTTERFLOW.png');
    expect(s.durationMs, 2000);
    expect(s.color, 'FlutterFlowTheme.of(context).primary');
    final main = FfSplash.setDuration(read('lib/main.dart')!, 3500);
    expect(main, contains('Duration(milliseconds: 3500)'));
    var nav = FfSplash.setImage(read('lib/flutter_flow/nav/nav.dart')!, 'assets/images/logo.png');
    nav = FfSplash.setColor(nav, 'Color(0xFF000000)');
    final again = FfSplash.read(main, nav)!;
    expect(again.image, 'assets/images/logo.png');
    expect(again.color, 'Color(0xFF000000)');
    expect(again.durationMs, 3500);
  });

  test('native splash is offered even without the package', () {
    final none = NativeSplash.read(read, hasPackage: false)!;
    expect(none.installed, isFalse);
    expect(none.file, 'flutter_native_splash.yaml');
    File(p.join(root(), 'flutter_native_splash.yaml'))
        .writeAsStringSync('flutter_native_splash:\n  color: "#121212"\n');
    final own = NativeSplash.read(read, hasPackage: true)!;
    expect(own.installed, isTrue);
    expect(own.color, '#121212');
  });

  test('native splash config is created or updated', () {
    const ns = NativeSplash(file: 'flutter_native_splash.yaml');
    final created = ns.write(null, color: '#121212', image: 'assets/splash/logo.png');
    expect(
      created,
      'flutter_native_splash:\n  color: "#121212"\n  image: assets/splash/logo.png\n'
      // Android 12+ reads only its own section.
      '  android_12:\n    color: "#121212"\n',
    );
    // A config without that section gets it.
    final added = ns.write('flutter_native_splash:\n  color: "#000000"\n', color: '#121212');
    expect(added, contains('android_12:'));
    expect(added, isNot(contains('#000000')));
    final updated = ns.write(
      'flutter_native_splash:\n  color: "#000000"\n  android_12:\n    color: "#000000"\n',
      color: '#121212',
    );
    expect(updated, contains('color: "#121212"'));
    expect(updated, isNot(contains('#000000')));
  });

  test('a native splash kept in step with the launch screen is marked', () {
    const yaml = 'flutter_native_splash:\n  color: "#121212"\n';
    final marked = markNativeSplash(yaml, managed: true);
    expect(marked, startsWith(nativeSplashMark));
    expect(markNativeSplash(marked, managed: true), marked);
    final read = NativeSplash.read((_) => marked, hasPackage: true)!;
    expect(read.managed, isTrue);
    expect(read.configured, isFalse);
    expect(markNativeSplash(marked, managed: false), yaml);
    expect(NativeSplash.read((_) => yaml, hasPackage: true)!.configured, isTrue);
  });

  test('native splash dark color goes in both sections', () {
    const ns = NativeSplash(file: 'flutter_native_splash.yaml');
    final created = ns.write(null, color: '#FFFFFF', colorDark: '#121212');
    expect(created, contains('  color_dark: "#121212"'));
    expect(created, contains('    color_dark: "#121212"'));
    expect(NativeSplash.read((_) => created, hasPackage: true)!.colorDark, '#121212');
    final updated = ns.write(
      'flutter_native_splash:\n  color: "#000000"\n',
      color: '#FFFFFF',
      colorDark: '#222222',
    );
    expect('color_dark: "#222222"'.allMatches(updated).length, 2);
  });

  test('native splash is turned off per platform', () {
    const ns = NativeSplash(file: 'flutter_native_splash.yaml');
    NativeSplash readBack(String yaml) => NativeSplash.read((_) => yaml, hasPackage: true)!;
    final created = ns.write(null, color: '#121212', platforms: {'android': true, 'web': false});
    expect(created, contains('web: false'));
    expect(created, isNot(contains('android:')));
    expect(readBack(created).platforms, {'android': true, 'ios': true, 'web': false});
    final back = ns.write(created, color: '#121212', platforms: {'web': true, 'ios': false});
    expect(back, isNot(contains('web:')));
    expect(readBack(back).platforms, {'android': true, 'ios': false, 'web': true});
  });

  test('FlutterFlow launch image size: wrapped as FlutterFlow writes it, then changed', () {
    const nav = '''
          final child = appStateNotifier.loading
              ? Container(
                  color: Color(0xFF1A1A1A),
                  child: Image.asset(
                    'assets/images/logo.png',
                    fit: BoxFit.none,
                  ),
                )
              : page;
''';
    expect(FfSplash.read('', nav)!.size, isNull);
    final sized = FfSplash.setSize(nav, 0.3);
    expect(sized, contains('width: MediaQuery.sizeOf(context).width * 0.3'));
    expect(sized, contains('height: MediaQuery.sizeOf(context).height * 0.3'));
    expect(sized, contains("Image.asset('assets/images/logo.png'"));
    expect(FfSplash.read('', sized)!.size, 0.3);
    final again = FfSplash.setSize(sized, 0.6);
    expect(FfSplash.read('', again)!.size, 0.6);
    expect('Center('.allMatches(again).length, 1);
  });

  test('native splash image fit is written for Android, iOS and Web and read back', () {
    const ns = NativeSplash(file: 'flutter_native_splash.yaml');
    NativeSplash readBack(String yaml) => NativeSplash.read((_) => yaml, hasPackage: true)!;

    final created = ns.write(null, color: '#121212', image: 'a.png', fit: SplashFit.stretch);
    expect(created, contains('android_gravity: fill'));
    expect(created, contains('ios_content_mode: scaleToFill'));
    expect(created, contains('web_image_mode: stretch'));
    expect(readBack(created).fit, SplashFit.stretch);

    final centered = ns.write(created, color: '#121212', fit: SplashFit.center);
    expect(centered, contains('web_image_mode: center'));
    expect(readBack(centered).fit, SplashFit.center);

    // No fit given: the current one is kept.
    final kept = ns.write(created, color: '#FF0000');
    expect(readBack(kept).fit, SplashFit.stretch);
    expect(readBack('flutter_native_splash:\n  color: "#121212"\n').fit, SplashFit.center);
  });

  test('ico header lists every size', () {
    final ico = buildIco([16, 256], [Uint8List(10), Uint8List(20)]);
    final b = ByteData.sublistView(ico);
    expect(b.getUint16(4, Endian.little), 2);
    expect(ico[6], 16);
    expect(ico[6 + 16], 0); // 256 is written as 0
    expect(b.getUint32(6 + 12, Endian.little), 6 + 32);
    expect(ico.length, 6 + 32 + 30);
  });

  testWidgets('icons are generated for each platform folder', (tester) async {
    await tester.runAsync(() async {
      // A 2x1 red PNG made with the engine.
      final gen = await IconGenerator.fromBytes(await _redPng());
      for (final d in ['web/icons', 'android/app/src/main/res', 'windows/runner/resources']) {
        Directory(p.join(root(), d)).createSync(recursive: true);
      }
      final app = await gen.writeAppIcons(root());
      final web = await gen.writeWebIcons(root());
      gen.dispose();
      expect(app, contains('android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png'));
      expect(app, contains('windows/runner/resources/app_icon.ico'));
      final xxx = File(p.join(root(), 'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png'));
      expect(pngWidth(xxx.readAsBytesSync()), 192);
      expect(web, ['web/favicon.png']);
      expect(pngWidth(File(p.join(root(), 'web/favicon.png')).readAsBytesSync()), 32);
    });
  });
}

Future<Uint8List> _redPng() async {
  final gen = await IconGenerator.fromBytes(
    // 1x1 opaque PNG.
    Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, //
      0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x02, 0x00, 0x00, 0x00, 0x90,
      0x77, 0x53, 0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8,
      0xCF, 0xC0, 0x00, 0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D, 0xB0, 0x00, 0x00, 0x00,
      0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ]),
  );
  final out = await gen.png(64);
  gen.dispose();
  return out;
}
