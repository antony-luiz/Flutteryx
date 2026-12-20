import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/app/ui_kit.dart';
import 'package:flutterloom/features/canvas/canvas_view.dart';
import 'package:flutterloom/features/editor/pages_panel.dart';
import 'package:flutterloom/features/editor/title_bar.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/editor/widgets.dart' show InspectorTab;
import 'package:flutterloom/features/palette/palette_panel.dart';
import 'package:flutterloom/features/properties/properties_panel.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/tree/tree_panel.dart';

import 'core/fixture_utils.dart';

/// The Construir panel and the inspector follow DESIGN.md › Side panels.
void main() {
  late ProviderContainer container;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final appData = Directory.systemTemp.createTempSync('loom_panels_');
    container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildLoomTheme(), home: const EditorPage()),
      ),
    );
    await tester.runAsync(() => container.read(editorProvider.notifier).openProject(project.path));
    await tester.pumpAndSettle();
  }

  testWidgets('a project opens with Páginas in front, also the next one', (tester) async {
    await open(tester);
    expect(find.byType(PagesPanel), findsOneWidget);
    expect(find.byType(TreePanel), findsNothing);

    // Go to the Árvore, then open another project: Páginas again.
    await tester.tap(find.byTooltip('Árvore'));
    await tester.pumpAndSettle();
    expect(find.byType(TreePanel), findsOneWidget);
    final other = copyFixture('nav_app');
    await tester.runAsync(() => container.read(editorProvider.notifier).openProject(other.path));
    await tester.pumpAndSettle();
    expect(find.byType(PagesPanel), findsOneWidget);
    expect(find.byType(TreePanel), findsNothing);
  });

  testWidgets('the + opens the widget picker in place of the tree; Esc closes it', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Árvore'));
    await tester.pumpAndSettle();
    expect(find.byType(TreePanel), findsOneWidget);
    expect(find.byType(PalettePanel), findsNothing);
    // No "Adicionar" tab any more: it is the toolbar's filled +.
    expect(find.text('Adicionar'), findsNothing);

    await tester.tap(find.byTooltip('Adicionar'));
    await tester.pumpAndSettle();
    expect(find.byType(PalettePanel), findsOneWidget);
    expect(find.byType(TreePanel), findsNothing);

    // Esc from inside the picker goes back to the tree.
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TreePanel), findsOneWidget);

    // The command palette's "Adicionar › Widget" opens it too.
    container.read(editorProvider.notifier).openWidgetPicker.value++;
    await tester.pumpAndSettle();
    expect(find.byType(PalettePanel), findsOneWidget);
    await tester.tap(find.byTooltip('Fechar (Esc)'));
    await tester.pumpAndSettle();
    expect(find.byType(TreePanel), findsOneWidget);

    // A widget clicked in the picker goes in and the picker closes.
    container.read(editorProvider.notifier).select('HomePage/body/child');
    await tester.tap(find.byTooltip('Adicionar'));
    await tester.pumpAndSettle();
    final before = container.read(editorProvider).buffers;
    await tester.tap(
      find.descendant(of: find.byType(PalettePanel), matching: find.text('Texto')).first,
    );
    await tester.pumpAndSettle();
    expect(identical(container.read(editorProvider).buffers, before), isFalse);
    expect(find.byType(PalettePanel), findsNothing);
    expect(find.byType(TreePanel), findsOneWidget);
    // (the edit's save / analysis timers)
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('search opens from the toolbar and a spacer is a thin row', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Árvore'));
    await tester.pumpAndSettle();
    expect(find.text('Pesquisar na árvore'), findsNothing);
    await tester.tap(find.byTooltip('Pesquisar na árvore'));
    await tester.pumpAndSettle();
    expect(find.text('Pesquisar na árvore'), findsOneWidget);

    // `const SizedBox(height: 12)` in the Column is a spacer: its size, no name.
    final root = container.read(editorProvider).current!.root!;
    final gap = root.descendants.firstWhere((n) => n.type == 'SizedBox');
    expect(spacerSize(gap), '12');
    expect(find.byTooltip('Espaço de 12'), findsWidgets);
  });

  testWidgets('the inspector shows one category; empty ones are not offered', (tester) async {
    await open(tester);
    final ctrl = container.read(editorProvider.notifier);
    ctrl.select('HomePage/body/child/children.2'); // Container
    await tester.pumpAndSettle();
    // Estilo first: the Container's look; Ações is another category.
    expect(container.read(inspectorTabProvider), InspectorTab.style);
    expect(find.text('+ Adicionar ação'), findsNothing);
    await tester.tap(find.byTooltip('Ações'));
    await tester.pumpAndSettle();
    expect(find.text('+ Adicionar ação'), findsOneWidget);
    // The page itself has no click actions: Ações goes, another one shows.
    final root = container.read(editorProvider).current!.root!;
    ctrl.select(root.id);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Ações'), findsOneWidget); // Ao carregar, atalhos
    ctrl.select('HomePage/body/child/children.0'); // Text
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Avançado'));
    await tester.pumpAndSettle();
    expect(find.text('Nome do widget'), findsWidgets);
    expect(container.read(inspectorTabProvider), InspectorTab.advanced);
  });

  testWidgets('a double click on a page in Páginas opens its Árvore', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Páginas'));
    await tester.pumpAndSettle();
    expect(find.byType(PagesPanel), findsOneWidget);
    expect(find.byType(TreePanel), findsNothing);

    // One click opens the page and stays in Páginas.
    final row = find.descendant(of: find.byType(PagesPanel), matching: find.text('SettingsPage'));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).currentClass, 'SettingsPage');
    expect(find.byType(PagesPanel), findsOneWidget);

    // A double click on another row shows the tree of that page (the first
    // click of it is on a new row, so it can't pair with the one above).
    // The panel's clock is frozen so the gap between the clicks is 80 ms
    // however long the machine takes to open the page.
    var clock = DateTime(2026);
    PagesPanel.now = () => clock;
    addTearDown(() => PagesPanel.now = DateTime.now);
    final home = find.descendant(of: find.byType(PagesPanel), matching: find.text('HomePage'));
    await tester.tap(home);
    await tester.pump(const Duration(milliseconds: 80));
    clock = clock.add(const Duration(milliseconds: 80));
    await tester.tap(home);
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).currentClass, 'HomePage');
    expect(find.byType(TreePanel), findsOneWidget);
    expect(find.byType(PagesPanel), findsNothing);
  });

  testWidgets('picking a widget on the canvas shows the Árvore', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Páginas'));
    await tester.pumpAndSettle();
    expect(find.byType(TreePanel), findsNothing);

    // Click a Text of the page on the canvas.
    final text = find.descendant(of: find.byType(CanvasView), matching: find.byType(Text));
    await tester.tap(text.first, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).selectedId, contains('/'));
    expect(find.byType(TreePanel), findsOneWidget);

    // With the widget picker open, a canvas pick keeps the picker.
    await tester.tap(find.byTooltip('Adicionar'));
    await tester.pumpAndSettle();
    expect(find.byType(PalettePanel), findsOneWidget);
    container.read(editorProvider.notifier).canvasPicked.value++;
    await tester.pumpAndSettle();
    expect(find.byType(PalettePanel), findsOneWidget);
  });

  testWidgets('the top bar logo is the grey mark that goes back to Projetos', (tester) async {
    await open(tester);
    final mark = find.byType(LoomMark);
    expect(mark, findsOneWidget);
    expect(
      find.ancestor(of: mark, matching: find.byTooltip('Voltar aos projetos')),
      findsOneWidget,
    );
    // No colored tile in the bar any more.
    expect(
      find.descendant(of: find.byType(LoomTitleBar), matching: find.byType(Image)),
      findsNothing,
    );
  });

  testWidgets('TabFade fades the new tab in and keeps the child state', (tester) async {
    Widget app(int tab) => MaterialApp(
      home: TabFade(tabKey: tab, child: const _Counter()),
    );
    await tester.pumpWidget(app(0));
    await tester.tap(find.byType(_Counter));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    FadeTransition fade() => tester.widget(
      find.descendant(of: find.byType(TabFade), matching: find.byType(FadeTransition)),
    );
    expect(fade().opacity.value, 1);

    await tester.pumpWidget(app(1));
    await tester.pump(LoomMotion.tab ~/ 4);
    expect(fade().opacity.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(fade().opacity.value, 1);
    // Same child element: the count survived the switch.
    expect(find.text('1'), findsOneWidget);
  });
}

class _Counter extends StatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  var n = 0;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => n++),
    child: Text('$n', textDirection: TextDirection.ltr),
  );
}
