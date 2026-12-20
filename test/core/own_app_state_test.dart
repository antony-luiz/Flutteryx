import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/app_state/app_state_codec.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

const _main = '''import 'package:flutter/material.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(home: Placeholder());
}
''';

void main() {
  test('template is an editable app state', () {
    var f = AppStateFile.parse(appStateTemplate)!;
    expect(f.className, 'AppState');
    expect(f.vars, isEmpty);
    final src = f.add('logado', 'bool', 'false');
    f = AppStateFile.parse(src)!;
    expect(f.vars.single.name, 'logado');
    expect(src, contains('bool get logado => _logado;'));
    expect(
      appStateUsages(
        {'a.dart': 'AppState().logado; FFAppState().logado'},
        'logado',
        className: 'AppState',
      ),
      {'a.dart': 1},
    );
  });

  test('main.dart is wired once', () {
    final out = wireAppStateInMain(_main)!;
    expect(out, contains("import 'app_state.dart';"));
    expect(out, contains('runApp(AppStateScope(child: const MyApp()))'));
    expect(wireAppStateInMain(out), out);
  });

  test('pages that read AppState watch it', () {
    const page = '''class P extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Text(AppState().nome);
  }
}
''';
    final out = ensureAppStateWatch(page);
    expect(out, contains('{\n    AppState.watch(context);\n    return Text'));
    expect(ensureAppStateWatch(out), out);
    expect(ensureAppStateWatch('x(FFAppState().a)'), 'x(FFAppState().a)');
  });

  test('actions keep the AppState class', () {
    final flow = parseFlow(
      parseExpression('''() {
        AppState().contador = AppState().contador + 1;
        AppState().update(() {});
        setState(() {});
      }''')!
          as ExprFunction,
    );
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.first.stateClass, 'AppState');
    expect(steps.first.mode, UpdateMode.increment);
    expect(steps.first.rebuild, isTrue);
    expect(steps[1].kind, StepKind.rebuild);
    final code = buildFlowClosure(flow);
    expect(code, contains('AppState().contador = AppState().contador + 1;'));
    expect(code, contains('AppState().update(() {});'));
    expect(code, contains('  setState(() {});'));
    expect(code, isNot(contains('FFAppState')));
    expect(code, isNot(contains('safeSetState')));
  });
}
