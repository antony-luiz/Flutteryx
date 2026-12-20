// Release-mode benchmark: `flutter run -d windows --release -t tool/bench_main.dart`.
// Prints timings for parse / edit / canvas update on a generated 2000-line
// page, then exits.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutterloom/core/edits/code_formatter.dart';
import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';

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
  b.writeln('          ],\n        ),\n      ),\n    );\n  }\n}');
  return b.toString();
}

void main() => runApp(const _Bench());

class _Bench extends StatefulWidget {
  const _Bench();
  @override
  State<_Bench> createState() => _BenchState();
}

class _BenchState extends State<_Bench> {
  final _registry = MarkerRegistry();
  final _theme = ThemeData();
  var _source = bigPage(150);
  var _cache = <String, Widget>{};
  late Widget _content = _build();

  Widget _build() {
    final root = parseDartFile('big.dart', _source).classNamed('BigPage')!.root!;
    final next = <String, Widget>{};
    final w = const Interpreter().build(
      root,
      PreviewScope(
        classes: const {},
        registry: _registry,
        theme: _theme,
        cache: _CacheView(_cache, next),
      ),
    );
    _cache = next;
    return w;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final out = StringBuffer();
    double ms(Stopwatch s) => s.elapsedMicroseconds / 1000;
    final lines = '\n'.allMatches(_source).length;
    out.writeln('BENCH arquivo: $lines linhas');

    for (var i = 0; i < 3; i++) {
      parseDartFile('big.dart', _source);
    }
    var sw = Stopwatch()..start();
    final parsed = parseDartFile('big.dart', _source);
    out.writeln('BENCH parse: ${ms(sw).toStringAsFixed(1)} ms');

    final formatter = CodeFormatter();
    sw = Stopwatch()..start();
    formatter.isFormatted(_source);
    out.writeln('BENCH isFormatted: ${ms(sw).toStringAsFixed(1)} ms');

    final times = <double>[];
    final parts = <String, List<double>>{'op': [], 'reparse': [], 'interpretar': [], 'frame': []};
    var p = parsed;
    for (var i = 0; i < 11; i++) {
      final total = Stopwatch()..start();
      sw = Stopwatch()..start();
      final ctx = EditContext(source: _source, file: p, formatter: formatter, wasFormatted: false);
      _source = WidgetOps.setProp(
        ctx,
        'BigPage/body/child/children.${20 + i}/child/child/children.2',
        '#0',
        "'X$i'",
      ).source;
      parts['op']!.add(ms(sw));
      sw = Stopwatch()..start();
      p = parseDartFile('big.dart', _source);
      parts['reparse']!.add(ms(sw));
      sw = Stopwatch()..start();
      final w = _build();
      parts['interpretar']!.add(ms(sw));
      sw = Stopwatch()..start();
      setState(() => _content = w);
      await SchedulerBinding.instance.endOfFrame;
      parts['frame']!.add(ms(sw));
      times.add(ms(total));
    }
    String med(List<double> l) => ((l..sort())[l.length ~/ 2]).toStringAsFixed(1);
    times.sort();
    out.writeln(
      'BENCH edição→canvas (op + reparse + interpretar + frame), mediana: '
      '${times[times.length ~/ 2].toStringAsFixed(1)} ms, pior: ${times.last.toStringAsFixed(1)} ms',
    );
    out.writeln(
      'BENCH   detalhamento (medianas): ${parts.entries.map((e) => '${e.key} ${med(e.value)} ms').join(', ')}',
    );

    final fmt = <double>[];
    for (var i = 0; i < 3; i++) {
      sw = Stopwatch()..start();
      formatter.tryFormat(_source);
      fmt.add(ms(sw));
    }
    fmt.sort();
    out.writeln(
      'BENCH formatar arquivo inteiro (em isolate, fora do caminho crítico): ${fmt[1].toStringAsFixed(1)} ms',
    );
    stdout.write(out.toString());
    final f = Platform.environment['LOOM_BENCH_OUT'];
    if (f != null) File(f).writeAsStringSync(out.toString());
    exit(0);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(home: IgnorePointer(child: _content));
}

class _CacheView implements Map<String, Widget> {
  _CacheView(this.previous, this.next);
  final Map<String, Widget> previous;
  final Map<String, Widget> next;

  @override
  Widget? operator [](Object? key) {
    final w = next[key] ?? previous[key];
    if (w != null) next[key as String] = w;
    return w;
  }

  @override
  void operator []=(String key, Widget value) => next[key] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
