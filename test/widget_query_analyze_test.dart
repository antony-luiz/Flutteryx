@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/page_query.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Rule 1: a named widget with its own query, deleted, leaves the page
/// without analyzer issues (no query, no supabase import left behind).
void main() {
  test('deleting a widget with a query: flutter analyze clean', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    String container() => c
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'Container')
        .id;
    ctrl.setWidgetQuery(container(), const PageQuery(table: 'ordens', rowsVar: 'x', rowVar: 'y'));
    ctrl.setWidgetName(container(), 'cartao');
    ctrl.select(container());
    ctrl.removeSelected();
    final home = c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;
    expect(home, isNot(contains('app_loading_indicator')));
    expect(await ctrl.save(), isTrue);
    await ctrl.closeProject();
    c.dispose();
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-pub', 'lib/pages/home_page.dart'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect('${r.stdout}', contains('No issues found'));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
