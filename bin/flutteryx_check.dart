// Command-line check used by AI assistants (Claude Code, Codex…) after
// editing a project by hand:
//   flutteryx-check [arquivos ou pastas…]   (padrão: lib)
// Exit code: 0 editable, 1 warnings, 2 errors.
//   flutteryx-check --save-version "o que mudou"
// Saves a version in the editor's history (Versões), so the person can
// restore the project as it was. Exit code: 0 saved or nothing changed,
// 2 failed.
import 'dart:io';

import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/project/settings.dart';
import 'package:flutterloom/core/versions/version_store.dart';

Future<void> main(List<String> args) async {
  appLanguage = resolveLanguage(SettingsStore().load().language);
  if (args.contains('-h') || args.contains('--help')) {
    stdout.writeln(tr('uso: flutteryx-check [arquivos ou pastas...]  (padrão: lib)'));
    stdout.writeln(tr('Mostra o que não abre no editor visual do Flutteryx.'));
    stdout.writeln(tr('uso: flutteryx-check --save-version "o que mudou"'));
    stdout.writeln(tr('Salva uma versão do projeto na aba Versões do Flutteryx.'));
    return;
  }
  final save = args.indexOf('--save-version');
  if (save >= 0) {
    exitCode = await _saveVersion(save + 1 < args.length ? args[save + 1] : '');
    return;
  }
  final report = checkPaths(args);
  stdout.writeln(report.summary());
  exitCode = report.exitCode;
}

Future<int> _saveVersion(String what) async {
  final store = VersionStore.forPath(Directory.current.path, appDataDir: appDataDir());
  if (store == null) {
    stderr.writeln(tr('Nenhum projeto Flutter (pubspec.yaml) nesta pasta.'));
    return 2;
  }
  try {
    final sha = await store.save(aiVersionMessage(what));
    stdout.writeln(
      sha == null
          ? tr('Nada mudou desde a última versão.')
          : trf('Versão salva ({0}). O usuário pode restaurá-la em Versões.', [
              sha.substring(0, 7),
            ]),
    );
    return 0;
  } on GitException catch (e) {
    stderr.writeln(e.message);
    return 2;
  }
}
