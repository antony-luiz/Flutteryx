@TestOn('windows')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/flutter_cli/flutter_process.dart';
import 'package:flutterloom/core/terminal/conpty.dart';

/// Closing Flutteryx ends the terminal's consoles: their reader and exit
/// waiter block inside Windows until the shell ends, and would keep the
/// process alive without its window (holding the single-instance lock).
void main() {
  test('closing ends the terminal console', () async {
    final pty = PtyProcess.start('powershell.exe', ['-NoLogo'], columns: 80, rows: 24);
    expect(pty, isNotNull);
    pty!.output.listen((_) {});
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(PtyProcess.openCount, 1);
    // What Flutteryx calls when its window closes.
    await ProcessRegistry.instance.killAll();
    expect(PtyProcess.openCount, 0);
    expect(await pty.exitCode.timeout(const Duration(seconds: 10)), isNotNull);
  });
}
