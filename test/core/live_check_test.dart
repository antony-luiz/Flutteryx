@Tags(['cli'])
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/code/lsp_controller.dart';
import 'package:flutterloom/features/console/console_model.dart';
import 'package:flutterloom/features/console/live_check.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'fixture_utils.dart';

/// The live check with the real Dart analysis server: an unsaved edit shows
/// its error in seconds, a change in one file shows the error in the file
/// that uses it, fixing clears them, the result matches `dart analyze lib`,
/// and with the switch off the old check runs.
void main() {
  test('errors while editing, across files, like dart analyze', () async {
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'lib', 'util_a.dart'))
        .writeAsStringSync('int dobro(int x) => x * 2;\n');
    File(p.join(project.path, 'lib', 'util_b.dart'))
        .writeAsStringSync("import 'util_a.dart';\n\nint quatro() => dobro(2);\n");
    final c = ProviderContainer(
      overrides: [appDataDirProvider.overrideWithValue(manualSaveAppData('loom_live_'))],
    );
    addTearDown(c.dispose);
    final sdk = await c.read(sdkProvider.future);
    expect(sdk, isNotNull);
    final pub = await Process.run(
      p.join(sdk!.root, 'bin', 'flutter.bat'),
      ['pub', 'get', '--offline'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect(pub.exitCode, 0, reason: '${pub.stdout}${pub.stderr}');
    final live = c.read(liveCheckProvider);
    final ctrl = c.read(editorProvider.notifier);
    final console = c.read(consoleProvider);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.liveCheckPending, isTrue);

    Future<bool> waitFor(bool Function() ok, {int seconds = 90}) async {
      for (var i = 0; i < seconds * 10; i++) {
        if (ok()) return true;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      return ok();
    }

    List<Problem> errorsIn(String name) => [
      for (final x in console.analyzerProblems)
        if (x.severity == 'error' && p.basename(x.file) == name) x,
    ];
    String abs(String rel) => c
        .read(editorProvider)
        .buffers
        .keys
        .firstWhere((k) => p.equals(k, p.join(project.path, rel)));

    // The first analysis of the whole project.
    expect(await waitFor(() => live.active && !ctrl.analyzing.value), isTrue);
    expect(console.analyzerProblems.where((x) => x.severity == 'error'), isEmpty);

    // 1. An unsaved edit: its error shows quickly.
    final home = abs('lib/pages/home_page.dart');
    final good = c.read(editorProvider).buffers[home]!;
    final watch = Stopwatch()..start();
    ctrl.setFileText(home, '$good\nvoid quebrado() { int x = "texto"; }\n');
    expect(await waitFor(() => errorsIn('home_page.dart').isNotEmpty, seconds: 15), isTrue);
    // ignore: avoid_print
    print('unsaved error shown in ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    expect(File(home).readAsStringSync(), good, reason: 'not saved');

    // 2. A change in one file shows the error in the file that uses it.
    ctrl.setFileText(home, good);
    final a = abs('lib/util_a.dart');
    ctrl.setFileText(a, 'int triplo(int x) => x * 3;\n');
    expect(await waitFor(() => errorsIn('util_b.dart').isNotEmpty, seconds: 15), isTrue);
    expect(errorsIn('home_page.dart'), isEmpty);

    // 3. Like dart analyze lib, once saved.
    await ctrl.save();
    await waitFor(() => !ctrl.analyzing.value, seconds: 20);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    Set<String> keys() => {
      for (final x in console.analyzerProblems)
        if (x.severity != 'info') '${p.basename(x.file)}:${x.line}:${x.code}',
    };
    final liveKeys = keys();
    await ctrl.analyzeProject(full: true);
    expect(keys(), liveKeys);

    // 4. Fixed: the error goes away.
    ctrl.setFileText(a, 'int dobro(int x) => x * 2;\n');
    expect(await waitFor(() => errorsIn('util_b.dart').isEmpty, seconds: 15), isTrue);

    // 5. Off: the old check (dart analyze after saving) is back.
    c.read(settingsProvider.notifier).update((s) => s.copyWith(liveCheck: false));
    expect(live.active, isFalse);
    expect(ctrl.liveCheckActive, isFalse);
    // No code editor uses the server: its memory goes back.
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(c.read(dartLspProvider).current, isNull);
    await waitFor(() => !ctrl.analyzing.value, seconds: 60);
    await ctrl.closeProject();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
