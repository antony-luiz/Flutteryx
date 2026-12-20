import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/data_binding.dart' show fieldReadBy;
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/edits/page_query.dart';
import 'package:flutterloom/core/edits/source_edit.dart';
import 'package:flutterloom/core/edits/widget_names.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

const _formPage = '''
import 'package:flutter/material.dart';

class FormPage extends StatefulWidget {
  const FormPage({super.key});

  @override
  State<FormPage> createState() => _FormPageState();
}

class _FormPageState extends State<FormPage> {
  // State field(s) for TextField widget.
  final textController = TextEditingController();
  final textFieldFocusNode = FocusNode();

  @override
  void dispose() {
    textController.dispose();
    textFieldFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          TextField(controller: textController, focusNode: textFieldFocusNode),
          Text(textController.text),
        ],
      ),
    );
  }
}
''';

/// A widget's own database query ("Consulta ao banco"), widget names.
void main() {
  group('codecs', () {
    test('single row: FlutterFlow querySingleRow and plain limit(1), read back', () {
      const ff = PageQuery(
        table: 'ordens',
        ffClass: 'OrdensDeServioTable',
        rowsVar: 'containerOrdensDeServioRowList',
        rowVar: 'containerOrdensDeServioRow',
      );
      expect(ff.future, 'OrdensDeServioTable().querySingleRow(queryFn: (q) => q)');
      final code = widgetQueryCode(ff, 'Container()', loading: 'const SizedBox()');
      expect(code, contains('return const Center(child: SizedBox());'));
      expect(code, isNot(contains('Scaffold')));
      expect(
        code,
        contains(
          'final containerOrdensDeServioRow = containerOrdensDeServioRowList.isNotEmpty '
          '? containerOrdensDeServioRowList.first : null;',
        ),
      );
      final back = pageQueryOf(ff.future, code)!;
      expect(
        (back.ffClass, back.rowVar, back.limit),
        ('OrdensDeServioTable', 'containerOrdensDeServioRow', null),
      );
      expect(queryNamePrefix(back), 'container');

      const plain = PageQuery(table: 'ordens', rowsVar: 'cardOrdensRows', rowVar: 'cardOrdensRow');
      expect(plain.future, "Supabase.instance.client.from('ordens').select().limit(1)");
      final back2 = pageQueryOf(plain.future, widgetQueryCode(plain, 'Card()', loading: 'X()'))!;
      expect((back2.rowVar, back2.limit), ('cardOrdensRow', null));
      expect(queryNamePrefix(back2), 'card');
      expect(queryVarNames('telatotal', ff).$1, 'telatotalOrdensDeServioRowList');
    });

    test('FlutterFlow widget query is a hidden wrapper named after the widget', () {
      const src = '''
class P extends StatelessWidget {
  Widget build(BuildContext context) {
    return Scaffold(
      body: Align(
        child: FutureBuilder<List<UsuariosLojasRow>>(
          future: UsuariosLojasTable().querySingleRow(
            queryFn: (q) => q.eqOrNull('user_id', currentUserUid),
          ),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return Center(child: SizedBox(width: 50.0, height: 50.0));
            }
            List<UsuariosLojasRow> telatotalUsuariosLojasRowList = snapshot.data!;
            final telatotalUsuariosLojasRow = telatotalUsuariosLojasRowList.isNotEmpty
                ? telatotalUsuariosLojasRowList.first
                : null;
            return Container(child: Text(telatotalUsuariosLojasRow!.nomeEmpresa!));
          },
        ),
      ),
    );
  }
}
''';
      final f = parseDartFile('p.dart', src);
      final container = f.classes.first.root!.descendants.firstWhere((n) => n.type == 'Container');
      final w = widgetQueryWrapper(container)!;
      expect(isHiddenWrapper(w), isTrue);
      expect(widgetNameOf(container, src), 'telatotal');
      final q = pageQueryOf(w.props['future']!.source, w.source)!;
      expect(q.filters.single.column, 'user_id');
      expect(q.rowVar, 'telatotalUsuariosLojasRow');
      // FlutterFlow's text split over lines reads as the row's column.
      const text = '''valueOrDefault<String>(
        visualizarOScelOrdensDeServioRow
            ?.idOrdem
            ?.toString(),
        '-',
      )''';
      expect(fieldReadBy(text), (variable: 'visualizarOScelOrdensDeServioRow', field: 'idOrdem'));
      expect(fieldReadBy("row?['nome']"), (variable: 'row', field: 'nome'));
      expect(fieldReadBy("'fixo'"), isNull);
    });

    test('name comment: written, read, replaced, removed', () {
      String apply(String src, String? name) {
        final n = parseDartFile('a.dart', src).classes.first.root!;
        return applyEdits(src, widgetNameEdits(n, src, name)).$1;
      }

      const src = '''
class A extends StatelessWidget {
  Widget build(BuildContext context) => Column(children: []);
}
''';
      final named = apply(src, 'colunaPrincipal');
      expect(named, contains('Column(\n// name: colunaPrincipal\nchildren: [])'));
      final root = parseDartFile('a.dart', named).classes.first.root!;
      expect(widgetNameOf(root, named), 'colunaPrincipal');
      final renamed = apply(named, 'outra');
      expect(renamed, contains('// name: outra\n'));
      expect(renamed, isNot(contains('colunaPrincipal')));
      expect(apply(renamed, null), src);
      expect(
        stateFieldName('_model\n    .contatoTextController ??=\n  TextEditingController(text: x)'),
        'contatoTextController',
      );
      expect(stateFieldName('_model.emailTextController!'), 'emailTextController');
      expect(isWidgetName('colunaPrincipal'), isTrue);
      expect(isWidgetName('coluna principal'), isFalse);
      expect(
        textFieldRenames('email', controller: 'textController', focusNode: 'textFieldFocusNode'),
        {
          'textController': 'emailTextController',
          'textControllerValidator': 'emailTextControllerValidator',
          'textFieldFocusNode': 'emailFocusNode',
        },
      );
    });
  });

  group('editor', () {
    late ProviderContainer c;
    late EditorController ctrl;
    late Directory project;

    setUp(() async {
      project = copyFixture('nav_app');
      File(p.join(project.path, 'lib/pages/form_page.dart')).writeAsStringSync(_formPage);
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
    });

    tearDown(() async {
      await ctrl.closeProject();
      c.dispose();
    });

    String file(String rel) =>
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, rel))]!;
    LoomNode find(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);

    test('container query: added, offered inside, renamed with the widget, deleted', () {
      ctrl.openClass('HomePage');
      const home = 'lib/pages/home_page.dart';
      ctrl.setWidgetQuery(
        find('Container').id,
        const PageQuery(
          table: 'ordens',
          filters: [QueryFilter('id', FilterOp.eq, '1')],
          rowsVar: 'x',
          rowVar: 'y',
        ),
      );
      expect(parseDartFile('home_page.dart', file(home)).hasErrors, isFalse);
      expect(file(home), contains('final containerOrdensRows = snapshot.data!;'));
      expect(file(home), contains('final containerOrdensRow = containerOrdensRows.isNotEmpty'));
      expect(file(home), contains('supabase_flutter.dart'));
      final container = find('Container');
      // The query is hidden: the tree shows the Container, selected again.
      expect(c.read(editorProvider).selectedId, container.id);
      expect(ctrl.widgetQuery(container.id)!.filters.single.column, 'id');
      // Inside the container its row is offered; outside it isn't.
      ctrl.select(find('Icon').id);
      expect(ctrl.flowVariables().map((v) => v.code), contains('containerOrdensRow'));
      // Listed under the table once, the columns by their own names.
      final vars = ctrl.flowVariables().where((v) => v.group == VarGroup.query).toList();
      expect(vars.map((v) => v.sub).toSet(), {'ordens'});
      expect(vars.first.label, contains('ordens › '));
      expect(ctrl.queryRowVars, {'containerOrdensRows': 'ordens', 'containerOrdensRow': 'ordens'});
      ctrl.select(find('ElevatedButton').id);
      expect(ctrl.flowVariables().map((v) => v.code), isNot(contains('containerOrdensRow')));

      // A name renames the rows (FlutterFlow: telatotalOrdensRows).
      ctrl.setWidgetName(container.id, 'cartao');
      expect(file(home), contains('// name: cartao'));
      expect(file(home), contains('cartaoOrdensRows'));
      expect(file(home), isNot(contains('containerOrdensRow')));
      expect(ctrl.widgetName(find('Container').id), 'cartao');

      // Query removed: the name stays, the import goes.
      ctrl.setWidgetQuery(find('Container').id, null);
      expect(file(home), isNot(contains('FutureBuilder')));
      expect(file(home), isNot(contains('supabase_flutter')));
      expect(ctrl.widgetName(find('Container').id), 'cartao');

      // Deleting a widget with a query takes the query and the import along.
      ctrl.setWidgetQuery(find('Container').id, const PageQuery(table: 'ordens', rowsVar: 'x'));
      expect(file(home), contains('cartaoOrdensRows'));
      ctrl.select(find('Container').id);
      ctrl.removeSelected();
      expect(file(home), isNot(contains('FutureBuilder')));
      expect(file(home), isNot(contains('cartao')));
      expect(file(home), isNot(contains('supabase_flutter')));
      expect(parseDartFile('home_page.dart', file(home)).hasErrors, isFalse);
    });

    test('text field name renames its state; the tree shows it', () {
      ctrl.openClass('FormPage');
      const form = 'lib/pages/form_page.dart';
      ctrl.setWidgetName(find('TextField').id, 'email');
      expect(file(form), contains('final emailTextController = TextEditingController();'));
      expect(file(form), contains('final emailFocusNode = FocusNode();'));
      expect(file(form), contains('Text(emailTextController.text)'));
      expect(file(form), isNot(contains('textController')));
      expect(ctrl.widgetName(find('TextField').id), 'email');
      expect(ctrl.flowVariables().map((v) => v.name), contains(contains('(email)')));
      // Unnamed again: only the comment goes; the state keeps its name.
      ctrl.setWidgetName(find('TextField').id, '');
      expect(file(form), isNot(contains('// name:')));
      expect(ctrl.widgetName(find('TextField').id), 'email');
      // Invalid names are refused.
      ctrl.setWidgetName(find('Column').id, 'meu nome');
      expect(file(form), isNot(contains('meu nome')));
      expect(parseDartFile('form_page.dart', file(form)).hasErrors, isFalse);
    });
  });
}
