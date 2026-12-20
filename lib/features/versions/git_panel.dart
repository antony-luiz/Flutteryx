import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ai/sandbox.dart' show lineDiff, DiffLine;
import '../../core/versions/version_store.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../../app/links.dart';

/// Versões › Git e GitHub: the project's own repository. Changed files with
/// their diff, commits of chosen files, the commit list, branches, sending
/// to and receiving from GitHub, and conflicts settled file by file.
class GitPanel extends ConsumerStatefulWidget {
  const GitPanel({super.key, this.onBusy});

  /// Tells the page a git command is running (its spinner).
  final ValueChanged<bool>? onBusy;

  @override
  ConsumerState<GitPanel> createState() => _GitPanelState();
}

/// What the Git list shows; chosen in the Versões side menu.
enum GitSide { changes, commits }

/// The Git list shown (kept while the page reopens).
final gitSide = ValueNotifier<GitSide>(GitSide.changes);

/// Changed files and commits of the project's Git, for the Versões menu
/// counts (null: no Git yet).
final gitCounts = ValueNotifier<({int changes, int commits})?>(null);

class _GitPanelState extends ConsumerState<GitPanel> {
  final _message = TextEditingController();
  RepoStatus? _st;
  List<GitChange> _changes = const [];
  List<GitCommit> _log = const [];
  List<GitBranch> _branches = const [];
  List<String> _conflicts = const [];

  /// Changed files left out of the next commit.
  final _excluded = <String>{};
  String? _openCommit;
  List<String> _commitFiles = const [];

  /// What the diff shows: a changed file (commit null) or a commit's file.
  ({String? commit, String path})? _sel;
  GitFileDiff? _diff;
  bool _busy = false;

  /// When GitHub was last asked for news (null: not yet, or it failed).
  DateTime? _checkedAt;
  bool _checking = false;
  bool _checkFailed = false;

  /// Files of the last commit, shown on the right when nothing changed.
  List<String> _lastFiles = const [];

  late final _ctrl = ref.read(editorProvider.notifier);
  String? get _root => ref.read(editorProvider).root;
  GitHubSync? get _git => _root == null ? null : GitHubSync(_root!);

  GitSide get _side => gitSide.value;

  void _onSide() => setState(() {});

  @override
  void initState() {
    super.initState();
    gitSide.addListener(_onSide);
    // GitHub is asked for news right away, so "igual ao GitHub" is true now.
    _load().then((_) => _check());
  }

