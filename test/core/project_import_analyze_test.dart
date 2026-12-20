@Tags(['cli'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/flutter_project.dart';
import 'package:flutterloom/core/project/project_import.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:path/path.dart' as p;

import 'fixture_utils.dart';

/// Imports [name] of fixture [from] into a copy of fixture [into] and runs
/// `flutter analyze` on the copy: the import must leave no errors.
Future<void> importAndAnalyze(
  String from,
  String name,
  String into, {
  Set<String> leaveOut = const {},
}) async {
  final srcRoot = fixturePath(from, '');
  final src = importSourceFrom(
    loadProjectSync(srcRoot),
    File(p.join(srcRoot, 'pubspec.yaml')).readAsStringSync(),
    designFile: const EditorState().isDesignFile,
  );
  final dir = copyFixture(into);
  try {
    final snap = loadProjectSync(dir.path);
    final lib = p.join(dir.path, 'lib');
    String rel(String f) => p.relative(f, from: lib).replaceAll(r'\', '/');
    final target = ImportTarget(
      packageName: snap.pubspec.name,
      ff: false,
      read: (r) {
        final f = File(p.join(lib, r));
        return f.existsSync() ? f.readAsStringSync() : null;
      },
      classFiles: {
        for (final f in snap.files.values)
          for (final c in f.classes) c.name: rel(f.path),
      },
      appStateVars: const {},
      dependencies: snap.pubspec.dependencies,
      assetExists: (r) => File(p.join(dir.path, r)).existsSync(),
    );
    final item = src.items.firstWhere((i) => i.name == name);
    final plan = planProjectImport(src: src, item: item, target: target, leaveOut: leaveOut);
    for (final e in plan.files.entries) {
      File(p.join(lib, e.key))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-fatal-infos', '--no-fatal-warnings', '--no-pub'],
      workingDirectory: dir.path,
      runInShell: true,
    );
    expect(r.exitCode, 0, reason: '${plan.files.keys}\n${r.stdout}\n${r.stderr}');
  } finally {
    for (var i = 0; i < 10; i++) {
      try {
        dir.deleteSync(recursive: true);
        break;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }
}

void main() {
  const timeout = Timeout(Duration(minutes: 4));

  test(
    'a page with the pages it opens',
    () => importAndAnalyze('nav_app', 'HomePage', 'messy_app'),
    timeout: timeout,
  );

  test(
    'a page without one of the pages it opens',
    () => importAndAnalyze('nav_app', 'HomePage', 'messy_app', leaveOut: {'SettingsPage'}),
    timeout: timeout,
  );

  test(
    'a page with its component',
    () => importAndAnalyze('messy_app', 'DashboardPage', 'nav_app'),
    timeout: timeout,
  );
}
