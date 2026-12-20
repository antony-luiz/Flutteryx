import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/project/web_app.dart';
import 'package:flutterloom/features/app_settings/web_app_page.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Configurações do app › Web: without the Web platform it sends to
/// Plataformas; with it, the install switch writes web/index.html.
void main() {
  Future<(ProviderContainer, EditorController)> open(WidgetTester tester, String root) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('web').path),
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
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(root));
    final ctrl = c.read(editorProvider.notifier);
    ctrl.setView(EditorView.appSettings);
    appSettingsSectionRequest.value = 'web';
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return (c, ctrl);
  }

  testWidgets('without the Web platform it offers to open Plataformas', (tester) async {
    final (_, ctrl) = await open(tester, copyFixture('nav_app').path);
    expect(find.text(tr('A plataforma Web não está ativada neste projeto.')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('web-open-platforms')));
    await tester.pumpAndSettle();
    // Plataformas lists every platform with a switch.
    expect(find.text('windows'), findsOneWidget);
    expect(find.byKey(const ValueKey('web-open-platforms')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });

  testWidgets('the install switch removes the manifest link', (tester) async {
    final root = copyFixture('nav_app').path;
    final web = Directory(p.join(root, 'web'))..createSync();
    File(p.join(web.path, 'index.html')).writeAsStringSync(
      '<html>\n<head>\n  <title>nav</title>\n'
      '  <link rel="manifest" href="manifest.json">\n</head>\n<body></body>\n</html>\n',
    );
    File(p.join(web.path, 'manifest.json')).writeAsStringSync(
      '{"name": "nav", "short_name": "nav", "start_url": ".", "display": "standalone",'
      ' "background_color": "#0175C2", "theme_color": "#0175C2"}',
    );
    final (_, ctrl) = await open(tester, root);
    expect(find.byKey(const ValueKey('web-open-platforms')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('web-installable')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('web-save')));
    await tester.pumpAndSettle();
    // Saving writes a version and reopens the project (real file work): it
    // runs outside the fake clock, until the page is no longer busy.
    final busy = find.descendant(
      of: find.byType(WebAppPage),
      matching: find.byType(LinearProgressIndicator),
    );
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('web-save')));
      for (var i = 0; i < 120; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        if (busy.evaluate().isEmpty) break;
      }
    });
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
    final html = File(p.join(web.path, 'index.html')).readAsStringSync();
    expect(html, isNot(contains('rel="manifest"')));
    final cfg = WebAppConfig.read((rel) {
      final f = File(p.join(root, rel));
      return f.existsSync() ? f.readAsStringSync() : null;
    })!;
    expect(cfg.installable, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });
}
