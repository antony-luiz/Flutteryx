import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/rename.dart' show resolveImport;
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/editor/pages_panel.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Folders in Páginas are real folders of the project: moving a page or a
/// component into one moves its files and fixes every import.
void main() {
  late Directory project;
  late ProviderContainer container;
  late EditorController ctrl;

  EditorState st() => container.read(editorProvider);
  String fileOf(String rel) => p.normalize(p.join(project.path, rel));

  Future<void> openFixture([void Function()? before]) async {
    project = copyFixture('nav_app');
    before?.call();
    container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('loom_folders_')),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);
    ctrl = container.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
  }

  /// Every import / export of the project's own files points at a file it has.
  void expectImportsResolve() {
    final s = st();
    final lib = p.join(s.root!, 'lib');
    final re = RegExp(r'''(?:import|export)\s+['"]([^'"]+)['"]''');
    for (final e in s.buffers.entries) {
      if (e.value == deletedFile || !e.key.endsWith('.dart')) continue;
      for (final m in re.allMatches(e.value)) {
        final to = resolveImport(
          m.group(1)!,
          filePath: e.key,
          packageName: s.projectName,
          libDir: lib,
        );
        if (to == null) continue;
        expect(
          s.buffers[to] != null && s.buffers[to] != deletedFile,
          isTrue,
          reason: '${p.basename(e.key)} → ${m.group(1)}',
        );
      }
      expect(s.parsed[e.key]?.hasErrors ?? false, isFalse, reason: e.key);
    }
  }

  test('create a folder, move a page in and out, nested folders, delete', () async {
    await openFixture();
    expect(ctrl.createFolder('', 'Cadastro e Perfil', pages: true), isNull);
    expect(Directory(fileOf('lib/pages/cadastro_e_perfil')).existsSync(), isTrue);
    expect(ctrl.emptyFolders(pages: true), ['cadastro_e_perfil']);
    expect(ctrl.createFolder('', '  ', pages: true), isNotNull);

    // In: the file moves on disk and home_page.dart's import follows it.
    expect(ctrl.moveToFolder('SettingsPage', 'cadastro_e_perfil'), isNull);
    final moved = fileOf('lib/pages/cadastro_e_perfil/settings_page.dart');
    expect(File(moved).existsSync(), isTrue);
    expect(File(fileOf('lib/pages/settings_page.dart')).existsSync(), isFalse);
    expect(st().classes['SettingsPage']!.file, moved);
    expect(ctrl.folderOf(st().classes['SettingsPage']!), 'cadastro_e_perfil');
    expect(
      File(fileOf('lib/pages/home_page.dart')).readAsStringSync(),
      contains("import 'cadastro_e_perfil/settings_page.dart';"),
    );
    expect(ctrl.emptyFolders(pages: true), isEmpty);
    expectImportsResolve();

    // A folder inside it; the page goes there.
    expect(ctrl.createFolder('cadastro_e_perfil', 'sub', pages: true), isNull);
    expect(ctrl.moveToFolder('SettingsPage', 'cadastro_e_perfil/sub'), isNull);
    expect(ctrl.folderOf(st().classes['SettingsPage']!), 'cadastro_e_perfil/sub');
    expectImportsResolve();

    // Renamed folder: the imports follow.
    expect(ctrl.renameFolder('cadastro_e_perfil', 'Conta', pages: true), isNull);
    expect(ctrl.folderOf(st().classes['SettingsPage']!), 'conta/sub');
    expectImportsResolve();

    // Deleting a folder keeps what was in it: one folder up.
    expect(ctrl.deleteFolder('conta', pages: true), isNull);
    expect(Directory(fileOf('lib/pages/conta')).existsSync(), isFalse);
    expect(ctrl.folderOf(st().classes['SettingsPage']!), 'sub');
    expectImportsResolve();

    // Out of the folders again.
    expect(ctrl.moveToFolder('SettingsPage', ''), isNull);
    expect(st().classes['SettingsPage']!.file, fileOf('lib/pages/settings_page.dart'));
    expect(ctrl.folderOf(st().classes['SettingsPage']!), '');
    expectImportsResolve();

    // A page created now (not saved yet) moves too.
    final extra = ctrl.createPage('Extra')!;
    expect(ctrl.moveToFolder(extra, 'sub'), isNull);
    expect(ctrl.folderOf(st().classes[extra]!), 'sub');
    // Deleting it still works from its folder, and nothing breaks.
    expect(ctrl.deletePage(extra), isTrue);
    expectImportsResolve();
    await ctrl.closeProject();
  });

  test("a moved page's own relative imports are counted from its new place", () async {
    await openFixture(() {
      File(fileOf('lib/app_state.dart')).writeAsStringSync('class AppState {}\n');
      File(fileOf('lib/components/booking_tile.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          "import 'package:flutter/material.dart';\n\n"
          'class BookingTile extends StatelessWidget {\n'
          '  const BookingTile({super.key});\n\n'
          '  @override\n'
          "  Widget build(BuildContext context) => const Text('Tile');\n"
          '}\n',
        );
      final settings = File(fileOf('lib/pages/settings_page.dart'));
      settings.writeAsStringSync(
        settings.readAsStringSync().replaceFirst(
          "import 'package:flutter/material.dart';",
          "import 'package:flutter/material.dart';\n"
              "import '../app_state.dart';\n"
              "import '../components/booking_tile.dart';\n"
              "import 'details_page.dart';\n\n"
              'final appState = AppState();\n'
              'const tile = BookingTile();\n'
              'const details = DetailsPage;',
        ),
      );
    });
    // The case of the report: a folder inside a folder.
    expect(ctrl.createFolder('', 'teste_pasta', pages: true), isNull);
    expect(ctrl.createFolder('teste_pasta', 'teste2', pages: true), isNull);
    expect(ctrl.moveToFolder('SettingsPage', 'teste_pasta/teste2'), isNull);
    final text = File(fileOf('lib/pages/teste_pasta/teste2/settings_page.dart')).readAsStringSync();
    expect(text, contains("import '../../../app_state.dart';"));
    expect(text, contains("import '../../../components/booking_tile.dart';"));
    expect(text, contains("import '../../details_page.dart';"));
    expectImportsResolve();
    // And back out of the folders.
    expect(ctrl.moveToFolder('SettingsPage', ''), isNull);
    expect(
      File(fileOf('lib/pages/settings_page.dart')).readAsStringSync(),
      contains("import '../app_state.dart';"),
    );
    expectImportsResolve();
    await ctrl.closeProject();
  });

  test('FlutterFlow: a page folder moves whole and lib/index.dart follows', () async {
    await openFixture();
    await ctrl.closeProject();
    File(fileOf('lib/flutter_flow/flutter_flow_theme.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('class FlutterFlowTheme {}\n');
    File(fileOf('lib/inicio/inicio_model.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('class InicioModel {}\n');
    File(fileOf('lib/inicio/inicio_widget.dart')).writeAsStringSync(
      "import 'package:flutter/material.dart';\n"
      "import 'inicio_model.dart';\n"
      "export 'inicio_model.dart';\n"
      '\n'
      'class InicioWidget extends StatefulWidget {\n'
      '  const InicioWidget({super.key});\n'
      '\n'
      '  @override\n'
      '  State<InicioWidget> createState() => _InicioWidgetState();\n'
      '}\n'
      '\n'
      'class _InicioWidgetState extends State<InicioWidget> {\n'
      '  final model = InicioModel();\n'
      '\n'
      '  @override\n'
      '  Widget build(BuildContext context) {\n'
      "    return const Scaffold(body: Text('Início'));\n"
      '  }\n'
      '}\n',
    );
    File(fileOf('lib/index.dart'))
        .writeAsStringSync("export '/inicio/inicio_widget.dart' show InicioWidget;\n");
    expect(await ctrl.openProject(project.path), isTrue);
    final info = st().classes['InicioWidget']!;
    expect(ctrl.folderUnit(info), [fileOf('lib/inicio')]);
    expect(ctrl.folderOf(info), '');
    // The FlutterFlow way: a page folder right in lib/.
    expect(ctrl.createFolder('', 'geral', pages: true), isNull);
    expect(Directory(fileOf('lib/geral')).existsSync(), isTrue);
    // Code folders of lib/ are not page folders.
    expect(ctrl.emptyFolders(pages: true), ['geral']);
    expect(ctrl.moveToFolder('InicioWidget', 'geral'), isNull);
    expect(File(fileOf('lib/geral/inicio/inicio_widget.dart')).existsSync(), isTrue);
    expect(File(fileOf('lib/geral/inicio/inicio_model.dart')).existsSync(), isTrue);
    expect(Directory(fileOf('lib/inicio')).existsSync(), isFalse);
    expect(ctrl.folderOf(st().classes['InicioWidget']!), 'geral');
    expect(
      st().buffers[fileOf('lib/index.dart')],
      contains("export '/geral/inicio/inicio_widget.dart' show InicioWidget;"),
    );

    // A component moves with its model, even before it is saved.
    expect(ctrl.createComponent('Aviso'), 'AvisoWidget');
    expect(ctrl.createFolder('', 'avisos', pages: false), isNull);
    expect(ctrl.moveToFolder('AvisoWidget', 'avisos'), isNull);
    expect(st().buffers.containsKey(fileOf('lib/components/avisos/aviso_widget.dart')), isTrue);
    expect(st().buffers.containsKey(fileOf('lib/components/avisos/aviso_model.dart')), isTrue);
    expect(ctrl.folderOf(st().classes['AvisoWidget']!), 'avisos');
    await ctrl.closeProject();
  });

  testWidgets('Páginas shows the folders; a page dragged onto one moves', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(openFixture);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildLoomTheme(), home: const EditorPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PagesPanel), findsOneWidget);
    ctrl.createFolder('', 'telas', pages: true);
    await tester.pumpAndSettle();
    final folder = find.descendant(of: find.byType(PagesPanel), matching: find.text('telas'));
    expect(folder, findsOneWidget);

    final page = find.descendant(of: find.byType(PagesPanel), matching: find.text('DetailsPage'));
    final g = await tester.startGesture(tester.getCenter(page));
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(0, 12));
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveTo(tester.getCenter(folder));
    await tester.pump(const Duration(milliseconds: 50));
    await g.up();
    await tester.pumpAndSettle();
    expect(ctrl.folderOf(st().classes['DetailsPage']!), 'telas');
    expect(File(fileOf('lib/pages/telas/details_page.dart')).existsSync(), isTrue);
    // The folder shows its count; closing it hides the page.
    await tester.tap(folder);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(PagesPanel), matching: find.text('DetailsPage')),
      findsNothing,
    );
    await tester.runAsync(ctrl.closeProject);
  });
}
