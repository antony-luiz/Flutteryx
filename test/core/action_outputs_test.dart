import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_outputs.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';

const _model = '''
import '/flutter_flow/flutter_flow_util.dart';

class PlanosModel extends FlutterFlowModel<PlanosWidget> {
  String? mesal = '-';

  @override
  void initState(BuildContext context) {}

  @override
  void dispose() {}
}
''';

void main() {
  test('types of action outputs', () {
    const custom = ActionStep(
      StepKind.customAction,
      field: 'abrirPagamento',
      value: '_model.mesalLimpeza',
    );
    expect(outputType(custom, actionReturns: {'abrirPagamento': 'Future<String?>'}), 'String?');
    expect(outputType(custom, actionReturns: {'abrirPagamento': 'Future<int>'}), 'int?');
    expect(outputType(custom, actionReturns: {'abrirPagamento': 'Future'}), 'dynamic');
    expect(outputType(const ActionStep(StepKind.apiCall, field: 'XCall')), 'ApiCallResponse?');
    expect(
      outputType(const ActionStep(StepKind.supabase, title: 'select', page: 'UsuariosTable')),
      'List<UsuariosRow>?',
    );
    expect(
      outputType(const ActionStep(StepKind.supabase, title: 'insert', page: 'UsuariosTable')),
      'UsuariosRow?',
    );
    expect(
      outputType(const ActionStep(StepKind.supabase, title: 'select', field: 'clientes')),
      'List<Map<String, dynamic>>?',
    );
    expect(outputFieldOf(' _model.x '), 'x');
    expect(outputFieldOf('resultado'), 'resultado');
    expect(outputFieldOf('FFAppState().x'), isNull);
    expect(outputFieldOf('null'), isNull);
    expect(
      outputSteps(const [custom, ActionStep(StepKind.customAction, value: 'FFAppState().a')]),
      [custom],
    );
  });

  test('output fields are added once to the model and listed as action outputs', () {
    const step = ActionStep(StepKind.supabase, title: 'select', field: 'clientes');
    final src = ensureOutputField(_model, 'linhas', outputType(step), outputSource(step));
    expect(
      src,
      contains(
        '  // Stores action output result for [Backend Call - Query Rows - clientes] action.\n'
        '  List<Map<String, dynamic>>? linhas;\n',
      ),
    );
    expect(ensureOutputField(src, 'linhas', 'int?', 'x'), src);
    expect(ensureOutputField(src, 'mesal', 'int?', 'x'), src);
    final vars = pageStateVars(src);
    final out = vars.singleWhere((v) => v.name == 'linhas');
    expect(out.group, VarGroup.output);
    expect(out.code, '_model.linhas');
    expect(outputTableOf(out.note), 'clientes');
    expect(vars.singleWhere((v) => v.name == 'mesal').group, VarGroup.page);
  });

  test('custom actions report their return type', () {
    final a = customActionsIn('Future<String?> abrirPagamento(String plano) async => null;');
    expect(a.single.returnType, 'Future<String?>');
    expect(a.single.params, ['plano']);
  });

  test('list access like FlutterFlow item at index', () {
    expect(listItemType('List<UsuariosRow>?'), 'UsuariosRow');
    expect(listItemType('String?'), isNull);
    const t = 'List<UsuariosRow>?';
    expect(listAccessDart('_model.u', t, access: ListAccess.whole), '_model.u');
    expect(listAccessDart('_model.u', t, access: ListAccess.length), '_model.u?.length');
    expect(
      listAccessDart('_model.u', t, access: ListAccess.first, field: 'nome'),
      '_model.u?.firstOrNull?.nome',
    );
    expect(listAccessDart('_model.u', t, access: ListAccess.last), '_model.u?.lastOrNull');
    expect(
      listAccessDart(
        '_model.u',
        'List<Map<String, dynamic>>',
        access: ListAccess.at,
        index: 2,
        field: 'nome',
        mapItem: true,
      ),
      "_model.u.elementAtOrNull(2)?['nome']",
    );
    // A non-null target (`bool`) gets FlutterFlow's `!` chain.
    expect(needsNonNull('bool'), isTrue);
    expect(needsNonNull('bool?'), isFalse);
    expect(
      listAccessDart('_model.u', t, access: ListAccess.at, field: 'acessoOS', nonNull: true),
      '_model.u!.elementAtOrNull(0)!.acessoOS!',
    );
    expect(
      listAccessDart('_model.u', t, access: ListAccess.length, nonNull: true),
      '_model.u!.length',
    );
  });
  test('FlutterFlow outputs after the doc comment of the model are outputs', () {
    const src = '''
class PlanosModel extends FlutterFlowModel<PlanosWidget> {
  ///  State fields for stateful widgets in this page.

  // Stores action output result for [Custom Action - abrirPagamento] action in Container widget.
  String? mesalLimpeza;
  // Stores action output result for [Custom Action - abrirPagamento] action in Container widget.
  String? anual;
  int tela = 0;

  @override
  void dispose() {}
}
''';
    final vars = pageStateVars(src);
    expect(vars.where((v) => v.group == VarGroup.output).map((v) => v.name), [
      'mesalLimpeza',
      'anual',
    ]);
    expect(vars.singleWhere((v) => v.name == 'tela').group, VarGroup.page);
  });
}
