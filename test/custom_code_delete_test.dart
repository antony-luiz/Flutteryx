@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/project/recycle_bin.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/files/files_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

const _functions = '''
/// Doubles it.
int dobro(int v) {
  return v * 2;
}

int triplo(int v) => dobro(v) + v;

int solta() => 1;
''';

void main() {
  late List<String> recycled;
  final original = moveToRecycleBin;

  setUp(() {
    recycled = [];
    moveToRecycleBin = (path) async {
      recycled.add(path);
      if (FileSystemEntity.isDirectorySync(path)) {
        Directory(path).deleteSync(recursive: true);
      } else {
        File(path).deleteSync();
      }
      return true;
    };
  });
  tearDown(() => moveToRecycleBin = original);

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('fx_del').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  String text(ProviderContainer c, String file) => c.read(editorProvider).buffers[file]!;

  test('removeTopLevelFunction takes the function and its comment', () {
    final out = removeTopLevelFunction(_functions, 'solta')!;
    expect(out, isNot(contains('solta')));
    expect(out, contains('triplo'));
    final first = removeTopLevelFunction(_functions, 'dobro')!;
    expect(first, isNot(contains('Doubles')));
    expect(first.startsWith('int triplo'), isTrue);
    expect(removeTopLevelFunction(_functions, 'nada'), isNull);
  });

  test('custom action and widget: deleted with export, flutter analyze clean', () async {
    final project = copyFixture('counter_app');
    final c = container();
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    final action = ctrl.createCustomAction('Enviar relatorio')!;
    final keep = ctrl.createCustomAction('Outra acao')!;
    final widget = ctrl.createCustomWidget('Mapa de lojas')!;
    final actionsIndex = p.join(p.dirname(action), 'index.dart');
    final widgetsIndex = p.join(p.dirname(widget), 'index.dart');

    expect(ctrl.deleteCustomAction(action), isTrue);
    expect(text(c, action), deletedFile);
    expect(text(c, actionsIndex), isNot(contains('enviar_relatorio')));
    expect(text(c, actionsIndex), contains('outra_acao'));
    expect(c.read(editorProvider).codeFiles['Custom actions'], [keep]);

    expect(ctrl.deleteCustomWidget(widget), isTrue);
    expect(text(c, widgetsIndex), deletedFile, reason: 'nothing else was exported or imported');
    expect(await ctrl.save(), isTrue);
    expect(File(action).existsSync(), isFalse);
    expect(File(widget).existsSync(), isFalse);

    final r = await Process.run(
      'flutter',
      ['analyze', 'lib'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect(r.exitCode, 0, reason: '${r.stdout}');
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('what is still used is not deleted', () async {
    final project = copyFixture('counter_app');
    final c = container();
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    final action = ctrl.createCustomAction('Enviar')!;
    final main = p.join(project.path, 'lib', 'main.dart');
    ctrl.setFileText(main, '${text(c, main)}\nvoid usar() => enviar();\n');
    expect(ctrl.deleteCustomAction(action), isFalse);
    expect(ctrl.lastMessage, contains('main.dart'));
    expect(text(c, action), isNot(deletedFile));
  });

  test('a custom function goes alone, unless another one calls it', () async {
    final project = copyFixture('counter_app');
    File(p.join(project.path, 'lib', 'flutter_flow', 'custom_functions.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync(_functions);
    final c = container();
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.customFunctionNames(), ['dobro', 'triplo', 'solta']);
    expect(ctrl.deleteCustomFunction('dobro'), isFalse);
    expect(ctrl.deleteCustomFunction('solta'), isTrue);
    expect(ctrl.customFunctionNames(), ['dobro', 'triplo']);
  });

  test('deleting from Arquivos forgets the files in the editor', () async {
    final project = copyFixture('counter_app');
    final extra = File(p.join(project.path, 'lib', 'extra', 'a.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('int a = 1;\n');
    final c = container();
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(c.read(editorProvider).buffers.containsKey(extra.path), isTrue);
    expect(await ctrl.deleteProjectPath(extra.parent.path), isTrue);
    expect(recycled, [extra.parent.path]);
    expect(c.read(editorProvider).buffers.containsKey(extra.path), isFalse);
    expect(c.read(editorProvider).isDirty, isFalse);
  });

  testWidgets('Código › Atalhos: right click deletes a custom action, with no trash icons', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = container();
    late String action;
    await tester.runAsync(() async {
      final ctrl = c.read(editorProvider.notifier);
      await ctrl.openProject(copyFixture('counter_app').path);
      action = ctrl.createCustomAction('Enviar relatorio')!;
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: const Scaffold(body: FilesPage()),
        ),
      ),
    );
    await tester.pump();
    expect(find.byIcon(TablerIcons.trash), findsNothing);
    // Atalhos › Custom actions lists it.
    await tester.tap(find.text('Custom actions'));
    await tester.pump();

    await tester.tap(find.text('enviar_relatorio'), buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Excluir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Excluir enviar_relatorio?'), findsOneWidget);
    expect(c.read(editorProvider).buffers[action], isNot(deletedFile));
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.read(editorProvider).buffers[action], deletedFile);
    expect(find.text('enviar_relatorio'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('right click: Explorer and delete with confirmation', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Directory project;
    final c = container();
    await tester.runAsync(() async {
      project = copyFixture('counter_app');
      File(p.join(project.path, 'apagar.txt')).writeAsStringSync('x');
      await c.read(editorProvider.notifier).openProject(project.path);
    });
    final file = File(p.join(project.path, 'apagar.txt'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: const Scaffold(body: FilesPage()),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('apagar.txt'));
    await tester.pump();
    expect(find.byTooltip('Mostrar na pasta'), findsNothing);

    await tester.tap(find.text('apagar.txt').first, buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Abrir no Explorador de Arquivos'), findsOneWidget);
    await tester.tap(find.text('Excluir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Nothing happens before the confirmation.
    expect(find.text('Excluir apagar.txt?'), findsOneWidget);
    expect(file.existsSync(), isTrue);
    await tester.tap(find.text('OK'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(recycled, [file.path]);
    expect(file.existsSync(), isFalse);
    expect(find.text('apagar.txt'), findsNothing);
    // The analysis that the deletion schedules.
    await tester.pump(const Duration(seconds: 2));
  });
}
