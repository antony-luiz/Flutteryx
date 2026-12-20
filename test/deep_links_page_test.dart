import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Configurações do app › Links diretos: "Salvar e aplicar" only when there
/// is something to apply.
void main() {
  testWidgets('the save button shows only with the links turned on', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('dl').path),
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
    appSettingsSectionRequest.value = 'deepLinks';
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Off and never applied: nothing to save.
    expect(find.byKey(const ValueKey('deep-links-apply')), findsNothing);
    // Turned on: the button appears.
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deep-links-apply')), findsOneWidget);
    // Off again before applying: gone again.
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deep-links-apply')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });
}
