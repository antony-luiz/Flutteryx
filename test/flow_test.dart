@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Full editing flow on a temp copy of the nav fixture, driven through the
/// UI where practical, ending with `flutter analyze` on the copy.
void main() {
  testWidgets('complete editing flow keeps the project compiling', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final project = copyFixture('nav_app');
    final appData = Directory.systemTemp.createTempSync('loom_appdata_');
    final container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildLoomTheme(), home: const EditorPage()),
      ),
    );
    final ctrl = container.read(editorProvider.notifier);

    // 1. Open the fixture.
    final opened = await tester.runAsync(() => ctrl.openProject(project.path));
    expect(opened, isTrue);
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).currentClass, 'HomePage');
    final homeFile = p.join(project.path, 'lib', 'pages', 'home_page.dart');
    String buffer() => container.read(editorProvider).buffers[p.normalize(homeFile)]!;

    // 2. Select a Text in the tree (a project opens in Páginas).
    await tester.tap(find.byTooltip('Árvore'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Bem-vindo ao Nav App').first);
    await tester.pump();
    expect(container.read(editorProvider).selectedId, 'HomePage/body/child/children.0');

    // 3. Change its text in the properties panel.
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.controller?.text == 'Bem-vindo ao Nav App',
    );
    expect(field, findsOneWidget);
    await tester.enterText(field, 'Olá FlutterLoom');
    await tester.pump(const Duration(milliseconds: 400));
    expect(buffer(), contains("'Olá FlutterLoom'"));

    // 4. Insert a Container into the Column via the palette.
    await tester.tap(find.textContaining('Column').first);
    await tester.pump();
    expect(container.read(editorProvider).selectedId, 'HomePage/body/child');
    await tester.tap(find.byTooltip('Adicionar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Container').first);
    await tester.pump();
    final column = container.read(editorProvider).currentFile!.findNode('HomePage/body/child')!;
    expect(column.slot('children')!.children.last.type, 'Container');
    expect(container.read(editorProvider).selectedId, 'HomePage/body/child/children.6');

    // 5. Remove a widget with the Delete key (from the tree).
    await tester.tap(find.text('Árvore'));
    await tester.pumpAndSettle();
    ctrl.select('HomePage/body/child/children.1'); // SizedBox(height: 12)
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    final afterRemove = container
        .read(editorProvider)
        .currentFile!
        .findNode('HomePage/body/child')!;
    expect(afterRemove.slot('children')!.children.map((n) => n.type).toList(), [
      'Text',
      'Container',
      'SizedBox',
      'ElevatedButton',
      'OutlinedButton',
      'Container',
    ]);

    // 6. Give a Container a tap action that navigates to another page.
    ctrl.setAction('HomePage/body/child/children.1', ActionTrigger.tap, const [
      ActionStep(StepKind.navigate, page: 'SettingsPage'),
    ]);
    await tester.pump();
    expect(buffer(), contains('InkWell('));
    expect(buffer(), contains('splashColor: Colors.transparent'));
    expect(buffer(), contains('const SettingsPage()'));

    // 7. Ctrl+S shortcut that shows a SnackBar.
    ctrl.setShortcut(const KeyCombo('keyS', control: true), const [
      ActionStep(StepKind.snackbar, text: 'Salvo!'),
    ]);
    await tester.pump();
    expect(buffer(), contains('CallbackShortcuts('));
    expect(buffer(), contains("import 'package:flutter/services.dart';"));
    expect(buffer(), contains('LogicalKeyboardKey.keyS'));

    // Undo/redo round trip on the last step.
    ctrl.undo();
    await tester.pump();
    expect(buffer(), isNot(contains('CallbackShortcuts(')));
    ctrl.redo();
    await tester.pump();
    expect(buffer(), contains('CallbackShortcuts('));

    // 8. Save (writes the file, with a backup outside the project).
    final saved = await tester.runAsync(() => ctrl.save());
    expect(saved, isTrue);
    await tester.pump(const Duration(milliseconds: 400));
    final disk = File(homeFile).readAsStringSync();
    expect(disk, buffer());
    expect(container.read(editorProvider).isDirty, isFalse);
    final backups = Directory(p.join(appData.path, 'backups'));
    expect(
      backups.listSync(recursive: true).whereType<File>().map((f) => p.basename(f.path)),
      contains('home_page.dart'),
    );
    expect(
      Directory(project.path).listSync(recursive: true).where((e) => e.path.contains('.loom')),
      isEmpty,
    );

    // 9. The edited copy still passes flutter analyze.
    final sdk = await tester.runAsync(() => locateFlutterSdk());
    final result = await tester.runAsync(
      () => Process.run(
        sdk!.flutterExecutable,
        ['analyze', '--no-fatal-infos', '--no-fatal-warnings', '--no-pub'],
        workingDirectory: project.path,
        runInShell: true,
      ),
    );
    expect(result!.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');

    await tester.runAsync(() => ctrl.closeProject());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      for (var i = 0; i < 10; i++) {
        try {
          project.deleteSync(recursive: true);
          appData.deleteSync(recursive: true);
          break;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
    });
  }, timeout: const Timeout(Duration(minutes: 4)));
}
