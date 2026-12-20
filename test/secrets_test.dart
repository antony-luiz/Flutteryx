import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/ai/agent_tools.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

/// Audit fixes: Supabase tokens never in plain text, and the AI asks before
/// a PowerShell command that is not a plain read-only one.
void main() {
  test('Supabase tokens are kept encrypted; plain files from older versions move in', () {
    final dir = Directory.systemTemp.createTempSync('fx_secrets');
    addTearDown(() => dir.deleteSync(recursive: true));
    final supa = Directory(p.join(dir.path, 'supabase'))..createSync();
    // As an older version left it.
    File(p.join(supa.path, 'tokens.json')).writeAsStringSync('{"_account":"sbp_old_token_123"}');
    final c = ProviderContainer(overrides: [appDataDirProvider.overrideWithValue(dir.path)]);
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);

    expect(ctrl.supabaseAccountToken, 'sbp_old_token_123');
    expect(File(p.join(supa.path, 'tokens.json')).existsSync(), isFalse);
    final saved = File(p.join(supa.path, 'tokens.dat'));
    expect(saved.existsSync(), isTrue);
    if (Platform.isWindows) {
      expect(String.fromCharCodes(saved.readAsBytesSync()), isNot(contains('sbp_old')));
    }

    ctrl.forgetSupabaseAccount();
    expect(ctrl.supabaseAccountToken, isNull);
  });

  test('only plain read-only commands inside the project skip the question', () {
    for (final ok in [
      'Get-ChildItem lib -Recurse',
      'Get-Content lib/main.dart',
      'git status',
      'git diff lib/main.dart',
      'flutter analyze',
      'dart pub outdated',
    ]) {
      expect(isSafeShellCommand(ok), isTrue, reason: ok);
    }
    for (final ask in [
      'Remove-Item lib -Recurse',
      'Get-Content lib/main.dart | Out-File x.txt',
      'Get-Content lib/main.dart; Remove-Item x',
      r'Get-Content $env:USERPROFILE\.ssh\id_rsa',
      r'Get-Content C:\Users\x\secret.txt',
      'Get-Content ../other/secret.txt',
      'Get-Content ~/secret.txt',
      'Invoke-WebRequest https://example.com',
      'git push',
      'dart run tool/x.dart',
      'flutter run',
      'ls > out.txt',
    ]) {
      expect(isSafeShellCommand(ask), isFalse, reason: ask);
    }
  });
}
