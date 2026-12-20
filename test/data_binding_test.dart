import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/data_binding.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/core/supabase/supabase_codec.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Texts from variables with a default, and ListViews built from data.
void main() {
  group('codec', () {
    test('text binding code round-trips with its default', () {
      for (final (value, type, ff) in [
        ('FFAppState().nome', 'String', true),
        ('FFAppState().total', 'int', true),
        ('AppState().nome', 'String', false),
        ('_model.cidade', 'String?', false),
        ("item['nome']", 'dynamic', false),
      ]) {
        final code = textBindingCode(value, type, "Sem 'nome'", ff: ff);
        final back = readTextBinding(code);
        expect(back?.value, value, reason: code);
        expect(back?.fallback, "Sem 'nome'", reason: code);
      }
      expect(
        textBindingCode('FFAppState().nome', 'String', '—', ff: true),
        "valueOrDefault<String>(FFAppState().nome, '—')",
      );
      expect(
        textBindingCode('AppState().total', 'int', '', ff: false),
        'AppState().total.toString()',
      );
      expect(readTextBinding("'Olá'"), isNull);
    });

    test('bound ListView code: list variable and table', () {
      final list = boundListViewCode(
        source: const ListFromValue('AppState().itens', nullable: true),
        args: 'shrinkWrap: true',
        child: 'Text(item)',
      );
      expect(list, contains('itemCount: (AppState().itens ?? const []).length'));
      expect(itemListOf(list), '(AppState().itens ?? const [])');
      final table = boundListViewCode(
        source: const ListFromTable('clientes'),
        args: '',
        child: 'Text(item)',
      );
      expect(table, startsWith('FutureBuilder<List<Map<String, dynamic>>>('));
      expect(
        tableOfFuture("Supabase.instance.client.from('clientes').select()")?.table,
        'clientes',
      );
      final ff = boundListViewCode(
        source: const ListFromTable('clientes', ffClass: 'ClientesTable'),
        args: '',
        child: 'Text(item)',
      );
      expect(ff, contains('FutureBuilder<List<ClientesRow>>(future: ClientesTable().queryRows('));
      expect(
        tableOfFuture('ClientesTable().queryRows(queryFn: (q) => q)')?.ffClass,
        'ClientesTable',
      );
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

    test('ListView from a table: FutureBuilder, item fields, text with default', () {
      ctrl.supabaseTables.value = const [
        SupaTable(
          name: 'clientes',
          columns: [
            SupaColumn(name: 'nome', pgType: 'text', dartType: 'String'),
            SupaColumn(name: 'cidade', pgType: 'text', dartType: 'String'),
          ],
        ),
      ];
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor('ListView.builder')!.template);
      final list = c.read(editorProvider).selected!;
      expect(list.type, 'ListView.builder');
      expect(ctrl.boundListSource(list.id), isNull);

      ctrl.bindListView(list.id, const ListFromTable('clientes'));
      expect(home(), contains("Supabase.instance.client.from('clientes').select()"));
      expect(home(), contains("import 'package:supabase_flutter/supabase_flutter.dart';"));
      final bound = c.read(editorProvider).selected!;
      expect(bound.type, 'ListView.builder');
      expect(bound.parent!.type, startsWith('FutureBuilder'));
      expect((ctrl.boundListSource(bound.id) as ListFromTable).table, 'clientes');

      // Inside the item: the row and its columns.
      final tile = bound.slot('itemBuilder')!.children.single;
      final title = tile.slot('title')!.children.single;
      ctrl.select(title.id);
      final items = ctrl.flowVariables().where((v) => v.group == VarGroup.item).toList();
      expect(items.map((v) => v.name), ['item', 'nome', 'cidade']);
      final nome = items[1];
      expect(nome.code, "item['nome']");
      ctrl.setProp(title.id, '#0', textBindingCode(nome.code, nome.type, 'Sem nome', ff: false));
      expect(home(), contains("Text(item['nome']?.toString() ?? 'Sem nome')"));

      // Back to a fixed count: the FutureBuilder goes away.
      ctrl.bindListView(bound.id, const ListFromValue('const [1, 2]'));
      expect(home(), isNot(contains('FutureBuilder')));
      expect(home(), contains('itemCount: const [1, 2].length'));
    });

    test('FlutterFlow dynamic children: local list, struct fields, names and chain kept', () async {
      File(p.join(project.path, 'lib/backend/schema/structs/cliente_struct.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
class ClienteStruct {
  String? _nome;
  String get nome => _nome ?? '';
  DateTime? get ultimoUso => null;
  bool hasNome() => _nome != null;
  @override
  int get hashCode => 0;
}
''');
      final page = File(p.join(project.path, 'lib/pages/clientes_page.dart'))
        ..writeAsStringSync('''
import 'package:flutter/material.dart';
import '../backend/schema/structs/cliente_struct.dart';

class ClientesPage extends StatefulWidget {
  const ClientesPage({super.key});
  @override
  State<ClientesPage> createState() => _ClientesPageState();
}

class _ClientesPageState extends State<ClientesPage> {
  List<ClienteStruct> clientes = [];
  List<ClienteStruct> outros = [];

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        final contas = clientes.where((e) => e.nome != '').toList();
        return ListView.builder(
          shrinkWrap: true,
          itemCount: contas.length,
          itemBuilder: (context, contasIndex) {
            final contasItem = contas[contasIndex];
            return Text(contasItem.nome);
          },
        ).animate();
      },
    );
  }
}
''');
      await ctrl.closeProject();
      expect(await ctrl.openProject(project.path), isTrue);
      ctrl.openClass('ClientesPage');
      String src() => c.read(editorProvider).buffers[p.normalize(page.path)]!;
      LoomNode list() => c
          .read(editorProvider)
          .currentFile!
          .classNamed('ClientesPage')!
          .root!
          .descendants
          .firstWhere((n) => n.type == 'ListView.builder');

      final source = ctrl.boundListSource(list().id);
      expect((source as ListFromValue).code, 'contas');

      final text = list().slot('itemBuilder')!.children.single;
      ctrl.select(text.id);
      final items = ctrl.flowVariables().where((v) => v.group == VarGroup.item).toList();
      expect(items.map((v) => v.code), ['contasItem', 'contasItem.nome', 'contasItem.ultimoUso']);

      // A fixed count would leave `contasItem` undefined: refused.
      ctrl.bindListView(list().id, null);
      expect(src(), contains('final contasItem = contas[contasIndex];'));

      // Another list keeps the item names and the animation.
      ctrl.bindListView(list().id, const ListFromValue('outros'));
      expect(src(), contains('itemBuilder: (context, contasIndex) {'));
      expect(src(), contains('final contasItem = outros[contasIndex];'));
      expect(src(), contains('itemCount: outros.length'));
      expect(src(), contains('.animate()'));
    });
  });
}
