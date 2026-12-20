import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/data_table_codec.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Native table and button settings (no packages), on a copy of nav_app.
void main() {
  late ProviderContainer c;
  late EditorController ctrl;
  late Directory project;

  setUp(() async {
    project = copyFixture('nav_app');
    c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_tb_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
  });

  tearDown(() async {
    await ctrl.closeProject();
    c.dispose();
  });

  String home() => c
      .read(editorProvider)
      .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;

  test('Tabela: PaginatedDataTable with its source file, columns edited in the panel', () {
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('PaginatedDataTable')!.template);
    final n = c.read(editorProvider).selected!;
    expect(n.type, 'PaginatedDataTable');
    // Still edited when a project has it; Adicionar › Tabela is AppDataTable.
    expect(specFor(n.type)!.displayName, 'Tabela paginada');
    expect(specFor('AppDataTable')!.displayName, 'Tabela');
    // Columns and source are settings, the header is a widget.
    expect(n.props.keys, containsAll(['columns', 'source', 'rowsPerPage']));
    expect(n.children.single.parentSlot, 'header');
    expect(tableColumns(n), [(title: 'Nome', field: 'nome'), (title: 'Valor', field: 'valor')]);
    expect(home(), contains("import '../widgets/list_table_source.dart';"));
    final helper = p.normalize(p.join(project.path, listTableSourceFile));
    expect(c.read(editorProvider).buffers[helper], contains('class ListTableSource'));

    ctrl.setTableColumns(n.id, [
      (title: 'Cliente', field: 'cliente'),
      (title: 'Total', field: 'total'),
    ]);
    final after = c.read(editorProvider).selected!;
    expect(tableColumns(after), [
      (title: 'Cliente', field: 'cliente'),
      (title: 'Total', field: 'total'),
    ]);
    ctrl.setProp(after.id, 'source.rows', 'const []');
    expect(home(), contains('rows: const []'));
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
  });

  test('button settings go into styleFrom like FlutterFlow buttons', () {
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('FilledButton.icon')!.template);
    final id = c.read(editorProvider).selected!.id;
    ctrl.setProp(
      id,
      'style.shape',
      'RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))',
    );
    ctrl.setProp(id, 'style.side', 'BorderSide(color: Color(0xFF000000), width: 2)');
    ctrl.setProp(id, 'style.overlayColor', 'Colors.red');
    ctrl.setProp(id, 'style.minimumSize', 'Size(200, 48)');
    final src = home().replaceAll(RegExp(r'\s+'), '');
    expect(src, contains('style:FilledButton.styleFrom('));
    expect(src, contains('borderRadius:BorderRadius.circular(12)'));
    expect(src, contains('side:constBorderSide(color:Color(0xFF000000),width:2)'));
    expect(src, contains('overlayColor:Colors.red'));
    expect(src, contains('minimumSize:constSize(200,48)'));
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
  });

  test('Adicionar has one ListView and one Botão (AppButton with hover and loading)', () {
    final names = paletteSpecs.map((s) => s.name).toList();
    expect(names, contains('AppButton'));
    expect(names, contains('ListView.builder'));
    expect(names, containsAll(['AppDataTable', 'AppCalendar']));
    for (final hidden in [
      'ListView',
      'PaginatedDataTable',
      'ElevatedButton',
      'FilledButton',
      'OutlinedButton',
      'TextButton',
    ]) {
      expect(names, isNot(contains(hidden)), reason: hidden);
    }
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('AppButton')!.template);
    final n = c.read(editorProvider).selected!;
    expect(n.type, 'AppButton');
    expect(n.children.single.parentSlot, 'icon');
    ctrl.setProp(n.id, 'hoverColor', 'Colors.orange');
    ctrl.setProp(n.id, 'hoverBorderColor', 'Colors.black');
    expect(home(), contains("import '../widgets/app_button.dart';"));
    expect(home(), contains('hoverColor: Colors.orange'));
    final helper = p.normalize(p.join(project.path, 'lib/widgets/app_button.dart'));
    final src = c.read(editorProvider).buffers[helper]!;
    expect(src, contains('class AppButton extends StatefulWidget'));
    expect(src, contains('CircularProgressIndicator'));
    // A helper of the app, not a component of the project.
    expect(c.read(editorProvider).components.map((x) => x.name), isNot(contains('AppButton')));
  });
}
