import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// FlutterFlow writes a Column's spacing as `[...].divide(SizedBox(height: 24.0))`:
/// the panel shows that number and edits it.
void main() {
  test('spacing written with divide is read, changed and removed', () async {
    final project = copyFixture('nav_app');
    final file = File(p.join(project.path, 'lib/pages/home_page.dart'));
    file.writeAsStringSync(
      file.readAsStringSync().replaceFirst(
        '          ],\n        ),\n      ),\n    );',
        '          ].divide(SizedBox(height: 24.0)),\n        ),\n      ),\n    );',
      ),
    );
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    final path = p.normalize(file.path);
    String home() => c.read(editorProvider).buffers[path]!;
    LoomNode column() =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == 'Column');

    expect(ctrl.usesDivideSpacing(column().id), isTrue);
    expect(ctrl.divideSpacing(column().id), 24);
    ctrl.setDivideSpacing(column().id, 8);
    expect(home(), contains('.divide(SizedBox(height: 8.0))'));
    expect(ctrl.divideSpacing(column().id), 8);
    // 0 removes it; the list stays.
    ctrl.setDivideSpacing(column().id, 0);
    expect(home(), isNot(contains('.divide(')));
    expect(home(), contains("child: const Text('Configurações'),"));
    // A plain Flutter project without divide uses `spacing:`.
    expect(ctrl.usesDivideSpacing(column().id), isFalse);
    await ctrl.closeProject();
    c.dispose();
  });
}
