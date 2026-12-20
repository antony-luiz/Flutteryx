import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/pubspec_deps.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../editor/widgets.dart';

import '../../app/i18n.dart';

/// Packages of pubspec.yaml: edit versions, add, remove, `pub get`.
class DependenciesPage extends ConsumerStatefulWidget {
  const DependenciesPage({super.key});

  @override
  ConsumerState<DependenciesPage> createState() => _DependenciesPageState();
}

class _DependenciesPageState extends ConsumerState<DependenciesPage> {
  String _q = '';
  bool _busy = false;

  /// pubspec.yaml changed since the last `pub get`.
  bool _pending = false;

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pubGet() => _run(() async {
    final code = await ref.read(editorProvider.notifier).pubGet();
    if (!mounted) return;
    if (code == null) {
      _snack(tr('Flutter SDK não encontrado.'));
    } else if (code == 0) {
      setState(() => _pending = false);
      _snack(tr('Pacotes baixados (flutter pub get).'));
    } else {
      _snack(tr('flutter pub get falhou. Veja Problemas › Saída.'));
    }
  });

  void _snack(String t) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<void> _add() async {
    final r = await showDialog<(String, String, DepSection)>(
      context: context,
      builder: (_) => const _AddDialog(),
    );
    if (r == null) return;
    final (name, version, section) = r;
    final ctrl = ref.read(editorProvider.notifier);
    if (version.isEmpty && section != DepSection.overrides) {
      await _run(() async {
        final code = await ctrl.pubAdd(name, dev: section == DepSection.dev);
        if (!mounted) return;
        if (code == null) {
          // No SDK: write `any` so the user can pin it later.
          if (await ctrl.setDependency(section, name, 'any')) setState(() => _pending = true);
        } else if (code != 0) {
          _snack(trf('Não foi possível adicionar "{0}" (veja Problemas › Saída).', [name]));
        } else {
          _snack('"$name" adicionado.');
        }
      });
    } else if (await ctrl.setDependency(section, name, version.isEmpty ? 'any' : version)) {
      setState(() => _pending = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    return ValueListenableBuilder<int>(
      valueListenable: ctrl.depsRevision,
      builder: (context, _, _) {
        final q = _q.trim().toLowerCase();
        final all = ctrl.readDependencies();
        final deps = all.where((d) => q.isEmpty || d.name.contains(q)).toList();
        return Container(
          color: c.bg,
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
                children: [
                  SectionPageHeader(
                    icon: TablerIcons.package,
                    title: tr('Dependências'),
                    subtitle: tr(
                      'Pacotes do pubspec.yaml. Altere a versão e pressione Enter; o arquivo é editado sem '
                      'mexer no resto (comentários e ordem ficam como estão) e um backup é guardado.',
                    ),
                    actions: [
                      if (_busy)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pubGet,
                        icon: const Icon(TablerIcons.download, size: 16),
                        label: const Text('flutter pub get'),
                      ),
                      FilledButton.icon(
                        onPressed: _busy ? null : _add,
                        icon: const Icon(TablerIcons.plus, size: 16),
                        label: Text(tr('Adicionar pacote')),
                      ),
                    ],
                  ),
                  if (_pending) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: Loom.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Loom.warning.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        children: [
                          const Icon(TablerIcons.info_circle, size: 16, color: Loom.warning),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr(
                                'pubspec.yaml alterado. Rode "flutter pub get" para baixar os pacotes.',
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _busy ? null : _pubGet,
                            child: Text(tr('Rodar agora')),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SearchField(
                    hint: tr('Pesquisar pacote…'),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                  for (final sec in DepSection.values)
                    if (deps.any((d) => d.section == sec)) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 20, 0, 8),
                        child: Text(
                          sec.label.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 0.6,
                            fontWeight: FontWeight.w700,
                            color: c.textMuted,
                          ),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: c.border),
                        ),
                        child: Column(
                          children: [
                            for (final d in deps.where((d) => d.section == sec))
                              _DepRow(
                                key: ValueKey('${sec.key}:${d.name}:${d.version}'),
                                dep: d,
                                onVersion: (v) async {
                                  if (await ctrl.setDependency(sec, d.name, v)) {
                                    setState(() => _pending = true);
                                  }
                                },
                                onRemove: () async {
                                  if (await confirm(
                                        context,
                                        trf('Remover {0}?', [d.name]),
                                        tr(
                                          'O pacote sai do pubspec.yaml (um backup é guardado). '
                                          'Imports dele no código passarão a dar erro.',
                                        ),
                                      ) &&
                                      await ctrl.removeDependency(sec, d.name)) {
                                    setState(() => _pending = true);
                                  }
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  if (deps.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        all.isEmpty ? tr('Nenhum pacote no pubspec.yaml.') : tr('Nada encontrado.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DepRow extends StatefulWidget {
  const _DepRow({super.key, required this.dep, required this.onVersion, required this.onRemove});
  final PubDep dep;
  final ValueChanged<String> onVersion;
  final VoidCallback onRemove;

  @override
  State<_DepRow> createState() => _DepRowState();
}

class _DepRowState extends State<_DepRow> {
  late final _c = TextEditingController(text: widget.dep.version ?? '');
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _apply() {
    final v = _c.text.trim();
    if (v == widget.dep.version) return;
    if (!isValidConstraint(v)) {
      setState(() => _error = tr('Versão inválida'));
      return;
    }
    setState(() => _error = null);
    widget.onVersion(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final d = widget.dep;
    final (icon, color) = switch (d.source) {
      DepSource.hosted => (TablerIcons.package, LoomColors.of(context).textSecondary),
      DepSource.sdk => (TablerIcons.brand_flutter, Loom.violet),
      DepSource.git => (TablerIcons.arrows_split_2, Loom.warning),
      DepSource.path => (TablerIcons.folder, Loom.success),
      DepSource.other => (TablerIcons.help_circle, c.textMuted),
    };
    final protected =
        d.source == DepSource.sdk && (d.name == 'flutter' || d.name == 'flutter_test');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border.withValues(alpha: 0.5))),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          SizedBox(
            width: 220,
            child: d.editable
                ? TextField(
                    controller: _c,
                    style: const TextStyle(
                      fontFamily: loomMono,
                      fontFamilyFallback: loomMonoFallback,
                      fontSize: 12.5,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '^1.0.0',
                      errorText: _error,
                    ),
                    onSubmitted: (_) => _apply(),
                    onTapOutside: (_) => _apply(),
                  )
                : Text(
                    d.detail ?? '',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.textMuted, fontSize: 12),
                  ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: protected ? tr('Necessário para o Flutter') : tr('Remover'),
            icon: const Icon(TablerIcons.trash, size: 17),
            onPressed: protected ? null : widget.onRemove,
          ),
        ],
      ),
    );
  }
}

class _AddDialog extends StatefulWidget {
  const _AddDialog();

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  final _name = TextEditingController();
  final _version = TextEditingController();
  var _section = DepSection.dependencies;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _version.dispose();
    super.dispose();
  }

  void _ok() {
    final n = _name.text.trim();
    final v = _version.text.trim();
    if (!isValidPackageName(n)) {
      setState(() => _error = tr('Nome inválido (use minúsculas, números e _).'));
      return;
    }
    if (v.isNotEmpty && !isValidConstraint(v)) {
      setState(() => _error = tr('Versão inválida (ex.: ^1.2.0).'));
      return;
    }
    Navigator.pop(context, (n, v, _section));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Adicionar pacote')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('Nome no pub.dev'), hintText: 'http'),
              onSubmitted: (_) => _ok(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _version,
              decoration: InputDecoration(
                labelText: tr('Versão (opcional)'),
                hintText: tr('vazio = última compatível'),
              ),
              onSubmitted: (_) => _ok(),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<DepSection>(
              initialValue: _section,
              decoration: InputDecoration(labelText: tr('Seção')),
              items: [
                for (final s in DepSection.values) DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (s) => setState(() => _section = s ?? _section),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Loom.error, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
        FilledButton(onPressed: _ok, child: Text(tr('Adicionar'))),
      ],
    );
  }
}
