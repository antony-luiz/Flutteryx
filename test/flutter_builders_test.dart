import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/codec/expr_eval.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';

/// Every Flutter widget drawn by the generated builders
/// (tool/gen_flutter_builders.dart) draws on its own, with no arguments,
/// without errors — and with a child and a label it shows them.
void main() {
  testWidgets('each generated builder draws without errors', (t) async {
    t.view.physicalSize = const Size(800, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final failed = <String, String>{};
    final old = FlutterError.onError;
    String? current;
    FlutterError.onError = (d) {
      final msg = d.exceptionAsString().split('\n').first;
      if (msg.contains('overflowed')) return;
      failed.putIfAbsent(current ?? '?', () => msg);
    };
    try {
      for (final type in Interpreter.generatedTypes) {
        current = type;
        final src =
            "import 'package:flutter/material.dart';\n"
            'class Probe extends StatelessWidget {\n'
            '  Widget build(BuildContext context) => SizedBox(width: 400, height: 300, '
            'child: $type());\n'
            '}\n';
        final cls = parseDartFile('probe.dart', src).classes.single;
        final theme = ThemeData();
        await t.pumpWidget(
          MaterialApp(
            home: Material(
              child: const Interpreter().build(
                cls.root!,
                PreviewScope(
                  classes: {cls.name: cls},
                  registry: MarkerRegistry(),
                  theme: theme,
                  env: EvalEnv(theme: theme),
                ),
              ),
            ),
          ),
        );
        await t.pumpWidget(const SizedBox());
        final e = t.takeException();
        if (e != null) failed.putIfAbsent(type, () => '$e'.split('\n').first);
      }
    } finally {
      FlutterError.onError = old;
    }
    expect(failed, isEmpty, reason: failed.entries.map((e) => '${e.key}: ${e.value}').join('\n'));
  });

  testWidgets('a generated builder shows its child and label', (t) async {
    final src =
        "import 'package:flutter/material.dart';\n"
        'class Probe extends StatelessWidget {\n'
        "  Widget build(BuildContext context) => Column(children: [\n"
        "    RotatedBox(quarterTurns: 1, child: Text('girado')),\n"
        "    InputChip(label: Text('etiqueta'), onPressed: () {}),\n"
        "    CupertinoButton(onPressed: () {}, child: Text('ios')),\n"
        '  ]);\n'
        '}\n';
    final cls = parseDartFile('probe.dart', src).classes.single;
    final theme = ThemeData();
    await t.pumpWidget(
      MaterialApp(
        home: Material(
          child: const Interpreter().build(
            cls.root!,
            PreviewScope(
              classes: {cls.name: cls},
              registry: MarkerRegistry(),
              theme: theme,
              env: EvalEnv(theme: theme),
            ),
          ),
        ),
      ),
    );
    expect(find.text('girado'), findsOneWidget);
    expect(find.text('etiqueta'), findsOneWidget);
    expect(find.text('ios'), findsOneWidget);
    expect(find.byType(RotatedBox), findsOneWidget);
    expect(find.byType(InputChip), findsOneWidget);
  });
}
