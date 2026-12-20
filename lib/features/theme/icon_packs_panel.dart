import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/theme/icon_packs.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';

/// Tema › Ícones: icon packs the project can use besides Material and Font
/// Awesome — pub.dev packages and icon fonts (.ttf) with a generated class.
/// Same card as [FontsPanel].
class IconPacksPanel extends ConsumerStatefulWidget {
  const IconPacksPanel({super.key});

  @override
  ConsumerState<IconPacksPanel> createState() => _IconPacksPanelState();
}

class _IconPacksPanelState extends ConsumerState<IconPacksPanel> {
  String? _busy;
  String? _error;

  EditorController get _ctrl => ref.read(editorProvider.notifier);

  Future<void> _run(String what, Future<String?> Function() job) async {
    setState(() {
      _busy = what;
      _error = null;
    });
    final e = await job();
    if (mounted) {
      setState(() {
        _busy = null;
        _error = e;
      });
    }
  }

  Future<void> _addPackage() async {
    final have = {for (final x in _ctrl.iconPacks) x.id};
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _IconPackageDialog(installed: have),
    );
    if (name == null) return;
    await _run(name, () => _ctrl.addIconPackage(name));
  }

  Future<void> _addFont() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: tr('Fonte de ícones (.ttf) e o config.json ou selection.json dela'),
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf', 'json', 'dart'],
    );
    final paths = files.map((f) => f.path).whereType<String>().toList();
    if (paths.isEmpty || !mounted) return;
    bool ext(String f, List<String> e) => e.contains(p.extension(f).toLowerCase());
    final font = paths.where((f) => ext(f, const ['.ttf', '.otf'])).firstOrNull;
    final map = paths.where((f) => ext(f, const ['.json', '.dart'])).firstOrNull;
    if (font == null || map == null) {
      setState(
        () => _error = tr(
          'Escolha os dois arquivos juntos: a fonte (.ttf) e o config.json (FlutterIcon, '
          'Fontello), o selection.json (IcoMoon) ou o .dart que vieram com ela.',
        ),
      );
      return;
    }
    // Name suggested by the config (`"name": "MyIcons"`), else the font file.
    var guess = p.basenameWithoutExtension(font);
    if (map.toLowerCase().endsWith('.json')) {
      final name = parseIconFontConfig(await File(map).readAsString())?.name;
      if (name != null) guess = name;
    }
    if (!mounted) return;
    final name = await showTextInput(
      context,
      tr('Nome dos ícones'),
      initial: iconClassName(guess),
      hint: tr('ex.: AppIcons'),
      action: tr('Adicionar'),
    );
    if (name == null || name.trim().isEmpty) return;
    await _run(name, () => _ctrl.addIconFont(font, map, name));
  }

  Future<void> _remove(IconPack pack) async {
    final users = _ctrl.iconPackUsers(pack);
    if (users.isNotEmpty) {
      setState(
        () => _error = trf(
          'Os ícones ainda são usados em {0}. Troque esses ícones antes de remover.',
          [users.take(3).join(', ')],
        ),
      );
      return;
    }
    final ok = await confirm(
      context,
      trf('Remover os ícones {0}?', [pack.id]),
      pack.kind == IconPackKind.package
          ? trf('O pacote {0} sai do pubspec.yaml.', [pack.id])
          : tr('A classe e a fonte saem do projeto (uma cópia fica no backup).'),
    );
    if (ok) await _run(pack.id, () => _ctrl.removeIconPack(pack));
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    ref.watch(editorProvider.select((s) => s.pubspec));
    return ValueListenableBuilder<int>(
      valueListenable: _ctrl.iconPacksRevision,
      builder: (context, _, _) {
        final packs = _ctrl.iconPacks;
        return Container(
          margin: const EdgeInsets.only(bottom: 18),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    tr('Ícones'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 10),
                  if (_busy != null) ...[
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      trf('Preparando {0}…', [_busy]),
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _ctrl.hasFontAwesome
                    ? tr(
                        'Material e Font Awesome já vêm prontos. Adicione outros pacotes de ícones '
                        'para escolhê-los no seletor de ícones.',
                      )
                    : tr(
                        'Material já vem pronto. Adicione outros pacotes de ícones para escolhê-los '
                        'no seletor de ícones.',
                      ),
                style: TextStyle(color: c.textMuted, fontSize: 12),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: Loom.error)),
                ),
              const SizedBox(height: 12),
              SectionLabel(tr('Pacotes de ícones do projeto'), count: packs.length),
              const SizedBox(height: 6),
              if (packs.isEmpty)
                Text(
                  tr(
                    'Nenhum pacote ainda. Adicione um do pub.dev (Phosphor, Lucide…) ou uma '
                    'fonte de ícones (.ttf) feita no FlutterIcon, Fontello ou IcoMoon.',
                  ),
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                )
              else
                Wrap(spacing: 8, runSpacing: 8, children: [for (final x in packs) _packChip(c, x)]),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                children: [
                  AddLink(
                    tr('Adicionar pacote do pub.dev'),
                    onPressed: _busy == null ? _addPackage : null,
                  ),
                  AddLink(
                    tr('Adicionar fonte de ícones (.ttf)'),
                    onPressed: _busy == null ? _addFont : null,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _packChip(LoomColors c, IconPack x) {
    final sample = x.classes.first.icons.values.take(5);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final g in sample)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: PackIcon(g, size: 16, color: c.textSecondary),
            ),
          const SizedBox(width: 2),
          Text(x.id, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          Text(
            x.kind == IconPackKind.package
                ? trf('{0} ícones · pub.dev', [x.count])
                : trf('{0} ícones · fonte', [x.count]),
            style: monoStyle(size: 11, color: c.textMuted),
          ),
          IconButton(
            tooltip: tr('Remover'),
            visualDensity: VisualDensity.compact,
            iconSize: 14,
            onPressed: _busy == null ? () => _remove(x) : null,
            icon: Icon(TablerIcons.x, color: c.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Popular icon packages on pub.dev and a search for any other name.
/// Same structure as the font picker of Tema › Fonte.
class _IconPackageDialog extends StatefulWidget {
  const _IconPackageDialog({required this.installed});
  final Set<String> installed;

  @override
  State<_IconPackageDialog> createState() => _IconPackageDialogState();
}

class _IconPackageDialogState extends State<_IconPackageDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final q = _q.trim().toLowerCase();
    final list = [
      for (final (pkg, label) in popularIconPackages)
        if (!widget.installed.contains(pkg) &&
            (q.isEmpty || pkg.contains(q) || label.toLowerCase().contains(q)))
          (pkg, label),
    ];
    final typed = _q.trim();
    final exact =
        typed.isNotEmpty &&
        !popularIconPackages.any((x) => x.$1 == typed) &&
        !widget.installed.contains(typed);

    Widget item(String pkg, String? label) => ListTile(
      dense: true,
      title: Text(label ?? pkg, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
        label == null ? tr('pub.dev · adicionar este pacote') : pkg,
        style: label == null
            ? TextStyle(fontSize: 11.5, color: c.textMuted)
            : monoStyle(size: 11.5, color: c.textMuted),
      ),
      onTap: () => Navigator.pop(context, pkg),
    );

    return AlertDialog(
      title: Text(tr('Adicionar pacote de ícones')),
      content: SizedBox(
        width: 440,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr('Buscar ou digitar o nome de um pacote do pub.dev'),
                prefixIcon: const Icon(TablerIcons.search, size: 16),
              ),
              onChanged: (v) => setState(() => _q = v),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) Navigator.pop(context, v.trim());
              },
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  children: [
                    if (exact) item(typed, null),
                    if (list.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 0, 4),
                        child: SectionLabel(tr('Populares')),
                      ),
                      for (final (pkg, label) in list) item(pkg, label),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar')))],
    );
  }
}
