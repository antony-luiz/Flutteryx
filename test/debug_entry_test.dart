import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/app_state/app_state_codec.dart';
import 'package:flutterloom/core/flutter_cli/debug_entry.dart';
import 'package:flutterloom/core/flutter_cli/flutter_process.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// "Depurar" starts the app through a debug entry written in `.dart_tool`
/// (the user's code untouched) that logs pages and App State changes; the
/// default "Erros e avisos" view shows them with the app's prints.
void main() {
  test('entry calls the app main and watches pages and App State', () {
    final src = debugEntrySource(
      package: 'nav_app',
      mainSource: 'void main() async {\n  runApp(const NavApp());\n}\n',
      pages: ['HomePage', 'SettingsPage'],
      appStateClass: 'AppState',
      appStateVars: ['contador', 'itens'],
    )!;
    expect(src, contains("import 'package:nav_app/main.dart' as app;"));
    expect(src, contains("import 'package:nav_app/app_state.dart' as st;"));
    expect(src, contains('  app.main();'));
    expect(src, contains("<String>{'HomePage', 'SettingsPage'}"));
    expect(src, contains("_fxCheck('contador', () => st.AppState().contador);"));
    expect(src, contains("_fxCheck('itens', () => st.AppState().itens);"));
    expect(src, contains('debugOnRebuildDirtyWidget'));
    expect(debugEntryPath, startsWith('.dart_tool/'));

    // main(List<String> args) gets an empty list; no main, no entry.
    final args = debugEntrySource(
      package: 'x',
      mainSource: 'Future<void> main(List<String> args) async {}',
    )!;
    expect(args, contains('app.main(const <String>[]);'));
    expect(args, isNot(contains('app_state.dart')));
    expect(debugEntrySource(package: 'x', mainSource: 'class A {}'), isNull);
  });

  test('"Erros e avisos" shows errors, warnings, prints and state changes', () {
    expect(isDebugPanelLine(LogLine('Compiling…', LogLevel.info)), isFalse);
    expect(isDebugPanelLine(LogLine('Waiting for connection', LogLevel.info)), isFalse);
    expect(isDebugPanelLine(LogLine('boom', LogLevel.error)), isTrue);
    expect(isDebugPanelLine(LogLine('cuidado', LogLevel.warning)), isTrue);
    expect(isDebugPanelLine(LogLine('tick 1', LogLevel.info, fromApp: true)), isTrue);
    expect(isDebugPanelLine(LogLine('flutter: tick 1', LogLevel.info)), isTrue);
    expect(isDebugPanelLine(LogLine('I/flutter (123): tick', LogLevel.info)), isTrue);
    expect(isDebugPanelLine(LogLine('⟳ App State › contador: 0 → 1', LogLevel.info)), isTrue);
  });

  test('the entry compiles against a real project', () async {
    final project = copyFixture('nav_app');
    final stateFile = File(p.join(project.path, 'lib', 'app_state.dart'));
    var state = AppStateFile.parse(appStateTemplate)!.add('contador', 'int', '0');
    state = AppStateFile.parse(state)!.add('itens', 'List<String>', '[]');
    stateFile.writeAsStringSync(state);
    final src = debugEntrySource(
      package: 'nav_app',
      mainSource: File(p.join(project.path, 'lib', 'main.dart')).readAsStringSync(),
      pages: ['HomePage', 'DetailsPage', 'SettingsPage'],
      appStateClass: 'AppState',
      appStateVars: [for (final v in AppStateFile.parse(state)!.vars) v.name],
    )!;
    // Analyzed inside lib/ (.dart_tool is excluded from analysis).
    File(p.join(project.path, 'lib', 'debug_entry_check.dart')).writeAsStringSync(src);
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-pub', 'lib'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
