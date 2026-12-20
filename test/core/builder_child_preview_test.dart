import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';

/// `TweenAnimationBuilder(builder: (_, t, child) => …, child: X)`: the canvas
/// drew the builder and X one under the other (X twice), in a Column with no
/// height limit. A `Stack(fit: StackFit.expand)` inside it had an endless
/// height and froze the installed editor (a card game opened in Flutteryx).
void main() {
  const src = '''
import 'package:flutter/material.dart';

class Backdrop extends StatelessWidget {
  const Backdrop({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        if (child != null) child!,
      ],
    );
  }
}

class Intro extends StatelessWidget {
  const Intro({super.key});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 500),
      builder: (_, t, child) => Opacity(opacity: t, child: child),
      child: Backdrop(
        child: Column(
          children: [
            const Spacer(),
            Text('MUNDO 1'),
          ],
        ),
      ),
    );
  }
}

class Loose extends StatelessWidget {
  const Loose({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Stack(
        fit: StackFit.expand,
        children: [Text('dentro')],
      ),
    );
  }
}
''';

  Future<List<String>> render(WidgetTester tester, String name) async {
    final file = parseDartFile('lib/intro.dart', src);
    final classes = {for (final c in file.classes) c.name: c};
    final errors = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString());
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: const Interpreter().build(
              classes[name]!.root!,
              PreviewScope(classes: classes, registry: MarkerRegistry(), theme: ThemeData()),
            ),
          ),
        ),
      );
    } finally {
      FlutterError.onError = old;
    }
    return errors;
  }

  testWidgets('builder gets the child once; expanding Stack has a size', (tester) async {
    expect(await render(tester, 'Intro'), isEmpty);
    // Drawn once, inside the builder, with the tween's end value (opacity 1).
    expect(find.text('MUNDO 1'), findsOneWidget);
    final opacity = tester.widget<Opacity>(
      find.ancestor(of: find.text('MUNDO 1'), matching: find.byType(Opacity)).first,
    );
    expect(opacity.opacity, 1);
  });

  testWidgets('Stack(fit: expand) with no height limit lays out loose', (tester) async {
    expect(await render(tester, 'Loose'), isEmpty);
    expect(find.text('dentro'), findsOneWidget);
    expect(tester.getSize(find.text('dentro')).height, lessThan(100));
  });
}
