import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

ExprFunction fn(String code) => parseExpression(code)! as ExprFunction;

void main() {
  test('FlutterFlow-like callback becomes condition blocks', () {
    final flow = parseFlow(
      fn('''() async {
        if (FFAppState().isConnected) {
          if (_model.bloque) {
            return;
          }
          _model.bloque = true;
          safeSetState(() {});
          Navigator.pop(context);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sem internet')));
        }
      }'''),
    );
    expect(flow.isAsync, isTrue);
    final c = flow.nodes.single as FlowCondition;
    expect(c.condition, 'FFAppState().isConnected');
    expect(c.then.first, isA<FlowCondition>());
    expect((c.then.first as FlowCondition).then.single, isA<FlowStop>());
    // Assignment + safeSetState is one "update page state" block.
    final upd = (c.then[1] as FlowAction).step;
    expect(upd.kind, StepKind.pageState);
    expect(upd.field, 'bloque');
    expect(upd.value, 'true');
    expect(upd.rebuild, isTrue);
    expect((c.then[2] as FlowAction).step.kind, StepKind.back);
    expect((c.otherwise.single as FlowAction).step.text, 'Sem internet');
    expect(flow.actionCount, 6);
  });

  test('else-if chains nest; code round-trips', () {
    final flow = parseFlow(
      fn("""(v) {
        if (v == 1) {
          debugPrint('um');
        } else if (v == 2) {
          debugPrint('dois');
        } else {
          debugPrint('outro');
        }
      }"""),
    );
    final outer = flow.nodes.single as FlowCondition;
    expect(outer.otherwise.single, isA<FlowCondition>());
    final code = buildFlowClosure(flow);
    expect(code, startsWith('(v) {'));
    final again = parseFlow(fn(code));
    final o2 = again.nodes.single as FlowCondition;
    expect(o2.condition, 'v == 1');
    expect(((o2.otherwise.single as FlowCondition).then.single as FlowAction).step.text, 'dois');
  });

  test('building: async when needed, empty conditions are valid', () {
    final flow = ActionFlow([
      FlowCondition('', [
        FlowAction(const ActionStep(StepKind.custom, code: 'await Future.delayed(Duration.zero)')),
      ]),
      FlowStop(),
    ]);
    final code = buildFlowClosure(flow);
    expect(code, startsWith('() async {'));
    expect(code, contains('if (true) {'));
    expect(code, contains('return;'));
    expect(parseExpression(code), isNotNull);
  });

  test('FlutterFlow actions become no-code blocks and round-trip', () {
    final flow = parseFlow(
      fn('''() async {
        FFAppState().aut = '';
        FFAppState().update(() {});
        _model.tela = _model.tela + 1;
        safeSetState(() {});
        _model.aberto = !_model.aberto;
        context.goNamed(
          HomePageWidget.routeName,
          extra: <String, dynamic>{'__transition_info__': TransitionInfo(hasTransition: true)},
        );
        context.pushNamed(ExpirouWidget.routeName);
        await showModalBottomSheet(
          isScrollControlled: true,
          backgroundColor: Color(0x83333333),
          enableDrag: false,
          context: context,
          builder: (context) {
            return Padding(
              padding: MediaQuery.viewInsetsOf(context),
              child: ProcessoWidget(ordem: widget!.ordem!),
            );
          },
        ).then((value) => safeSetState(() {}));
      }'''),
    );
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.map((s) => s.kind), [
      StepKind.appState,
      StepKind.pageState,
      StepKind.pageState,
      StepKind.navigate,
      StepKind.navigate,
      StepKind.bottomSheet,
    ]);
    expect(steps[0].field, 'aut');
    expect(steps[0].value, "''");
    expect(steps[0].rebuild, isTrue);
    expect(steps[1].mode, UpdateMode.increment);
    expect(steps[1].value, '1');
    expect(steps[2].mode, UpdateMode.toggle);
    expect(steps[2].rebuild, isFalse);
    expect(steps[3].replace, isTrue);
    expect(steps[3].page, 'HomePageWidget');
    expect(steps[3].extra, contains('__transition_info__'));
    expect(steps[4].replace, isFalse);
    expect(steps[5].page, 'ProcessoWidget');
    expect(steps[5].code, 'ordem: widget!.ordem!');
    expect(steps[5].options['backgroundColor'], 'Color(0x83333333)');
    expect(steps[5].rebuild, isTrue);

    final code = buildFlowClosure(flow);
    expect(code, contains("FFAppState().aut = '';"));
    expect(code, contains('FFAppState().update(() {});'));
    expect(code, contains('_model.tela = _model.tela + 1;'));
    expect(code, contains('_model.aberto = !_model.aberto;'));
    expect(code, contains('context.goNamed(HomePageWidget.routeName, extra:'));
    expect(code, contains('context.pushNamed(ExpirouWidget.routeName);'));
    expect(code, contains('.then((value) => safeSetState(() {}));'));
    final again = parseFlow(fn(code));
    expect([for (final n in again.nodes) (n as FlowAction).step.kind], steps.map((s) => s.kind));
  });

  test('unfocus, rebuild, safePop and custom actions', () {
    final flow = parseFlow(
      fn('''() async {
        FocusScope.of(context).unfocus();
        safeSetState(() {});
        _model.pdf = await actions.gerarPDF(widget!.cliente, 'x');
        await actions.instalarApp();
        context.safePop();
      }'''),
    );
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.map((s) => s.kind), [
      StepKind.unfocus,
      StepKind.rebuild,
      StepKind.customAction,
      StepKind.customAction,
      StepKind.back,
    ]);
    expect(steps[2].field, 'gerarPDF');
    expect(steps[2].code, "widget!.cliente, 'x'");
    expect(steps[2].value, '_model.pdf');
    final code = buildFlowClosure(flow);
    expect(code, contains("_model.pdf = await actions.gerarPDF(widget!.cliente, 'x');"));
    expect(code, contains('await actions.instalarApp();'));
    expect(code, contains('context.safePop();'));
    expect(code, contains('FocusScope.of(context).unfocus();'));
  });

  test('navigation keeps the page parameters', () {
    final flow = parseFlow(
      fn('''() {
        Navigator.push(context, MaterialPageRoute(builder: (_) => MyHomePage(title: 'Início', id: f(a, b))));
        Navigator.push(context, MaterialPageRoute(builder: (_) => const Outra()));
      }'''),
    );
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.map((s) => s.kind), [StepKind.navigate, StepKind.navigate]);
    expect(steps[0].page, 'MyHomePage');
    expect(steps[0].code, "title: 'Início', id: f(a, b)");
    final code = buildFlowClosure(flow);
    // No const with arguments (they may not be constant); const without.
    expect(code, contains("(_) => MyHomePage(title: 'Início', id: f(a, b))"));
    expect(code, contains('(_) => const Outra()'));
    expect(splitArgs(steps[0].code), [('title', "'Início'"), ('id', 'f(a, b)')]);
    expect(splitArgs("'a, b', x"), [(null, "'a, b'"), (null, 'x')]);
    expect(placeholderFor('String'), "''");
    expect(placeholderFor('int?'), 'null');
  });

  test('page parameters: required and type', () {
    final f = parseDartFile('x.dart', '''
import 'package:flutter/material.dart';
class MyHomePage extends StatelessWidget {
  const MyHomePage({super.key, required this.title, this.count = 0, int? extra});
  final String title;
  final int count;
  @override
  Widget build(BuildContext context) => Scaffold(body: Text(title));
}
''');
    final ps = f.classes.single.params;
    expect(
      [for (final w in ps) (w.name, w.isRequired, w.type)],
      [('title', true, 'String'), ('count', false, 'int'), ('extra', false, 'int?')],
    );
  });

  test('wait (delay) blocks round-trip in FlutterFlow layout', () {
    final flow = parseFlow(
      fn('''() async {
        await Future.delayed(
          Duration(
            milliseconds: 5000,
          ),
        );
        await Future.delayed(const Duration(seconds: 2));
        await Future.delayed(Duration.zero);
      }'''),
    );
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.map((s) => s.kind), [StepKind.wait, StepKind.wait, StepKind.custom]);
    expect(steps[0].value, '5000');
    expect(steps[0].title, 'milliseconds');
    expect(steps[1].title, 'seconds');
    expect(steps[1].extra, 'const');
    expect(waitLabel(steps[1]), '2 s');
    final code = buildFlowClosure(ActionFlow([FlowAction(steps[0]), FlowAction(steps[1])]));
    expect(code, startsWith('() async {'));
    expect(code, contains('await Future.delayed(\n'));
    expect(code, contains('milliseconds: 5000,'));
    expect(code, contains('const Duration(\n'));
    final again = parseFlow(fn(code));
    expect([for (final n in again.nodes) (n as FlowAction).step.value], ['5000', '2']);
  });

  test('multi-field App State blocks, rebuild kinds and periodic actions', () {
    final flow = parseFlow(
      fn('''() async {
        _model.instantTimer = InstantTimer.periodic(
          duration: Duration(milliseconds: 3000),
          callback: (timer) async {
            if (FFAppState().statosCONEXAO == 3) {
              return;
            }
            FFAppState().conexao = 1;
            FFAppState().statosCONEXAO = 1;
            FFAppState().update(() {});
            _model.diagnostico = [];
            _model.updatePage(() {});
            FFAppState().dispositivoSAUDE = 0;
            safeSetState(() {});
          },
          startImmediately: true,
        );
        _model.instantTimer?.cancel();
      }'''),
    );
    final periodic = flow.nodes.first as FlowPeriodic;
    expect(periodic.target, '_model.instantTimer');
    expect(periodic.intervalMs, '3000');
    expect(periodic.startImmediately, isTrue);
    final body = periodic.body;
    expect(body.first, isA<FlowCondition>());
    final app = (body[1] as FlowAction).step;
    expect(app.kind, StepKind.appState);
    expect(app.allUpdates.map((u) => u.field), ['conexao', 'statosCONEXAO']);
    expect(app.rebuildCall, 'update');
    final page = (body[2] as FlowAction).step;
    expect(page.rebuildCall, 'updatePage');
    final current = (body[3] as FlowAction).step;
    expect(current.rebuildCall, 'safe');
    expect((flow.nodes[1] as FlowAction).step.kind, StepKind.cancelTimer);

    final code = buildFlowClosure(flow);
    expect(code, contains('_model.instantTimer = InstantTimer.periodic('));
    expect(code, contains('duration: Duration(milliseconds: 3000),'));
    expect(code, contains('startImmediately: true,'));
    expect(
      code.replaceAll(RegExp(r'\s+'), ' '),
      contains(
        'FFAppState().conexao = 1; FFAppState().statosCONEXAO = 1; FFAppState().update(() {});',
      ),
    );
    expect(code, contains('_model.updatePage(() {});'));
    expect(code, contains('FFAppState().dispositivoSAUDE = 0;\n      safeSetState(() {});'));
    expect(code, contains('_model.instantTimer?.cancel();'));
    final again = parseFlow(fn(code));
    expect(again.nodes.first, isA<FlowPeriodic>());
    expect(again.actionCount, flow.actionCount);
  });

  test('_shouldSetState is hidden and written back like FlutterFlow', () {
    const code = '''() async {
      var _shouldSetState = false;
      if (_model.botao) {
        if (_shouldSetState) safeSetState(() {});
        return;
      }
      _model.query2 = await DepositoTable().queryRows(queryFn: (q) => q.eqOrNull('id', widget!.id));
      _shouldSetState = true;
      if (_model.query2 == null) {
        return;
      }
      Navigator.pop(context);
      if (_shouldSetState) safeSetState(() {});
    }''';
    final flow = parseFlow(fn(code));
    expect(flow.ffShouldSetState, isTrue);
    // No block mentions it.
    String all(List<FlowNode> l) => l
        .map(
          (n) => switch (n) {
            FlowAction() => n.step.toDart(),
            FlowCondition() => '${n.condition} ${all(n.then)} ${all(n.otherwise)}',
            _ => '',
          },
        )
        .join();
    expect(all(flow.nodes), isNot(contains('_shouldSetState')));
    expect(flow.nodes.first, isA<FlowCondition>());
    final out = buildFlowClosure(flow);
    String norm(String s) => s.replaceAll(RegExp(r'[\s{}]+'), '');
    expect(norm(out), norm(code));

    // New flow with an output action gets it automatically.
    final fresh = ActionFlow([
      FlowAction(const ActionStep(StepKind.customAction, field: 'x', value: '_model.r')),
      FlowStop(),
    ], isAsync: true);
    final gen = buildFlowClosure(fresh);
    expect(gen, contains('var _shouldSetState = false;'));
    expect(gen, contains('_shouldSetState = true;'));
    expect(gen, contains('if (_shouldSetState) safeSetState(() {});\n  return;'));
  });

  test('FlutterFlow parallel actions become one block with branches; code round-trips', () {
    final flow = parseFlow(
      fn('''() async {
        await Future.wait([
          Future(() async {
            if (_model.buscar == 1) {
              debugPrint('um');
              return;
            } else {
              return;
            }
          }),
          Future(() async {
            debugPrint('dois');
          }),
        ]);
        debugPrint('fim');
      }'''),
    );
    final par = flow.nodes.first as FlowParallel;
    expect(par.branches, hasLength(2));
    expect(par.branches.first.single, isA<FlowCondition>());
    expect((par.branches[1].single as FlowAction).step.text, 'dois');
    expect(flowLabel(par), isNotEmpty);
    par.branches.add([FlowAction(const ActionStep(StepKind.print, text: 'tres'))]);
    final code = buildFlowClosure(flow);
    expect(code, contains('await Future.wait(['));
    expect(code, contains('Future(() async {'));
    final again = parseFlow(fn(code));
    final p2 = again.nodes.first as FlowParallel;
    expect(p2.branches, hasLength(3));
    expect((p2.branches[2].single as FlowAction).step.text, 'tres');
    expect((again.nodes[1] as FlowAction).step.text, 'fim');
    // A new parallel block builds valid, async code.
    final fresh = buildFlowClosure(ActionFlow([FlowParallel()]));
    expect(fresh, startsWith('() async {'));
  });
}
