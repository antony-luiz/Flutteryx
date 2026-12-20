@Tags(['perf'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

/// Times opening a project in the editor, opening each page and selecting
/// widgets in the tree (LOOM_PERF_PROJECT: a COPY of a project folder).
void main() {
  final dir = Platform.environment['LOOM_PERF_PROJECT'];

  testWidgets('open a project, its pages and tree', (tester) async {
    if (dir == null) return;
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(
          Directory.systemTemp.createTempSync('loom_perf_').path,
        ),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(), home: const EditorPage()),
      ),
    );
    final ctrl = c.read(editorProvider.notifier);
    void log(String s) => stdout.writeln('PERF $s');
    final frames = <FrameTiming>[];
    var sw = Stopwatch()..start();
    await tester.runAsync(() => ctrl.openProject(dir));
    log('openProject: ${sw.elapsedMilliseconds} ms');

    // Frames pumped for 1 s: a canvas that never settles keeps rebuilding.
    Future<(int, int)> settle() async {
      var builds = 0;
      final w = Stopwatch()..start();
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (SchedulerBinding.instance.hasScheduledFrame) builds++;
      }
      return (w.elapsedMilliseconds, builds);
    }

    var (t, b) = await settle();
    log('first page: 60 frames in $t ms, $b still scheduling');
    final classes = c.read(editorProvider).classes.values.where((x) => x.root != null).toList();
    for (final cls in classes) {
      sw = Stopwatch()..start();
      ctrl.openClass(cls.name);
      await tester.pump();
      final open = sw.elapsedMilliseconds;
      (t, b) = await settle();
      // Select a few nodes, as when clicking through the tree.
      final nodes = c.read(editorProvider).current?.root?.descendants.take(12).toList() ?? [];
      sw = Stopwatch()..start();
      var state = 0;
      var frame = 0;
      final counts = <String, int>{};
      final times = <String, int>{};
      if (cls.name == 'GameScreen') {
        String? last;
        final clock = Stopwatch()..start();
        debugOnRebuildDirtyWidget = (e, _) {
          final now = clock.elapsedMicroseconds;
          if (last != null) times[last!] = (times[last!] ?? 0) + now;
          clock.reset();
          final k = e.widget.runtimeType.toString();
          last = k;
          counts[k] = (counts[k] ?? 0) + 1;
        };
      }
      for (final n in nodes) {
        final a = Stopwatch()..start();
        ctrl.select(n.id);
        state += a.elapsedMicroseconds;
        final b2 = Stopwatch()..start();
        await tester.pump();
        frame += b2.elapsedMicroseconds;
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnRebuildDirtyWidget = null;
      if (counts.isNotEmpty) {
        final total = counts.values.fold(0, (a, b) => a + b);
        log('   rebuilds per select: ${total ~/ nodes.length}');
        final slow = times.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        for (final e in slow.take(25)) {
          log(
            '     ${e.key}: ${e.value ~/ nodes.length ~/ 1000} ms (${counts[e.key]! ~/ nodes.length}x)',
          );
        }
      }
      final sel = nodes.isEmpty ? 0 : sw.elapsedMilliseconds ~/ nodes.length;
      if (nodes.isNotEmpty) {
        log(
          '   select: state ${state ~/ nodes.length ~/ 1000} ms, frame ${frame ~/ nodes.length ~/ 1000} ms',
        );
      }
      log(
        '${cls.name.padRight(28)} open $open ms · 60 frames $t ms ($b busy) · '
        'select ${nodes.length}× ~$sel ms',
      );
    }
    frames.clear();
    await tester.runAsync(() => ctrl.closeProject());
    await tester.pump(const Duration(seconds: 5));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
