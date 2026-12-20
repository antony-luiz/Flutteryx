import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/code/code_editor.dart';
import 'package:flutterloom/features/console/console_panel.dart';
import 'package:flutterloom/features/console/terminal_balloon.dart';
import 'package:flutterloom/features/debug/debug_controller.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:re_editor/re_editor.dart' show CodeEditor;

import 'core/fixture_utils.dart';

ProviderContainer _container() {
  final c = ProviderContainer(
    overrides: [
      appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_ce_').path),
      sdkProvider.overrideWith((ref) async => null),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

/// The code editor used in Código and Arquivos, and the panel
/// under the editor (Saída, Terminal, Depurador).
void main() {
  Future<LoomCodeEditorState> pumpEditor(
    WidgetTester tester,
    ProviderContainer c, {
    required String text,
    String? path,
    ValueChanged<String>? onChanged,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: Scaffold(
            body: LoomCodeEditor(text: text, path: path, onChanged: onChanged, lsp: false),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    return tester.state<LoomCodeEditorState>(find.byType(LoomCodeEditor));
  }

  testWidgets('Ctrl+D selects the next occurrence; Backspace edits them all', (tester) async {
    final c = _container();
    var changed = '';
    final ed = await pumpEditor(tester, c, text: 'foo bar foo', onChanged: (t) => changed = t);
    // Clicked at the end of the line: the cursor is in the last "foo".
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(ed.text, ' bar ');
    expect(changed, ' bar ');
    // Esc goes back to one cursor: the next edit happens once.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(ed.text.length, 4);
    // The editor's own click timer.
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a file with Windows line ends keeps them', (tester) async {
    final c = _container();
    var changed = '';
    final ed = await pumpEditor(tester, c, text: 'a=1\r\nb=2\r\n', onChanged: (t) => changed = t);
    expect(ed.text, 'a=1\r\nb=2\r\n');
    ed.setText('a=1\r\nb=3\r\n');
    await tester.pump();
    expect(changed, 'a=1\r\nb=3\r\n');
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Alt+↑ moves the line; Ctrl+H opens replace', (tester) async {
    final c = _container();
    final ed = await pumpEditor(tester, c, text: 'one\ntwo');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(ed.text, 'two\none');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text(tr('Substituir tudo')), findsOneWidget);
    // The editor's own click timer.
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a click beside a line number toggles a breakpoint', (tester) async {
    final c = _container();
    final path = '${Directory.systemTemp.path}${Platform.pathSeparator}bp.dart';
    await pumpEditor(tester, c, text: 'void main() {\n  print(1);\n}\n', path: path);
    final gutter = find.byTooltip(
      tr('Clique para pôr ou tirar um ponto de parada (F9 na linha do cursor)'),
    );
    expect(gutter, findsOneWidget);
    final box = tester.getRect(gutter);
    // Second line (the editor's top padding is 6, lines are ~17.5 high).
    await tester.tapAt(Offset(box.left + 8, box.top + 6 + 17.5 * 1.5));
    await tester.pump();
    expect(c.read(debugProvider).breakpointsOf(path), {2});
    await tester.tapAt(Offset(box.left + 8, box.top + 6 + 17.5 * 1.5));
    await tester.pump();
    expect(c.read(debugProvider).breakpointsOf(path), isEmpty);
    // The editor's own click timer.
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('F9 toggles a breakpoint on the cursor line', (tester) async {
    final c = _container();
    final path = '${Directory.systemTemp.path}${Platform.pathSeparator}bp_f9.dart';
    await pumpEditor(tester, c, text: 'void main() {\n  print(1);\n}\n', path: path);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump();
    expect(c.read(debugProvider).breakpointsOf(path), {2});
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump();
    expect(c.read(debugProvider).breakpointsOf(path), isEmpty);
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('the terminal icon opens a resizable balloon that closes outside', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _container();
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
    expect(find.byType(TerminalBalloon), findsNothing);
    await tester.tap(find.byKey(const ValueKey('terminal-button')));
    await tester.pumpAndSettle();
    expect(find.byType(TerminalBalloon), findsOneWidget);
    expect(c.read(terminalBalloonProvider).tab, TerminalTab.output);
    // The debugger is in the Depurar tab: the balloon has only a shortcut.
    expect(find.byKey(const ValueKey('terminal-tab-debug')), findsNothing);
    expect(find.byKey(const ValueKey('terminal-open-debug')), findsOneWidget);
    // Next to the icon, under it.
    final icon = tester.getRect(find.byKey(const ValueKey('terminal-button')));
    final balloon = tester.getRect(find.byType(TerminalBalloon));
    expect(balloon.top, greaterThan(icon.bottom));
    expect((balloon.right - icon.right).abs(), lessThan(40));
    // The corner grows it to the left and down.
    final before = c.read(terminalBalloonProvider).size.width;
    await tester.drag(find.byKey(const ValueKey('terminal-resize')), const Offset(-80, 60));
    await tester.pumpAndSettle();
    expect(c.read(terminalBalloonProvider).size.width, greaterThan(before));
    // A click outside closes it.
    await tester.tapAt(const Offset(40, 900));
    await tester.pumpAndSettle();
    expect(find.byType(TerminalBalloon), findsNothing);
    expect(c.read(terminalBalloonProvider).open, isFalse);
    // Opened from elsewhere (a build) it shows too.
    c.read(terminalBalloonProvider).show(TerminalTab.output);
    await tester.pumpAndSettle();
    expect(find.byType(TerminalBalloon), findsOneWidget);
    c.read(terminalBalloonProvider).close();
    await tester.pumpAndSettle();
    expect(find.byType(TerminalBalloon), findsNothing);

    // Checking: nothing in front of the icon, the status is in the balloon.
    final editorCtrl = c.read(editorProvider.notifier);
    editorCtrl.analyzing.value = true;
    await tester.pump();
    expect(find.text('Verificando…'), findsNothing);
    expect(find.byKey(const ValueKey('issues-icon')), findsOneWidget);

    // The problems balloon opens the same way, under its icon.
    await tester.tap(find.byKey(issuesButtonKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('issues-checking')), findsOneWidget);
    expect(find.byKey(const ValueKey('issues-full-check')), findsOneWidget);
    editorCtrl.analyzing.value = false;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('issues-checking')), findsNothing);
    final bug = tester.getRect(find.byKey(issuesButtonKey));
    final issues = tester.getRect(find.byType(IssuesPopover));
    expect(issues.top, greaterThan(bug.bottom));
    expect((issues.right - bug.right).abs(), lessThan(40));
    expect(find.byKey(const ValueKey('issues-resize')), findsOneWidget);
    await tester.tapAt(const Offset(40, 900));
    await tester.pumpAndSettle();
    expect(find.byType(IssuesPopover), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => c.read(editorProvider.notifier).closeProject());
  });
}
