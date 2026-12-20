import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/properties/wrapper_sections.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Widgets merged in Adicionar (one entry, its look switched in "Tipo") and
/// the options every widget has in "Mais opções" (hidden wrappers): set,
/// changed, removed, and gone with the widget. Analyze clean at the end.
void main() {
  test('Adicionar offers one of each kind and none of the replaced ones', () {
    final names = paletteSpecs.map((s) => s.name).toSet();
    for (final group in widgetKindGroups) {
      expect(names, contains(group.first.$1));
      for (final other in group.skip(1)) {
        expect(names, isNot(contains(other.$1)));
      }
    }
    for (final gone in [
      'GestureDetector',
      'InkWell',
      'Center',
      'Align',
      'ClipRRect',
      'Tooltip',
      'MouseRegion',
      'FittedBox',
      'AspectRatio',
      'Positioned',
      'Scaffold',
      'Placeholder',
      'PageView',
      'Transform.rotate',
      'Transform.scale',
      'InteractiveViewer',
      'BottomNavigationBar',
      'RichText',
      'AppEmptyState',
      'ListTile',
      'SingleChildScrollView',
      'AppRatingBar',
    ]) {
      expect(names, isNot(contains(gone)), reason: gone);
    }
  });

  test('kinds switch keeping what both take; options set and removed', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('wk').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    Iterable<LoomNode> nodes() => c.read(editorProvider).current!.root!.descendants;
    LoomNode first(String t) => nodes().firstWhere((n) => n.type == t);
    String home() {
      final s = c.read(editorProvider);
      return s.buffers[s.current!.file]!;
    }

    // Compared without spaces and line breaks (the editor formats the file).
    String flat(String x) => x.replaceAll(RegExp(r'\s+'), '');
    bool has(String x) => flat(home()).contains(flat(x));
    void yes(String x) => expect(has(x), isTrue, reason: x);
    void no(String x) => expect(has(x), isFalse, reason: x);
    bool errors() => c.read(editorProvider).parsed.values.any((f) => f.hasErrors);
    void add(String code) {
      ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
      ctrl.insertSmart(code);
    }

    // Divider ↔ VerticalDivider: the height becomes the width.
    add('Divider(height: 24, thickness: 2, color: Colors.red)');
    ctrl.swapWidgetType(first('Divider').id, 'VerticalDivider');
    expect(errors(), isFalse);
    expect(
      has('VerticalDivider(width: 24, thickness: 2, color: Colors.red)'),
      isTrue,
      reason: 'VerticalDivider(width: 24, thickness: 2, color: Colors.red)',
    );
    ctrl.swapWidgetType(first('VerticalDivider').id, 'Divider');
    expect(
      has('Divider(height: 24, thickness: 2, color: Colors.red)'),
      isTrue,
      reason: 'Divider(height: 24, thickness: 2, color: Colors.red)',
    );

    // Text ↔ SelectableText keep the text and its style.
    add("Text('Olá', style: TextStyle(fontSize: 20), overflow: TextOverflow.ellipsis)");
    final t = nodes().lastWhere((n) => n.type == 'Text');
    ctrl.swapWidgetType(t.id, 'SelectableText');
    yes("SelectableText('Olá', style: TextStyle(fontSize: 20))");

    // Checkbox gets its text beside it.
    add('Checkbox(value: false, onChanged: (v) {})');
    ctrl.swapWidgetType(first('Checkbox').id, 'CheckboxListTile');
    expect(errors(), isFalse);
    // (the box keeps the page value it was tied to on insert)
    yes("CheckboxListTile(");
    yes("title: const Text(");

    // Progress circle ↔ bar.
    add('CircularProgressIndicator(color: Colors.blue)');
    ctrl.swapWidgetType(first('CircularProgressIndicator').id, 'LinearProgressIndicator');
    expect(
      has('LinearProgressIndicator(color: Colors.blue)'),
      isTrue,
      reason: 'LinearProgressIndicator(color: Colors.blue)',
    );

    // "Mais opções": a tip and a cursor around the text, hidden in the tree.
    final txt = nodes().firstWhere((n) => n.type == 'SelectableText');
    ctrl.setWrapperArgs(txt.id, WrapperKind.tooltip, 'Tooltip', {'message': "'Ajuda'"});
    var sel = nodes().firstWhere((n) => n.type == 'SelectableText');
    ctrl.setWrapperArgs(sel.id, WrapperKind.cursor, 'MouseRegion', {
      'cursor': 'SystemMouseCursors.click',
    });
    expect(errors(), isFalse);
    yes("Tooltip(message: 'Ajuda'");
    yes('MouseRegion(cursor: SystemMouseCursors.click');
    sel = nodes().firstWhere((n) => n.type == 'SelectableText');
    expect(wrapperOf(sel, WrapperKind.tooltip), isNotNull);
    expect(wrapperOf(sel, WrapperKind.cursor), isNotNull);
    // Changed, then removed by emptying it.
    ctrl.setWrapperArgs(sel.id, WrapperKind.tooltip, 'Tooltip', {'message': "'Outra'"});
    yes("Tooltip(message: 'Outra'");
    sel = nodes().firstWhere((n) => n.type == 'SelectableText');
    ctrl.setWrapperArgs(sel.id, WrapperKind.tooltip, 'Tooltip', {'message': null});
    no('Tooltip(');

    // An image with rounded corners and a proportion; a text that shrinks.
    add("Image.network('https://picsum.photos/200', fit: BoxFit.cover)");
    var img = first('Image.network');
    ctrl.setWrapperArgs(img.id, WrapperKind.imageRadius, 'ClipRRect', {
      'borderRadius': 'BorderRadius.circular(12)',
    });
    img = first('Image.network');
    ctrl.setWrapperArgs(img.id, WrapperKind.aspect, 'AspectRatio', {'aspectRatio': '1.78'});
    add("Text('Grande')");
    final big = nodes().lastWhere((n) => n.type == 'Text');
    ctrl.setWrapperArgs(big.id, WrapperKind.textFit, 'FittedBox', const {});
    expect(errors(), isFalse);
    yes('ClipRRect(borderRadius: BorderRadius.circular(12)');
    yes('AspectRatio(aspectRatio: 1.78');
    yes('FittedBox(');

    // A widget in a Stack gets its position.
    add("Stack(children: [Text('No canto')])");
    final inStack = nodes().firstWhere((n) => n.type == 'Text' && n.parent?.type == 'Stack');
    ctrl.setWrapperArgs(inStack.id, WrapperKind.positioned, 'Positioned', {
      'top': '8',
      'right': '8',
    });
    expect(errors(), isFalse);
    yes('Positioned(top: 8, right: 8');

    // Rotate, zoom and pinch-to-zoom, on the image (hidden in the tree).
    img = first('Image.network');
    ctrl.setWrapperArgs(img.id, WrapperKind.rotate, 'Transform.rotate', {'angle': '0.5236'});
    img = first('Image.network');
    ctrl.setWrapperArgs(img.id, WrapperKind.scale, 'Transform.scale', {'scale': '1.2'});
    img = first('Image.network');
    ctrl.setWrapperArgs(img.id, WrapperKind.zoom, 'InteractiveViewer', const {
      'minScale': '1',
      'maxScale': '4',
    });
    expect(errors(), isFalse);
    yes('Transform.rotate(angle: 0.5236');
    yes('Transform.scale(scale: 1.2');
    yes('InteractiveViewer(minScale: 1, maxScale: 4');
    img = first('Image.network');
    for (final k in [WrapperKind.rotate, WrapperKind.scale, WrapperKind.zoom]) {
      expect(wrapperOf(img, k), isNotNull, reason: '$k');
    }
    expect(nodes().where((n) => n.type.startsWith('Transform.')).every(isHiddenWrapper), isTrue);
    // Turned off: only that one goes.
    ctrl.removeWrapper(img.id, WrapperKind.zoom);
    no('InteractiveViewer(');
    yes('Transform.scale(scale: 1.2');

    // Deleted: the hidden wrappers go with the widget.
    for (final type in ['Image.network', 'SelectableText']) {
      ctrl.select(first(type).id);
      ctrl.removeSelected();
    }
    ctrl.select(nodes().firstWhere((n) => n.type == 'Text' && n.source.contains('Grande')).id);
    ctrl.removeSelected();
    ctrl.select(nodes().firstWhere((n) => n.type == 'Text' && n.source.contains('No canto')).id);
    ctrl.removeSelected();
    expect(errors(), isFalse);
    for (final gone in [
      'ClipRRect',
      'AspectRatio',
      'FittedBox',
      'MouseRegion',
      'Positioned',
      'Transform.',
      'InteractiveViewer',
    ]) {
      expect(has('$gone('), isFalse, reason: '$gone ${home()}');
    }

    expect(await ctrl.save(), isTrue);
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-pub', 'lib'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}');
    await ctrl.closeProject();
    c.dispose();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
