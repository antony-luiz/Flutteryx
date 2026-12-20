import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/versions/version_store.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../settings/settings_controller.dart';
import 'git_panel.dart';

import '../../app/i18n.dart';

/// The tab of Versões shown: 0 Histórico, 1 Git e GitHub (kept while the
/// editor reopens the project; the command palette opens Git directly).
final versionsTab = ValueNotifier<int>(0);

/// Versões: saved versions of the project (manual and one automatic per
/// day) with restore, and the project's own Git repository (GitPanel).
class VersionsPage extends ConsumerStatefulWidget {
  const VersionsPage({super.key});

  @override
  ConsumerState<VersionsPage> createState() => _VersionsPageState();
}

class _VersionsPageState extends ConsumerState<VersionsPage> {
  final _message = TextEditingController();
  List<ProjectVersion>? _versions;

  int get _tab => versionsTab.value;
  String? _expanded;
  List<String> _files = const [];
  bool _busy = false;
  late final _ctrl = ref.read(editorProvider.notifier);

  @override
  void initState() {
    super.initState();
    versionsTab.addListener(_onTab);
    _ctrl.versionsRevision.addListener(_load);
    _load();
  }

  void _onTab() => setState(() {});

  @override
  void dispose() {
    versionsTab.removeListener(_onTab);
    _ctrl.versionsRevision.removeListener(_load);
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final store = _ctrl.versions;
    final list = store == null ? <ProjectVersion>[] : await store.list();
    if (!mounted) return;
    setState(() => _versions = list);
  }

