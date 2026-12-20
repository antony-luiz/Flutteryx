import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';
import 'package:flutterloom/core/flutter_cli/flutter_updates.dart';
import 'package:flutterloom/core/flutter_cli/flutter_versions.dart';
import 'package:flutterloom/core/toolchain/toolchain.dart';
import 'package:flutterloom/features/app_settings/project_flutter_page.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/flutter_sdk/flutter_page.dart';
import 'package:flutterloom/features/flutter_sdk/project_sdk.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/toolchain/toolchain_panel.dart';
import 'package:path/path.dart' as p;

/// A folder that passes for an installed SDK; its `flutter` always succeeds.
FlutterSdk fakeSdk(String root, String version) {
  for (final name in ['flutter.bat', 'dart.bat']) {
    File(p.join(root, 'bin', name))
      ..createSync(recursive: true)
      ..writeAsStringSync('@exit /b 0\r\n');
  }
  return FlutterSdk(root, version: version);
}

Directory tempDir(String name) {
  final d = Directory.systemTemp.createTempSync(name);
  addTearDown(() {
    try {
      d.deleteSync(recursive: true);
    } catch (_) {}
  });
  return d;
}

/// Opens [root] and waits for the analysis that opening starts, which runs
/// the (fake) SDK inside the project folder.
Future<void> openAndSettle(ProviderContainer c, String root) async {
  final ctrl = c.read(editorProvider.notifier);
  expect(await ctrl.openProject(root), isTrue);
  await Future<void>.delayed(const Duration(milliseconds: 200));
  while (ctrl.analyzing.value) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Directory sampleProject() {
  final d = tempDir('fx_pin_project');
  File(p.join(d.path, 'pubspec.yaml')).writeAsStringSync(
    'name: demo\nenvironment:\n  sdk: ^3.0.0\ndependencies:\n  flutter:\n    sdk: flutter\n',
  );
  File(p.join(d.path, 'lib', 'main.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync(
      "import 'package:flutter/material.dart';\n"
      'void main() => runApp(const MaterialApp(home: Scaffold()));\n',
    );
  return d;
}

void main() {
  group('flutterCompat', () {
    test('sorts versions around the tested one', () {
      expect(flutterCompat(recommendedFlutterVersion), FlutterCompat.tested);
      // Only the exact version was tested, not its whole family.
      expect(flutterCompat('3.47.10'), FlutterCompat.newer);
      expect(flutterCompat('3.47.1'), FlutterCompat.older);
      expect(flutterCompat('3.50.0'), FlutterCompat.newer);
      expect(flutterCompat('3.48.0-1.0.pre'), FlutterCompat.newer);
      expect(flutterCompat('3.35.0'), FlutterCompat.older);
      expect(flutterCompat(minimumFlutterVersion), FlutterCompat.older);
      expect(flutterCompat('3.24.5'), FlutterCompat.tooOld);
      expect(flutterCompat(null), FlutterCompat.unknown);
      expect(flutterCompat('abc'), FlutterCompat.unknown);
    });

    test('the recommended version is never below the minimum', () {
      expect(compareFlutterVersions(recommendedFlutterVersion, minimumFlutterVersion), 1);
    });
  });

  group('ProjectFlutter', () {
    test('keeps the version while the pin is off', () {
      final root = tempDir('fx_pin').path;
      expect(ProjectFlutter.read(root).active, isFalse);
      const ProjectFlutter(version: '3.35.0', pinned: true).write(root);
      expect(ProjectFlutter.read(root).active, isTrue);
      const ProjectFlutter(version: '3.35.0').write(root);
      final off = ProjectFlutter.read(root);
      expect(off.active, isFalse);
      expect(off.version, '3.35.0');
    });

    test('a version that is not plain never reaches a path', () {
      final root = tempDir('fx_pin').path;
      final f = File(p.join(root, ProjectFlutter.file))..createSync(recursive: true);
      for (final bad in [r'..\..\evil', '../evil', r'C:\evil', '3.47.1/../..']) {
        f.writeAsStringSync('{"version": ${_json(bad)}, "pinned": true}');
        expect(ProjectFlutter.read(root).version, isNull, reason: bad);
      }
      f.writeAsStringSync('not json');
      expect(ProjectFlutter.read(root).active, isFalse);
    });
  });

  group('resolveProjectSdk', () {
    test('general, pinned, pinned equal to general and missing', () {
      final base = tempDir('fx_versions').path;
      final general = fakeSdk(p.join(tempDir('fx_general').path, 'flutter'), '3.47.1');
      fakeSdk(managedFlutterRoot(base, '3.35.0'), '3.35.0');
      expect(installedFlutterVersions(base), ['3.35.0']);

      var r = resolveProjectSdk(general, const ProjectFlutter(version: '3.35.0'), base: base);
      expect(r.sdk, same(general));
      expect(r.missing, isFalse);

      r = resolveProjectSdk(
        general,
        const ProjectFlutter(version: '3.35.0', pinned: true),
        base: base,
      );
      expect(r.sdk!.root, managedFlutterRoot(base, '3.35.0'));
      expect(r.sdk!.version, '3.35.0');

      r = resolveProjectSdk(
        general,
        const ProjectFlutter(version: '3.47.1', pinned: true),
        base: base,
      );
      expect(r.sdk, same(general));

      r = resolveProjectSdk(
        general,
        const ProjectFlutter(version: '3.41.0', pinned: true),
        base: base,
      );
      expect(r.sdk, same(general));
      expect(r.missing, isTrue);
    });

    test('an interrupted install does not count as installed', () {
      final base = tempDir('fx_versions').path;
      fakeSdk(p.join(base, '3.35.0.tmp', 'flutter'), '3.35.0');
      expect(installedFlutterVersions(base), isEmpty);
      expect(findFlutterVersion('3.35.0', base: base), isNull);
    });
  });

  test('an untested version lists what may happen; the tested one does not', () {
    expect(flutterCompatRisks(FlutterCompat.tested), isEmpty);
    expect(flutterCompatRisks(flutterCompat('3.50.0')).join(' '), contains('widgets'));
    expect(flutterCompatRisks(FlutterCompat.tooOld), isNotEmpty);
  });

  test('download amounts and time left', () {
    const mb = 1024 * 1024;
    expect(formatBytes(512 * mb), '512 MB');
    expect(formatBytes(1536 * mb), anyOf('1,5 GB', '1.5 GB'));
    expect(downloadRemaining(100, 400, const Duration(seconds: 1)), isNull);
    expect(downloadRemaining(100, 400, const Duration(seconds: 60)), const Duration(minutes: 3));
    final text = downloadDetail(100 * mb, 400 * mb, const Duration(seconds: 60));
    expect(text, allOf(contains('100 MB'), contains('400 MB'), contains('3 min')));
    expect(downloadDetail(100 * mb, null, Duration.zero), contains('100 MB'));
  });

  testWidgets('the bar shows the amount downloaded and the percentage', (tester) async {
    final c = ProviderContainer(
      overrides: [toolDetectorProvider.overrideWithValue(() => const {})],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: const Scaffold(body: ToolchainProgress()),
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    final ctrl = c.read(toolchainProvider.notifier);
    ctrl.state = ctrl.state.copyWith(
      busy: ToolId.flutter,
      progress: 0.25,
      received: 100 * 1024 * 1024,
      total: 400 * 1024 * 1024,
      downloadStart: DateTime.now().subtract(const Duration(minutes: 1)),
    );
    await tester.pump();
    expect(find.text('25%'), findsOneWidget);
    expect(find.textContaining('100 MB'), findsOneWidget);
    expect(find.textContaining('400 MB'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('the install uses the requested stable release, not the latest', () {
    final json = {
      'base_url': 'https://x',
      'current_release': {'stable': 'new'},
      'releases': [
        {
          'hash': 'new',
          'channel': 'stable',
          'version': '3.50.0',
          'archive': 'a.zip',
          'sha256': 'AA',
        },
        {'hash': 'b', 'channel': 'beta', 'version': '3.47.1', 'archive': 'b.zip', 'sha256': 'BB'},
        {'hash': 'o', 'channel': 'stable', 'version': '3.47.1', 'archive': 'o.zip', 'sha256': 'CC'},
      ],
    };
    final r = FlutterRelease.stableNamed(json, '3.47.1')!;
    expect(r.url, 'https://x/o.zip');
    expect(r.sha256, 'cc');
    expect(FlutterRelease.stableNamed(json, '1.0.0'), isNull);
  });

  group('project', () {
    late String base;
    late FlutterSdk general;

    List<Object> overrides() => [
      appDataDirProvider.overrideWithValue(tempDir('fx_pin_data').path),
      sdkProvider.overrideWith((ref) async => general),
      flutterVersionsDirProvider.overrideWithValue(base),
      flutterStableReleasesProvider.overrideWith((ref) async => const <FlutterReleaseInfo>[]),
      toolDetectorProvider.overrideWithValue(() => const {}),
    ].cast<Object>();

    setUp(() {
      base = tempDir('fx_versions').path;
      general = fakeSdk(p.join(tempDir('fx_general').path, 'flutter'), '3.47.1');
      fakeSdk(managedFlutterRoot(base, '3.35.0'), '3.35.0');
    });

    test('the editor uses the pinned SDK of the open project', () async {
      final project = sampleProject();
      const ProjectFlutter(version: '3.35.0', pinned: true).write(project.path);
      final c = ProviderContainer(overrides: overrides().cast());
      addTearDown(c.dispose);
      expect((await c.read(projectSdkProvider.future))!.root, general.root);
      await openAndSettle(c, project.path);
      expect((await c.read(projectSdkProvider.future))!.version, '3.35.0');
      expect((await c.read(sdkProvider.future))!.root, general.root);
    });

    testWidgets('the tab shows both versions and the switch pins the project', (tester) async {
      final project = sampleProject();
      final c = ProviderContainer(overrides: overrides().cast());
      addTearDown(c.dispose);
      await tester.runAsync(() => openAndSettle(c, project.path));
      await tester.runAsync(() => c.read(projectSdkInfoProvider.future));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: buildLoomTheme(),
            home: const Scaffold(body: ProjectFlutterPage()),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Versão geral'), findsWidgets);
      expect(find.text('Usar a versão fixada'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      // Pins the version shown (the general one): nothing to download.
      await tester.tap(find.byType(Switch));
      // Providers rebuild on a frame here, so frames and real time alternate.
      for (var i = 0; i < 5; i++) {
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await tester.pump();
      final pin = ProjectFlutter.read(project.path);
      expect(pin.active, isTrue);
      expect(pin.version, '3.47.1');
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('Baixar e instalar 3.47.1'), findsNothing);
    });

    testWidgets('a pinned version that is missing offers the download', (tester) async {
      final project = sampleProject();
      const ProjectFlutter(version: '3.41.0', pinned: true).write(project.path);
      final c = ProviderContainer(overrides: overrides().cast());
      addTearDown(c.dispose);
      await tester.runAsync(() => openAndSettle(c, project.path));
      final info = (await tester.runAsync(() => c.read(projectSdkInfoProvider.future)))!;
      expect(info.pinnedMissing, isTrue);
      expect(info.sdk!.root, general.root);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: buildLoomTheme(),
            home: const Scaffold(body: ProjectFlutterPage()),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Baixar e instalar 3.41.0'), findsOneWidget);
    });
  });
}

String _json(String s) => '"${s.replaceAll(r'\', r'\\')}"';
