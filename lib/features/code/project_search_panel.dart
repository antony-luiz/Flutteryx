import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../core/code/project_search.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import 'lsp_controller.dart';

/// Ctrl+Shift+F (search) / Ctrl+Shift+H (replace) anywhere: the Código tab
/// shows the project search; the value is (replace mode, a counter).
final projectSearchRequest = ValueNotifier<(bool, int)?>(null);

/// "Buscar no projeto": every file of the project, with replace.
class ProjectSearchPanel extends ConsumerStatefulWidget {
  const ProjectSearchPanel({super.key, this.replace = false});
  final bool replace;

  @override
  ConsumerState<ProjectSearchPanel> createState() => _ProjectSearchPanelState();
}

class _ProjectSearchPanelState extends ConsumerState<ProjectSearchPanel> {
  final _query = TextEditingController();
  final _replace = TextEditingController();
  final _focus = FocusNode();
  late bool _replaceMode = widget.replace;
  bool _case = false;
  bool _regex = false;
  bool _word = false;
  List<SearchHit> _hits = const [];
  final _closed = <String>{};
  Timer? _debounce;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    projectSearchRequest.addListener(_onRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void didUpdateWidget(covariant ProjectSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.replace != oldWidget.replace) setState(() => _replaceMode = widget.replace);
  }

  void _onRequest() {
    final r = projectSearchRequest.value;
    if (r == null || !mounted) return;
    setState(() => _replaceMode = r.$1);
    _focus.requestFocus();
  }

  @override
  void dispose() {
    projectSearchRequest.removeListener(_onRequest);
    _debounce?.cancel();
    _query.dispose();
    _replace.dispose();
    _focus.dispose();
    super.dispose();
  }

