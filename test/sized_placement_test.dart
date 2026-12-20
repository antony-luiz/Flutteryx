import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/placement.dart';
import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Lists, pull-to-refresh and fields dropped where nothing gives them a
/// size (a Row, a horizontal scroll) come with one: the app would break, and
/// the installed editor's preview (no Flutter checks) could stop responding.
void main() {
  for (final where in ['Row', 'horizontal scroll', 'Column']) {
    for (final type in ['RefreshIndicator', 'ListView', 'TextField']) {
      testWidgets('$type dropped in a $where: sized, drawn without errors, deleted clean', (
        tester,
      ) async {
        late ProviderContainer c;
        late EditorController ctrl;
        await tester.runAsync(() async {
          c = ProviderContainer(
            overrides: [
              appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('sp').path),
              sdkProvider.overrideWith((ref) async => null),
            ],
          );
          ctrl = c.read(editorProvider.notifier);
          await ctrl.openProject(copyFixture('nav_app').path);
        });
        ctrl.openClass('HomePage');
        Iterable<LoomNode> nodes() => c.read(editorProvider).current!.root!.descendants;
        String home() {
          final s = c.read(editorProvider);
          return s.buffers[s.current!.file]!;
        }

        ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
        final before = home();
        if (where == 'Row') ctrl.insertSmart('Row(children: [])');
        if (where == 'horizontal scroll') {
          ctrl.insertSmart(
            'SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: []))',
          );
        }
        final parent = where == 'Column'
            ? nodes().firstWhere((n) => n.type == 'Column')
            : nodes().lastWhere((n) => n.type == 'Row');
        final withParent = home();
        ctrl.insertAt(DropTarget(parent.id, 'children'), specFor(type)!.template);
        expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
        // The new widget itself stays selected.
        expect(c.read(editorProvider).selected?.type, type);

        final s = c.read(editorProvider);
        await tester.pumpWidget(
          MaterialApp(
            home: const Interpreter().build(
              s.current!.root!,
              PreviewScope(classes: s.classes, registry: MarkerRegistry(), theme: ThemeData()),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: home());

        // Deleted: its box goes with it.
        ctrl.select(c.read(editorProvider).selected!.id);
        ctrl.removeSelected();
        expect(home(), isNot(contains('$type(')));
        expect(home(), isNot(contains('SizedBox(width: 300')));
        expect(home(), isNot(contains('height: 200')));
        expect(home(), isNot(contains('Expanded(')));
        expect(before, isNot(contains('$type(')));
        expect(withParent, isNotEmpty);
        await tester.runAsync(ctrl.closeProject);
        c.dispose();
      });
    }
  }

  testWidgets('moving a list with no size into a Row is refused', (tester) async {
    late ProviderContainer c;
    late EditorController ctrl;
    await tester.runAsync(() async {
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('sp').path),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      ctrl = c.read(editorProvider.notifier);
      await ctrl.openProject(copyFixture('nav_app').path);
    });
    ctrl.openClass('HomePage');
    Iterable<LoomNode> nodes() => c.read(editorProvider).current!.root!.descendants;
    final col = nodes().firstWhere((n) => n.type == 'Column');
    ctrl.select(col.id);
    ctrl.insertSmart("ListView(shrinkWrap: true, children: [Text('a')])");
    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart('Row(children: [])');
    final row = nodes().lastWhere((n) => n.type == 'Row');
    final list = nodes().firstWhere((n) => n.type == 'ListView');
    final before = c.read(editorProvider).buffers[c.read(editorProvider).current!.file];
    ctrl.moveTo(list.id, DropTarget(row.id, 'children'));
    expect(c.read(editorProvider).buffers[c.read(editorProvider).current!.file], before);
    await tester.runAsync(ctrl.closeProject);
    c.dispose();
  });

  // A height-only box with a pull-to-refresh list, straight in a Row (how it
  // ended up in a real page): the installed editor froze on hover.
  const badRow =
      "Row(children: [Text('Painel'), SizedBox(height: 200, child: RefreshIndicator("
      "onRefresh: () async {}, child: ListView(padding: EdgeInsets.zero, children: const "
      "[ListTile(title: Text('Item'))])))])";

  testWidgets('a list with no width in a Row: listed in Erros, drawn boxed, deletable', (
    tester,
  ) async {
    late ProviderContainer c;
    late EditorController ctrl;
    await tester.runAsync(() async {
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('sp').path),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      ctrl = c.read(editorProvider.notifier);
      await ctrl.openProject(copyFixture('nav_app').path);
    });
    ctrl.openClass('HomePage');
    Iterable<LoomNode> nodes() => c.read(editorProvider).current!.root!.descendants;
    String home() {
      final s = c.read(editorProvider);
      return s.buffers[s.current!.file]!;
    }

    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart('Row(children: [])');
    final clean = home();
    expect(ctrl.layoutProblems, isEmpty);
    // Written by hand (or by an older version): the editor doesn't fix it.
    ctrl.apply('x', (e) => EditResult(e.source.replaceFirst('Row(children: [])', badRow)));
    expect(home(), contains('SizedBox(height: 200, child: RefreshIndicator('));
    final probs = ctrl.layoutProblems;
    expect(probs, hasLength(1));
    expect(probs.single.severity, 'error');
    expect(probs.single.message, contains('largura'));
    expect(ctrl.syntaxProblems, contains(probs.single));
    final list = nodes().firstWhere((n) => n.type == 'ListView');
    expect(home().substring(probs.single.offset!), startsWith('ListView('));
    expect(unboundedLayoutOf(list)?.opener.type, 'Row');

    // Drawn in a fixed size instead of an endless layout (and no exception).
    final s = c.read(editorProvider);
    await tester.pumpWidget(
      MaterialApp(
        home: const Interpreter().build(
          s.current!.root!,
          PreviewScope(classes: s.classes, registry: MarkerRegistry(), theme: ThemeData()),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ListView)).width, lessThanOrEqualTo(300));
    // Hovering it is just a hit test now.
    final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: tester.getCenter(find.byType(ListView)));
    await g.moveBy(const Offset(5, 5));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await g.removePointer();

    // Deleting the pull-to-refresh takes its box with it; the error goes.
    ctrl.select(nodes().firstWhere((n) => n.type == 'RefreshIndicator').id);
    ctrl.removeSelected();
    expect(home(), isNot(contains('RefreshIndicator(')));
    expect(home(), isNot(contains('height: 200')));
    expect(ctrl.layoutProblems, isEmpty);
    expect(clean, isNot(contains('RefreshIndicator(')));
    await tester.runAsync(ctrl.closeProject);
    c.dispose();
  });

  testWidgets('moving a height-only box with a list inside into a Row is refused', (tester) async {
    late ProviderContainer c;
    late EditorController ctrl;
    await tester.runAsync(() async {
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('sp').path),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      ctrl = c.read(editorProvider.notifier);
      await ctrl.openProject(copyFixture('nav_app').path);
    });
    ctrl.openClass('HomePage');
    Iterable<LoomNode> nodes() => c.read(editorProvider).current!.root!.descendants;
    String home() {
      final s = c.read(editorProvider);
      return s.buffers[s.current!.file]!;
    }

    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart('Row(children: [])');
    // In the Column it comes in a box with a height: fine there.
    ctrl.insertAt(
      DropTarget(nodes().firstWhere((n) => n.type == 'Column').id, 'children'),
      specFor('RefreshIndicator')!.template,
    );
    expect(ctrl.layoutProblems, isEmpty);
    final box = nodes().firstWhere(
      (n) => n.type == 'SizedBox' && n.children.any((x) => x.type == 'RefreshIndicator'),
    );
    final row = nodes().lastWhere((n) => n.type == 'Row');
    final before = home();
    ctrl.moveTo(box.id, DropTarget(row.id, 'children'));
    expect(home(), before);
    expect(ctrl.layoutProblems, isEmpty);
    // With a width it can go.
    ctrl.select(box.id);
    ctrl.setProp(box.id, 'width', '240');
    final sized = nodes().firstWhere(
      (n) => n.type == 'SizedBox' && n.children.any((x) => x.type == 'RefreshIndicator'),
    );
    ctrl.moveTo(sized.id, DropTarget(nodes().lastWhere((n) => n.type == 'Row').id, 'children'));
    expect(home(), isNot(before));
    expect(ctrl.layoutProblems, isEmpty);
    await tester.runAsync(ctrl.closeProject);
    c.dispose();
  });
}
