import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

List<ActionStep> steps(String code) => [
  for (final n in parseFlow(parseExpression(code)! as ExprFunction).nodes) (n as FlowAction).step,
];

void main() {
  test('FlutterFlow table calls become Supabase blocks and round-trip', () {
    final s = steps('''() async {
      _model.query2 = await DepositoTable().queryRows(
        queryFn: (q) => q.eqOrNull('id', widget!.id).order('created_at'),
      );
      await DepositoTable().insert({
        'nome': widget!.nome,
        'quantidade': widget!.itens,
      });
      await DepositoTable().update(
        data: {'nome': widget!.nome},
        matchingRows: (rows) => rows.eqOrNull('id', widget!.id),
      );
      await DepositoTable().delete(matchingRows: (rows) => rows.eqOrNull('id', widget!.id));
    }''');
    expect(s.map((x) => x.kind).toSet(), {StepKind.supabase});
    expect(s.map((x) => x.title), ['select', 'insert', 'update', 'delete']);
    expect(s[0].page, 'DepositoTable');
    expect(s[0].value, '_model.query2');
    expect(s[0].filters.single.column, 'id');
    expect(s[0].filters.single.op, FilterOp.eq);
    expect(s[0].filters.single.value, 'widget!.id');
    expect(s[0].text, 'created_at');
    expect(s[1].options.keys, ['nome', 'quantidade']);
    expect(s[2].options['nome'], 'widget!.nome');

    final code = s.map((x) => x.toDart()).join('\n');
    expect(
      code,
      contains(
        "_model.query2 = await DepositoTable().queryRows(queryFn: (q) => q.eqOrNull('id', widget!.id).order('created_at'));",
      ),
    );
    expect(
      code,
      contains(
        "await DepositoTable().insert({'nome': widget!.nome, 'quantidade': widget!.itens});",
      ),
    );
    expect(code, contains("matchingRows: (rows) => rows.eqOrNull('id', widget!.id)"));
    final again = steps('() async {\n$code\n}');
    expect(again.map((x) => x.title), ['select', 'insert', 'update', 'delete']);
  });

  test('plain supabase_flutter chains', () {
    final s = steps('''() async {
      final rows = await Supabase.instance.client.from('pedidos').select().eq('status', 'aberto').order('criado', ascending: true);
      await Supabase.instance.client.from('pedidos').update({'status': 'pago'}).eq('id', 3);
    }''');
    // `final rows = …` is a declaration (kept as code); the update is a block.
    expect(s.last.kind, StepKind.supabase);
    expect(s.last.field, 'pedidos');
    expect(s.last.title, 'update');
    expect(s.last.filters.single.value, '3');
    const sel = ActionStep(
      StepKind.supabase,
      title: 'select',
      field: 'pedidos',
      value: '_model.lista',
      text: 'criado',
      replace: true,
      filters: [QueryFilter('status', FilterOp.eq, "'aberto'")],
    );
    expect(
      sel.toDart(),
      "_model.lista = await Supabase.instance.client.from('pedidos').select().eq('status', 'aberto').order('criado', ascending: true);",
    );
    final back = steps('() async {\n${sel.toDart()}\n}').single;
    expect(back.kind, StepKind.supabase);
    expect(back.replace, isTrue);
  });
}
