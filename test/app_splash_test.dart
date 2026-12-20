import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/app_splash_codec.dart';
import 'package:flutterloom/core/project/app_config.dart' show nativeSplashMark;
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// The launch screen drawn by Flutter (lib/widgets/app_splash.dart): its
/// settings, MaterialApp's builder, and analyze clean before and after it
/// is removed.
void main() {
  test('settings are written in the helper and read back', () {
    final s = appSplashSettingsOf(appSplashSource);
    expect(s.image, isNull);
    expect(s.durationMs, 1500);
    expect(s.size, 0.3);
    expect(s.platforms.values.every((x) => x), isTrue);

    final out = setAppSplashSettings(
      appSplashSource,
      s.copyWith(
        image: 'assets/images/logo.png',
        color: 'Colors.black',
        durationMs: 2500,
        size: 0.2,
        platforms: {...s.platforms, 'windows': false, 'web': false},
      ),
    );
    expect(out, contains("static const image = 'assets/images/logo.png';"));
    expect(out, contains('static Color backgroundColor(BuildContext context) => Colors.black;'));
    expect(out, contains('static const windows = false;'));
    final back = appSplashSettingsOf(out);
    expect(back.image, 'assets/images/logo.png');
    expect(back.color, 'Colors.black');
    expect(back.durationMs, 2500);
    expect(back.size, 0.2);
    expect(back.platforms['windows'], isFalse);
    expect(back.platforms['web'], isFalse);
    expect(back.platforms['android'], isTrue);

    // Its own size.
    final own = setAppSplashSettings(out, back.copyWith(clearSize: true));
    expect(appSplashSettingsOf(own).size, isNull);
  });

  test("MaterialApp's builder: added, kept inside and taken back out", () {
    final plain = splashBuilderCode(null);
    expect(plain, '(context, child) => AppSplash(child: child!)');
    expect(builderWithoutSplash(plain), isNull);
    const mine = '(context, child) => MediaQuery(data: MediaQuery.of(context), child: child!)';
    final wrapped = splashBuilderCode(mine);
    expect(showsSplash(wrapped), isTrue);
    expect(builderWithoutSplash(wrapped), mine);
    expect(showsSplash(mine), isFalse);
    expect(
      dropImport(
        "import 'a.dart';\nimport 'widgets/app_splash.dart';\n",
        'widgets/app_splash.dart',
      ),
      "import 'a.dart';\n",
    );
  });

  test('added to an app and removed: analyze clean both times', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('spl').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.appSplash, isNull);

    final image = File(p.join(Directory.systemTemp.createTempSync('img').path, 'logo.png'))
      ..writeAsBytesSync(File('branding/flutteryx_icon_256.png').readAsBytesSync());
    expect(
      await ctrl.setAppSplash(
        const AppSplashSettings(size: 0.4, platforms: {'windows': true, 'web': false}),
        imageFile: image.path,
      ),
      isTrue,
    );
    final s = ctrl.appSplash!;
    expect(s.image, startsWith('assets/'));
    expect(s.size, 0.4);
    expect(s.platforms['web'], isFalse);
    final main = p.join(project.path, 'lib', 'main.dart');
    String mainSrc() => c.read(editorProvider).buffers[p.normalize(main)]!;
    expect(mainSrc(), contains('AppSplash(child: child!)'));
    expect(mainSrc(), contains("import 'widgets/app_splash.dart';"));
    // The image is declared, so Image.asset finds it.
    final pubspec = File(p.join(project.path, 'pubspec.yaml')).readAsStringSync();
    expect(pubspec, contains(p.posix.dirname(s.image!)));

    // Changing a setting doesn't add the builder twice.
    expect(await ctrl.setAppSplash(s.copyWith(durationMs: 800)), isTrue);
    expect('AppSplash('.allMatches(mainSrc()).length, 1);
    expect(ctrl.appSplash!.durationMs, 800);

    Future<void> analyzeClean() async {
      expect(await ctrl.save(), isTrue);
      final r = await Process.run(
        'flutter',
        ['analyze', '--no-pub', 'lib'],
        workingDirectory: project.path,
        runInShell: true,
      );
      expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}\n${r.stderr}');
    }

    await analyzeClean();

    ctrl.removeAppSplash();
    expect(ctrl.appSplash, isNull);
    expect(mainSrc(), isNot(contains('AppSplash')));
    expect(mainSrc(), isNot(contains('app_splash.dart')));
    await analyzeClean();
    expect(File(p.join(project.path, appSplashFile)).existsSync(), isFalse);
    await ctrl.closeProject();
    c.dispose();
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('Tela de carregamento: turned on (the app one), a platform off, turned off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('spw').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(), home: const EditorPage()),
      ),
    );
    await tester.runAsync(
      () => c.read(editorProvider.notifier).openProject(copyFixture('nav_app').path),
    );
    final ctrl = c.read(editorProvider.notifier);
    ctrl.setView(EditorView.appSettings);
    appSettingsSectionRequest.value = 'splash';
    await tester.pumpAndSettle();
    // Off: no kind to choose, no settings.
    expect(ctrl.splashMode, SplashMode.off);
    expect(find.text(tr('Do app (recomendada)')), findsNothing);
    expect(find.byKey(const ValueKey('splash-platform-windows')), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('splash-on')));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Turned on: the launch screen of the app.
    expect(ctrl.splashMode, SplashMode.app);
    expect(find.text(tr('Do app (recomendada)')), findsOneWidget);
    // Every platform, Windows included, with the image size and the preview.
    for (final k in splashPlatforms.keys) {
      expect(find.byKey(ValueKey('splash-platform-$k')), findsOneWidget);
    }
    expect(find.text(tr('Tamanho da imagem')), findsOneWidget);
    expect(find.text(tr('Computador').toUpperCase()), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('splash-platform-windows')));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ctrl.appSplash!.platforms['windows'], isFalse);
    expect(ctrl.appSplash!.platforms['android'], isTrue);

    // One or the other: the native splash's settings aren't shown.
    expect(find.byKey(const ValueKey('native-splash-platform-android')), findsNothing);
    expect(find.text(tr('Splash nativo (flutter_native_splash)').toUpperCase()), findsNothing);

    // Turned off: nothing left behind, nothing shown.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('splash-on')));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ctrl.splashMode, SplashMode.off);
    expect(ctrl.appSplash, isNull);
    expect(find.byKey(const ValueKey('splash-platform-windows')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });

  testWidgets('a FlutterFlow project shows only its own launch image', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('spf').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(), home: const EditorPage()),
      ),
    );
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'lib', 'flutter_flow', 'flutter_flow_theme.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('class FlutterFlowTheme {}');
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    final ctrl = c.read(editorProvider.notifier);
    expect(ctrl.isFlutterFlowProject, isTrue);
    ctrl.setView(EditorView.appSettings);
    appSettingsSectionRequest.value = 'splash';
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('splash-on')), findsNothing);
    expect(find.text(tr('Splash nativo (flutter_native_splash)').toUpperCase()), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });

  test('the native splash takes the launch screen color (no white flash before it)', () async {
    final project = copyFixture('nav_app');
    // As if the project already had the generator (no internet in tests).
    final pubspec = File(p.join(project.path, 'pubspec.yaml'));
    pubspec.writeAsStringSync(
      pubspec.readAsStringSync().replaceFirst(
        RegExp(r'dev_dependencies:\r?\n'),
        'dev_dependencies:\n  flutter_native_splash: ^2.4.8\n',
      ),
    );
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('spn').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.splashBackgroundHex('Colors.black').light, '#000000');
    expect(ctrl.splashBackgroundHex('Color(0xFF0E7490)').light, '#0E7490');
    expect(ctrl.splashBackgroundHex('Theme.of(context).scaffoldBackgroundColor').light, isNotNull);
    expect(ctrl.splashBackgroundHex('AppState().cor').light, isNull);

    expect(await ctrl.setAppSplash(const AppSplashSettings(color: 'Color(0xFF0E7490)')), isTrue);
    final yaml = File(p.join(project.path, 'flutter_native_splash.yaml')).readAsStringSync();
    expect(yaml, contains('color: "#0E7490"'));
    expect(yaml, contains('android_12:'));
    expect(ctrl.readNativeSplash()!.image, isNull);
    // Kept in step by Flutteryx: not a native splash of the project's own.
    expect(yaml, startsWith(nativeSplashMark));
    expect(ctrl.splashMode, SplashMode.app);

    // Native instead: the app's one goes, the background stays as the
    // project's own native splash.
    await ctrl.setSplashMode(SplashMode.native);
    expect(ctrl.appSplash, isNull);
    final own = File(p.join(project.path, 'flutter_native_splash.yaml')).readAsStringSync();
    expect(own, isNot(contains(nativeSplashMark)));
    expect(own, contains('color: "#0E7490"'));
    expect(ctrl.splashMode, SplashMode.native);

    // Back to the app's: it starts from that background.
    await ctrl.setSplashMode(SplashMode.app);
    expect(ctrl.appSplash!.color, 'Color(0xFF0E7490)');
    expect(ctrl.splashMode, SplashMode.app);
    expect(
      File(p.join(project.path, 'flutter_native_splash.yaml')).readAsStringSync(),
      startsWith(nativeSplashMark),
    );

    // Off, after the app's (as in the report): the native config kept in step
    // isn't taken for one of the project's own.
    await ctrl.setSplashMode(SplashMode.off);
    expect(ctrl.appSplash, isNull);
    expect(ctrl.splashMode, SplashMode.off);
    await ctrl.closeProject();
    c.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test("turned off: the project's own native splash goes too", () async {
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'flutter_native_splash.yaml'))
        .writeAsStringSync('flutter_native_splash:\n  color: "#000000"\n');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('spo').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.splashMode, SplashMode.native);
    // The generator isn't in the project: only its config is left to delete.
    expect(await ctrl.setSplashMode(SplashMode.off), isTrue);
    expect(File(p.join(project.path, 'flutter_native_splash.yaml')).existsSync(), isFalse);
    expect(ctrl.splashMode, SplashMode.off);
    await ctrl.closeProject();
    c.dispose();
  });
}
