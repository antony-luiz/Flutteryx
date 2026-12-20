import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/app_calendar_codec.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/app_data_table_codec.dart';
import 'package:flutterloom/core/edits/data_binding.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/edits/local_state.dart';
import 'package:flutterloom/core/edits/theme_text_style.dart';
import 'package:flutterloom/core/edits/typed_value.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/core/supabase/supabase_codec.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Page/component state, typed values, custom action arguments, theme text
/// styles, the table and the calendar of Adicionar.
void main() {
  group('codecs', () {
    test('typed values and how they are cleared', () {
      expect(valueKindOf('String?'), ValueKind.text);
      expect(valueKindOf('bool'), ValueKind.boolean);
      expect(valueKindOf('int'), ValueKind.integer);
      expect(valueKindOf('List<String>'), ValueKind.list);
      // As FlutterFlow writes them.
      expect(clearValueCode('String'), "''");
      expect(clearValueCode('List<String>'), '[]');
      expect(clearValueCode('int'), '0');
      expect(clearValueCode('bool'), 'false');
      expect(clearValueCode('DateTime?'), 'null');
      expect(clearValueCode(''), isNull);
    });

    test('custom action arguments: one per parameter, back to code', () {
      const src = '''
Future<List<String>?> diagnosticoCritico(
  BuildContext context,
  List<String> pacotesProtegidos,
  List<String> instaladoresSeguros, {
  int? limite,
}) async => [];
''';
      final info = customActionsIn(src).single;
      expect(info.params, ['context', 'pacotesProtegidos', 'instaladoresSeguros', 'limite']);
      expect(info.types, ['BuildContext', 'List<String>', 'List<String>', 'int?']);
      expect(info.named, {'limite'});
      const code = 'context, FFAppState().appsSEGUROS.toList(), f(a, b), limite: 3';
      final args = actionArguments(info, code);
      expect(args['pacotesProtegidos'], 'FFAppState().appsSEGUROS.toList()');
      expect(args['instaladoresSeguros'], 'f(a, b)');
      expect(args['limite'], '3');
      expect(actionArgumentsCode(info, args), code);
      expect(
        actionArgumentsCode(info, {...args, 'limite': ''}),
        'context, FFAppState().appsSEGUROS.toList(), f(a, b)',
      );
      expect(splitArguments("'a, b', [1, 2], x"), ["'a, b'", '[1, 2]', 'x']);
    });

    test('local state: FlutterFlow model fields with list helpers, removed again', () {
      const model = '''
class HomeModel extends FlutterFlowModel<HomeWidget> {
  ///  Local state fields for this page.

  int conexao = 0;

  @override
  void initState(BuildContext context) {}
}
''';
      final out = addLocalState(model, type: 'List<String>', name: 'diag', ff: true);
      expect(out, contains('  List<String> diag = [];'));
      expect(out, contains('void addToDiag(String item) => diag.add(item);'));
      expect(out.indexOf('diag = []'), lessThan(out.indexOf('conexao')));
      final named = addLocalState(
        out,
        type: 'String',
        name: 'filtro',
        initial: "'Todas'",
        ff: true,
      );
      expect(named, contains("  String filtro = 'Todas';"));
      expect(addLocalState(named, type: 'int', name: 'conexao', ff: true), named);
      final back = removeLocalState(removeLocalState(named, 'diag'), 'filtro');
      expect(back, model);

      // A component without the comment gets it.
      const comp = 'class CardModel extends FlutterFlowModel<CardWidget> {\n}\n';
      expect(
        addLocalState(comp, type: 'bool', name: 'aberto', ff: true, component: true),
        contains('///  Local state fields for this component.\n\n  bool? aberto;'),
      );
    });

    test('theme text style: base and override, base swapped', () {
      final e = parseExpression(
        'FlutterFlowTheme.of(context).headlineSmall.override(fontSize: 18.0, lineHeight: 1.2)',
      )!;
      final ts = readThemeTextStyle(e)!;
      expect(ts.base, 'headlineSmall');
      expect(ts.override?.named.keys, containsAll(['fontSize', 'lineHeight']));
      expect(
        ts.withBase('bodyMedium'),
        'FlutterFlowTheme.of(context).bodyMedium.override(fontSize: 18.0, lineHeight: 1.2)',
      );
      expect(
        readThemeTextStyle(parseExpression('FlutterFlowTheme.of(context).labelSmall')!)?.base,
        'labelSmall',
      );
      expect(readThemeTextStyle(parseExpression('TextStyle(fontSize: 12)')!), isNull);
    });

    test('the preview uses the same table and calendar the app gets', () {
      String read(String f) => File(f).readAsStringSync().replaceAll('\r\n', '\n');
      expect(
        read('lib/core/preview/app_widgets/app_data_table.dart'),
        appDataTableSource.trimLeft(),
      );
      expect(read('lib/core/preview/app_widgets/app_calendar.dart'), appCalendarSource.trimLeft());
    });
  });

  group('editor', () {
    late ProviderContainer c;
    late EditorController ctrl;
    late Directory project;

    setUp(() async {
      project = copyFixture('nav_app');
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(
            Directory.systemTemp.createTempSync('loom_db_').path,
          ),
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
    LoomNode find(String type) => c
        .read(editorProvider)
        .currentFile!
        .classNamed('HomePage')!
        .root!
        .descendants
        .firstWhere((n) => n.type == type);

    test('page state: created in the State (page becomes stateful), offered, removed', () {
      expect(ctrl.addLocalStateVar('String', 'filtro', initial: "'Todas'"), isNull);
      expect(home(), contains('extends State<HomePage>'));
      expect(home(), contains("String filtro = 'Todas';"));
      expect(ctrl.localStateVars().map((v) => v.code), contains('filtro'));
      expect(ctrl.addLocalStateVar('int', 'filtro'), isNotNull);
      expect(ctrl.addLocalStateVar('int', '1x'), isNotNull);
      ctrl.removeLocalStateVar('filtro');
      expect(home(), isNot(contains('filtro')));
    });

    test('table: helper written, rows from a list, a database table and back', () {
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor('AppDataTable')!.template);
      expect(
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, appDataTableFile))],
        appDataTableSource,
      );
      expect(home(), contains("import '../widgets/app_data_table.dart';"));
      final table = find('AppDataTable');
      expect(ctrl.boundTableSource(table.id), isNull);

      ctrl.supabaseTables.value = const [
        SupaTable(
          name: 'clientes',
          columns: [SupaColumn(name: 'nome', pgType: 'text', dartType: 'String')],
        ),
      ];
      ctrl.bindTable(table.id, const ListFromTable('clientes'));
      expect(home(), contains("Supabase.instance.client.from('clientes').select()"));
      expect(home(), contains('rows: rows'));
      final bound = find('AppDataTable');
      expect(bound.parent!.type, startsWith('FutureBuilder'));
      expect((ctrl.boundTableSource(bound.id) as ListFromTable).table, 'clientes');

      ctrl.bindTable(bound.id, const ListFromValue('lista', nullable: true));
      expect(home(), isNot(contains('FutureBuilder')));
      expect(home(), contains('rows: lista ?? const []'));
      expect((ctrl.boundTableSource(find('AppDataTable').id) as ListFromValue).code, 'lista');

      ctrl.bindTable(find('AppDataTable').id, null);
      expect(home(), contains("{'nome': '—', 'valor': '—'}"));
      expect(ctrl.boundTableSource(find('AppDataTable').id), isNull);

      ctrl.setAppTableColumns(find('AppDataTable').id, ['Cliente'], ['nome']);
      expect(home(), contains("columns: const ['Cliente']"));
      expect(home(), contains("fields: const ['nome']"));

      // A row tap brings the row and its fields into the actions.
      ctrl.select(find('AppDataTable').id);
      final vars = ctrl.flowVariables().where((v) => v.group == VarGroup.item).toList();
      expect(vars.map((v) => v.code), ['row', "AppDataTable.valueOf(row, 'nome')"]);
    });

    test('FlutterFlow theme text style: fields go into override()', () {
      final text = find('Text');
      ctrl.setProp(text.id, 'style', 'FlutterFlowTheme.of(context).bodyMedium');
      ctrl.setProp(find('Text').id, 'style.fontSize', '18');
      expect(home(), contains('FlutterFlowTheme.of(context).bodyMedium.override(fontSize: 18)'));
      ctrl.setProp(find('Text').id, 'style.lineHeight', '1.4');
      expect(home(), contains('lineHeight: 1.4'));
      expect(home(), isNot(contains('copyWith')));
    });

    test('table query: hidden in the tree, never nested, deleted with the table', () {
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor('AppDataTable')!.template);
      ctrl.bindTable(find('AppDataTable').id, const ListFromTable('a'));
      ctrl.bindTable(find('AppDataTable').id, const ListFromTable('b'));
      expect('FutureBuilder<'.allMatches(home()).length, 1);
      expect(home(), contains(".from('b')"));
      final table = find('AppDataTable');
      expect(hiddenWrapperKind(table.parent!), WrapperKind.dataQuery);
      expect(c.read(editorProvider).selectedId, table.id);
      ctrl.removeSelected();
      expect(home(), isNot(contains('FutureBuilder')));
      expect(home(), isNot(contains('AppDataTable(')));
    });

    test('Row/Column scroll: hidden SingleChildScrollView like FlutterFlow', () {
      final column = find('Column');
      ctrl.setWrapperScroll(column.id, true);
      expect(home(), contains('SingleChildScrollView('));
      final again = find('Column');
      expect(hiddenWrapperKind(again.parent!), WrapperKind.scroll);
      ctrl.setWrapperScroll(again.id, false);
      expect(home(), isNot(contains('SingleChildScrollView')));
      // A Row scrolls sideways.
      ctrl.select(find('Column').id);
      ctrl.insertSmart(specFor('Row')!.template);
      ctrl.setWrapperScroll(find('Row').id, true);
      expect(home(), contains('SingleChildScrollView('));
      expect(home(), contains('scrollDirection: Axis.horizontal'));
      expect(hiddenWrapperKind(find('Row').parent!), WrapperKind.scroll);
    });

    test('calendar/table actions keep their parameter and async when added again', () {
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor('AppCalendar')!.template);
      final id = find('AppCalendar').id;
      ctrl.removeAction(id, ActionTrigger.tap);
      expect(home(), isNot(contains('onDateSelected')));
      ctrl.setAction(id, ActionTrigger.tap, [const ActionStep(StepKind.print, code: 'x')]);
      expect(home(), contains('onDateSelected: (date) async {'));
    });

    test('calendar: the picked day is kept in the page and offered anywhere on it', () {
      // A calendar written by an older Flutteryx (no onChanged yet).
      final helper = p.normalize(p.join(project.path, appCalendarFile));
      File(helper)
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '/// A month calendar (written by Flutteryx; edit it in the Flutteryx panel).\nclass AppCalendar {}\n',
        );
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor('AppCalendar')!.template);
      expect(home(), contains('// State field(s) for Calendar widget.'));
      expect(home(), contains('DateTime? calendarSelectedDay;'));
      expect(home(), contains('onChanged: (date) => setState(() => calendarSelectedDay = date)'));
      expect(ctrl.calendarStateOf(find('AppCalendar').id), 'calendarSelectedDay');
      expect(c.read(editorProvider).buffers[helper], appCalendarSource);
      // Any widget of the page sees it.
      ctrl.select(find('Text').id);
      final v = ctrl.flowVariables().firstWhere((v) => v.code == 'calendarSelectedDay');
      expect(v.group, VarGroup.widget);
      expect(v.type, 'DateTime?');
    });

    test('calendar: helper written and the picked date in its actions', () {
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor('AppCalendar')!.template);
      expect(
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, appCalendarFile))],
        appCalendarSource,
      );
      ctrl.select(find('AppCalendar').id);
      final date = ctrl.flowVariables().firstWhere((v) => v.group == VarGroup.item);
      expect((date.code, date.type), ('date', 'DateTime'));
    });
  });
}
