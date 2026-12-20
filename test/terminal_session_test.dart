@Tags(['cli'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/console/terminal_balloon.dart';
import 'package:flutterloom/features/console/terminal_session.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:xterm/xterm.dart';

import 'core/fixture_utils.dart';

/// The Terminal tab of the terminal balloon runs a real PowerShell: it
/// starts once, keys typed on it reach the shell, and the command line
/// under it sends a whole command.
void main() {
  testWidgets('typing in the terminal reaches PowerShell', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('loom_term_')),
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
    await tester.runAsync(
      () => c.read(editorProvider.notifier).openProject(copyFixture('nav_app').path),
    );
    await tester.pumpAndSettle();
    final term = c.read(terminalProvider);
    String screen() => term.terminal.buffer.getText();
    Future<void> waitFor(bool Function() ok) async {
      for (var i = 0; i < 60 && !ok(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
    }

    c.read(terminalBalloonProvider).show(TerminalTab.terminal);
    await waitFor(() => screen().contains('PS '));
    expect(term.running, isTrue);
    // One shell, one terminal (rebuilds while starting don't start more).
    final first = term.terminal;
    await tester.pump();
    expect(identical(term.terminal, first), isTrue);
    expect(tester.widget<TerminalView>(find.byType(TerminalView)).terminal, same(first));

    // Keys on the terminal itself.
    await tester.tap(find.byType(TerminalView));
    await tester.pump();
    for (final k in [
      LogicalKeyboardKey.keyE,
      LogicalKeyboardKey.keyC,
      LogicalKeyboardKey.keyH,
      LogicalKeyboardKey.keyO,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.keyX,
      LogicalKeyboardKey.keyY,
      LogicalKeyboardKey.keyZ,
    ]) {
      await tester.sendKeyEvent(k);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await waitFor(() => RegExp(r'^xyz\s*$', multiLine: true).hasMatch(screen()));
    expect(RegExp(r'^xyz\s*$', multiLine: true).hasMatch(screen()), isTrue, reason: screen());

    term.kill();
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => c.read(editorProvider.notifier).closeProject());
    await tester.pump(const Duration(seconds: 5));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
