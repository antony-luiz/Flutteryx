import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/versions/version_store.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late String root;
  late VersionStore store;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('fx_versions_');
    root = p.join(tmp.path, 'app');
    Directory(p.join(root, 'lib')).createSync(recursive: true);
    Directory(p.join(root, 'build')).createSync();
    File(p.join(root, 'lib', 'main.dart')).writeAsStringSync('void main() {}\n');
    File(p.join(root, 'build', 'out.txt')).writeAsStringSync('generated');
    store = VersionStore(projectRoot: root, projectName: 'app', baseDir: p.join(tmp.path, 'hist'));
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('saves versions outside the project, skips unchanged and restores', () async {
    if (await runGit(['--version']) == null) return; // no git on this machine
    final v1 = await store.save('Primeira');
    expect(v1, isNotNull);
    expect(Directory(p.join(root, '.git')).existsSync(), isFalse);
    expect(await store.save('Nada mudou'), isNull);

    File(p.join(root, 'lib', 'main.dart')).writeAsStringSync('void main() { print(1); }\n');
    File(p.join(root, 'lib', 'novo.dart')).writeAsStringSync('// novo\n');
    expect(await store.save('Diário', auto: true), isNotNull);

    final list = await store.list();
    expect(list.map((v) => v.message), ['Diário', 'Primeira']);
    expect(list.first.auto, isTrue);
    expect(list.first.files, 2);
    expect(list.last.auto, isFalse);
    expect(
      await store.changes(list.first.sha),
      containsAll(['M lib/main.dart', 'A lib/novo.dart']),
    );
    expect(await store.dailyDue(), isFalse);
    expect(await store.dailyDue(DateTime.now().add(const Duration(days: 1))), isTrue);

    await store.restore(v1!, 'Primeira');
    expect(File(p.join(root, 'lib', 'main.dart')).readAsStringSync(), 'void main() {}\n');
    expect(File(p.join(root, 'lib', 'novo.dart')).existsSync(), isFalse);
    // Build output is never versioned nor touched.
    expect(File(p.join(root, 'build', 'out.txt')).existsSync(), isTrue);
    final after = await store.list();
    expect(after.first.message, 'Restaurado: Primeira');
    // Nothing was unsaved, so no extra "Antes de restaurar" version.
    expect(after[1].message, 'Diário');
  });

  test('push to a GitHub repo that already has a README merges and sends', () async {
    if (await runGit(['--version']) == null) return;
    Future<void> git(List<String> a, String cwd) async {
      final r = await runGit(['-c', 'user.name=T', '-c', 'user.email=t@t', ...a], cwd: cwd);
      expect(r!.exitCode, 0, reason: '${a.join(' ')}: ${r.stderr}');
    }

    // "GitHub": a bare repo whose first commit (README) the project lacks.
    final remote = p.join(tmp.path, 'remote.git');
    await git(['init', '--bare', '-b', 'main', remote], tmp.path);
    final seed = p.join(tmp.path, 'seed');
    await git(['clone', remote, seed], tmp.path);
    File(p.join(seed, 'README.md')).writeAsStringSync('# otica\n');
    await git(['add', '-A'], seed);
    await git(['commit', '-m', 'Initial commit'], seed);
    await git(['push', 'origin', 'main'], seed);

    final gh = GitHubSync(root);
    await gh.connect(remote);
    await git(['add', '-A'], root);
    await git(['commit', '-m', 'projeto'], root);
    final log = await gh.commitAndPush('envio');
    expect(log, contains('mescladas'));
    expect(log, contains('Enviado para origin/main'));
    // GitHub now has both: the README and the project.
    final files = await runGit(['ls-tree', '-r', '--name-only', 'main'], cwd: remote);
    expect('${files!.stdout}', allOf(contains('README.md'), contains('lib/main.dart')));
  });

  test('GitHubSync reports a folder that is not a repository', () async {
    if (await runGit(['--version']) == null) return;
    final st = await GitHubSync(root).status();
    expect(st.gitMissing, isFalse);
    // The temp folder may sit inside some repo on a dev machine; only check
    // the plain case.
    if (!st.isRepo) expect(st.remote, '');
  });

  group('project git', () {
    late GitHubSync gh;
    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    String read(String rel) => File(p.join(root, rel)).readAsStringSync();

    setUp(() async {
      gh = GitHubSync(root);
      if (await runGit(['--version']) == null) return;
      await gh.init();
      await gh.setIdentity('Teste', 't@t.dev');
    });

    test('lists changes, shows the diff and commits only the chosen files', () async {
      if (await runGit(['--version']) == null) return;
      expect(File(p.join(root, '.gitignore')).readAsStringSync(), contains('build/'));
      await gh.commit('primeiro');
      var st = await gh.status();
      expect(st.hasHead, isTrue);
      expect(st.changed, 0);

      write('lib/main.dart', 'void main() { print(2); }\n');
      write('lib/novo.dart', '// novo\n');
      final changes = await gh.changes();
      expect(
        {for (final c in changes) c.path: c.kind},
        {'lib/main.dart': 'M', 'lib/novo.dart': 'A'},
      );
      final d = await gh.diff('lib/main.dart');
      expect(d.before, 'void main() {}\n');
      expect(d.after, contains('print(2)'));

      await gh.commit('só o main', paths: ['lib/main.dart']);
      expect((await gh.changes()).map((c) => c.path), ['lib/novo.dart']);
      final log = await gh.log();
      expect(log.map((c) => c.message), ['só o main', 'primeiro']);
      expect(log.first.author, 'Teste');
      expect(await gh.commitFiles(log.first.sha), ['M lib/main.dart']);
      final cd = await gh.commitDiff(log.first.sha, 'lib/main.dart');
      expect(cd.before, 'void main() {}\n');
      expect(cd.after, contains('print(2)'));

      // Discard: a new file goes away, a changed one goes back.
      await gh.discard((await gh.changes()).single);
      expect(File(p.join(root, 'lib', 'novo.dart')).existsSync(), isFalse);
      write('lib/main.dart', 'mudado\n');
      await gh.discard((await gh.changes()).single);
      expect(read('lib/main.dart'), contains('print(2)'));
      st = await gh.status();
      expect(st.changed, 0);
    });

    test('branches: create, switch, merge, conflict picked per file', () async {
      if (await runGit(['--version']) == null) return;
      await gh.commit('base');
      final main = (await gh.status()).branch;
      await gh.createBranch('tela-nova');
      expect((await gh.status()).branch, 'tela-nova');
      expect(() => gh.createBranch('nome com espaço'), throwsA(isA<GitException>()));
      write('lib/main.dart', 'void main() { /* branch */ }\n');
      write('lib/so_branch.dart', '// b\n');
      await gh.commit('na branch');

      await gh.switchTo(main);
      expect(File(p.join(root, 'lib', 'so_branch.dart')).existsSync(), isFalse);
      write('lib/main.dart', 'void main() { /* main */ }\n');
      await gh.commit('no main');

      final branches = await gh.branches();
      expect(branches.map((b) => b.name), containsAll([main, 'tela-nova']));
      expect(branches.firstWhere((b) => b.current).name, main);

      await expectLater(gh.mergeBranch('tela-nova'), throwsA(isA<GitConflictException>()));
      var st = await gh.status();
      expect(st.merging, isTrue);
      expect(await gh.conflicts(), ['lib/main.dart']);
      expect((await gh.changes()).firstWhere((c) => c.path == 'lib/main.dart').kind, 'U');
      await expectLater(gh.finishMerge(), throwsA(isA<GitException>()));

      await gh.resolve('lib/main.dart', mine: false);
      expect(read('lib/main.dart'), contains('branch'));
      await gh.finishMerge();
      st = await gh.status();
      expect(st.merging, isFalse);
      expect(File(p.join(root, 'lib', 'so_branch.dart')).existsSync(), isTrue);

      // Merged: the branch can be deleted now.
      await gh.deleteBranch('tela-nova');
      expect((await gh.branches()).map((b) => b.name), isNot(contains('tela-nova')));
    });

    test('a merge can be cancelled, keeping the files as before', () async {
      if (await runGit(['--version']) == null) return;
      await gh.commit('base');
      final main = (await gh.status()).branch;
      await gh.createBranch('outra');
      write('lib/main.dart', 'outra\n');
      await gh.commit('outra');
      await gh.switchTo(main);
      write('lib/main.dart', 'minha\n');
      await gh.commit('minha');
      await expectLater(gh.mergeBranch('outra'), throwsA(isA<GitConflictException>()));
      await gh.abortMerge();
      expect((await gh.status()).merging, isFalse);
      expect(read('lib/main.dart').trim(), 'minha');
    });

    test('pull with a conflict leaves the merge open to pick a side', () async {
      if (await runGit(['--version']) == null) return;
      Future<void> git(List<String> a, String cwd) async {
        final r = await runGit(['-c', 'user.name=T', '-c', 'user.email=t@t', ...a], cwd: cwd);
        expect(r!.exitCode, 0, reason: '${a.join(' ')}: ${r.stderr}');
      }

      final remote = p.join(tmp.path, 'remote.git');
      await git(['init', '--bare', '-b', 'main', remote], tmp.path);
      await gh.connect(remote);
      await git(['branch', '-M', 'main'], root);
      await gh.commitAndPush('base');
      final other = p.join(tmp.path, 'other');
      await git(['clone', remote, other], tmp.path);
      File(p.join(other, 'lib', 'main.dart')).writeAsStringSync('do github\n');
      await git(['commit', '-am', 'github'], other);
      await git(['push', 'origin', 'main'], other);

      write('lib/main.dart', 'meu\n');
      await gh.commit('meu');
      await gh.fetch();
      final st = await gh.status();
      expect(st.behind, 1);
      expect(st.ahead, 1);
      expect((await gh.log()).first.pushed, isFalse);
      await expectLater(gh.pull(), throwsA(isA<GitConflictException>()));
      expect(await gh.conflicts(), ['lib/main.dart']);
      await gh.resolve('lib/main.dart', mine: true);
      await gh.finishMerge();
      expect(read('lib/main.dart').trim(), 'meu');
      expect(await gh.push(), contains('origin/main'));
      expect((await gh.status()).ahead, 0);
      // Nothing left: it says so instead of "Enviado".
      expect(await gh.push(), contains('Nada para enviar'));
    });
  });

  test('web address of a remote', () {
    expect(GitHubSync.webUrl('https://github.com/a/b.git'), 'https://github.com/a/b');
    expect(GitHubSync.webUrl('git@github.com:a/b.git'), 'https://github.com/a/b');
    expect(GitHubSync.webUrl('https://tok@github.com/a/b'), 'https://github.com/a/b');
    expect(GitHubSync.webUrl(''), isNull);
  });

  test('flutteryx-check --save-version: the same history the editor opens', () async {
    if (await runGit(['--version']) == null) return; // no git on this machine
    File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: app\n');
    final appData = p.join(tmp.path, 'appdata');
    final fromCli = VersionStore.forPath(p.join(root, 'lib'), appDataDir: appData)!;
    final editor = VersionStore(
      projectRoot: root,
      projectName: 'app',
      baseDir: p.join(appData, 'history'),
    );
    expect(fromCli.gitDir, editor.gitDir);
    expect(await fromCli.save(aiVersionMessage('nova tela de login')), isNotNull);
    expect((await editor.list()).single.message, 'IA: nova tela de login');
    expect(aiVersionMessage('  '), 'IA: edição no código');
    expect(VersionStore.forPath(tmp.path, appDataDir: appData), isNull);
  });
}
