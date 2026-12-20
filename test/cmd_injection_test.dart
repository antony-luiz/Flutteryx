import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/ai/cli_agent.dart';
import 'package:flutterloom/core/flutter_cli/flutter_process.dart';
import 'package:flutterloom/features/console/console_model.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

// Values read from a project reach cmd.exe when a .bat/.cmd runs with
// runInShell: & or | there would start another command.
void main() {
  test('only a UUID from chat.json is passed to --resume', () {
    const id = '3f2b8c1e-9a4d-4b7e-8c21-5d6e7f809a1b';
    expect(isCliSessionId(id), isTrue);
    expect(isCliSessionId('x&calc'), isFalse);
    expect(isCliSessionId('$id&calc'), isFalse);
    expect(isCliSessionId('x" & calc & rem "'), isFalse);
    List<String> args(String resume) =>
        cliArguments(AiEngine.claudeCode, root: r'C:\p', flutterFlow: false, resume: resume);
    expect(args(id), containsAllInOrder(['--resume', id]));
    expect(args('x&calc'), isNot(contains('--resume')));
    expect(args('x&calc'), isNot(contains('x&calc')));
  });

  test('Codex no longer gets the project folder on its command line', () {
    final args = cliArguments(AiEngine.codex, root: r'C:\a&calc', flutterFlow: false);
    expect(args, isNot(contains('-C')));
    expect(args, isNot(contains(r'C:\a&calc')));
  });

  test('adding a platform refuses a pubspec name that is not a Dart package name', () async {
    final project = copyFixture('nav_app');
    final pubspec = File(p.join(project.path, 'pubspec.yaml'));
    pubspec.writeAsStringSync(
      pubspec.readAsStringSync().replaceFirst('name: nav_app', 'name: app&calc'),
    );
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_cmd_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(await ctrl.addPlatform('windows'), isFalse);
    final errors = c
        .read(consoleProvider)
        .lines
        .where((l) => l.level == LogLevel.error)
        .map((l) => l.text);
    expect(errors, contains(contains('app&calc')));
    expect(Directory(p.join(project.path, 'windows')).existsSync(), isFalse);
  });
}
