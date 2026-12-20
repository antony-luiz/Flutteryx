@Tags(['perf'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/codec/expr_eval.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';
import 'package:flutterloom/core/project/flutter_project.dart';

import 'core/fixture_utils.dart';

/// Renders every widget class of a project in the canvas interpreter and
/// reports framework errors, plus what the canvas couldn't draw: dashed
/// `Tipo?` boxes, `</>` code boxes and texts with "…". Uses LOOM_ROBUST_DIR
/// (project folders separated by `;`) when set, otherwise the fixtures.
/// Read-only.
void main() {
  final external = Platform.environment['LOOM_ROBUST_DIR'];
  final dirs = external != null
      ? [
          for (final d in external.split(';'))
            if (d.trim().isNotEmpty) d.trim(),
        ]
      : [
          for (final f in ['counter_app', 'nav_app', 'messy_app']) fixturePath(f, ''),
        ];

  for (final dir in dirs) {
    testWidgets('render all classes of $dir', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final snap = (await tester.runAsync(() => loadProject(dir)))!;
      final classes = {
        for (final f in snap.files.values)
          for (final c in f.classes) c.name: c,
      };
      ProjectData.use(snap.files.values);
      final errors = <String>[];
      final kinds = <String, int>{};
      final old = FlutterError.onError;
      FlutterError.onError = (d) {
        final msg = d.exceptionAsString().split('\n').first;
        final kind = msg.contains('overflowed')
            ? 'overflow'
            : msg.contains('unbounded') || msg.contains('infinite')
            ? 'layout sem limite'
            : 'outro';
        kinds[kind] = (kinds[kind] ?? 0) + 1;
        if (kind == 'outro' && errors.length < 15) errors.add(msg);
      };
      var rendered = 0;
      final fallbacks = <String, int>{};
      var ellipsis = 0;
      final codes = <String, int>{};
      Interpreter.debugOnFallback = (label, code) {
        fallbacks[label] = (fallbacks[label] ?? 0) + 1;
        if (label == '</>') {
          final short = code.replaceAll(RegExp(r'\s+'), ' ');
          final k = short.length > 50 ? '${short.substring(0, 50)}…' : short;
          codes[k] = (codes[k] ?? 0) + 1;
        }
      };
      try {
        for (final c in classes.values) {
          if (c.root == null) continue;
          final theme = ThemeData();
          final env = EvalEnv(
            theme: theme,
            vars: classConstants(c, EvalEnv(theme: theme)),
          );
          final w = const Interpreter().build(
            c.root!,
            PreviewScope(
              classes: classes,
              registry: MarkerRegistry(),
              theme: theme,
              // As the canvas does: State values, `this` and build's locals.
              env: env.child(runPrelude(c.buildPrelude, env)),
            ),
          );
          await tester.pumpWidget(MaterialApp(home: Material(child: w)));
          rendered++;
          // Values the canvas couldn't compute (code boxes cut long code
          // with "…" too; those are counted as `</>`).
          for (final t in tester.widgetList<Text>(find.byType(Text))) {
            final text = t.data ?? t.textSpan?.toPlainText() ?? '';
            if (text.contains('…') && text.length < 80) ellipsis++;
          }
          await tester.pumpWidget(const SizedBox());
        }
      } finally {
        FlutterError.onError = old;
        Interpreter.debugOnFallback = null;
      }
      final top = fallbacks.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      final dashed = fallbacks.entries
          .where((e) => e.key != '</>')
          .fold<int>(0, (sum, e) => sum + e.value);
      // ignore: avoid_print
      print(
        'MEDIDA $dir: caixas Tipo? $dashed, caixas </> ${fallbacks['</>'] ?? 0}, '
        'textos com … $ellipsis; mais comuns: '
        '${top.take(12).map((e) => '${e.key} ${e.value}').join(', ')}',
      );
      final topCodes = codes.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      for (final e in topCodes.take(8)) {
        // ignore: avoid_print
        print('  </> ${e.value}x ${e.key}');
      }
      // ignore: avoid_print
      print('CANVAS $dir: ${classes.length} classes, $rendered renderizadas, erros: $kinds');
      for (final e in errors) {
        // ignore: avoid_print
        print('  - $e');
      }
      expect(rendered, greaterThan(0));
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
