@Tags(['cli'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/debug/vm_debugger.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';
import 'package:flutterloom/core/terminal/conpty.dart';
import 'package:path/path.dart' as p;

/// The debugger on a real Dart program: a breakpoint stops it, the stack and
/// the variables show, stepping and resuming work. And the terminal's
/// pseudo console runs a real shell.
void main() {
  test(
    'breakpoint, variables, step and resume',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final sdk = await locateFlutterSdk();
      expect(sdk, isNotNull);
      final dir = Directory.systemTemp.createTempSync('loom_dbg_');
      final script = File(p.join(dir.path, 'app.dart'))
        ..writeAsStringSync('''
import 'dart:async';

int add(int a, int b) {
  final sum = a + b;
  return sum;
}

Future<void> main() async {
  var total = 0;
  for (var i = 0; i < 3; i++) {
    total = add(total, i);
    print('total \$total');
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
}
''');
      final dart = p.join(sdk!.dartSdk, 'bin', 'dart.exe');
      final proc = await Process.start(dart, [
        '--enable-vm-service=0',
        '--pause-isolates-on-start',
        script.path,
      ]);
      addTearDown(proc.kill);
      final uri = Completer<String>();
      proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
        final m = RegExp(r'(http://127\.0\.0\.1:\d+/\S*)').firstMatch(l);
        if (m != null && !uri.isCompleted) uri.complete(m.group(1));
      });
      proc.stderr.drain<void>();
      final vm = await VmDebugger.connect(
        await uri.future.timeout(const Duration(seconds: 30)),
        dir.path,
        'app',
      );
      expect(vm, isNotNull);
      addTearDown(vm!.close);
      final pauses = StreamIterator(vm.pauses.where((x) => x != null).cast<DebugPause>());
      // Paused on start: the breakpoint goes in, then the program runs.
      await vm.setBreakpoints(script.path, {4});
      await vm.resume();
      expect(await pauses.moveNext().timeout(const Duration(seconds: 20)), isTrue);
      var pause = pauses.current;
      if (pause.reason != 'PauseBreakpoint') {
        await vm.resume();
        await pauses.moveNext().timeout(const Duration(seconds: 20));
        pause = pauses.current;
      }
      expect(pause.reason, 'PauseBreakpoint');
      final top = pause.frames.first;
      expect(top.name, contains('add'));
      expect(top.line, 4);
      expect(p.equals(top.path!, script.path), isTrue);
      expect(top.vars.map((v) => v.name), containsAll(['a', 'b']));
      // A line can have several stops; stepping goes on until the next line.
      for (var i = 0; i < 4 && pauses.current.frames.first.line == 4; i++) {
        await vm.stepOver();
        await pauses.moveNext().timeout(const Duration(seconds: 20));
      }
      expect(pauses.current.frames.first.line, 5);
      expect(pauses.current.frames.first.vars.map((v) => v.name), contains('sum'));
      await vm.setBreakpoints(script.path, const {});
      await vm.resume();
      // Any later pause would hold the program: it must run to the end.
      unawaited(() async {
        while (await pauses.moveNext()) {
          await vm.resume();
        }
      }());
      expect(await proc.exitCode.timeout(const Duration(seconds: 20)), 0);
    },
  );

  test('pseudo console runs PowerShell', () async {
    final pty = PtyProcess.start(
      'powershell.exe',
      ['-NoLogo', '-NoProfile'],
      columns: 100,
      rows: 20,
    );
    expect(pty, isNotNull);
    final out = StringBuffer();
    pty!.output.listen(out.write);
    await Future<void>.delayed(const Duration(seconds: 3));
    pty.write('echo "olá-terminal"\r');
    await Future<void>.delayed(const Duration(seconds: 2));
    pty.write('exit\r');
    expect(await pty.exitCode.timeout(const Duration(seconds: 15)), 0);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(out.toString(), contains('olá-terminal'));
  });
}
