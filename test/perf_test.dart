@Tags(['perf'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/code_formatter.dart';
import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';

/// Generates a formatted page with ~[cards] cards (~13 lines each).
String bigPage(int cards) {
  final b = StringBuffer()
    ..writeln("import 'package:flutter/material.dart';")
    ..writeln()
    ..writeln('class BigPage extends StatelessWidget {')
    ..writeln('  const BigPage({super.key});')
    ..writeln()
    ..writeln('  @override')
    ..writeln('  Widget build(BuildContext context) {')
    ..writeln('    return Scaffold(')
    ..writeln("      appBar: AppBar(title: const Text('Grande')),")
    ..writeln('      body: SingleChildScrollView(')
    ..writeln('        child: Column(')
    ..writeln('          children: [');
  for (var i = 0; i < cards; i++) {
    b
      ..writeln('            Card(')
      ..writeln('              child: Padding(')
      ..writeln('                padding: const EdgeInsets.all(16),')
      ..writeln('                child: Row(')
      ..writeln('                  children: [')
      ..writeln('                    const Icon(Icons.star, color: Colors.amber),')
      ..writeln('                    const SizedBox(width: 12),')
      ..writeln("                    Text('Item $i', style: const TextStyle(fontSize: 16)),")
      ..writeln('                    const Spacer(),')
      ..writeln("                    TextButton(onPressed: () {}, child: const Text('Abrir')),")
      ..writeln('                  ],')
      ..writeln('                ),')
      ..writeln('              ),')
      ..writeln('            ),');
  }
  b
    ..writeln('          ],')
    ..writeln('        ),')
    ..writeln('      ),')
    ..writeln('    );')
    ..writeln('  }')
    ..writeln('}');
  return b.toString();
}

double ms(Stopwatch s) => s.elapsedMicroseconds / 1000;

void main() {
  final src = bigPage(150);
  final lines = '\n'.allMatches(src).length;

  test('parse / edit timings on a $lines-line file', () {
    final formatter = CodeFormatter();
    final results = <String, double>{};
    // Warm-up (JIT).
    for (var i = 0; i < 3; i++) {
      parseDartFile('big.dart', src);
    }
    var sw = Stopwatch()..start();
    final parsed = parseDartFile('big.dart', src);
    results['parse'] = ms(sw);

    sw = Stopwatch()..start();
    final formatted = formatter.isFormatted(src);
    results['isFormatted (1x por arquivo, no carregamento)'] = ms(sw);
    expect(formatted, isTrue);

    final id = 'BigPage/body/child/children.75/child/child/children.2';
    expect(parsed.findNode(id)!.type, 'Text');

    for (final fmt in [false, true]) {
      final times = <double>[];
      for (var i = 0; i < 5; i++) {
        sw = Stopwatch()..start();
        final ctx = EditContext(source: src, file: parsed, formatter: formatter, wasFormatted: fmt);
        final r = WidgetOps.setProp(ctx, id, '#0', "'Novo $i'");
        parseDartFile('big.dart', r.source);
        times.add(ms(sw));
      }
      times.sort();
      results['setProp + reparse (${fmt ? 'com' : 'sem'} formatação), mediana'] = times[2];
    }
    // ignore: avoid_print
    results.forEach((k, v) => print('PERF $k: ${v.toStringAsFixed(1)} ms'));
  });

  testWidgets('canvas update after an edit', (tester) async {
    final registry = MarkerRegistry();
    final theme = ThemeData();
    final formatter = CodeFormatter();
    var source = src;
    var cache = <String, Widget>{};
    Widget build(bool useCache) {
      final root = parseDartFile('big.dart', source).classNamed('BigPage')!.root!;
      final next = <String, Widget>{};
      final w = const Interpreter().build(
        root,
        PreviewScope(classes: {}, registry: registry, theme: theme, cache: useCache ? next : null),
      );
      if (useCache) {
        next.addAll(cache..addAll(next));
        cache = next;
      }
      return MaterialApp(home: w);
    }

    for (final useCache in [false, true]) {
      source = src;
      cache = {};
      await tester.pumpWidget(build(useCache));
      final times = <double>[];
      for (var i = 0; i < 5; i++) {
        final parsed = parseDartFile('big.dart', source);
        final ctx = EditContext(
          source: source,
          file: parsed,
          formatter: formatter,
          wasFormatted: false,
        );
        final sw = Stopwatch()..start();
        source = WidgetOps.setProp(
          ctx,
          'BigPage/body/child/children.${10 + i}/child/child/children.2',
          '#0',
          "'X$i'",
        ).source;
        await tester.pumpWidget(build(useCache));
        times.add(ms(sw));
      }
      times.sort();
      // ignore: avoid_print
      print(
        'PERF edição→canvas (${useCache ? 'com' : 'sem'} cache de subárvores, debug/JIT), mediana: '
        '${times[2].toStringAsFixed(1)} ms',
      );
    }
  });
}
