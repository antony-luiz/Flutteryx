// "Testar o app dentro do canvas": the page works like the app — taps run
// the action blocks, page/App State change and the texts follow, pages
// open and close, typed text stays in its controller.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/codec/expr_eval.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';
import 'package:flutterloom/core/preview/play_eval.dart';
import 'package:flutterloom/core/preview/play_runtime.dart';
import 'package:flutterloom/features/canvas/canvas_view.dart' show PlayDebugPanel;

String closure(List<FlowNode> nodes, {List<String> params = const []}) =>
    buildFlowClosure(ActionFlow(nodes, isAsync: true, params: params));

const appStateSrc = '''
import 'package:flutter/foundation.dart';

class AppState extends ChangeNotifier {
  static final AppState _instance = AppState._internal();
  factory AppState() => _instance;
  AppState._internal();

  String _userName = 'Ana';
  String get userName => _userName;
  set userName(String value) {
    _userName = value;
    notifyListeners();
  }
}
''';

String homeSrc() {
  final add = closure([
    FlowAction(
      const ActionStep(
        StepKind.pageState,
        updates: [StateUpdate('counter', UpdateMode.increment, '1')],
      ),
    ),
    FlowCondition('counter >= 2', [
      FlowAction(
        const ActionStep(
          StepKind.pageState,
          updates: [StateUpdate('done', UpdateMode.set, 'true')],
        ),
      ),
    ]),
  ]);
  final rename = closure([
    FlowAction(
      const ActionStep(
        StepKind.appState,
        stateClass: 'AppState',
        updates: [StateUpdate('userName', UpdateMode.set, 'nameController.text')],
      ),
    ),
    FlowAction(const ActionStep(StepKind.snackbar, text: 'Salvo')),
  ]);
  final open = closure([FlowAction(const ActionStep(StepKind.navigate, page: 'DetailsPage'))]);
  final api = closure([
    FlowAction(
      const ActionStep(StepKind.custom, code: "await http.get(Uri.parse('https://example.com'));"),
    ),
  ]);
  return '''
import 'package:flutter/material.dart';
import '../app_state.dart';
import 'details_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int counter = 0;
  bool done = false;
  final nameController = TextEditingController();
  final tasks = const ['Comprar pão', 'Pagar conta'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('Total: \$counter'),
          Text('Olá \${AppState().userName}'),
          if (done) Text('Pronto'),
          for (final t in tasks) Text(t),
          ElevatedButton(onPressed: $add, child: Text('Somar')),
          SizedBox(width: 200, child: TextField(controller: nameController)),
          ElevatedButton(onPressed: $rename, child: Text('Salvar nome')),
          ElevatedButton(onPressed: $open, child: Text('Abrir')),
          ElevatedButton(onPressed: $api, child: Text('API')),
        ],
      ),
    );
  }
}
''';
}

String detailsSrc() {
  final back = closure([FlowAction(const ActionStep(StepKind.back))]);
  return '''
import 'package:flutter/material.dart';

class DetailsPage extends StatelessWidget {
  const DetailsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('Detalhes'),
          TextButton(onPressed: $back, child: Text('Voltar')),
        ],
      ),
    );
  }
}
''';
}

