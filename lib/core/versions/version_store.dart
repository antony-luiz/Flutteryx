import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../app/i18n.dart';

/// Runs `git` (Git for Windows on PATH). Null when git is not installed.
Future<ProcessResult?> runGit(
  List<String> args, {
  String? cwd,
  Duration timeout = const Duration(minutes: 2),
}) async {
  try {
    return await Process.run(
      'git',
      args,
      workingDirectory: cwd,
      environment: const {'GIT_TERMINAL_PROMPT': '0', 'LC_ALL': 'C'},
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(timeout);
  } on ProcessException {
    return null;
  }
}

bool _ok(ProcessResult? r) => r != null && r.exitCode == 0;
String _out(ProcessResult? r) => r == null ? '' : '${r.stdout}'.trim();
String _err(ProcessResult? r) =>
    r == null ? tr('Git não encontrado. Instale o Git para Windows.') : '${r.stderr}'.trim();

class GitException implements Exception {
  GitException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One saved version of the project.
class ProjectVersion {
  const ProjectVersion({
    required this.sha,
    required this.date,
    required this.message,
    required this.auto,
    required this.files,
  });
  final String sha;
  final DateTime date;
  final String message;

  /// Made by the daily automatic save.
  final bool auto;

  /// Files changed compared to the previous version.
  final int files;

  String get short => sha.substring(0, 7);
}

const _autoTrailer = 'Flutteryx-Auto: yes';

/// Generated folders never versioned.
const _excludes = [
  'build/',
  '.dart_tool/',
  '.idea/',
  '*.iml',
  '.flutter-plugins',
  '.flutter-plugins-dependencies',
  'windows/flutter/ephemeral/',
  'linux/flutter/ephemeral/',
  'macos/Flutter/ephemeral/',
  'ios/Flutter/ephemeral/',
  '.ffai_staging/',
  'node_modules/',
];

/// Version history of a project, kept as a private git repository in
/// `%APPDATA%\Flutteryx\history\<project>-<hash>.git` with the project as
/// its work tree. Nothing is written inside the project (its own `.git`,
/// if any, is never touched) except when a version is restored.
class VersionStore {
  VersionStore({required this.projectRoot, required String projectName, required String baseDir})
    : gitDir = p.join(baseDir, '$projectName-${_hash(p.normalize(projectRoot).toLowerCase())}.git');

  final String projectRoot;
  final String gitDir;

  List<String> _a(List<String> args) => ['--git-dir=$gitDir', '--work-tree=$projectRoot', ...args];

  Future<ProcessResult?> _git(List<String> args) => runGit(_a(args), cwd: projectRoot);

  /// The repository being created: the daily version and a "Salvar versão"
  /// right when the project opens wait for the same creation.
  Future<void>? _ensuring;

  Future<void> _ensure() {
    final f = _ensuring ??= _create();
    // Failed: the next save tries again.
    return f.catchError((Object e) {
      _ensuring = null;
      throw e;
    });
  }

  Future<void> _create() async {
    if (Directory(gitDir).existsSync()) return;
    // A bare layout (gitDir is the repository itself) used with a work tree.
    final r = await runGit(['init', '--quiet', '--bare', gitDir]);
    if (!_ok(r)) throw GitException(_err(r));
    for (final kv in const [
      ['core.bare', 'false'],
      ['core.autocrlf', 'false'],
      ['core.longpaths', 'true'],
      ['core.quotepath', 'false'],
      ['user.name', 'Flutteryx'],
      ['user.email', 'historico@flutteryx.local'],
    ]) {
      await runGit(['--git-dir=$gitDir', 'config', kv[0], kv[1]]);
    }
    final info = Directory(p.join(gitDir, 'info'))..createSync(recursive: true);
    File(p.join(info.path, 'exclude')).writeAsStringSync('${_excludes.join('\n')}\n');
  }

  /// Saves the project as it is on disk. Returns the new version, or null
  /// when nothing changed since the last one.
  Future<String?> save(String message, {bool auto = false}) =>
      _queued(() => _save(message, auto: auto));

  /// Writes to the history one at a time (git locks its index).
  Future<void> _queue = Future<void>.value();

  Future<T> _queued<T>(Future<T> Function() run) {
    final next = _queue.then((_) => run());
    _queue = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<String?> _save(String message, {bool auto = false}) async {
    await _ensure();
    final add = await _git(['add', '-A', '--', '.']);
    if (!_ok(add)) throw GitException(_err(add));
    final hasHead = _ok(await _git(['rev-parse', '--verify', '--quiet', 'HEAD']));
    if (hasHead && _ok(await _git(['diff', '--cached', '--quiet']))) return null;
    final msg = message.trim().isEmpty ? tr('Versão salva') : message.trim();
    final r = await _git([
      'commit',
      '--quiet',
      '--no-verify',
      '-m',
      msg,
      if (auto) ...['-m', _autoTrailer],
    ]);
    if (!_ok(r)) throw GitException(_err(r));
    return _out(await _git(['rev-parse', 'HEAD']));
  }

  Future<List<ProjectVersion>> list({int limit = 200}) async {
    if (!Directory(gitDir).existsSync()) return const [];
    final r = await _git([
      'log',
      '-n',
      '$limit',
      '--format=%x1e%H%x1f%cI%x1f%s%x1f%b',
      '--shortstat',
    ]);
    if (!_ok(r)) return const [];
    final out = <ProjectVersion>[];
    for (final chunk in '${r!.stdout}'.split('\x1e')) {
      final f = chunk.split('\x1f');
      if (f.length < 4) continue;
      final files = RegExp(r'(\d+) files? changed').firstMatch(f[3]);
      out.add(
        ProjectVersion(
          sha: f[0].trim(),
          date: DateTime.tryParse(f[1])?.toLocal() ?? DateTime.now(),
          message: f[2],
          auto: f[3].contains(_autoTrailer),
          files: int.tryParse(files?.group(1) ?? '') ?? 0,
        ),
      );
    }
    return out;
  }

  /// Files a version changed (`M lib/x.dart`).
  Future<List<String>> changes(String sha) async {
    final r = await _git(['show', '--format=', '--name-status', '--no-renames', sha]);
    return [
      for (final l in _out(r).split('\n'))
        if (l.trim().isNotEmpty) l.replaceFirst('\t', ' '),
    ];
  }

  /// True when no automatic version was made today.
  Future<bool> dailyDue([DateTime? now]) async {
    final today = now ?? DateTime.now();
    for (final v in await list(limit: 50)) {
      if (!v.auto) continue;
      return !(v.date.year == today.year && v.date.month == today.month && v.date.day == today.day);
    }
    return true;
  }

  /// Puts the project back as it was in [sha]. The current state is saved
  /// first, so the restore itself can be undone.
  Future<void> restore(String sha, String label) => _queued(() async {
    await _save(trf('Antes de restaurar "{0}"', [label]));
    final r = await _git(['restore', '--source=$sha', '--staged', '--worktree', '--', ':/']);
    if (!_ok(r)) throw GitException(_err(r));
    await _save('Restaurado: $label');
  });

  /// The history the editor keeps for the Flutter project holding [path]
  /// (the folder with pubspec.yaml, searched upward), in
  /// `<appDataDir>\history`. Null outside a Flutter project.
  static VersionStore? forPath(String path, {required String appDataDir}) {
    var root = p.normalize(p.absolute(path));
    if (!FileSystemEntity.isDirectorySync(root)) root = p.dirname(root);
    while (!File(p.join(root, 'pubspec.yaml')).existsSync()) {
      final up = p.dirname(root);
      if (up == root) return null;
      root = up;
    }
    final pubspec = File(p.join(root, 'pubspec.yaml')).readAsStringSync();
    final name = RegExp(r'^name:\s*([\w-]+)', multiLine: true).firstMatch(pubspec)?.group(1);
    if (name == null) return null;
    return VersionStore(
      projectRoot: root,
      projectName: name,
      baseDir: p.join(appDataDir, 'history'),
    );
  }
}

/// Message of a version an AI assistant saves (`flutteryx-check
/// --save-version`): marked so the person sees who made it.
String aiVersionMessage(String what) =>
    what.trim().isEmpty ? tr('IA: edição no código') : trf('IA: {0}', [what.trim()]);

String _hash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// A pull or merge stopped on files changed on both sides. The merge stays
/// open: the user picks a side per file, then finishes or cancels it.
class GitConflictException extends GitException {
  GitConflictException(super.message);
}

/// Git has no name and e-mail for commits on this computer.
class GitIdentityException extends GitException {
  GitIdentityException() : super(tr('Diga seu nome e e-mail para assinar os commits.'));
}

/// A file changed in the project since the last commit.
class GitChange {
  const GitChange(this.path, this.index, this.work);

  /// Relative to the repository root, with `/`.
  final String path;

  /// `git status` letters (index and work tree; `?` untracked).
  final String index;
  final String work;

  bool get untracked => index == '?';

  /// Changed on both sides of a merge.
  bool get conflicted =>
      index == 'U' || work == 'U' || (index == 'A' && work == 'A') || (index == 'D' && work == 'D');

  /// One letter for the list: A added, D deleted, M modified, U conflict.
  String get kind {
    if (conflicted) return 'U';
    if (untracked || index == 'A') return 'A';
    if (index == 'D' || work == 'D') return 'D';
    return 'M';
  }
}

/// A commit of the project's repository.
class GitCommit {
  const GitCommit({
    required this.sha,
    required this.author,
    required this.date,
    required this.message,
    this.pushed = true,
  });
  final String sha;
  final String author;
  final DateTime date;
  final String message;

  /// False when it is only on this computer (not sent to GitHub yet).
  final bool pushed;

  String get short => sha.substring(0, 7);
}

/// The text of a file before and after a change, for the diff view.
class GitFileDiff {
  const GitFileDiff(this.path, this.before, this.after, {this.binary = false});
  final String path;
  final String before;
  final String after;
  final bool binary;
}

class GitBranch {
  const GitBranch(this.name, {this.current = false, this.remoteOnly = false});
  final String name;
  final bool current;

  /// Only on GitHub (opening it brings it here).
  final bool remoteOnly;
}

/// The project's own git repository: changes, commits, branches, merges
/// and sending the code to GitHub.
class GitHubSync {
  GitHubSync(this.projectRoot);
  final String projectRoot;

  Future<ProcessResult?> _git(List<String> args, {Duration? timeout}) => runGit(
    ['-c', 'core.quotepath=false', ...args],
    cwd: projectRoot,
    timeout: timeout ?? const Duration(minutes: 2),
  );

  Future<RepoStatus> status() async {
    if (await runGit(['--version']) == null) return const RepoStatus(gitMissing: true);
    final top = await _git(['rev-parse', '--show-toplevel']);
    if (!_ok(top)) return const RepoStatus();
    final branch = _out(await _git(['rev-parse', '--abbrev-ref', 'HEAD']));
    final remote = await _git(['remote', 'get-url', 'origin']);
    final changed = await changes();
    var ahead = 0, behind = 0;
    final counts = await _git(['rev-list', '--left-right', '--count', '@{u}...HEAD']);
    if (_ok(counts)) {
      final n = _out(counts).split(RegExp(r'\s+'));
      behind = int.tryParse(n.first) ?? 0;
      ahead = int.tryParse(n.last) ?? 0;
    }
    final hasHead = _ok(await _git(['rev-parse', '--verify', '--quiet', 'HEAD']));
    final last = hasHead ? _out(await _git(['log', '-1', '--format=%s'])) : '';
    return RepoStatus(
      isRepo: true,
      root: p.normalize(_out(top)),
      branch: branch == 'HEAD' ? '' : branch,
      remote: _ok(remote) ? _out(remote) : '',
      changed: changed.length,
      ahead: ahead,
      behind: behind,
      lastCommit: last,
      hasHead: hasHead,
      hasUpstream: _ok(counts),
      merging: _ok(await _git(['rev-parse', '--verify', '--quiet', 'MERGE_HEAD'])),
    );
  }

  /// Makes the project a git repository (with a `.gitignore` of the
  /// generated folders when it has none). Nothing happens when it is one.
  Future<void> init({String branch = 'main'}) async {
    if (_ok(await _git(['rev-parse', '--show-toplevel']))) return;
    final r = await _git(['init', '-b', branch]);
    if (!_ok(r)) throw GitException(_err(r));
    final ignore = File(p.join(projectRoot, '.gitignore'));
    if (!ignore.existsSync()) ignore.writeAsStringSync('${_excludes.join('\n')}\n');
  }

  /// Makes the project a git repository (if needed) linked to [url].
  Future<void> connect(String url, {String branch = 'main'}) async {
    await init(branch: branch);
    final has = _ok(await _git(['remote', 'get-url', 'origin']));
    final r = await _git(['remote', has ? 'set-url' : 'add', 'origin', url.trim()]);
    if (!_ok(r)) throw GitException(_err(r));
  }

  /// Files changed since the last commit (untracked ones included).
  Future<List<GitChange>> changes() async {
    final r = await _git(['status', '--porcelain=v1', '-z', '-uall', '--no-renames']);
    if (!_ok(r)) return const [];
    return [
      for (final e in '${r!.stdout}'.split('\x00'))
        if (e.length > 3) GitChange(e.substring(3), e[0], e[1]),
    ];
  }

  /// The file as in the last commit and as it is now.
  Future<GitFileDiff> diff(String path) async {
    final head = await _git(['show', 'HEAD:$path']);
    final before = _ok(head) ? '${head!.stdout}' : '';
    final f = File(p.join(projectRoot, path));
    var after = '';
    var binary = before.contains('\x00');
    if (f.existsSync()) {
      final bytes = f.readAsBytesSync();
      if (bytes.take(8000).contains(0)) {
        binary = true;
      } else {
        after = utf8.decode(bytes, allowMalformed: true);
      }
    }
    return GitFileDiff(path, before, after, binary: binary);
  }

  /// Commits [paths] (all the changes when null) with [message].
  Future<void> commit(String message, {List<String>? paths}) async {
    final msg = message.trim().isEmpty ? tr('Atualização pelo Flutteryx') : message.trim();
    final st = await status();
    if (paths == null || st.merging) {
      final add = await _git(['add', '-A']);
      if (!_ok(add)) throw GitException(_err(add));
    } else {
      if (paths.isEmpty) throw GitException(tr('Escolha ao menos um arquivo.'));
      // Only the chosen files go in: the rest stays changed, uncommitted.
      if (st.hasHead) await _git(['reset', '-q']);
      final list = File(
        p.join(
          Directory.systemTemp.path,
          'flutteryx_paths_${DateTime.now().microsecondsSinceEpoch}',
        ),
      )..writeAsStringSync(paths.join('\x00'));
      try {
        final add = await _git([
          'add',
          '-A',
          '--pathspec-from-file=${list.path}',
          '--pathspec-file-nul',
        ]);
        if (!_ok(add)) throw GitException(_err(add));
      } finally {
        try {
          list.deleteSync();
        } catch (_) {}
      }
    }
    final c = await _git(['commit', '-m', msg]);
    if (!_ok(c)) {
      final e = '${_err(c)}\n${_out(c)}'.trim();
      if (_needsIdentity(e)) throw GitIdentityException();
      if (e.contains('nothing to commit') || e.contains('nothing added')) {
        throw GitException(tr('Nada para enviar no commit.'));
      }
      throw GitException(e);
    }
  }

  static bool _needsIdentity(String e) =>
      e.contains('user.email') || e.contains('identity') || e.contains('user.name');

  /// Name and e-mail of this repository's commits (when Git has none).
  Future<void> setIdentity(String name, String email) async {
    for (final kv in [
      ['user.name', name.trim()],
      ['user.email', email.trim()],
    ]) {
      final r = await _git(['config', kv[0], kv[1]]);
      if (!_ok(r)) throw GitException(_err(r));
    }
  }

  /// Sends the current branch to GitHub; brings GitHub's new commits in
  /// first when there are any.
  Future<String> push() async {
    final st = await status();
    final branch = st.branch.isEmpty ? 'main' : st.branch;
    final log = <String>[];
    var push = await _git(['push', '-u', 'origin', branch], timeout: const Duration(minutes: 5));
    if (!_ok(push) && _behind(_err(push))) {
      // GitHub has commits this copy doesn't (e.g. the README made with the
      // repository): bring them in, then send again.
      log.add(await _mergeRemote(branch));
      push = await _git(['push', '-u', 'origin', branch], timeout: const Duration(minutes: 5));
    }
    if (!_ok(push)) throw GitException(_friendly(_err(push)));
    // Git says so on stderr when GitHub already had every commit.
    log.add(
      _err(push).contains('Everything up-to-date')
          ? tr('Nada para enviar: o GitHub já tem todos os commits.')
          : trf('Enviado para origin/{0}', [branch]),
    );
    return log.join('\n');
  }

  /// Commits everything (or [paths]) when there are changes and pushes.
  Future<String> commitAndPush(String message, {List<String>? paths}) async {
    final st = await status();
    final log = <String>[];
    if (st.changed > 0) {
      await commit(message, paths: paths);
      final msg = message.trim().isEmpty ? tr('Atualização pelo Flutteryx') : message.trim();
      log.add('Commit: $msg');
    }
    log.add(await push());
    return log.join('\n');
  }

  static bool _behind(String err) =>
      err.contains('fetch first') ||
      err.contains('non-fast-forward') ||
      err.contains('rejected') && err.contains('behind');

  /// Merges origin/[branch] (unrelated histories allowed: a repository
  /// created on GitHub with a README). Conflicts leave the merge open.
  Future<String> _mergeRemote(String branch) async {
    final fetch = await _git(['fetch', 'origin', branch], timeout: const Duration(minutes: 5));
    if (!_ok(fetch)) throw GitException(_friendly(_err(fetch)));
    await _merge('origin/$branch', tr('Mesclar alterações do GitHub'), unrelated: true);
    return tr('Alterações do GitHub mescladas');
  }

  Future<void> _merge(String ref, String message, {bool unrelated = false}) async {
    final merge = await _git([
      'merge',
      ref,
      '--no-edit',
      if (unrelated) '--allow-unrelated-histories',
      '-m',
      message,
    ]);
    if (_ok(merge)) return;
    final e = '${_err(merge)}\n${_out(merge)}'.trim();
    if ((await conflicts()).isNotEmpty) {
      throw GitConflictException(
        tr(
          'Os dois lados mudaram os mesmos arquivos. Escolha qual versão manter em cada um e '
          'conclua a mesclagem (ou cancele para voltar como estava).',
        ),
      );
    }
    if (_needsIdentity(e)) {
      await _git(['merge', '--abort']);
      throw GitIdentityException();
    }
    throw GitException(_friendly(e));
  }

  /// Git's usual refusals in plain words.
  static String _friendly(String e) {
    if (e.contains('would be overwritten') || e.contains('Please commit your changes')) {
      return tr(
        'Você tem alterações sem commit nos mesmos arquivos. Faça o commit delas (ou desfaça) '
        'e tente de novo.',
      );
    }
    if (e.contains('Could not read from remote') ||
        e.contains('Authentication failed') ||
        e.contains('could not read Username')) {
      return trf('Não deu para falar com o GitHub (login ou internet).\n\n{0}', [e]);
    }
    return e;
  }

  Future<String> pull() async {
    final st = await status();
    final r = await _git(['pull', '--ff-only'], timeout: const Duration(minutes: 5));
    if (_ok(r)) return _out(r).isEmpty ? tr('Atualizado.') : _out(r);
    final e = _err(r);
    // Diverged (both sides have commits): merge instead of failing.
    if (e.contains('Not possible to fast-forward') || e.contains('diverg')) {
      return _mergeRemote(st.branch.isEmpty ? 'main' : st.branch);
    }
    throw GitException(_friendly(e));
  }

  /// Brings GitHub's news (commits and branches) without changing files.
  Future<void> fetch() async {
    final r = await _git(['fetch', '--prune', 'origin'], timeout: const Duration(minutes: 5));
    if (!_ok(r)) throw GitException(_friendly(_err(r)));
  }

  /// Commits of the current branch, newest first.
  Future<List<GitCommit>> log({int limit = 150}) async {
    final r = await _git(['log', '-n', '$limit', '--format=%x1e%H%x1f%an%x1f%cI%x1f%s']);
    if (!_ok(r)) return const [];
    final unpushed = await _git(['rev-list', '@{u}..HEAD']);
    final hasUpstream = _ok(unpushed);
    final local = {if (hasUpstream) ..._out(unpushed).split('\n').where((l) => l.isNotEmpty)};
    final out = <GitCommit>[];
    for (final chunk in '${r!.stdout}'.split('\x1e')) {
      final f = chunk.split('\x1f');
      if (f.length < 4) continue;
      final sha = f[0].trim();
      out.add(
        GitCommit(
          sha: sha,
          author: f[1],
          date: DateTime.tryParse(f[2])?.toLocal() ?? DateTime.now(),
          message: f[3].trim(),
          pushed: hasUpstream && !local.contains(sha),
        ),
      );
    }
    return out;
  }

  /// Files a commit changed (`M lib/x.dart`), against its first parent.
  Future<List<String>> commitFiles(String sha) async {
    final r = await _git([
      'show',
      '--format=',
      '--name-status',
      '--no-renames',
      '--diff-merges=first-parent',
      sha,
    ]);
    return [
      for (final l in _out(r).split('\n'))
        if (l.trim().isNotEmpty) l.replaceFirst('\t', ' '),
    ];
  }

  /// [path] before and after commit [sha].
  Future<GitFileDiff> commitDiff(String sha, String path) async {
    final before = await _git(['show', '$sha^:$path']);
    final after = await _git(['show', '$sha:$path']);
    final b = _ok(before) ? '${before!.stdout}' : '';
    final a = _ok(after) ? '${after!.stdout}' : '';
    return GitFileDiff(path, b, a, binary: b.contains('\x00') || a.contains('\x00'));
  }

  /// Puts [change] back as in the last commit (a new file is deleted).
  Future<void> discard(GitChange change) async {
    final file = File(p.join(projectRoot, change.path));
    if (change.untracked || change.index == 'A') {
      await _git(['rm', '-q', '--cached', '--ignore-unmatch', '--', change.path]);
      if (file.existsSync()) file.deleteSync();
      return;
    }
    final r = await _git(['restore', '--source=HEAD', '--staged', '--worktree', '--', change.path]);
    if (!_ok(r)) throw GitException(_err(r));
  }

  /// Local branches (the current one marked) and GitHub's that are not here.
  Future<List<GitBranch>> branches() async {
    final current = _out(await _git(['rev-parse', '--abbrev-ref', 'HEAD']));
    final local = _lines(await _git(['for-each-ref', '--format=%(refname:short)', 'refs/heads']));
    final remote = _lines(
      await _git(['for-each-ref', '--format=%(refname:short)', 'refs/remotes/origin']),
    ).where((l) => l.startsWith('origin/') && l != 'origin/HEAD');
    return [
      for (final b in local) GitBranch(b, current: b == current),
      for (final r in remote)
        if (!local.contains(r.substring('origin/'.length)))
          GitBranch(r.substring('origin/'.length), remoteOnly: true),
    ];
  }

  static List<String> _lines(ProcessResult? r) =>
      _out(r).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

  /// Opens branch [name] (one only on GitHub is brought here).
  Future<void> switchTo(String name) async {
    final r = await _git(['switch', name]);
    if (!_ok(r)) throw GitException(_friendly(_err(r)));
  }

  /// Creates branch [name] from the current one and opens it.
  Future<void> createBranch(String name) async {
    final n = name.trim();
    if (n.isEmpty || !_ok(await _git(['check-ref-format', '--branch', n]))) {
      throw GitException(trf('"{0}" não serve como nome de branch (sem espaços nem ~^:?*[).', [n]));
    }
    final r = await _git(['switch', '-c', n]);
    if (!_ok(r)) throw GitException(_friendly(_err(r)));
  }

  /// Deletes branch [name] (refused when its commits were never merged).
  Future<void> deleteBranch(String name) async {
    final r = await _git(['branch', '-d', name]);
    if (_ok(r)) return;
    final e = _err(r);
    throw GitException(
      e.contains('not fully merged')
          ? trf('A branch "{0}" tem commits que não foram mesclados; ela não foi excluída.', [name])
          : e,
    );
  }

  /// Merges branch [name] into the current one.
  Future<void> mergeBranch(String name) => _merge(name, trf('Mesclar a branch {0}', [name]));

  /// Files still in conflict in an open merge.
  Future<List<String>> conflicts() async =>
      _lines(await _git(['diff', '--name-only', '--diff-filter=U']));

  /// Settles the conflict of [path] keeping this computer's version
  /// ([mine]) or the other side's.
  Future<void> resolve(String path, {required bool mine}) async {
    final r = await _git(['checkout', mine ? '--ours' : '--theirs', '--', path]);
    if (_ok(r)) {
      final add = await _git(['add', '--', path]);
      if (!_ok(add)) throw GitException(_err(add));
      return;
    }
    // That side deleted the file: keep it deleted.
    final rm = await _git(['rm', '-q', '--', path]);
    if (!_ok(rm)) throw GitException(_err(r));
  }

  /// Ends an open merge with a commit (every conflict settled).
  Future<void> finishMerge() async {
    if ((await conflicts()).isNotEmpty) {
      throw GitException(tr('Ainda há arquivos em conflito.'));
    }
    final r = await _git(['commit', '--no-edit']);
    if (!_ok(r)) {
      if (_needsIdentity(_err(r))) throw GitIdentityException();
      throw GitException(_err(r));
    }
  }

  /// Gives up an open merge: the files go back to how they were before it.
  Future<void> abortMerge() async {
    final r = await _git(['merge', '--abort']);
    if (!_ok(r)) throw GitException(_err(r));
  }

  /// The repository's page on GitHub (or another host), from its remote.
  static String? webUrl(String remote) {
    var r = remote.trim();
    if (r.isEmpty) return null;
    final ssh = RegExp(r'^git@([^:]+):(.+)$').firstMatch(r);
    if (ssh != null) r = 'https://${ssh.group(1)}/${ssh.group(2)}';
    if (!r.startsWith('http')) return null;
    r = r.replaceFirst(RegExp(r'//[^/@]+@'), '//');
    return r.endsWith('.git') ? r.substring(0, r.length - 4) : r;
  }
}

class RepoStatus {
  const RepoStatus({
    this.gitMissing = false,
    this.isRepo = false,
    this.root = '',
    this.branch = '',
    this.remote = '',
    this.changed = 0,
    this.ahead = 0,
    this.behind = 0,
    this.lastCommit = '',
    this.hasHead = false,
    this.hasUpstream = false,
    this.merging = false,
  });
  final bool gitMissing;
  final bool isRepo;
  final String root;
  final String branch;
  final String remote;
  final int changed;
  final int ahead;
  final int behind;
  final String lastCommit;

  /// Has at least one commit.
  final bool hasHead;

  /// The branch is linked to one on GitHub.
  final bool hasUpstream;

  /// A merge is open (conflicts being settled).
  final bool merging;
}
