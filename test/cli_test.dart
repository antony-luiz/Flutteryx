@Tags(['cli'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/flutter_cli/flutter_process.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';

import 'core/fixture_utils.dart';

/// Real `flutter run -d windows` on a fixture copy (slow: builds the app):
/// start → hot reload → hot restart → stop, then checks no process is left.
/// Run with: flutter test test/cli_test.dart --tags cli
void main() {
  test('run, reload, restart and stop without orphans', () async {
    final sdk = await locateFlutterSdk();
    expect(sdk, isNotNull, reason: 'Flutter SDK not found');
    final dir = copyFixture('counter_app');
    final lines = <LogLine>[];
    final cli = FlutterCli(sdk!, dir.path);

    // Fixtures have no platform folders; add Windows support to the copy.
    final created = await cli.run(['create', '--platforms=windows', '.'], lines.add);
    expect(created, 0);

    final devices = await cli.devices();
    expect(devices.map((d) => d.id), contains('windows'));

    final states = <RunState>[];
    final session = RunSession(
      cli,
      devices.firstWhere((d) => d.id == 'windows'),
      lines.add,
      states.add,
    );
    await session.start();

    Future<void> waitFor(bool Function() cond, Duration timeout) async {
      final end = DateTime.now().add(timeout);
      while (!cond()) {
        if (DateTime.now().isAfter(end)) {
          fail(
            'timeout; last lines:\n${lines.reversed.take(30).map((l) => l.text).toList().reversed.join('\n')}',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }

    await waitFor(() => session.state == RunState.running, const Duration(minutes: 6));
    final pids = ProcessRegistry.instance.pids;
    expect(pids, isNotEmpty);

    session.hotReload();
    await waitFor(() => lines.any((l) => l.text.contains('Reloaded')), const Duration(minutes: 1));
    await waitFor(() => session.state == RunState.running, const Duration(seconds: 30));

    session.hotRestart();
    await waitFor(() => lines.any((l) => l.text.contains('Restarted')), const Duration(minutes: 1));

    await session.stop();
    expect(session.isActive, isFalse);
    await Future<void>.delayed(const Duration(seconds: 2));
    // The app process must be gone.
    final tasks = await Process.run('tasklist', ['/FI', 'IMAGENAME eq counter_app.exe']);
    expect(
      (tasks.stdout as String).contains('counter_app.exe'),
      isFalse,
      reason: tasks.stdout as String,
    );
    for (final pid in pids) {
      final t = await Process.run('tasklist', ['/FI', 'PID eq $pid']);
      expect((t.stdout as String).contains(' $pid '), isFalse, reason: 'pid $pid still alive');
    }

    for (var i = 0; i < 10; i++) {
      try {
        dir.deleteSync(recursive: true);
        break;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
