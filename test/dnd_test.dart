import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/preview/node_marker.dart';
import 'package:flutterloom/features/canvas/canvas_view.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/command_palette.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/palette/palette_panel.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/tree/tree_panel.dart';

import 'core/fixture_utils.dart';

/// Drag and drop in the tree and from the palette onto the canvas.
void main() {
  late Directory project;
  late Directory appData;
  late ProviderContainer container;

  Future<void> open(WidgetTester tester, {String fixture = 'nav_app'}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    project = copyFixture(fixture);
    appData = Directory.systemTemp.createTempSync('loom_dnd_');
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
    // A project opens in Páginas; these tests work in the Árvore.
    await tester.tap(find.byTooltip('Árvore'));
    await tester.pumpAndSettle();
  }

  Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
    final g = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(0, 12));
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveTo(to - const Offset(0, 4));
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveTo(to);
    await tester.pump(const Duration(milliseconds: 50));
    await g.up();
    await tester.pump(const Duration(milliseconds: 100));
  }

  List<String> columnTypes() => container
      .read(editorProvider)
      .currentFile!
      .findNode('HomePage/body/child')!
      .slot('children')!
      .children
      .map((n) => n.type)
      .toList();

  testWidgets('tree: drag a row above another one', (tester) async {
    await open(tester);
    final tree = find.byType(TreePanel);
    final source = find.descendant(of: tree, matching: find.text('OutlinedButton'));
    final target = find.descendant(of: tree, matching: find.textContaining('Bem-vindo'));
    final targetRect = tester.getRect(target);
    await drag(tester, tester.getCenter(source), Offset(targetRect.center.dx, targetRect.top + 2));
    expect(columnTypes().first, 'OutlinedButton');
    expect(container.read(editorProvider).selected!.type, 'OutlinedButton');
    await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
  });

  testWidgets('palette: drop a Text after the Container on the canvas', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Adicionar'));
    await tester.pumpAndSettle();
    final tile = find.descendant(of: find.byType(PalettePanel), matching: find.text('Texto'));
    final marker = find.byWidgetPredicate(
      (w) => w is NodeMarker && w.nodeId == 'HomePage/body/child/children.2',
    );
    final rect = tester.getRect(marker.first);
    await drag(tester, tester.getCenter(tile), Offset(rect.center.dx, rect.bottom - 3));
    expect(columnTypes(), [
      'Text',
      'SizedBox',
      'Container',
      'Text',
      'SizedBox',
      'ElevatedButton',
      'OutlinedButton',
    ]);
    await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
  });

  testWidgets('canvas: drag a widget already on the screen to another place', (tester) async {
    await open(tester);
    Rect rectOf(String id) =>
        tester.getRect(find.byWidgetPredicate((w) => w is NodeMarker && w.nodeId == id).first);
    // The OutlinedButton (last child) goes above the first Text.
    final button = rectOf('HomePage/body/child/children.5');
    final firstText = rectOf('HomePage/body/child/children.0');
    await drag(tester, button.center, Offset(firstText.center.dx, firstText.top + 2));
    expect(columnTypes(), [
      'OutlinedButton',
      'Text',
      'SizedBox',
      'Container',
      'SizedBox',
      'ElevatedButton',
    ]);
    expect(container.read(editorProvider).selected!.type, 'OutlinedButton');
    // A plain click (no movement) only selects.
    final before = columnTypes();
    await tester.tap(
      find
          .byWidgetPredicate((w) => w is NodeMarker && w.nodeId == 'HomePage/body/child/children.3')
          .first,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(columnTypes(), before);

    // Select the Container, then drag it by the icon inside: the Container
    // (not the icon) moves, to the end of the column.
    const box = 'HomePage/body/child/children.3';
    container.read(editorProvider.notifier).select(box);
    await tester.pump();
    final icon = rectOf('$box/child/child');
    final last = rectOf('HomePage/body/child/children.5');
    await drag(tester, icon.center, Offset(last.center.dx, last.bottom - 2));
    expect(columnTypes(), [
      'OutlinedButton',
      'Text',
      'SizedBox',
      'SizedBox',
      'ElevatedButton',
      'Container',
    ]);
    await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
  });

  testWidgets('canvas: drag the side handles to resize (only widgets with width/height)', (
    tester,
  ) async {
    await open(tester);
    final ctrl = container.read(editorProvider.notifier);
    Rect rectOf(String id) =>
        tester.getRect(find.byWidgetPredicate((w) => w is NodeMarker && w.nodeId == id).first);
    Future<void> pull(Offset from, Offset by) async {
      final g = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 50));
      await g.moveBy(by / 2);
      await tester.pump(const Duration(milliseconds: 50));
      await g.moveBy(by / 2);
      await tester.pump(const Duration(milliseconds: 50));
      await g.up();
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Container: its own width / height.
    const box = 'HomePage/body/child/children.2';
    ctrl.select(box);
    await tester.pump();
    var r = rectOf(box);
    final (right, _) = resizeHandles(r);
    await pull(right.center, const Offset(40, 0));
    String? prop(String id, String k) =>
        container.read(editorProvider).currentFile!.findNode(id)!.props[k]?.source;
    final w = double.parse(prop(box, 'width')!);
    r = rectOf(box);
    final (_, bottom) = resizeHandles(r);
    await pull(bottom.center, const Offset(0, 30));
    final h = double.parse(prop(box, 'height')!);
    expect(w, greaterThan(0));
    expect(h, greaterThan(0));
    expect(container.read(editorProvider).selected!.type, 'Container');

    // A Text has no width/height: no handles, dragging there does nothing.
    const text = 'HomePage/body/child/children.0';
    ctrl.select(text);
    await tester.pump();
    final before = container.read(editorProvider).buffers.values.join();
    final (tRight, _) = resizeHandles(rectOf(text));
    await pull(tRight.center, const Offset(30, 0));
    expect(container.read(editorProvider).buffers.values.join(), before);
    expect(resizeAxes(container.read(editorProvider).selected), (width: false, height: false));
    await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
  });

  testWidgets('canvas: wheel over a scrolling page scrolls it; Ctrl + wheel zooms', (tester) async {
    await open(tester, fixture: 'messy_app');
    // A short device so the page has something to scroll.
    container.read(canvasProvider.notifier).setCustomSize(const Size(390, 400));
    await tester.pumpAndSettle();
    final box = find.byWidgetPredicate(
      (w) => w is NodeMarker && w.nodeId == 'DashboardPage/body/child/children.7',
    );
    final before = tester.getRect(box.first);
    final cs = container.read(canvasProvider);
    final body = find.byWidgetPredicate((w) => w is NodeMarker && w.nodeId == 'DashboardPage/body');
    final at = tester.getCenter(body.first);
    tester.binding.handlePointerEvent(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, 200)),
    );
    await tester.pump();
    final after = tester.getRect(box.first);
    expect(after.top, lessThan(before.top));
    // The canvas itself did not pan or zoom.
    expect(container.read(canvasProvider).offset, cs.offset);
    expect(container.read(canvasProvider).zoom, cs.zoom);
    // Ctrl + wheel zooms even over the page.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    tester.binding.handlePointerEvent(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, -100)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(container.read(canvasProvider).zoom, greaterThan(cs.zoom));
    // Outside the device the wheel zooms too.
    final zoom = container.read(canvasProvider).zoom;
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: tester.getRect(body.first).centerLeft - const Offset(20, 0),
        scrollDelta: const Offset(0, -100),
      ),
    );
    await tester.pump();
    expect(container.read(canvasProvider).zoom, greaterThan(zoom));
    await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
  });

  testWidgets('canvas: Personalizado frame is resized by dragging its edges', (tester) async {
    await open(tester);
    final cv = container.read(canvasProvider.notifier);
    expect(find.byKey(const ValueKey('frame-handle-right')), findsNothing);
    // Picking Personalizado starts from the size on screen, no dialog.
    final phone = container.read(canvasProvider).size;
    cv.setDevice(DeviceKind.custom);
    await tester.pumpAndSettle();
    expect(container.read(canvasProvider).size, phone);
    final selected = container.read(editorProvider).selectedId;
    Future<void> drag(String key, Offset by) async {
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(ValueKey('frame-handle-$key'))),
      );
      for (var i = 0; i < 5; i++) {
        await g.moveBy(by / 5);
        await tester.pump();
      }
      await g.up();
      await tester.pump();
    }

    final zoom = container.read(canvasProvider).zoom;
    await drag('right', const Offset(60, 0));
    var s = container.read(canvasProvider).size;
    expect(s.width, greaterThan(phone.width + 30 / zoom));
    expect(s.height, phone.height);
    await drag('bottom', const Offset(0, -40));
    s = container.read(canvasProvider).size;
    expect(s.height, lessThan(phone.height));
    final before = s;
    await drag('corner', const Offset(-30, -30));
    s = container.read(canvasProvider).size;
    expect(s.width, lessThan(before.width));
    expect(s.height, lessThan(before.height));
    // Dragging a handle doesn't select or move widgets.
    expect(container.read(editorProvider).selectedId, selected);
    expect(tester.takeException(), isNull);
    cv.setDevice(DeviceKind.phone);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('frame-handle-right')), findsNothing);
    await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
  });

  testWidgets('canvas: dragging outside the device pans the view', (tester) async {
    await open(tester);
    final page = find.byWidgetPredicate((w) => w is NodeMarker && w.nodeId == 'HomePage');
    final device = tester.getRect(page.first);
    final before = container.read(canvasProvider).offset;
    // Just left of the device, on the dotted background.
    expect(device.left, greaterThan(30));
    final from = Offset(device.left - 20, device.center.dy);
    final g = await tester.startGesture(from);
    await g.moveBy(const Offset(30, -20));
    await g.moveBy(const Offset(30, -20));
    await g.up();
    await tester.pump();
    expect(container.read(canvasProvider).offset, before + const Offset(60, -40));
    await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
  });

  testWidgets('actions: flow editor saves blocks; Salvar only when changed', (tester) async {
    await open(tester);
    final ctrl = container.read(editorProvider.notifier);
    ctrl.select('HomePage/body/child/children.2'); // Container
    await tester.pumpAndSettle();
    // Actions are their own inspector category.
    await tester.tap(find.byTooltip('Ações'));
    await tester.pumpAndSettle();
    // The properties list builds lazily: scroll down to the Actions section.
    await tester.scrollUntilVisible(
      find.text('+ Adicionar ação'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('properties-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Adicionar ação'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ao clicar').last);
    await tester.pumpAndSettle();
    expect(find.text('Editor de fluxo de ações'), findsOneWidget);
    expect(find.byKey(const ValueKey('flow-save')), findsNothing);
    await tester.tap(find.byTooltip('Inserir bloco').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voltar').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('flow-save')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('flow-save')));
    await tester.pumpAndSettle();
    expect(
      container
          .read(editorProvider)
          .buffers
          .values
          .any((t) => t.contains('Navigator.pop(context)')),
      isTrue,
    );
    expect(find.byKey(const ValueKey('flow-save')), findsNothing);
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('Editor de fluxo de ações'), findsNothing);
    await tester.runAsync(() => ctrl.closeProject());
  });

  testWidgets('command palette: search bar opens it, typing filters, Enter runs', (tester) async {
    await open(tester);
    final ctrl = container.read(editorProvider.notifier);
    await tester.tap(find.byType(PaletteSearchBar));
    await tester.pumpAndSettle();
    expect(find.text('Buscar comandos, páginas, widgets e configurações'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'ir banco');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    // Banco de dados lives inside Configurações do app.
    expect(container.read(editorProvider).view, EditorView.appSettings);

    // Ctrl+K, then a page by name without accents.
    ctrl.setView(EditorView.build);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'pagina details');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).currentClass, 'DetailsPage');
    await tester.runAsync(() => ctrl.closeProject());
  });
}
