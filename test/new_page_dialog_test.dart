import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/project/page_models.dart';
import 'package:flutterloom/features/ai/ai_controller.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/new_page_dialog.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// "Nova página" / "Novo componente": blank right away, or handed to the
/// IA tab from a model (its code and picture), Figma or a description.
void main() {
  // Assets read in one test are cached with that test's futures.
  setUp(rootBundle.clear);

  test('every model points to a real template class and has its picture', () {
    for (final m in [...pageModels, ...componentModels]) {
      final src = File(m.asset).readAsStringSync();
      expect(src, contains('class ${m.cls} '), reason: m.asset);
      expect(File(m.preview).existsSync(), isTrue, reason: m.preview);
      expect(m.component, m.file.startsWith('components/'), reason: m.asset);
    }
  });

  for (final page in [true, false]) {
    testWidgets('dialog (${page ? 'page' : 'component'}): blank, model, Figma, describe', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1366, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late ProviderContainer c;
      late EditorController ctrl;
      await tester.runAsync(() async {
        final project = copyFixture('nav_app');
        c = ProviderContainer(
          overrides: [
            appDataDirProvider.overrideWithValue(
              Directory.systemTemp.createTempSync('loom_npd_').path,
            ),
            sdkProvider.overrideWith((ref) async => null),
          ],
        );
        ctrl = c.read(editorProvider.notifier);
        await ctrl.openProject(project.path);
      });
      addTearDown(c.dispose);

      Future<void> open() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: buildLoomTheme(dark: true),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => TextButton(
                    onPressed: () => showNewPageDialog(context, ref, page: page),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      // Every model is offered with its picture.
      await open();
      final models = page ? pageModels : componentModels;
      expect(find.text(models.first.name), findsOneWidget);
      expect(find.byType(Image), findsWidgets);

      // Blank: needs a name, then creates it at once.
      await tester.enterText(find.byType(TextField), 'Contato');
      await tester.pump();
      await tester.tap(find.text('Criar em branco'));
      await tester.pumpAndSettle();
      final made = c.read(editorProvider).classes.keys;
      expect(made, contains(page ? 'ContatoPage' : 'Contato'));

      // A model: created at once from its code (no AI), and opened.
      await open();
      await tester.tap(find.text(models.first.name));
      for (
        var i = 0;
        i < 200 &&
            !c
                .read(editorProvider)
                .classes
                .keys
                .any((k) => k.startsWith(models.first.cls.replaceAll(RegExp('Page\$'), '')));
        i++
      ) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(c.read(editorProvider).view, isNot(EditorView.ai));
      expect(c.read(aiRequestProvider), isNull);
      expect(c.read(editorProvider).currentClass, isNotNull);

      // Figma and a description go to the IA tab too.
      await open();
      await tester.enterText(find.byType(TextField), 'Resumo');
      await tester.tap(find.text('Importar do Figma'));
      await tester.pumpAndSettle();
      final f = c.read(aiRequestProvider.notifier).take()!;
      expect(f.kind, AiRequestKind.figma);
      expect(f.name, 'Resumo');
      expect(f.component, !page);
      await open();
      await tester.tap(find.text('Descrever para a IA'));
      await tester.pumpAndSettle();
      expect(c.read(aiRequestProvider.notifier).take()!.kind, AiRequestKind.draft);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(ctrl.closeProject);
    });
  }
}
