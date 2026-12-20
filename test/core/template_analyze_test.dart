@Tags(['cli'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/project_templates.dart';

import 'fixture_utils.dart';
import 'project_templates_test.dart' show templateFromDisk;

/// Every template, written into a fresh project, compiles with no issues
/// (needs the Flutter SDK on PATH).
void main() {
  for (final t in projectTemplates) {
    test('template ${t.id} compiles', () async {
      final project = copyFixture('counter_app');
      await writeTemplate(project.path, 'counter_app', templateFromDisk(t.id));
      final r = await Process.run(
        'flutter',
        ['analyze', '--no-fatal-infos', '--no-fatal-warnings'],
        workingDirectory: project.path,
        runInShell: true,
      );
      expect(r.exitCode, 0, reason: '${r.stdout}');
      expect('${r.stdout}', contains('No issues found'));
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}