  /// Fetches GitHub's news in the background (no files change), then
  /// refreshes the counts. A failure only shows in the status line.
  Future<void> _check() async {
    final git = _git;
    if (!mounted || git == null || _checking) return;
    final st = _st;
    if (st == null || !st.isRepo || st.remote.isEmpty) return;
    setState(() => _checking = true);
    var failed = false;
    try {
      await git.fetch();
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _checkFailed = failed;
      if (!failed) _checkedAt = DateTime.now();
    });
    await _load();
  }

  @override
  void dispose() {
    gitSide.removeListener(_onSide);
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final git = _git;
    if (git == null) return;
    final st = await git.status();
    var changes = const <GitChange>[];
    var log = const <GitCommit>[];
    var branches = const <GitBranch>[];
    var conflicts = const <String>[];
    if (st.isRepo) {
      changes = await git.changes();
      log = st.hasHead ? await git.log() : const [];
      branches = await git.branches();
      conflicts = st.merging ? await git.conflicts() : const [];
    }
    final lastFiles = changes.isEmpty && log.isNotEmpty
        ? await git.commitFiles(log.first.sha)
        : const <String>[];
    if (!mounted) return;
    gitCounts.value = st.isRepo ? (changes: changes.length, commits: log.length) : null;
    setState(() {
      _st = st;
      _lastFiles = lastFiles;
      _changes = changes;
      _log = log;
      _branches = branches;
      _conflicts = conflicts;
      _excluded.removeWhere((p) => !changes.any((c) => c.path == p));
      if (_sel case (commit: null, :final path) when !changes.any((c) => c.path == path)) {
        _sel = null;
        _diff = null;
      }
    });
    if (_sel case (commit: null, :final path)) await _showDiff(null, path);
  }

  void _snack(String t) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  void _setBusy(bool v) {
    if (!mounted) return;
    setState(() => _busy = v);
    widget.onBusy?.call(v);
  }

  /// Runs a git job; asks for the commit name/e-mail when Git has none and
  /// tries again. [reload] reopens the project when the job changed files.
  Future<void> _run(Future<void> Function(GitHubSync git) job, {bool reload = false}) async {
    final git = _git;
    if (git == null || _busy) return;
    _setBusy(true);
    try {
      // The open files go to disk first: git works on what is saved.
      await _ctrl.save();
      try {
        await job(git);
      } on GitIdentityException {
        if (!mounted) return;
        final who = await showDialog<(String, String)>(
          context: context,
          builder: (_) => const _IdentityDialog(),
        );
        if (who == null) return;
        await git.setIdentity(who.$1, who.$2);
        await job(git);
      }
    } on GitConflictException catch (e) {
      _snack(e.message);
      reload = true;
    } on GitException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('$e');
    } finally {
      if (reload) await _reloadProject();
      _setBusy(false);
      await _load();
    }
  }

  /// The files changed on disk (pull, branch, merge, discard): the editor
  /// reads them again and the same page stays open.
  Future<void> _reloadProject() async {
    if (!mounted) return;
    final root = _root;
    if (root == null) return;
    final page = ref.read(editorProvider).currentClass;
    // The panel may be rebuilt while the project reopens: no ref after this.
    final ctrl = _ctrl;
    await ctrl.openProject(root);
    if (page != null) ctrl.openClass(page);
    ctrl.setView(EditorView.versions);
  }

  Future<void> _showDiff(String? commit, String path) async {
    if (!mounted) return;
    final git = _git;
    if (git == null) return;
    setState(() => _sel = (commit: commit, path: path));
    final d = commit == null ? await git.diff(path) : await git.commitDiff(commit, path);
    if (mounted && _sel == (commit: commit, path: path)) setState(() => _diff = d);
  }

  List<String> get _chosen => [
    for (final c in _changes)
      if (!_excluded.contains(c.path)) c.path,
  ];

  Future<void> _commit({required bool push}) async {
    final paths = _chosen;
    final all = paths.length == _changes.length;
    final msg = _message.text.trim().isEmpty ? tr('Atualização pelo Flutteryx') : _message.text;
    await _run((git) async {
      if (_changes.isNotEmpty) {
        // The same point goes into the Histórico, with the commit's name.
        await _ctrl.saveVersion(msg);
        await git.commit(msg, paths: all ? null : paths);
        _message.clear();
      }
      _snack(push ? await git.push() : tr('Commit feito.'));
    }, reload: push);
  }

  /// Enviar: sends the commits made before ("Só commit").
  Future<void> _push() => _run((git) async => _snack(await git.push()), reload: true);

  Future<void> _pull() => _run((git) async {
    await _ctrl.saveVersion(tr('Antes de receber do GitHub'));
    final out = await git.pull();
    _snack(out.split('\n').last);
  }, reload: true);

  Future<void> _fetch() => _run((git) async {
    if ((_st?.remote ?? '').isEmpty) return;
    await git.fetch();
    _checkedAt = DateTime.now();
    _checkFailed = false;
  });

  Future<void> _discard(GitChange c) async {
    final ok = await confirm(
      context,
      tr('Desfazer as mudanças?'),
      c.kind == 'A'
          ? trf('O arquivo novo {0} é apagado.', [c.path])
          : trf('{0} volta a ficar como no último commit.', [c.path]),
    );
    if (!ok) return;
    await _run((git) => git.discard(c), reload: true);
  }

  Future<void> _connect() async {
    final url = await showDialog<String>(
      context: context,
      builder: (_) => _ConnectDialog(initial: _st?.remote ?? ''),
    );
    if (url == null || url.trim().isEmpty) return;
    await _run((git) async {
      await git.connect(url);
      _snack(trf('Projeto ligado a {0}', [url]));
    });
  }

  Future<void> _newBranch() async {
    final name = await showTextInput(
      context,
      tr('Nova branch'),
      hint: tr('ex.: tela-de-login'),
      action: tr('Criar'),
    );
    if (name == null || name.trim().isEmpty) return;
    await _run((git) => git.createBranch(name));
  }

  Future<void> _mergeBranch() async {
    final name = await _pickBranch(
      tr('Mesclar na branch atual'),
      tr('Os commits da branch escolhida entram na atual.'),
      [
        for (final b in _branches)
          if (!b.current && !b.remoteOnly) b.name,
      ],
    );
    if (name == null) return;
    await _run((git) => git.mergeBranch(name), reload: true);
  }

  Future<void> _deleteBranch() async {
    final name = await _pickBranch(
      tr('Excluir uma branch'),
      tr('Só sai a branch deste computador, e só se os commits dela já foram mesclados.'),
      [
        for (final b in _branches)
          if (!b.current && !b.remoteOnly) b.name,
      ],
    );
    if (name == null) return;
    await _run((git) => git.deleteBranch(name));
  }

  Future<String?> _pickBranch(String title, String help, List<String> names) {
    if (names.isEmpty) {
      _snack(tr('Não há outra branch. Crie uma em "Nova branch".'));
      return Future.value();
    }
    return showDialog<String>(
      context: context,
      builder: (ctx) => _BranchPickDialog(title: title, help: help, names: names),
    );
  }

  // ------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final st = _st;
    if (st == null) return const Center(child: CircularProgressIndicator());
    if (st.gitMissing) {
      return _empty(
        c,
        tr(
          'O Git não está instalado. Instale o Git para Windows para guardar commits e enviar para o GitHub.',
        ),
        FilledButton(
          onPressed: () => openUrl('https://git-scm.com/download/win'),
          child: Text(tr('Baixar o Git')),
        ),
      );
    }
    if (!st.isRepo) {
      return _empty(
        c,
        tr(
          'Este projeto ainda não usa Git. Com ele, cada commit guarda o código e dá para '
          'enviar ao GitHub, trabalhar em branches e ver o que mudou em cada arquivo.',
        ),
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton(
              onPressed: _busy ? null : () => _run((git) => git.init()),
              child: Text(tr('Começar a usar Git')),
            ),
            OutlinedButton(
              onPressed: _busy ? null : _connect,
              child: Text(tr('Conectar ao GitHub')),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(c, st),
        if (st.merging) ...[const SizedBox(height: 12), _mergeCard(c)],
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 380, child: _leftPanel(c, st)),
              const SizedBox(width: 16),
              Expanded(child: _diffView(c)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _empty(LoomColors c, String text, Widget action) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(TablerIcons.arrows_split_2, size: 28, color: c.textMuted),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.textMuted),
          ),
          const SizedBox(height: 16),
          action,
        ],
      ),
    ),
  );

  Widget _toolbar(LoomColors c, RepoStatus st) {
    final hasRemote = st.remote.isNotEmpty;
    final web = GitHubSync.webUrl(st.remote);
    return Row(
      children: [
        PopupMenuButton<String>(
          popUpAnimationStyle: LoomMotion.popupStyle,
          tooltip: tr('Trocar de branch'),
          position: PopupMenuPosition.under,
          enabled: !_busy && !st.merging,
          onSelected: (v) {
            switch (v) {
              case '+new':
                _newBranch();
              case '+merge':
                _mergeBranch();
              case '+delete':
                _deleteBranch();
              default:
                _run((git) => git.switchTo(v), reload: true);
            }
          },
          itemBuilder: (_) => [
            for (final b in _branches)
              PopupMenuItem(
                value: b.current ? null : b.name,
                enabled: !b.current,
                height: 32,
                child: Row(
                  children: [
                    Icon(
                      b.current
                          ? TablerIcons.check
                          : b.remoteOnly
                          ? TablerIcons.cloud
                          : TablerIcons.arrows_split_2,
                      size: 15,
                      color: b.current ? c.accent : c.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Text(b.name, style: monoStyle(size: 12.5, color: c.textStrong)),
                    if (b.remoteOnly) ...[
                      const SizedBox(width: 8),
                      Text(tr('no GitHub'), style: TextStyle(fontSize: 11, color: c.textMuted)),
                    ],
                  ],
                ),
              ),
            const PopupMenuDivider(height: 6),
            PopupMenuItem(value: '+new', height: 32, child: Text(tr('Nova branch…'))),
            PopupMenuItem(
              value: '+merge',
              height: 32,
              child: Text(tr('Mesclar outra branch na atual…')),
            ),
            PopupMenuItem(value: '+delete', height: 32, child: Text(tr('Excluir uma branch…'))),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(color: c.border),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(TablerIcons.arrows_split_2, size: 15, color: c.textMuted),
                const SizedBox(width: 6),
                Text(
                  st.branch.isEmpty ? '—' : st.branch,
                  style: monoStyle(size: 12.5, color: c.textStrong),
                ),
                const SizedBox(width: 4),
                Icon(TablerIcons.chevron_down, size: 16, color: c.textMuted),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        if (hasRemote && _checking) ...[
          const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 1.6)),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            !hasRemote
                ? tr('Sem GitHub: os commits ficam só neste computador.')
                : _checking
                ? tr('Conferindo o GitHub…')
                : [
                    if (!st.hasUpstream)
                      tr('branch ainda não enviada ao GitHub')
                    else if (st.ahead == 0 && st.behind == 0)
                      tr('Igual ao GitHub'),
                    if (st.ahead > 0) trf('{0} commit(s) para enviar', [st.ahead]),
                    if (st.behind > 0) trf('{0} commit(s) novo(s) no GitHub', [st.behind]),
                    if (_checkFailed)
                      tr('não deu para conferir o GitHub agora')
                    else if (_checkedAt != null)
                      trf('conferido às {0}', [
                        '${_two(_checkedAt!.hour)}:${_two(_checkedAt!.minute)}',
                      ]),
                  ].join(' · '),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: c.textMuted),
          ),
        ),
        const SizedBox(width: 12),
        const Spacer(),
        if (hasRemote) ...[
          IconButton(
            tooltip: tr('Conferir de novo o GitHub'),
            onPressed: _busy || _checking ? null : _fetch,
            icon: const Icon(TablerIcons.refresh, size: 17),
          ),
          const SizedBox(width: 4),
          // Receber: only when GitHub has news (or it could not be checked).
          Tooltip(
            message: st.behind > 0 || (_checkedAt == null && !_checking)
                ? tr('Traz para cá os commits novos do GitHub')
                : tr('Nada novo no GitHub'),
            child: OutlinedButton.icon(
              onPressed:
                  _busy ||
                      _checking ||
                      st.merging ||
                      !st.hasUpstream ||
                      (st.behind == 0 && _checkedAt != null)
                  ? null
                  : _pull,
              icon: const Icon(TablerIcons.download, size: 16),
              label: Text(
                st.behind > 0 ? trf('Receber {0} commit(s)', [st.behind]) : tr('Receber'),
              ),
            ),
          ),
          // Enviar: only commits made before and not on GitHub yet (changes
          // are sent with "Commit e enviar" below).
          if (st.hasHead && (st.ahead > 0 || !st.hasUpstream)) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: tr('Manda para o GitHub os commits que ainda não foram enviados'),
              child: FilledButton.icon(
                onPressed: _busy || st.merging ? null : _push,
                icon: const Icon(TablerIcons.upload, size: 16),
                label: Text(
                  st.ahead > 0 ? trf('Enviar {0} commit(s)', [st.ahead]) : tr('Enviar branch'),
                ),
              ),
            ),
          ],
        ] else ...[
          IconButton(
            tooltip: tr('Atualizar'),
            onPressed: _busy ? null : _load,
            icon: const Icon(TablerIcons.refresh, size: 17),
          ),
          const SizedBox(width: 4),
          FilledButton.icon(
            onPressed: _busy ? null : _connect,
            icon: const Icon(TablerIcons.link, size: 16),
            label: Text(tr('Conectar ao GitHub')),
          ),
        ],
        PopupMenuButton<String>(
          popUpAnimationStyle: LoomMotion.popupStyle,
          tooltip: tr('Mais opções'),
          icon: const Icon(TablerIcons.dots_vertical, size: 18),
          onSelected: (v) => switch (v) {
            'open' => openUrl(web!),
            _ => _connect(),
          },
          itemBuilder: (_) => [
            if (web != null)
              PopupMenuItem(value: 'open', height: 32, child: Text(tr('Abrir no GitHub'))),
            PopupMenuItem(
              value: 'connect',
              height: 32,
              child: Text(hasRemote ? tr('Trocar repositório') : tr('Conectar ao GitHub')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _mergeCard(LoomColors c) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    decoration: BoxDecoration(
      color: c.surface,
      border: Border.all(color: Loom.warning.withValues(alpha: 0.6)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            StatusDot(color: Loom.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _conflicts.isEmpty
                    ? tr('Mesclagem pronta: conclua para criar o commit.')
                    : trf('Mesclagem com {0} arquivo(s) em conflito', [_conflicts.length]),
                style: TextStyle(color: c.textStrong, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => _run((git) => git.abortMerge(), reload: true),
              child: Text(tr('Cancelar mesclagem')),
            ),
            const SizedBox(width: 6),
            FilledButton(
              onPressed: _busy || _conflicts.isNotEmpty
                  ? null
                  : () => _run((git) => git.finishMerge(), reload: true),
              child: Text(tr('Concluir mesclagem')),
            ),
          ],
        ),
        if (_conflicts.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            tr(
              'Os dois lados mudaram estes arquivos. Escolha qual versão fica em cada um '
              '(clique no nome para ver as marcações do Git).',
            ),
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
          const SizedBox(height: 6),
          for (final f in _conflicts)
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _showDiff(null, f),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(f, style: monoStyle(size: 12.5, color: c.textStrong)),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run((git) => git.resolve(f, mine: true), reload: true),
                  child: Text(tr('Manter o meu')),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run((git) => git.resolve(f, mine: false), reload: true),
                  child: Text(tr('Manter o outro')),
                ),
              ],
            ),
        ],
      ],
    ),
  );

  Widget _leftPanel(LoomColors c, RepoStatus st) => Container(
    decoration: BoxDecoration(
      border: Border.all(color: c.border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [Expanded(child: _side == GitSide.changes ? _changesList(c, st) : _commitsList(c))],
    ),
  );

  Widget _kind(String k) => SizedBox(
    width: 16,
    child: Text(
      k,
      style: monoStyle(
        size: 12,
        color: switch (k) {
          'A' => Loom.success,
          'D' => Loom.error,
          'U' => Loom.warning,
          _ => Loom.warning,
        },
      ),
    ),
  );

  Widget _pathLabel(LoomColors c, String path) {
    final slash = path.lastIndexOf('/');
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: path.substring(slash + 1),
            style: TextStyle(fontSize: 12.5, color: c.textStrong),
          ),
          if (slash > 0)
            TextSpan(
              text: '  ${path.substring(0, slash)}',
              style: TextStyle(fontSize: 11.5, color: c.textMuted),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _changesList(LoomColors c, RepoStatus st) {
    if (_changes.isEmpty) {
      return _listEmpty(
        c,
        tr('Nada mudou desde o último commit.'),
        _log.isEmpty ? null : (tr('Ver os commits'), () => gitSide.value = GitSide.commits),
      );
    }
    final chosen = _chosen.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 10, 0),
          child: Row(
            children: [
              Checkbox(
                tristate: true,
                value: chosen == _changes.length ? true : (chosen == 0 ? false : null),
                onChanged: st.merging
                    ? null
                    : (_) => setState(() {
                        if (chosen == _changes.length) {
                          _excluded.addAll(_changes.map((e) => e.path));
                        } else {
                          _excluded.clear();
                        }
                      }),
              ),
              Expanded(
                child: Text(
                  trf('{0} de {1} no próximo commit', [chosen, _changes.length]),
                  style: TextStyle(fontSize: 12, color: c.textMuted),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _changes.length,
            itemBuilder: (context, i) {
              final ch = _changes[i];
              final sel = _sel == (commit: null, path: ch.path);
              return Material(
                color: sel ? c.selected : Colors.transparent,
                child: InkWell(
                  onTap: () => _showDiff(null, ch.path),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4, right: 4),
                    child: Row(
                      children: [
                        Checkbox(
                          value: !_excluded.contains(ch.path),
                          onChanged: st.merging
                              ? null
                              : (v) => setState(
                                  () => v == true
                                      ? _excluded.remove(ch.path)
                                      : _excluded.add(ch.path),
                                ),
                        ),
                        _kind(ch.kind),
                        const SizedBox(width: 4),
                        Expanded(child: _pathLabel(c, ch.path)),
                        IconButton(
                          tooltip: tr('Desfazer as mudanças deste arquivo'),
                          onPressed: _busy || ch.conflicted ? null : () => _discard(ch),
                          icon: const Icon(TablerIcons.arrow_back_up, size: 15),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Divider(height: 1, color: c.border),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _message,
                enabled: !_busy && !st.merging,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: tr('Mensagem do commit (o que mudou?)'),
                ),
              ),
              const SizedBox(height: 8),
              // One main action: with GitHub, commit and send in one click
              // ("Só commit" keeps it on this computer); without it, Commit.
              Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: st.remote.isNotEmpty
                          ? tr('Guarda as alterações marcadas num commit e manda para o GitHub')
                          : tr('Guarda as alterações marcadas num commit, neste computador'),
                      child: FilledButton(
                        onPressed: _busy || st.merging || chosen == 0
                            ? null
                            : () => _commit(push: st.remote.isNotEmpty),
                        child: Text(st.remote.isNotEmpty ? tr('Commit e enviar') : tr('Commit')),
                      ),
                    ),
                  ),
                  if (st.remote.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: tr('Guarda num commit sem enviar; envie depois pelo Enviar'),
                      child: TextButton(
                        onPressed: _busy || st.merging || chosen == 0
                            ? null
                            : () => _commit(push: false),
                        child: Text(tr('Só commit')),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _listEmpty(LoomColors c, String text, (String, VoidCallback)? action) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.textMuted),
          ),
          if (action != null) ...[
            const SizedBox(height: 10),
            TextButton(onPressed: action.$2, child: Text(action.$1)),
          ],
        ],
      ),
    ),
  );

  Future<void> _toggleCommit(GitCommit cm) async {
    if (_openCommit == cm.sha) {
      setState(() => _openCommit = null);
      return;
    }
    final files = await _git?.commitFiles(cm.sha) ?? const <String>[];
    if (!mounted) return;
    setState(() {
      _openCommit = cm.sha;
      _commitFiles = files;
    });
    if (files.isNotEmpty) await _showDiff(cm.sha, files.first.substring(2));
  }

  Widget _commitsList(LoomColors c) {
    if (_log.isEmpty) {
      return _listEmpty(c, tr('Nenhum commit ainda. Faça o primeiro em Alterações.'), (
        tr('Ver as alterações'),
        () => gitSide.value = GitSide.changes,
      ));
    }
    return ListView.separated(
      itemCount: _log.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: c.border),
      itemBuilder: (context, i) {
        final cm = _log[i];
        final open = _openCommit == cm.sha;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => _toggleCommit(cm),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cm.message,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: c.textStrong,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${cm.author} · ${_date(cm.date)} · ',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, color: c.textMuted),
                                ),
                              ),
                              Text(cm.short, style: monoStyle(size: 11, color: c.textMuted)),
                              if (!cm.pushed && (_st?.remote ?? '').isNotEmpty) ...[
                                const SizedBox(width: 8),
                                StatusDot(color: Loom.warning, size: 6),
                                const SizedBox(width: 4),
                                Text(
                                  tr('não enviado'),
                                  style: TextStyle(fontSize: 11, color: c.textMuted),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      open ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                      size: 18,
                      color: c.textMuted,
                    ),
                  ],
                ),
              ),
            ),
            if (open)
              for (final f in _commitFiles)
                Material(
                  color: _sel == (commit: cm.sha, path: f.substring(2))
                      ? c.selected
                      : Colors.transparent,
                  child: InkWell(
                    onTap: () => _showDiff(cm.sha, f.substring(2)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 4, 12, 4),
                      child: Row(
                        children: [
                          _kind(f[0]),
                          const SizedBox(width: 4),
                          Expanded(child: _pathLabel(c, f.substring(2))),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }

  /// Nothing changed: the last commit and its files (a click shows a diff).
  Widget _lastCommit(LoomColors c) {
    if (_log.isEmpty) {
      return _listEmpty(c, tr('Nenhum commit ainda. Faça o primeiro em Alterações.'), null);
    }
    final cm = _log.first;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      children: [
        SectionLabel(tr('Último commit')),
        const SizedBox(height: 10),
        Text(
          cm.message,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textStrong),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Flexible(
              child: Text(
                '${cm.author} · ${_date(cm.date)} · ',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
            ),
            Text(cm.short, style: monoStyle(size: 11.5, color: c.textMuted)),
            const SizedBox(width: 8),
            if ((_st?.remote ?? '').isNotEmpty) ...[
              StatusDot(color: cm.pushed ? Loom.success : Loom.warning, size: 6),
              const SizedBox(width: 4),
              Text(
                cm.pushed ? tr('no GitHub') : tr('não enviado'),
                style: TextStyle(fontSize: 11.5, color: c.textMuted),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Text(
          trf('{0} arquivo(s) neste commit. Clique para ver o que mudou.', [_lastFiles.length]),
          style: TextStyle(fontSize: 12, color: c.textMuted),
        ),
        const SizedBox(height: 6),
        for (final f in _lastFiles.take(200))
          InkWell(
            onTap: () {
              gitSide.value = GitSide.commits;
              setState(() {
                _openCommit = cm.sha;
                _commitFiles = _lastFiles;
              });
              _showDiff(cm.sha, f.substring(2));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  _kind(f[0]),
                  const SizedBox(width: 4),
                  Expanded(child: _pathLabel(c, f.substring(2))),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _diffView(LoomColors c) {
    final d = _diff;
    final sel = _sel;
    Widget frame(Widget child, {Widget? header}) => Container(
      decoration: BoxDecoration(
        color: c.code,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?header,
          Expanded(child: child),
        ],
      ),
    );
    if (sel == null && _changes.isEmpty) {
      return frame(_lastCommit(c));
    }
    if (sel == null || d == null || d.path != sel.path) {
      return frame(
        _listEmpty(
          c,
          sel == null
              ? tr('Escolha um arquivo à esquerda para ver o que mudou nele.')
              : tr('Carregando…'),
          null,
        ),
      );
    }
    final lines = d.binary ? const <DiffLine>[] : lineDiff(d.before, d.after);
    final added = lines.where((l) => l.kind == '+').length;
    final removed = lines.where((l) => l.kind == '-').length;
    final header = Container(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              d.path,
              overflow: TextOverflow.ellipsis,
              style: monoStyle(size: 12.5, color: c.textStrong),
            ),
          ),
          if (!d.binary) ...[
            Text('+$added', style: monoStyle(size: 11.5, color: Loom.success)),
            const SizedBox(width: 8),
            Text('−$removed', style: monoStyle(size: 11.5, color: Loom.error)),
          ],
        ],
      ),
    );
    if (d.binary || lines.isEmpty) {
      return frame(
        _listEmpty(
          c,
          d.binary
              ? tr('Arquivo binário (imagem, fonte…): não dá para mostrar as linhas.')
              : tr('Sem diferença no texto (só espaços ou fim de linha).'),
          null,
        ),
        header: header,
      );
    }
    const maxShown = 3000;
    final shown = lines.length > maxShown ? lines.sublist(0, maxShown) : lines;
    final longest = shown.fold<int>(0, (m, l) => l.text.length > m ? l.text.length : m);
    return frame(
      LayoutBuilder(
        builder: (context, box) {
          final width = (longest * 7.4 + 48).clamp(box.maxWidth, 20000.0);
          return Scrollbar(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: shown.length + (lines.length > maxShown ? 1 : 0),
                  itemExtent: 19,
                  itemBuilder: (context, i) {
                    if (i == shown.length) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Text(
                          trf('… e mais {0} linhas', [lines.length - maxShown]),
                          style: TextStyle(fontSize: 12, color: c.textMuted),
                        ),
                      );
                    }
                    final l = shown[i];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.centerLeft,
                      color: switch (l.kind) {
                        '+' => Loom.success.withValues(alpha: 0.08),
                        '-' => Loom.error.withValues(alpha: 0.08),
                        _ => null,
                      },
                      child: Text(
                        '${l.kind} ${l.text}',
                        softWrap: false,
                        style: monoStyle(
                          size: 12,
                          color: switch (l.kind) {
                            '+' => Loom.success,
                            '-' => Loom.error,
                            _ => c.textSecondary,
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
      header: header,
    );
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

String _date(DateTime d) =>
    '${_two(d.day)}/${_two(d.month)}/${d.year} ${_two(d.hour)}:${_two(d.minute)}';

class _BranchPickDialog extends StatelessWidget {
  const _BranchPickDialog({required this.title, required this.help, required this.names});
  final String title;
  final String help;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(help, style: TextStyle(fontSize: 12, color: c.textMuted)),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final n in names)
                      ListTile(
                        dense: true,
                        leading: Icon(TablerIcons.arrows_split_2, size: 16, color: c.textMuted),
                        title: Text(n, style: monoStyle(size: 13, color: c.textStrong)),
                        onTap: () => Navigator.pop(context, n),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('Cancelar')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectDialog extends StatefulWidget {
  const _ConnectDialog({required this.initial});
  final String initial;

  @override
  State<_ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<_ConnectDialog> {
  late final _url = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Conectar ao GitHub')),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Crie o repositório vazio em github.com/new e cole o endereço dele.'),
            style: TextStyle(fontSize: 12, color: LoomColors.of(context).textMuted),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _url,
            autofocus: true,
            decoration: InputDecoration(
              labelText: tr('Endereço do repositório'),
              hintText: 'https://github.com/usuario/meu-app.git',
            ),
            onSubmitted: (t) => Navigator.pop(context, t),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'O login é feito pelo Git (Gerenciador de Credenciais), na primeira vez que enviar.',
            ),
            style: TextStyle(fontSize: 11, color: LoomColors.of(context).textDim),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
      FilledButton(onPressed: () => Navigator.pop(context, _url.text), child: Text(tr('Conectar'))),
    ],
  );
}

/// Name and e-mail that sign the commits (when Git has none yet).
class _IdentityDialog extends StatefulWidget {
  const _IdentityDialog();

  @override
  State<_IdentityDialog> createState() => _IdentityDialogState();
}

class _IdentityDialogState extends State<_IdentityDialog> {
  final _name = TextEditingController();
  final _email = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  void _ok() {
    if (_name.text.trim().isEmpty || !_email.text.contains('@')) return;
    Navigator.pop(context, (_name.text.trim(), _email.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Quem faz os commits?')),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'O Git assina cada commit com um nome e um e-mail. Use o e-mail da sua conta do '
              'GitHub. Fica guardado só neste projeto.',
            ),
            style: TextStyle(fontSize: 12, color: LoomColors.of(context).textMuted),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(labelText: tr('Nome')),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _email,
            decoration: InputDecoration(labelText: tr('E-mail')),
            onSubmitted: (_) => _ok(),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
      FilledButton(onPressed: _ok, child: Text(tr('Salvar e continuar'))),
    ],
  );
}
