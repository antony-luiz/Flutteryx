import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/debug/action_breakpoints.dart';
import 'package:flutterloom/features/debug/debug_controller.dart';
import 'package:flutterloom/features/debug/debug_views.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Breakpoints put on actions, without reading code (AGENTS.md rule 20).
void main() {
  testWidgets('the Pontos tab lists the page actions and marks them', (tester) async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_bp_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    c.read(editorProvider.notifier).openClass('HomePage');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: const Scaffold(body: BreakpointsView()),
        ),
      ),
    );
    await tester.pump();

    // Empty: one sentence and a button that opens the list.
    await tester.tap(find.text(tr('Adicionar ponto de parada')));
    await tester.pumpAndSettle();
    expect(find.text(tr('Onde o app deve parar?')), findsOneWidget);
    final dots = find.byType(BreakpointDot);
    expect(dots, findsNWidgets(2));

    // A click stops on the first statement of that button's onPressed.
    await tester.tap(dots.first);
    await tester.pump();
    final file = c.read(editorProvider).current!.file;
    final lines = File(file).readAsLinesSync();
    final first = lines.indexWhere((l) => l.contains('Navigator.push(')) + 1;
    expect(c.read(debugProvider).breakpointsOf(file), {first});
    // Again: taken out.
    await tester.tap(dots.first);
    await tester.pump();
    expect(c.read(debugProvider).breakpointsOf(file), isEmpty);
    await tester.tap(dots.last);
    await tester.tap(find.text(tr('Pronto')));
    await tester.pumpAndSettle();
    expect(c.read(debugProvider).breakpointsOf(file), hasLength(1));
    // The list of the tab shows it, with "+ Adicionar" still there.
    expect(find.textContaining('home_page.dart:'), findsOneWidget);
    expect(find.text('+ ${tr('Adicionar ponto de parada')}'), findsOneWidget);

    // Opened again: on "Marcados", with the counts in the tabs.
    await tester.tap(find.text('+ ${tr('Adicionar ponto de parada')}'));
    await tester.pumpAndSettle();
    expect(find.text('${tr('Marcados')} 1'), findsOneWidget);
    expect(find.text('${tr('Toques e cliques')} 2'), findsOneWidget);
    expect(find.byType(BreakpointDot), findsOneWidget);
    await tester.tap(find.text(tr('Tirar todos')));
    await tester.pump();
    expect(c.read(debugProvider).breakpointsOf(file), isEmpty);
    expect(
      find.text(tr('Nenhuma ação marcada. Clique na bolinha de uma ação nas outras abas.')),
      findsOneWidget,
    );
  });
}
