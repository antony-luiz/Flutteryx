import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';

/// A Row aligned by `baseline` needs a textBaseline. Without it the layout
/// failed and everything after it vanished from the canvas (FlutterFlow
/// writes `textBaseline: TextBaseline.alphabetic`, other code may omit it).
void main() {
  for (final baseline in ['\n            textBaseline: TextBaseline.alphabetic,', '']) {
    testWidgets('baseline Row renders (textBaseline: ${baseline.isNotEmpty})', (tester) async {
      final src =
          '''
import 'package:flutter/material.dart';

class PriceWidget extends StatelessWidget {
  const PriceWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,$baseline
          children: [
            Text('R\\\$ 29,90', style: TextStyle(fontSize: 27.0)),
            Text('/mês', style: TextStyle(fontSize: 12.0)),
          ],
        ),
        Text('depois da linha'),
      ],
    );
  }
}
''';
      final file = parseDartFile('lib/price.dart', src);
      final cls = file.classes.single;
      final errors = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: const Interpreter().build(
                cls.root!,
                PreviewScope(
                  classes: {cls.name: cls},
                  registry: MarkerRegistry(),
                  theme: ThemeData(),
                ),
              ),
            ),
          ),
        );
      } finally {
        FlutterError.onError = old;
      }
      expect(errors, isEmpty);
      expect(find.text('/mês'), findsOneWidget);
      expect(find.text('depois da linha'), findsOneWidget);
    });
  }
}
