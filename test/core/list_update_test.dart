import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/action_outputs.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

ExprFunction fn(String code) => parseExpression(code)! as ExprFunction;

/// "Adicionar à lista" and friends: one item into or out of a list state,
/// FlutterFlow's helpers or List's own methods.
void main() {
  test("FlutterFlow's addTo/removeFrom read as list blocks and written back", () {
    final flow = parseFlow(
      fn('''() async {
        _model.diag = [];
        safeSetState(() {});
        _model.addToDiag(_model.logcoletar!);
        safeSetState(() {});
        FFAppState().removeFromBotLogs('x');
        FFAppState().removeAtIndexFromBotLogs(0);
        FFAppState().update(() {});
      }'''),
    );
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.map((s) => s.kind), [StepKind.pageState, StepKind.pageState, StepKind.appState]);
    final add = steps[1].allUpdates.single;
    expect(add.field, 'diag');
    expect(add.mode, UpdateMode.addToList);
    expect(add.value, '_model.logcoletar!');
    expect(add.helper, isTrue);
    expect(steps[1].rebuild, isTrue);
    // Two app state list changes are one block with two fields.
    expect(steps[2].allUpdates.map((u) => u.mode), [
      UpdateMode.removeFromList,
      UpdateMode.removeAtIndex,
    ]);
    expect(steps[2].allUpdates.first.field, 'botLogs');

    final code = buildFlowClosure(flow);
    expect(code, contains('_model.addToDiag(_model.logcoletar!);'));
    expect(code, contains("FFAppState().removeFromBotLogs('x');"));
    expect(code, contains('FFAppState().removeAtIndexFromBotLogs(0);'));
    expect(code, isNot(contains('_model.diag + ')));
  });

  test("plain Flutter: List's own add / remove / removeAt", () {
    final flow = parseFlow(
      fn('''() async {
        _model.itens.add(texto);
        setState(() {});
        AppState().logs.removeAt(2);
      }'''),
    );
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.first.allUpdates.single.mode, UpdateMode.addToList);
    expect(steps.first.allUpdates.single.helper, isFalse);
    expect(steps.last.stateClass, 'AppState');
    final code = buildFlowClosure(flow);
    expect(code, contains('_model.itens.add(texto);'));
    expect(code, contains('AppState().logs.removeAt(2);'));
  });

  test('a new "Adicionar à lista" block writes one item', () {
    const ff = ActionStep(
      StepKind.pageState,
      updates: [StateUpdate('diag', UpdateMode.addToList, '_model.logcoletar!', true)],
    );
    expect(ff.toDart(), startsWith('_model.addToDiag(_model.logcoletar!);'));
    const plain = ActionStep(
      StepKind.pageState,
      updates: [StateUpdate('diag', UpdateMode.addToList, 'x')],
    );
    expect(plain.toDart(), startsWith('_model.diag.add(x);'));
  });

  test('a value that may be null going into a list of non-null items gets !', () {
    expect(nonNullCode('_model.logcoletar', 'String?', 'String'), '_model.logcoletar!');
    expect(nonNullCode('_model.logcoletar', 'String', 'String'), '_model.logcoletar');
    expect(nonNullCode('a ?? b', 'String?', 'String'), '(a ?? b)!');
    expect(nonNullCode('x', 'String?', 'String?'), 'x');
  });
}
