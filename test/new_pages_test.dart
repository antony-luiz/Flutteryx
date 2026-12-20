import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/data_types.dart';
import 'package:flutterloom/features/app_settings/push_page.dart';
import 'package:flutterloom/features/data_types/data_area.dart';
import 'package:flutterloom/features/data_types/data_types_page.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// The new screens (Tipos de dados, Notificações push) open and
/// work without layout errors, in the dark and the light theme.
void main() {
  for (final dark in [true, false]) {
    testWidgets('new screens draw and save (${dark ? 'dark' : 'light'})', (tester) async {
      tester.view.physicalSize = const Size(1366, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final project = copyFixture('nav_app');
      final c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(
            Directory.systemTemp.createTempSync('loom_np_').path,
          ),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(c.dispose);
      final ctrl = c.read(editorProvider.notifier);
      await tester.runAsync(() => ctrl.openProject(project.path));
      ctrl.saveDataStruct(const DataStruct('Cliente', [DataField('nome', 'String')]));
      ctrl.saveDataEnum(const DataEnum('Status', ['aberto']));
      Future<void> show(Widget page) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: buildLoomTheme(dark: dark),
              home: Scaffold(body: page),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      // The types and enums are listed in the Dados side menu.
      dataTypeChoice.value = null;
      await show(const DataArea(view: EditorView.dataTypes));
      expect(find.text('Cliente'), findsOneWidget);
      await tester.tap(find.text('Cliente'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('nome'), findsOneWidget);
      await tester.tap(find.text('Status'));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await show(const PushPage());
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(ctrl.closeProject);
    });
  }
}
