import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';
import 'package:flutterloom/core/flutter_cli/flutter_updates.dart';
import 'package:flutterloom/core/flutter_cli/flutter_versions.dart';
import 'package:flutterloom/core/project/settings.dart';
import 'package:flutterloom/core/toolchain/toolchain.dart';
import 'package:flutterloom/features/flutter_sdk/flutter_base_dialog.dart';
import 'package:flutterloom/features/flutter_sdk/flutter_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/toolchain/toolchain_panel.dart';

const _sdkRoot = r'C:\nowhere\flutter';
const _old = '3.35.0';

void main() {
  group('shouldOfferFlutterBase', () {
    test('only when the recommended version is newer than the installed one', () {
      expect(shouldOfferFlutterBase('3.35.0', null, recommended: '3.47.1'), isTrue);
      expect(shouldOfferFlutterBase('3.47.1', null, recommended: '3.47.1'), isFalse);
      expect(shouldOfferFlutterBase('3.50.0', null, recommended: '3.47.1'), isFalse);
      expect(shouldOfferFlutterBase(null, null, recommended: '3.47.1'), isFalse);
      expect(shouldOfferFlutterBase('abc', null, recommended: '3.47.1'), isFalse);
    });

    test('"do not show again" lasts until the base changes', () {
      expect(shouldOfferFlutterBase('3.35.0', '3.47.1', recommended: '3.47.1'), isFalse);
      expect(shouldOfferFlutterBase('3.35.0', '3.47.1', recommended: '3.50.2'), isTrue);
    });
  });

  test('the dismissed base is saved with the settings', () {
    final s = const Settings().copyWith(dismissedFlutterBase: '3.47.1');
    expect(Settings.fromJson(s.toJson()).dismissedFlutterBase, '3.47.1');
    expect(const Settings().dismissedFlutterBase, isNull);
  });

  ProviderContainer container(String version) {
    final dir = Directory.systemTemp.createTempSync('fx_base');
    addTearDown(() => dir.deleteSync(recursive: true));
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(dir.path),
        sdkProvider.overrideWith((ref) async => FlutterSdk(_sdkRoot, version: version)),
        toolDetectorProvider.overrideWithValue(
          () => {for (final id in ToolId.values) id: ToolStatus(id, installed: true)},
        ),
        flutterStableReleasesProvider.overrideWith((ref) async => const <FlutterReleaseInfo>[]),
        flutterUpdateProvider.overrideWith(
          (ref) async => FlutterUpdateStatus(
            sdk: FlutterSdk(_sdkRoot, version: version),
            installed: FlutterVersionInfo(version: version, channel: 'stable'),
            latest: const FlutterReleaseInfo(version: '99.0.0', channel: 'stable'),
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> pump(WidgetTester tester, ProviderContainer c, Widget home) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: Scaffold(body: home),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Widget offerButton(ProviderContainer c) => Consumer(
    builder: (context, ref, _) => TextButton(
      onPressed: () => offerFlutterBaseAtStartup(context, ref),
      child: const Text('offer'),
    ),
  );

  Future<void> offer(WidgetTester tester) async {
    await tester.tap(find.text('offer'));
    // Providers answer on a frame here, so frames and real time alternate.
    for (var i = 0; i < 4; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('the balloon can be turned off for this base', (tester) async {
    final c = container(_old);
    await tester.runAsync(() => c.read(sdkProvider.future));
    await pump(tester, c, offerButton(c));
    await offer(tester);
    expect(
      find.text('Nova versão recomendada: Flutter $recommendedFlutterVersion'),
      findsOneWidget,
    );
    expect(find.text('Atualizar para $recommendedFlutterVersion'), findsOneWidget);

    await tester.tap(find.text('Não mostrar novamente'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.read(settingsProvider).dismissedFlutterBase, recommendedFlutterVersion);

    await offer(tester);
    expect(find.byType(FlutterBaseDialog), findsNothing);
  });

  testWidgets('a dismissal of an older base does not hide the new one', (tester) async {
    final c = container(_old);
    c.read(settingsProvider.notifier).update((s) => s.copyWith(dismissedFlutterBase: '3.40.0'));
    await tester.runAsync(() => c.read(sdkProvider.future));
    await pump(tester, c, offerButton(c));
    await offer(tester);
    expect(find.byType(FlutterBaseDialog), findsOneWidget);
    await tester.tap(find.text('Depois'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.read(settingsProvider).dismissedFlutterBase, '3.40.0');
  });

  testWidgets('no balloon on the recommended version', (tester) async {
    final c = container(recommendedFlutterVersion);
    await tester.runAsync(() => c.read(sdkProvider.future));
    await pump(tester, c, offerButton(c));
    await offer(tester);
    expect(find.byType(FlutterBaseDialog), findsNothing);
  });

  Future<void> flutterTab(WidgetTester tester, ProviderContainer c) async {
    await tester.runAsync(() => c.read(flutterUpdateProvider.future));
    await pump(tester, c, const FlutterPage());
  }

  testWidgets('Flutter tab: "Atualizar" only goes to a newer recommended', (tester) async {
    final c = container(_old);
    await flutterTab(tester, c);
    expect(find.text('Atualizar para $recommendedFlutterVersion'), findsOneWidget);
    expect(find.text('Atualizar para 99.0.0'), findsNothing);
  });

  testWidgets('Flutter tab: on the recommended version there is no update', (tester) async {
    final c = container(recommendedFlutterVersion);
    await flutterTab(tester, c);
    expect(find.textContaining('Atualizar para'), findsNothing);
    expect(find.textContaining('Usar a recomendada'), findsNothing);
    // A newer release that is not recommended is not announced.
    expect(find.textContaining('99.0.0'), findsNothing);
    expect(find.text('Você está na versão mais recente.'), findsNothing);
  });

  testWidgets('Flutter tab: above the recommended it only offers to go back', (tester) async {
    final c = container('98.0.0');
    await flutterTab(tester, c);
    expect(find.textContaining('Atualizar para'), findsNothing);
    expect(find.text('Usar a recomendada ($recommendedFlutterVersion)'), findsOneWidget);
  });
}
