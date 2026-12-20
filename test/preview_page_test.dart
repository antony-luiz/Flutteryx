import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/flutter_cli/flutter_process.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';
import 'package:flutterloom/features/canvas/canvas_view.dart' show DeviceKind;
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/run_controller.dart';
import 'package:flutterloom/features/preview/preview_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

class _PhonesRun extends RunController {
  @override
  RunUiState build() => const RunUiState(
    devices: [
      FlutterDevice('R58M123', 'Galaxy S21', 'android-arm64'),
      FlutterDevice('emulator-5554', 'sdk gphone64', 'android-x64', emulator: true),
      FlutterDevice('windows', 'Windows', 'windows'),
    ],
    emulators: [FlutterEmulator('Pixel_7', 'Pixel 7', 'android')],
  );

  @override
  Future<void> findPhones() async {}
}

/// The app running inside the editor (no flutter process).
class _InsideRun extends RunController {
  @override
  RunUiState build() => const RunUiState(state: RunState.running, webUrl: 'http://127.0.0.1:63376');

  @override
  Future<void> refreshDevices() async {}

  @override
  Future<void> refreshEmulators() async {}
}

/// "Depurar": Executar opens the app inside the editor (a web page served
/// by `flutter run -d web-server`), with what it prints beside it.
void main() {
  test('the served address is read from flutter run', () {
    expect(
      servedUrlOf(r'lib\main.dart is being served at http://127.0.0.1:5317'),
      'http://127.0.0.1:5317',
    );
    expect(servedUrlOf('Waiting for connection from debug service'), isNull);
    // Emulators listed by `flutter emulators`.
    final emus = parseEmulators(
      'Id               • Name           • Manufacturer • Platform\n'
      '\n'
      'Pixel_7_API_34   • Pixel 7 API 34 • Google       • android\n',
    );
    expect(emus.single.id, 'Pixel_7_API_34');
    expect(emus.single.name, 'Pixel 7 API 34');
    expect(parseEmulators('No emulators available.'), isEmpty);
    // The page's console reaches the editor.
    expect(consoleBridgeJs, contains('window.chrome.webview.postMessage'));
  });

  testWidgets('the phones balloon lists phones and emulators to pick, and searches again', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runProvider.overrideWith(_PhonesRun.new)],
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: const Scaffold(body: Center(child: PhonesBalloon())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Only Android devices: the phone and the running emulator.
    expect(find.text('Galaxy S21'), findsOneWidget);
    expect(find.text('sdk gphone64'), findsOneWidget);
    expect(find.text('Windows'), findsNothing);
    expect(find.text('Usar'), findsNWidgets(2));
    // A closed emulator opens from here.
    expect(find.text('Pixel 7'), findsOneWidget);
    expect(find.text('Abrir'), findsOneWidget);
    expect(find.byKey(const ValueKey('phones-search')), findsOneWidget);
  });

  test('Depurar opens in the frame of the canvas size', () {
    expect(frameForCanvas(DeviceKind.phone, const Size(390, 844)).$1, PreviewFrame.phone);
    expect(frameForCanvas(DeviceKind.desktop, const Size(1440, 900)).$1, PreviewFrame.desktop);
    expect(frameForCanvas(DeviceKind.tablet, const Size(820, 1180)), (
      PreviewFrame.free,
      const Size(820, 1180),
    ));
    expect(frameForCanvas(DeviceKind.custom, const Size(500, 700)), (
      PreviewFrame.free,
      const Size(500, 700),
    ));
  });

  test('the framed app falls on whole screen pixels (sharp text)', () {
    const frames = [
      (Size(390, 844), EdgeInsets.all(14)),
      (Size(1440, 900), EdgeInsets.fromLTRB(1, 37, 1, 1)),
    ];
    for (final (page, insets) in frames) {
      for (final dpr in [1.0, 1.25, 1.5, 2.0]) {
        for (final box in const [Size(881, 569), Size(1303, 811), Size(2400, 1300)]) {
          final fit = fitPreview(box: box, page: page, insets: insets, dpr: dpr);
          final outer = insets.inflateSize(page) * fit.scale;
          final reason = '$page in $box at $dpr';
          void whole(double v, double tolerance) =>
              expect((v * dpr - (v * dpr).round()).abs(), lessThan(tolerance), reason: reason);
          whole(page.height * fit.scale, 1e-6);
          whole(page.width * fit.scale, 0.1);
          whole(fit.offset.dx + insets.left * fit.scale, 1e-6);
          whole(fit.offset.dy + insets.top * fit.scale, 1e-6);
          // It fits, filling nearly all the space of one side.
          expect(outer.width, lessThanOrEqualTo(box.width + 1e-6), reason: reason);
          expect(outer.height, lessThanOrEqualTo(box.height + 1e-6), reason: reason);
          final filled = [outer.width / box.width, outer.height / box.height];
          expect(filled.reduce((a, b) => a > b ? a : b), greaterThan(0.96), reason: reason);
        }
      }
    }
  });

  test('a run that never started is not taken as stopped by the user', () {
    final s = RunSession(
      FlutterCli(FlutterSdk('C:/nowhere'), Directory.systemTemp.path),
      FlutterDevice.webServer,
      (_) {},
      (_) {},
    );
    expect(s.everRunning, isFalse);
    expect(s.stopRequested, isFalse);
    expect(s.exitCode, isNull);
    expect(const RunUiState().embedded, isTrue);
    expect(const RunUiState().startFailed, isFalse);
  });

  testWidgets("the computer frame's address bar goes from side to side", (tester) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ProviderContainer c;
    await tester.runAsync(() async {
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('pv').path),
          sdkProvider.overrideWith((ref) async => null),
          runProvider.overrideWith(_InsideRun.new),
        ],
      );
      final project = copyFixture('nav_app').path;
      Directory('$project/web').createSync();
      File('$project/web/index.html').writeAsStringSync('<html></html>');
      await c.read(editorProvider.notifier).openProject(project);
    });
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(dark: true), home: const PreviewPage()),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(TablerIcons.device_desktop));
    await tester.pump();
    expect(tester.takeException(), isNull);
    // The page area is 1119 wide (the side panel takes 380, the line 1).
    final bar = find.ancestor(
      of: find.text('http://127.0.0.1:63376').first,
      matching: find.byType(Row),
    );
    final rect = tester.getRect(bar.first);
    expect(rect.left, lessThan(40));
    expect(rect.right, greaterThan(1080));
    // The embedded browser starts (and fails: no WebView2 in tests) before
    // the page is closed.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(c.read(editorProvider.notifier).closeProject);
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('Executar goes to Depurar; with no web folder it says how to add it', (tester) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ProviderContainer c;
    await tester.runAsync(() async {
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('pv').path),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      await c.read(editorProvider.notifier).openProject(copyFixture('nav_app').path);
    });
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(runProvider.notifier).run());
    expect(c.read(editorProvider).view, EditorView.preview);
    expect(c.read(runProvider).state, RunState.idle);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(dark: true), home: const PreviewPage()),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    // The Web platform is turned on in the app settings, not here.
    expect(find.text('Abrir Plataformas'), findsOneWidget);
    expect(c.read(editorProvider.notifier).hasPlatform('web'), isFalse);
    // "Onde" starts inside the editor, whatever device is known outside.
    expect(find.text('Aqui dentro'), findsOneWidget);
    expect(find.byKey(const ValueKey('debug-run')), findsOneWidget);
    expect(find.textContaining('Dentro do Flutteryx (web)', findRichText: true), findsOneWidget);
    // Saída, Variáveis and Pontos beside the app.
    expect(find.text('Saída'), findsOneWidget);
    expect(find.text('Variáveis'), findsOneWidget);
    expect(find.text('Pontos'), findsOneWidget);
    // Phone and desktop frames.
    expect(find.byIcon(TablerIcons.device_mobile), findsOneWidget);
    expect(find.byIcon(TablerIcons.device_desktop), findsOneWidget);
    // And a free size, dragged by its edges.
    expect(find.byIcon(TablerIcons.arrows_maximize), findsOneWidget);

    // "Erros e avisos" by default: errors, the app's prints and its state
    // changes, without the Flutter tool's lines (shown in "Tudo").
    final run = c.read(runProvider.notifier);
    run.addAppLog(LogLine('Compilando a web', LogLevel.info));
    run.addAppLog(LogLine('olá do app', LogLevel.info, fromApp: true));
    run.addAppLog(LogLine('⟳ App State › contador: 0 → 1', LogLevel.info, fromApp: true));
    run.addAppLog(LogLine('falhou', LogLevel.error));
    await tester.pump();
    expect(find.text('olá do app'), findsOneWidget);
    expect(find.text('⟳ App State › contador: 0 → 1'), findsOneWidget);
    expect(find.text('falhou'), findsOneWidget);
    expect(find.text('Compilando a web'), findsNothing);
    await tester.tap(find.text('Tudo'));
    await tester.pump();
    expect(find.text('Compilando a web'), findsOneWidget);
    // Opens App settings › Plataformas.
    await tester.tap(find.text('Erros e avisos'));
    await tester.tap(find.text('Abrir Plataformas'));
    await tester.pump();
    expect(c.read(editorProvider).view, EditorView.appSettings);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(c.read(editorProvider.notifier).closeProject);
    // The "SDK not found" line of the device refresh is flushed on a timer.
    await tester.pump(const Duration(milliseconds: 100));
  });
}