  SearchQuery get _q =>
      SearchQuery(_query.text, caseSensitive: _case, regex: _regex, wholeWord: _word);

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _search);
  }

  Map<String, String> _files() {
    final s = ref.read(editorProvider);
    final root = s.root;
    if (root == null) return const {};
    final buffers = {
      for (final e in s.buffers.entries)
        if (e.value != deletedFile) e.key: e.value,
    };
    return projectTextFiles(root, buffers);
  }

  Future<void> _search() async {
    final q = _q;
    if (q.pattern == null) {
      setState(() => _hits = const []);
      return;
    }
    setState(() => _busy = true);
    final files = _files();
    final hits = await compute((args) => searchFiles(args.$1, args.$2), (files, q));
    if (!mounted) return;
    setState(() {
      _hits = hits;
      _busy = false;
    });
  }

  Future<void> _replaceAll() async {
    final q = _q;
    if (q.pattern == null || _hits.isEmpty) return;
    final files = _hits.map((h) => h.path).toSet();
    final ok = await confirm(
      context,
      tr('Substituir tudo?'),
      trf(
        '{0} ocorrência(s) em {1} arquivo(s) serão substituídas por "{2}". Dá para desfazer '
        'com Ctrl+Z nos arquivos de código.',
        [_hits.length, files.length, _replace.text],
      ),
    );
    if (!ok || !mounted) return;
    final s = ref.read(editorProvider);
    final ctrl = ref.read(editorProvider.notifier);
    final all = _files();
    for (final path in files) {
      final old = all[path];
      if (old == null) continue;
      final text = replaceAllIn(old, q, _replace.text);
      if (text == old) continue;
      final key = s.buffers.keys.where((k) => p.equals(k, path)).firstOrNull;
      if (key != null) {
        ctrl.setFileText(key, text);
      } else {
        await ctrl.writeProjectFile(path, text);
      }
      ref.read(dartLspProvider).openTexts[p.normalize(path).toLowerCase()]?.call(text);
    }
    await _search();
  }

  void _open(SearchHit h) {
    ref.read(editorProvider.notifier).openCodeFile(h.path);
    codeRevealRequest.value = (path: h.path, line: h.line, column: h.column);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final root = ref.read(editorProvider).root ?? '';
    final byFile = <String, List<SearchHit>>{};
    for (final h in _hits) {
      (byFile[h.path] ??= []).add(h);
    }
    Widget toggle(String label, bool on, VoidCallback onTap, String tip) => Tooltip(
      message: tip,
      child: InkWell(
        onTap: () {
          onTap();
          _schedule();
        },
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: on ? c.accent.withValues(alpha: 0.2) : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(label, style: monoStyle(size: 11.5, color: on ? c.accent : c.textMuted)),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Row(
            children: [
              InkWell(
                onTap: () => setState(() => _replaceMode = !_replaceMode),
                borderRadius: BorderRadius.circular(6),
                child: Icon(
                  _replaceMode ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                  size: 16,
                  color: c.textMuted,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  key: const ValueKey('project-search'),
                  controller: _query,
                  focusNode: _focus,
                  style: monoStyle(size: 12.5),
                  decoration: InputDecoration(isDense: true, hintText: tr('Buscar no projeto')),
                  onChanged: (_) => _schedule(),
                  onSubmitted: (_) => _search(),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 8, 4),
          child: Row(
            children: [
              toggle('Aa', _case, () => _case = !_case, tr('Maiúsculas e minúsculas')),
              toggle('ab', _word, () => _word = !_word, tr('Palavra inteira')),
              toggle('.*', _regex, () => _regex = !_regex, tr('Expressão regular')),
            ],
          ),
        ),
        if (_replaceMode)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('project-replace'),
                    controller: _replace,
                    style: monoStyle(size: 12.5),
                    decoration: InputDecoration(isDense: true, hintText: tr('Substituir por')),
                  ),
                ),
                IconButton(
                  key: const ValueKey('project-replace-all'),
                  tooltip: tr('Substituir tudo'),
                  iconSize: 17,
                  visualDensity: VisualDensity.compact,
                  onPressed: _hits.isEmpty ? null : _replaceAll,
                  icon: const Icon(TablerIcons.replace),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: Text(
            _busy
                ? tr('Buscando…')
                : _query.text.isEmpty
                ? ''
                : trf('{0} resultado(s) em {1} arquivo(s)', [_hits.length, byFile.length]),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
        ),
        Expanded(
          child: ListView(
            children: [
              for (final e in byFile.entries) ...[
                InkWell(
                  onTap: () => setState(
                    () => _closed.contains(e.key) ? _closed.remove(e.key) : _closed.add(e.key),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 5, 10, 3),
                    child: Row(
                      children: [
                        Icon(
                          _closed.contains(e.key)
                              ? TablerIcons.chevron_right
                              : TablerIcons.chevron_down,
                          size: 15,
                          color: c.textMuted,
                        ),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Text(
                            root.isNotEmpty && p.isWithin(root, e.key)
                                ? p.relative(e.key, from: root)
                                : e.key,
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(size: 11.5, color: c.text),
                          ),
                        ),
                        Text('${e.value.length}', style: monoStyle(size: 11, color: c.textMuted)),
                      ],
                    ),
                  ),
                ),
                if (!_closed.contains(e.key))
                  for (final h in e.value.take(200))
                    InkWell(
                      onTap: () => _open(h),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(26, 2, 10, 2),
                        child: _HitLine(hit: h),
                      ),
                    ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HitLine extends StatelessWidget {
  const _HitLine({required this.hit});
  final SearchHit hit;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final t = hit.lineText;
    final s = (hit.column - 1).clamp(0, t.length);
    final e = (s + hit.length).clamp(0, t.length);
    // Some context before the match, trimmed.
    final from = (s - 30).clamp(0, s);
    return Text.rich(
      TextSpan(
        style: monoStyle(size: 11.5, color: c.text2),
        children: [
          TextSpan(
            text: '${hit.line}  ',
            style: TextStyle(color: c.textDim),
          ),
          TextSpan(text: '${from > 0 ? '…' : ''}${t.substring(from, s).trimLeft()}'),
          TextSpan(
            text: t.substring(s, e),
            style: TextStyle(color: c.textStrong, backgroundColor: c.accent.withValues(alpha: 0.3)),
          ),
          TextSpan(text: t.substring(e)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