  void _snack(String t) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } on GitException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<void> _save() => _run(() async {
    final made = await _ctrl.saveVersion(_message.text);
    _message.clear();
    _snack(made ? tr('Versão salva.') : tr('Nada mudou desde a última versão.'));
  });

  Future<void> _restore(ProjectVersion v) async {
    final ok = await confirm(
      context,
      tr('Voltar para esta versão?'),
      trf(
        'O projeto volta a ficar como em "{0}" ({1}).\nAntes disso o estado atual é salvo como uma versão, então dá para desfazer.',
        [v.message, _date(v.date)],
      ),
    );
    if (!ok) return;
    await _run(() => _ctrl.restoreVersion(v));
  }

  Future<void> _toggle(ProjectVersion v) async {
    if (_expanded == v.sha) {
      setState(() => _expanded = null);
      return;
    }
    final files = await _ctrl.versions?.changes(v.sha) ?? const [];
    if (mounted) {
      setState(() {
        _expanded = v.sha;
        _files = files;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final daily = ref.watch(settingsProvider.select((s) => s.dailyVersion));
    return ListenableBuilder(
      listenable: Listenable.merge([gitCounts, gitSide]),
      builder: (context, _) {
        final counts = gitCounts.value;
        final side = gitSide.value;
        void git(GitSide s) {
          gitSide.value = s;
          versionsTab.value = 1;
        }

        final (icon, title, help) = _tab == 0
            ? (
                TablerIcons.history,
                tr('Histórico'),
                tr(
                  'Salve o projeto como uma versão e volte para ela quando quiser. '
                  'O histórico fica no Flutteryx (fora da pasta do projeto).',
                ),
              )
            : (
                side == GitSide.changes ? TablerIcons.file_diff : TablerIcons.git_commit,
                side == GitSide.changes ? tr('Alterações') : tr('Commits'),
                tr(
                  'O Git do próprio projeto: veja o que mudou, faça commits, '
                  'trabalhe em branches e envie para o GitHub.',
                ),
              );
        return SideNavLayout(
          title: tr('Versões'),
          subtitle: tr('Guarde o projeto e volte quando quiser.'),
          sectionKey: (_tab, side),
          nav: [
            SideNavSection(tr('FLUTTERYX'), first: true),
            SideNavItem(
              icon: TablerIcons.history,
              label: tr('Histórico'),
              trailing: _versions == null ? null : '${_versions!.length}',
              active: _tab == 0,
              onTap: () => versionsTab.value = 0,
            ),
            SideNavSection(tr('GIT E GITHUB')),
            SideNavItem(
              icon: TablerIcons.file_diff,
              label: tr('Alterações'),
              trailing: counts == null ? null : '${counts.changes}',
              active: _tab == 1 && side == GitSide.changes,
              onTap: () => git(GitSide.changes),
            ),
            SideNavItem(
              icon: TablerIcons.git_commit,
              label: tr('Commits'),
              trailing: counts == null ? null : '${counts.commits}',
              active: _tab == 1 && side == GitSide.commits,
              onTap: () => git(GitSide.commits),
            ),
          ],
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionPageHeader(
                  icon: icon,
                  title: title,
                  subtitle: help,
                  actions: [
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                  ],
                ),
                if (_tab == 1)
                  Expanded(
                    child: GitPanel(
                      onBusy: (b) {
                        if (mounted) setState(() => _busy = b);
                      },
                    ),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _message,
                          enabled: !_busy,
                          decoration: InputDecoration(
                            hintText: tr('Descreva a versão (ex.: tela de login pronta)'),
                            prefixIcon: Icon(TablerIcons.notes, size: 18),
                          ),
                          onSubmitted: (_) => _save(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: _busy ? null : _save,
                        icon: const Icon(TablerIcons.device_floppy, size: 16),
                        label: Text(tr('Salvar versão')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      LoomSwitch(
                        value: daily,
                        onChanged: (v) => ref
                            .read(settingsProvider.notifier)
                            .update((s) => s.copyWith(dailyVersion: v)),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        tr('Salvar uma versão automática por dia'),
                        style: TextStyle(color: c.textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(child: _history(c)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _history(LoomColors c) {
    final list = _versions;
    if (list == null) return const Center(child: CircularProgressIndicator());
    if (list.isEmpty) {
      return Center(
        child: Text(
          tr('Nenhuma versão ainda. Clique em "Salvar versão".'),
          style: TextStyle(color: c.textMuted),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListView.separated(
        itemCount: list.length,
        separatorBuilder: (_, _) => Divider(height: 1, color: c.border),
        itemBuilder: (context, i) {
          final v = list[i];
          final open = _expanded == v.sha;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () => _toggle(v),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        v.auto ? TablerIcons.clock : TablerIcons.bookmark,
                        size: 16,
                        color: i == 0 ? c.accent : c.textMuted,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              v.message,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              trf('{0} · {1} arquivo(s) · {2}{3}', [
                                _date(v.date),
                                v.files,
                                v.short,
                                i == 0 ? ' · atual' : '',
                              ]),
                              style: TextStyle(color: c.textMuted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (i > 0)
                        TextButton.icon(
                          onPressed: _busy ? null : () => _restore(v),
                          icon: const Icon(TablerIcons.restore, size: 15),
                          label: Text(tr('Voltar para esta')),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(40, 0, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final f in _files.take(60))
                        Text(
                          _fileLabel(f),
                          style: TextStyle(
                            fontFamily: loomMono,
                            fontFamilyFallback: loomMonoFallback,
                            fontSize: 12,
                            color: c.textSecondary,
                          ),
                        ),
                      if (_files.length > 60)
                        Text(
                          trf('… e mais {0}', [_files.length - 60]),
                          style: TextStyle(color: c.textMuted, fontSize: 12),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

String _date(DateTime d) =>
    '${_two(d.day)}/${_two(d.month)}/${d.year} ${_two(d.hour)}:${_two(d.minute)}';

String _fileLabel(String line) {
  final kind = line.isEmpty ? '' : line[0];
  final path = line.length > 2 ? line.substring(2) : line;
  return '${switch (kind) {
    'A' => '+',
    'D' => '−',
    _ => '~',
  }} $path';
}
