import 'dart:io';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/code/code_editor.dart';
import 'package:re_editor/re_editor.dart' show CodeEditor;
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/project/app_icons.dart';
import 'package:flutterloom/features/assets/media_player.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/files/files_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// The Files tab on a temp copy of a fixture: tree, Dart editor, image
/// viewer, editing and saving a text file.
void main() {
  testWidgets('browse, open and save project files', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final appData = Directory(manualSaveAppData('loom_files_'));
    // An image and a text file to open.
    await tester.runAsync(() async {
      final gen = await IconGenerator.fromBytes(
        File(p.join('assets', 'branding', 'flutteryx_icon_256.png')).readAsBytesSync(),
      );
      File(p.join(project.path, 'assets', 'images', 'logo.png'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(await gen.png(64));
      gen.dispose();
    });
    File(p.join(project.path, 'NOTAS.md')).writeAsStringSync('# Notas\n');
    // A sound and a video: opened in the media player.
    File(p.join(project.path, 'assets', 'images', 'tap.wav')).writeAsBytesSync([1, 2, 3]);
    File(p.join(project.path, 'assets', 'images', 'clip.mp4')).writeAsBytesSync([1, 2, 3]);
    // Hidden folders never appear.
    Directory(p.join(project.path, 'build', 'x')).createSync(recursive: true);

    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: FilesPage()),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('lib'), findsOneWidget);
    expect(find.text('pubspec.yaml'), findsOneWidget);
    expect(find.text('build'), findsNothing);

    // lib/ starts open, main.dart selected; a Dart file opens in the code
    // editor with the buffer's text.
    await tester.tap(find.text('main.dart').first);
    await tester.pump();
    expect(
      tester.state<LoomCodeEditorState>(find.byType(LoomCodeEditor)).text,
      contains('MaterialApp'),
    );

    // Image.
    await tester.tap(find.text('assets'));
    await tester.pump();
    await tester.tap(find.text('images'));
    await tester.pump();
    await tester.tap(find.text('logo.png'));
    // The size is decoded by the engine (real async).
    for (var i = 0; i < 5 && find.textContaining('64 × 64').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('64 × 64'), findsOneWidget);

    // Sound and video: the media player (no WebView2 in tests, so it offers
    // to open the file in Windows).
    for (final name in ['tap.wav', 'clip.mp4']) {
      await tester.tap(find.text(name));
      for (var i = 0; i < 5 && find.text('Abrir no Windows').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(find.byType(MediaPlayer), findsOneWidget);
      expect(find.text('Não deu para tocar este arquivo aqui.'), findsOneWidget);
    }

    // Text file: edit + Ctrl+S writes it.
    await tester.tap(find.text('NOTAS.md'));
    await tester.pump();
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    tester.state<LoomCodeEditorState>(find.byType(LoomCodeEditor)).setText('# Notas\nnovo texto\n');
    await tester.pump();
    expect(find.text('Salvar'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    final notes = File(p.join(project.path, 'NOTAS.md'));
    for (var i = 0; i < 60 && notes.readAsStringSync() != '# Notas\nnovo texto\n'; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(notes.readAsStringSync(), '# Notas\nnovo texto\n');
    for (var i = 0; i < 20 && find.text('Salvar').evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(find.text('Salvar'), findsNothing);

    // Search finds files deep in the tree.
    await tester.enterText(find.byType(TextField).first, 'home_page');
    await tester.pump();
    expect(find.text('home_page.dart'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => c.read(editorProvider.notifier).closeProject());
    // Let the editor's debounce timers (file watcher) run out.
    await tester.pump(const Duration(seconds: 5));
    // The code editor takes desktop keys (Ctrl+S) only on a desktop platform.
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('autosave writes any file a second after typing; off, it waits for Salvar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final notes = File(p.join(project.path, 'NOTAS.md'))..writeAsStringSync('# Notas\n');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_as_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: FilesPage()),
        ),
      ),
    );
    await tester.pump();
    Future<void> waitDisk(String text) async {
      for (var i = 0; i < 40 && notes.readAsStringSync() != text; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    // Off: typing does not reach the disk, Salvar shows.
    c.read(settingsProvider.notifier).update((x) => x.copyWith(autoSave: false));
    await tester.tap(find.text('NOTAS.md'));
    await tester.pump();
    // Saved by hand: the hint of the key shows.
    expect(find.text('Ctrl+S salva'), findsOneWidget);
    final ed = tester.state<LoomCodeEditorState>(find.byType(LoomCodeEditor));
    ed.setText('# Notas\nmanual\n');
    await tester.pump(const Duration(seconds: 2));
    expect(notes.readAsStringSync(), '# Notas\n');
    expect(find.text('Salvar'), findsOneWidget);

    // On: the waiting change goes, and the next ones a second later.
    c.read(settingsProvider.notifier).update((x) => x.copyWith(autoSave: true));
    await tester.pump();
    await waitDisk('# Notas\nmanual\n');
    expect(notes.readAsStringSync(), '# Notas\nmanual\n');
    ed.setText('# Notas\nautomático\n');
    await tester.pump();
    expect(find.text('Salvar'), findsNothing);
    // Saved by itself: no key to remember.
    expect(find.text('Ctrl+S salva'), findsNothing);
    await waitDisk('# Notas\nautomático\n');
    expect(notes.readAsStringSync(), '# Notas\nautomático\n');

    // Leaving the file before the second passes still saves it.
    ed.setText('# Notas\nsaiu rápido\n');
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await waitDisk('# Notas\nsaiu rápido\n');
    expect(notes.readAsStringSync(), '# Notas\nsaiu rápido\n');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => c.read(editorProvider.notifier).closeProject());
    await tester.pump(const Duration(seconds: 5));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('+ creates a file or a folder in the chosen folder; a new Dart file is tracked', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final appData = Directory(manualSaveAppData('loom_files_new_'));
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: FilesPage()),
        ),
      ),
    );
    await tester.pump();

    // "+" offers the new file and folder where it creates them (lib/ at first).
    await tester.tap(find.byTooltip('Adicionar'));
    await tester.pumpAndSettle();
    expect(find.text('em lib/'), findsNWidgets(2));
    expect(find.text('Custom action'), findsOneWidget);
    expect(find.text('Custom function'), findsNothing);
    await tester.tap(find.text('Nova pasta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'servicos');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final folder = p.join(project.path, 'lib', 'servicos');
    expect(Directory(folder).existsSync(), isTrue);

    // The new folder is the one "+" uses now; a Dart file there is tracked.
    await tester.tap(find.byTooltip('Adicionar'));
    await tester.pumpAndSettle();
    expect(find.text('em lib/servicos/'), findsNWidgets(2));
    await tester.tap(find.text('Novo arquivo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'api.dart');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final file = p.join(folder, 'api.dart');
    expect(File(file).existsSync(), isTrue);
    expect(c.read(editorProvider).buffers.containsKey(file), isTrue);
    // In the tree and opened beside it.
    expect(find.text('api.dart'), findsWidgets);

    // Same name again, or a bad one: it says why and creates nothing.
    expect(ctrl.createProjectPath(file, folder: false), isNotNull);
    expect(ctrl.createProjectPath(p.join(folder, 'a?b.dart'), folder: false), isNotNull);
    expect(ctrl.createProjectPath(p.join(appData.path, 'x.txt'), folder: false), isNotNull);

    // Right click on a folder: new file there.
    await tester.tap(find.text('servicos'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Novo arquivo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'LEIA.md');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(File(p.join(folder, 'LEIA.md')).existsSync(), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => ctrl.closeProject());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Renomear: a file or folder gets the new name and the imports follow it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final appData = Directory(manualSaveAppData('loom_files_ren_'));
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    final lib = p.join(project.path, 'lib');
    // A package import too, to an edited (unsaved) file.
    final main = p.join(lib, 'main.dart');
    ctrl.setFileText(
      main,
      c
          .read(editorProvider)
          .buffers[main]!
          .replaceFirst(
            "import 'pages/home_page.dart';",
            "import 'package:nav_app/pages/home_page.dart';",
          ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: FilesPage()),
        ),
      ),
    );
    await tester.pump();

    // A file, by the right-click menu (lib/ starts open).
    await tester.tap(find.text('pages'));
    await tester.pump();
    await tester.tap(find.text('details_page.dart'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Renomear'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'detalhes_page.dart');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final details = p.join(lib, 'pages', 'detalhes_page.dart');
    expect(File(details).existsSync(), isTrue);
    expect(File(p.join(lib, 'pages', 'details_page.dart')).existsSync(), isFalse);
    expect(find.text('detalhes_page.dart'), findsOneWidget);
    var s = c.read(editorProvider);
    final home = p.join(lib, 'pages', 'home_page.dart');
    expect(s.buffers[home], contains("import 'detalhes_page.dart';"));
    // Fixed on disk at once too.
    expect(File(home).readAsStringSync(), contains("import 'detalhes_page.dart';"));
    expect(s.classes.values.any((i) => i.file == details), isTrue);

    // A folder: the files inside move, relative and package imports follow,
    // and the unsaved change stays unsaved.
    expect(ctrl.renameProjectPath(p.join(lib, 'pages'), 'telas'), isNull);
    s = c.read(editorProvider);
    final telas = p.join(lib, 'telas');
    expect(s.buffers.containsKey(p.join(telas, 'home_page.dart')), isTrue);
    expect(s.buffers.keys.any((f) => f.contains('${p.separator}pages${p.separator}')), isFalse);
    expect(s.buffers[main], contains("import 'package:nav_app/telas/home_page.dart';"));
    expect(s.buffers[main] != s.disk[main], isTrue);
    expect(s.buffers[p.join(telas, 'home_page.dart')], contains("import 'detalhes_page.dart';"));

    // Refused: an existing name, a bad one, what the project needs.
    expect(
      ctrl.renameProjectPath(p.join(telas, 'home_page.dart'), 'settings_page.dart'),
      isNotNull,
    );
    expect(ctrl.renameProjectPath(p.join(telas, 'home_page.dart'), 'a:b.dart'), isNotNull);
    expect(ctrl.renameProjectPath(main, 'inicio.dart'), isNotNull);
    expect(ctrl.renameProjectPath(lib, 'codigo'), isNotNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => ctrl.closeProject());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
    'right click pins a file or folder to ATALHOS and takes it out; saved in the project',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final project = copyFixture('nav_app');
      final appData = Directory(manualSaveAppData('loom_files_pin_'));
      final c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(appData.path),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(c.dispose);
      final ctrl = c.read(editorProvider.notifier);
      await tester.runAsync(() => ctrl.openProject(project.path));
      Future<void> pump() => tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: buildLoomTheme(dark: true),
            home: Scaffold(body: FilesPage(key: UniqueKey())),
          ),
        ),
      );
      await pump();
      await tester.pump();
      final pages = p.join(project.path, 'lib', 'pages');
      expect(find.text('pages'), findsOneWidget);

      // Pin the folder: it shows in ATALHOS too, and is saved.
      await tester.tap(find.text('pages'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adicionar aos atalhos'));
      await tester.pumpAndSettle();
      expect(find.text('pages'), findsNWidgets(2));
      expect(readShortcuts(project.path), [pages]);
      // Opens inline, under ATALHOS.
      await tester.tap(find.text('pages').first);
      await tester.pumpAndSettle();
      expect(find.text('home_page.dart'), findsWidgets);

      // A file too; kept when the page opens again.
      await tester.tap(find.text('pubspec.yaml'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adicionar aos atalhos'));
      await tester.pumpAndSettle();
      expect(readShortcuts(project.path), [pages, p.join(project.path, 'pubspec.yaml')]);
      await pump();
      await tester.pump();
      expect(find.text('pubspec.yaml'), findsNWidgets(2));

      // Renamed, the pin follows; removed by right click on the shortcut.
      await tester.tap(find.text('pages').last, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Renomear'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'telas');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(readShortcuts(project.path).first, p.join(project.path, 'lib', 'telas'));
      await tester.tap(find.text('telas').first, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remover dos atalhos'));
      await tester.pumpAndSettle();
      expect(readShortcuts(project.path), [p.join(project.path, 'pubspec.yaml')]);
      expect(find.text('telas'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => ctrl.closeProject());
      await tester.pump(const Duration(seconds: 5));
    },
  );
}
