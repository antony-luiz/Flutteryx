import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Files another tool (an AI) adds to lib/ show up without reopening the
/// project, including those written to a temporary file and renamed.
void main() {
  test('a custom action written by another tool appears live', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.customActions(), isEmpty);

    final dir = Directory(p.join(project.path, 'lib', 'custom_code', 'actions'))
      ..createSync(recursive: true);
    // Written to a temporary name, then renamed (as many tools save).
    final tmp = File(p.join(dir.path, 'coletar_log.dart.tmp'))
      ..writeAsStringSync('Future<String?> coletarLog() async => null;\n');
    tmp.renameSync(p.join(dir.path, 'coletar_log.dart'));
    // A plain write too.
    File(p.join(dir.path, 'outra.dart'))
        .writeAsStringSync('Future<void> outra(String x) async {}\n');

    for (var i = 0; i < 40 && ctrl.customActions().length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(ctrl.customActions().map((a) => a.name), containsAll(['coletarLog', 'outra']));
    await ctrl.closeProject();
    c.dispose();
  });

  test('a folder moved in brings its files', () {
    final dir = Directory.systemTemp.createTempSync('loom_watch_');
    File(p.join(dir.path, 'a.dart')).writeAsStringSync('');
    File(p.join(dir.path, 'b.txt')).writeAsStringSync('');
    final files = watchedDartFiles(FileSystemCreateEvent(dir.path, true));
    expect(files.map(p.basename), ['a.dart']);
    final moved = watchedDartFiles(
      FileSystemMoveEvent(p.join(dir.path, 'x.tmp'), false, p.join(dir.path, 'a.dart')),
    );
    expect(moved.map(p.basename), ['a.dart']);
  });
}