void main() {
  group('PlayEvaluator', () {
    final state = <String, Object?>{
      'n': 3,
      'name': 'Ana',
      'items': const ['a', 'b'],
    };
    final app = <String, Object?>{'logged': true};
    final ev = PlayEvaluator(
      resolve: (n) => state.containsKey(n) ? state[n] : playUnknown,
      special: (owner, n) => owner == 'app' ? app[n] : state[n],
    );

    test('comparisons, logic, texts and lists', () {
      expect(ev.evalSource('n > 2 && name == "Ana"'), true);
      expect(ev.evalSource('n >= 5 || !AppState().logged'), false);
      expect(ev.evalSource(r"'Olá $name, ${n * 2} itens'"), 'Olá Ana, 6 itens');
      expect(ev.evalSource('items.length'), 2);
      expect(ev.evalSource('items.contains("b") ? "sim" : "não"'), 'sim');
      expect(ev.evalSource('_model.n + 1'), 4);
      expect(ev.evalSource('missing ?? "padrão"'), playUnknown);
      expect(ev.evalSource('null ?? "padrão"'), 'padrão');
      expect(ev.evalSource('Task(title: "x").title'), 'x');
    });

    test('what it does not know stays unknown', () {
      expect(ev.evalSource('Theme.of(context).primaryColor'), playUnknown);
      expect(ev.evalSource('n / 0'), playUnknown);
    });
  });

  group('test mode in the canvas', () {
    late Map<String, WidgetClassInfo> classes;
    late Map<String, String> sources;

    setUp(() {
      sources = {
        'lib/app_state.dart': appStateSrc,
        'lib/pages/home_page.dart': homeSrc(),
        'lib/pages/details_page.dart': detailsSrc(),
      };
      classes = {
        for (final e in sources.entries)
          for (final c in parseDartFile(e.key, e.value).classes) c.name: c,
      };
    });

    Widget app(PlayRuntime rt) => MaterialApp(
      home: Material(
        child: ListenableBuilder(
          listenable: rt,
          builder: (context, _) {
            final theme = Theme.of(context);
            final page = const Interpreter().build(
              classes[rt.page.className]!.root!,
              PreviewScope(
                classes: classes,
                registry: MarkerRegistry(),
                theme: theme,
                markIds: false,
                play: rt,
                env: EvalEnv(theme: theme, play: rt.evalForCanvas),
              ),
            );
            return playHost(rt, page);
          },
        ),
      ),
    );

    testWidgets('taps change the page state and the texts follow', (tester) async {
      final rt = PlayRuntime(classes: classes, sources: sources, start: 'HomePage');
      addTearDown(rt.dispose);
      await tester.pumpWidget(app(rt));
      expect(find.text('Total: 0'), findsOneWidget);
      expect(find.text('Olá Ana'), findsOneWidget);
      expect(find.text('Pronto'), findsNothing);
      // The list of the page is drawn with its real items.
      expect(find.text('Comprar pão'), findsOneWidget);
      expect(find.text('Pagar conta'), findsOneWidget);

      await tester.tap(find.text('Somar'));
      await tester.pumpAndSettle();
      expect(find.text('Total: 1'), findsOneWidget);
      expect(find.text('Pronto'), findsNothing);

      await tester.tap(find.text('Somar'));
      await tester.pumpAndSettle();
      expect(find.text('Total: 2'), findsOneWidget);
      // The condition of the flow ran its "then" branch.
      expect(find.text('Pronto'), findsOneWidget);
    });

    testWidgets('typed text goes to App State and a snack bar shows', (tester) async {
      final rt = PlayRuntime(classes: classes, sources: sources, start: 'HomePage');
      addTearDown(rt.dispose);
      await tester.pumpWidget(app(rt));
      await tester.enterText(find.byType(TextField), 'Bruno');
      await tester.tap(find.text('Salvar nome'));
      await tester.pump();
      expect(rt.app['userName'], 'Bruno');
      expect(find.text('Olá Bruno'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Salvo'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('pages open and go back', (tester) async {
      final rt = PlayRuntime(classes: classes, sources: sources, start: 'HomePage');
      addTearDown(rt.dispose);
      await tester.pumpWidget(app(rt));
      await tester.tap(find.text('Somar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(rt.page.className, 'DetailsPage');
      expect(find.text('Detalhes'), findsOneWidget);
      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();
      expect(rt.page.className, 'HomePage');
      // The page below kept its state.
      expect(find.text('Total: 1'), findsOneWidget);

      rt.restart();
      await tester.pumpAndSettle();
      expect(find.text('Total: 0'), findsOneWidget);
    });

    testWidgets('actions that need the real app are listed, not run', (tester) async {
      final rt = PlayRuntime(classes: classes, sources: sources, start: 'HomePage');
      addTearDown(rt.dispose);
      await tester.pumpWidget(app(rt));
      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();
      expect(rt.log.last.skipped, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('debugger: step by step, what each block changed, the panel', (tester) async {
      final rt = PlayRuntime(classes: classes, sources: sources, start: 'HomePage');
      addTearDown(rt.dispose);
      await tester.pumpWidget(app(rt));
      rt.setStepping(true);
      await tester.tap(find.text('Somar'));
      await tester.pump();
      // Stopped before the first block: nothing changed yet.
      expect(rt.pausedAt, isNotNull);
      expect(rt.page.state['counter'], 0);
      rt.next();
      await tester.pump();
      // The state update ran and stopped before the condition.
      expect(rt.page.state['counter'], 1);
      expect(rt.pausedAt, startsWith('Se'));
      expect(rt.log.last.changes, ['counter: 0 → 1']);
      rt.resume();
      await tester.pumpAndSettle();
      expect(rt.pausedAt, isNull);
      expect(rt.log.last.text, contains('counter >= 2'));
      expect(rt.variables['counter'], 1);
      expect(rt.variables['AppState.userName'], 'Ana');

      // The panel shows the blocks and the variables.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLoomTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 330,
              height: 600,
              child: ListenableBuilder(
                listenable: rt,
                builder: (_, _) => PlayDebugPanel(play: rt, onClose: () {}),
              ),
            ),
          ),
        ),
      );
      expect(find.text('counter: 0 → 1'), findsOneWidget);
      expect(find.text("'Ana'"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('the editor preview (no test running) stays as it was', () {
    final env = EvalEnv(vars: const {'n': 2});
    // Without the test, comparisons are computed only from known values.
    expect(evalExpr(parseExpression('n > 1'), env), true);
    expect(evalExpr(parseExpression('n > total'), env), unknown);
  });
}
