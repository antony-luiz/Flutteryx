import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/data_binding.dart';
import 'package:flutterloom/core/edits/page_query.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Database queries "Tempo real" (Supabase realtime, a StreamBuilder) and
/// "Carregar mais ao rolar" (infinite pagination: the limit grows near the
/// end of the list).
void main() {
  group('code', () {
    const plain = PageQuery(
      table: 'tarefas',
      filters: [QueryFilter('dono', FilterOp.eq, 'userId')],
      order: 'criada',
      rowsVar: 'tarefasRows',
      realtime: true,
      pageSize: 20,
    );
    const ff = PageQuery(
      table: 'tarefas',
      ffClass: 'TarefasTable',
      order: 'criada',
      ascending: false,
      rowsVar: 'tarefasRowList',
      realtime: true,
    );

    test('realtime: a stream kept in the page, read back the same', () {
      expect(
        plain.stream,
        "tarefasRowsStream ??= Supabase.instance.client.from('tarefas')"
        ".stream(primaryKey: ['id']).eq('dono', userId).order('criada', ascending: true)"
        '.limit(tarefasRowsLimit)',
      );
      expect(
        ff.stream,
        'tarefasRowListStream ??= SupaFlow.client.from(TarefasTable().tableName)'
        ".stream(primaryKey: ['id']).order('criada')"
        '.map((list) => list.map((item) => TarefasRow(item)).toList())',
      );
      for (final q in [plain, ff]) {
        final code = widgetQueryCode(q, 'ListView(children: [])', loading: 'const Text("…")');
        expect(code, startsWith('StreamBuilder<List<${q.rowType}>>(stream: ${q.stream}'));
        final stream = RegExp(r'stream: (.+?), builder:').firstMatch(code)![1]!;
        final back = pageQueryOf(stream, code)!;
        expect(back.realtime, isTrue);
        expect(back.table, q.ffClass == null ? q.table : '');
        expect(back.ffClass, q.ffClass);
        expect(back.order, q.order);
        expect(back.ascending, q.ascending);
        expect(back.pageSize, q.pageSize);
        expect(back.filters.map((f) => (f.column, f.op, f.value)), [
          for (final f in q.filters) (f.column, f.op, f.value),
        ]);
      }
    });

    test('realtime keeps one compared filter (what Supabase accepts)', () {
      const q = PageQuery(
        table: 't',
        filters: [
          QueryFilter('nome', FilterOp.ilike, "'%a%'"),
          QueryFilter('a', FilterOp.gt, '1'),
          QueryFilter('b', FilterOp.eq, '2'),
        ],
        rowsVar: 'r',
        realtime: true,
      );
      expect(q.stream, contains(".gt('a', 1)"));
      expect(q.stream, isNot(contains('ilike')));
      expect(q.stream, isNot(contains(".eq('b'")));
    });

    test('load more: the limit is a field that grows near the end', () {
      const q = PageQuery(table: 'produtos', rowsVar: 'produtosRows', pageSize: 30);
      expect(q.future, endsWith('.limit(produtosRowsLimit)'));
      final code = widgetQueryCode(q, 'ListView(children: [])', loading: 'const Text("…")');
      expect(code, contains('NotificationListener<ScrollNotification>('));
      expect(code, contains('produtosRowsLimit += 30;'));
      final future = RegExp(r'future: (.+?), builder:').firstMatch(code)![1]!;
      final back = pageQueryOf(future, code)!;
      expect(back.pageSize, 30);
      expect(back.limit, isNull);
      expect(back.realtime, isFalse);
      // FlutterFlow tables take it as `limit:`.
      const f = PageQuery(table: 'p', ffClass: 'PTable', rowsVar: 'pRowList', pageSize: 10);
      expect(f.future, endsWith(', limit: pRowListLimit)'));
      expect(queryFields(f), [('pRowListLimit', 'int pRowListLimit = 10;')]);
    });
  });

  test('in the editor: fields in the State, hidden wrapper, all gone on removal', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_rt_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    final file = p.normalize(p.join(project.path, 'lib/pages/home_page.dart'));
    String home() => c.read(editorProvider).buffers[file]!;
    bool errors() => c.read(editorProvider).parsed.values.any((f) => f.hasErrors);
    String container() => c
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'Container')
        .id;

    ctrl.setWidgetQuery(
      container(),
      const PageQuery(table: 'ordens', rowsVar: 'x', realtime: true, pageSize: 15),
    );
    expect(errors(), isFalse);
    final q = ctrl.widgetQuery(container())!;
    expect(q.realtime, isTrue);
    expect(q.pageSize, 15);
    final rows = q.rowsVar;
    expect(home(), contains('Stream<List<Map<String, dynamic>>>? ${rows}Stream;'));
    expect(home(), contains('int ${rows}Limit = 15;'));
    expect(home(), contains("import 'package:supabase_flutter/supabase_flutter.dart';"));
    // The tree shows the Container, not the stream or the listener.
    final node = c
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'Container');
    expect(hiddenWrapperKind(node.parent!), WrapperKind.loadMore);
    expect(hiddenWrapperKind(node.parent!.parent!), WrapperKind.dataQuery);

    // Changed: no pages any more, still realtime; the limit field goes.
    ctrl.setWidgetQuery(container(), q.withNames(rows, null).copyWithPaging(null));
    expect(errors(), isFalse);
    expect(home(), isNot(contains('${rows}Limit')));
    expect(home(), contains('${rows}Stream'));
    expect(home(), isNot(contains('NotificationListener')));

    // Removed: nothing of it stays.
    ctrl.setWidgetQuery(container(), null);
    expect(errors(), isFalse);
    expect(home(), isNot(contains('${rows}Stream')));
    expect(home(), isNot(contains('StreamBuilder')));
    expect(home(), isNot(contains('supabase_flutter')));

    // The page's own query, loading by pages.
    ctrl.setPageQuery(const PageQuery(table: 'ordens', rowsVar: 'ordensRows', pageSize: 25));
    expect(errors(), isFalse);
    expect(ctrl.pageQuery?.pageSize, 25);
    expect(home(), contains('int ordensRowsLimit = 25;'));
    // Set again: one listener, not two.
    ctrl.setPageQuery(ctrl.pageQuery);
    expect(RegExp('NotificationListener').allMatches(home()).length, 1);
    ctrl.setPageQuery(null);
    expect(errors(), isFalse);
    expect(home(), isNot(contains('ordensRowsLimit')));
    await ctrl.closeProject();
    c.dispose();
  });

  test('a list bound to a table ("Origem dos itens") in realtime: on, off, deleted', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_rtl_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    final file = p.normalize(p.join(project.path, 'lib/pages/home_page.dart'));
    String home() => c.read(editorProvider).buffers[file]!;
    bool errors() => c.read(editorProvider).parsed.values.any((f) => f.hasErrors);
    Iterable<LoomNode> nodes() => c.read(editorProvider).current!.root!.descendants;
    String list() => nodes().firstWhere((n) => n.type == 'ListView.builder').id;

    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart("ListView.builder(itemCount: 3, itemBuilder: (context, index) => Text('a'))");
    expect(errors(), isFalse);
    ctrl.bindListView(list(), const ListFromTable('tarefas'));
    expect(home(), contains('FutureBuilder'));

    // On: a StreamBuilder and its stream in the State.
    ctrl.bindListView(list(), const ListFromTable('tarefas', realtime: true));
    expect(errors(), isFalse);
    expect(
      home().replaceAll(RegExp(r'\s+'), ''),
      contains("stream:listTarefasRowsStream??=Supabase.instance.client.from('tarefas')"),
    );
    expect(home(), contains('Stream<List<Map<String, dynamic>>>? listTarefasRowsStream;'));
    expect(home(), contains("import 'package:supabase_flutter/supabase_flutter.dart';"));
    final live = ctrl.boundListSource(list())! as ListFromTable;
    expect(live.realtime, isTrue);
    expect(live.streamVar, 'listTarefasRowsStream');

    // Off: back to reading once, the field goes.
    ctrl.bindListView(list(), live.withRealtime(false));
    expect(errors(), isFalse);
    expect(home(), isNot(contains('listTarefasRowsStream')));
    expect((ctrl.boundListSource(list())! as ListFromTable).realtime, isFalse);

    // Deleted while live: the list, its stream field and the import go.
    ctrl.bindListView(list(), const ListFromTable('tarefas', realtime: true));
    ctrl.select(list());
    ctrl.removeSelected();
    expect(errors(), isFalse);
    expect(home(), isNot(contains('listTarefasRowsStream')));
    expect(home(), isNot(contains('StreamBuilder')));
    expect(home(), isNot(contains('supabase_flutter')));
    await ctrl.closeProject();
    c.dispose();
  });

  test('Abrir URL with values: written and read back', () {
    const step = ActionStep(StepKind.openUrl, code: r"'https://wa.me/${AppState().telefone}'");
    final code = step.toDart();
    expect(code, r"launchUrl(Uri.parse('https://wa.me/${AppState().telefone}'));");
    final back = parseSteps(parseExpression('() async { $code }')! as ExprFunction);
    expect(back.single.kind, StepKind.openUrl);
    expect(back.single.code, r"'https://wa.me/${AppState().telefone}'");
    // A fixed address stays a text.
    const fixed = ActionStep(StepKind.openUrl, text: 'https://a.b');
    expect(
      parseSteps(parseExpression('() async { ${fixed.toDart()} }')! as ExprFunction).single.text,
      'https://a.b',
    );
  });
}

extension on PageQuery {
  PageQuery copyWithPaging(int? size) => PageQuery(
    table: table,
    ffClass: ffClass,
    filters: filters,
    order: order,
    ascending: ascending,
    limit: limit,
    rowsVar: rowsVar,
    rowVar: rowVar,
    realtime: realtime,
    primaryKey: primaryKey,
    pageSize: size,
  );
}
