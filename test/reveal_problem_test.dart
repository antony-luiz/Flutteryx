import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/console/console_panel.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Clicking a problem opens it where it can be fixed without code: the page
/// with the widget selected (and the tree in front), or the action's flow.
void main() {
  late ProviderContainer c;
  late EditorController ctrl;
  late WidgetRef wref;
  late BuildContext ctx;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('rp').path),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      ctrl = c.read(editorProvider.notifier);
      await ctrl.openProject(copyFixture('nav_app').path);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                wref = ref;
                ctx = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
    c.dispose();
  }

  testWidgets('a problem in a widget selects it on its page, tree in front', (tester) async {
    await open(tester);
    ctrl.openClass('SettingsPage');
    ctrl.setView(EditorView.theme);
    final reveals = ctrl.revealInTree.value;
    // `'Bem-vindo ao Nav App'` inside the Text of HomePage.
    revealLocation(wref, 'lib/pages/home_page.dart', 19, column: 13, flowContext: ctx);
    final s = c.read(editorProvider);
    expect(s.view, EditorView.build);
    expect(s.currentClass, 'HomePage');
    expect(s.selected?.type, 'Text');
    expect(ctrl.revealInTree.value, reveals + 1);
    await tester.pump();
    expect(Navigator.of(ctx).canPop(), isFalse);
    await close(tester);
  });

  testWidgets('a problem inside an action opens its flow on that block', (tester) async {
    await open(tester);
    // `Navigator.push(` inside the onPressed of "Ver detalhes".
    revealLocation(wref, 'lib/pages/home_page.dart', 34, column: 17, flowContext: ctx);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.read(editorProvider).currentClass, 'HomePage');
    expect(c.read(editorProvider).selected?.type, 'ElevatedButton');
    // The Action Flow Editor is open over the editor.
    expect(Navigator.of(ctx).canPop(), isTrue);
    expect(tester.takeException(), isNull);
    Navigator.of(ctx).pop();
    await tester.pumpAndSettle();
    await close(tester);
  });

  testWidgets('a problem outside the widgets keeps the page open with a message', (tester) async {
    await open(tester);
    // `Widget build(BuildContext context) {` of HomePage.
    revealLocation(wref, 'lib/pages/home_page.dart', 10, column: 3, flowContext: ctx);
    await tester.pump();
    expect(c.read(editorProvider).currentClass, 'HomePage');
    expect(c.read(editorProvider).view, EditorView.build);
    expect(ctrl.lastMessage, contains('fora dos widgets'));
    await close(tester);
  });
}
