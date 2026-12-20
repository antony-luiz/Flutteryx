import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/canvas/canvas_view.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// A component's root Container gets the canvas resize handles (like the
/// containers inside it); a page's Scaffold does not.
void main() {
  test('component root Container is resizable, page Scaffold is not', () async {
    final project = copyFixture('nav_app');
    final comp = File(p.join(project.path, 'lib/components/aviso_widget.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
import 'package:flutter/material.dart';

class AvisoWidget extends StatelessWidget {
  const AvisoWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 380,
      color: const Color(0xFF1B1B1B),
      child: const Text('Aguarde'),
    );
  }
}
''');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);

    ctrl.openClass('HomePage');
    final page = c.read(editorProvider).current!.root!;
    expect(page.type, 'Scaffold');
    expect(resizeAxes(page, page: true), (width: false, height: false));
    // Containers inside a page keep their handles.
    final body = page.descendants.firstWhere((n) => n.type == 'Container');
    expect(resizeAxes(body, page: true), (width: true, height: true));

    ctrl.openClass('AvisoWidget');
    final root = c.read(editorProvider).current!.root!;
    expect(root.type, 'Container');
    expect(c.read(editorProvider).current!.isPage, isFalse);
    expect(resizeAxes(root), (width: true, height: true));
    expect(resizeAxes(root, page: true), (width: false, height: false));
    // What dragging the handles writes.
    ctrl.setSize(root.id, width: 420);
    ctrl.setSize(c.read(editorProvider).current!.root!.id, height: 60);
    final src = c.read(editorProvider).buffers[p.normalize(comp.path)]!;
    expect(src, contains('width: 420'));
    expect(src, contains('height: 60'));

    await ctrl.closeProject();
    c.dispose();
  });
}
