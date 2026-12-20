import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/theme/font_codec.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';

/// Tema › Fonte: the app's font (titles and texts in FlutterFlow projects)
/// and the font families bundled in the project.
class FontsPanel extends ConsumerStatefulWidget {
  const FontsPanel({super.key});

  @override
  ConsumerState<FontsPanel> createState() => _FontsPanelState();
}

class _FontsPanelState extends ConsumerState<FontsPanel> {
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

  /// Picks and applies a font for the app (or a FlutterFlow group).
  Future<void> _choose({bool titles = false}) async {
    final ff = _ctrl.flutterFlowThemePath != null;
    final r = await showDialog<_FontChoice>(
      context: context,
      builder: (_) => _FontPickerDialog(
        bundled: [
          for (final f in _ctrl.projectFonts)
            if (!_ctrl.iconFontFamilies.contains(f.family)) f.family,
        ],
        allowDefault: !ff,
        current: _ctrl.projectFont(titles: titles),
      ),
    );
    if (r == null) return;
    final family = r.family;
    await _run(family ?? 'Roboto', () async {
      final bundled = _ctrl.projectFonts.any((f) => f.family == family);
      // Flutteryx projects bundle Google Fonts in assets/fonts (works
      // offline); FlutterFlow ones load them with the google_fonts package.
      if (family != null && !bundled && !ff) {
        final e = await _ctrl.addGoogleFont(family);
        if (e != null) return e;
      }
      return _ctrl.setProjectFont(family, titles: titles);
    });
  }

  Future<void> _addGoogle() async {
    final r = await showDialog<_FontChoice>(
      context: context,
      builder: (_) => const _FontPickerDialog(bundled: [], allowDefault: false),
    );
    final family = r?.family;
    if (family == null) return;
    await _run(family, () => _ctrl.addGoogleFont(family));
  }

  Future<void> _addFiles() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: tr('Arquivos da fonte (.ttf / .otf)'),
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
    );
    final paths = files.map((f) => f.path).whereType<String>().toList();
    if (paths.isEmpty || !mounted) return;
    // Family name suggested from the first file (`Poppins-Bold.ttf`).
    final guess = p.basenameWithoutExtension(paths.first).split(RegExp('[-_]')).first;
    final family = await showTextInput(
      context,
      tr('Nome da fonte'),
      initial: guess,
      hint: tr('ex.: Minha Fonte'),
      action: tr('Adicionar'),
    );
    if (family == null || family.trim().isEmpty) return;
    await _run(family, () => _ctrl.addFontFiles(family, paths));
  }

  Future<void> _remove(String family) async {
    final ok = await confirm(
      context,
      trf('Remover a fonte {0}?', [family]),
      tr(
        'Os arquivos saem de assets/fonts (uma cópia fica no backup). Textos que usam a fonte voltam para a padrão.',
      ),
    );
    if (ok) {
      await _run(family, () async {
        await _ctrl.removeFont(family);
        return null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    ref.watch(editorProvider.select((s) => s.pubspec));
    final ff = _ctrl.flutterFlowThemePath != null;
    // Icon fonts are listed in Tema › Ícones.
    final icons = _ctrl.iconFontFamilies;
    final fonts = [
      for (final f in _ctrl.projectFonts)
        if (!icons.contains(f.family)) f,
    ];

    Widget fontRow(String label, String? family, VoidCallback onChange) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: TextStyle(color: c.textMuted, fontSize: 12.5)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  family ?? tr('Padrão (Roboto)'),
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                Text(
                  tr('Aa Bb Cc 123 — O rápido texto de exemplo'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: family, fontSize: 16, color: c.text),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: _busy == null ? onChange : null,
            child: Text(tr('Trocar fonte')),
          ),
        ],
      ),
    );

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
              Text(tr('Fonte'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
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
          const SizedBox(height: 12),
          if (ff) ...[
            fontRow(tr('Títulos'), _ctrl.projectFont(titles: true), () => _choose(titles: true)),
            fontRow(tr('Textos'), _ctrl.projectFont(), () => _choose()),
          ] else
            fontRow(tr('Fonte do app'), _ctrl.projectFont(), () => _choose()),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!, style: const TextStyle(color: Loom.error)),
            ),
          const SizedBox(height: 6),
          SectionLabel(tr('Fontes do projeto'), count: fonts.length),
          const SizedBox(height: 6),
          if (fonts.isEmpty)
            Text(
              ff
                  ? tr(
                      'Nenhuma fonte própria. As fontes do Google Fonts são carregadas pelo pacote '
                      'google_fonts; adicione arquivos para usar uma fonte própria.',
                    )
                  : tr(
                      'Nenhuma fonte ainda. A fonte escolhida é baixada do Google Fonts para '
                      'assets/fonts e funciona sem internet.',
                    ),
              style: TextStyle(color: c.textMuted, fontSize: 12),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in fonts)
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                    decoration: BoxDecoration(
                      color: c.bg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          f.family,
                          style: TextStyle(fontFamily: f.family, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          trf('{0} arquivo(s)', [f.files.length]),
                          style: monoStyle(size: 11, color: c.textMuted),
                        ),
                        IconButton(
                          tooltip: tr('Remover'),
                          visualDensity: VisualDensity.compact,
                          iconSize: 14,
                          onPressed: _busy == null ? () => _remove(f.family) : null,
                          icon: Icon(TablerIcons.x, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: _busy == null ? _addGoogle : null,
                child: Text('+ ${tr('Adicionar do Google Fonts')}'),
              ),
              TextButton(
                onPressed: _busy == null ? _addFiles : null,
                child: Text('+ ${tr('Adicionar arquivos (.ttf/.otf)')}'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FontChoice {
  const _FontChoice(this.family);

  /// Null = Flutter's default font.
  final String? family;
}

/// Bundled fonts, popular Google Fonts and a search for any other family.
class _FontPickerDialog extends StatefulWidget {
  const _FontPickerDialog({required this.bundled, required this.allowDefault, this.current});
  final List<String> bundled;
  final bool allowDefault;
  final String? current;

  @override
  State<_FontPickerDialog> createState() => _FontPickerDialogState();
}

class _FontPickerDialogState extends State<_FontPickerDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final q = _q.trim().toLowerCase();
    bool match(String f) => q.isEmpty || f.toLowerCase().contains(q);
    final google = popularFonts.where((f) => !widget.bundled.contains(f) && match(f)).toList();
    final typed = _q.trim();
    final exact =
        typed.isNotEmpty &&
        ![...popularFonts, ...widget.bundled].any((f) => f.toLowerCase() == typed.toLowerCase());

    Widget item(String? family, {String? subtitle}) {
      final selected = family == widget.current;
      return ListTile(
        dense: true,
        selected: selected,
        title: Text(
          family ?? tr('Padrão (Roboto)'),
          style: TextStyle(fontFamily: family, fontSize: 14.5),
        ),
        subtitle: subtitle == null
            ? null
            : Text(subtitle, style: TextStyle(fontSize: 11.5, color: c.textMuted)),
        trailing: selected ? Icon(TablerIcons.check, size: 16, color: c.accent) : null,
        onTap: () => Navigator.pop(context, _FontChoice(family)),
      );
    }

    return AlertDialog(
      title: Text(tr('Escolher fonte')),
      content: SizedBox(
        width: 440,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr('Buscar ou digitar o nome de uma fonte do Google Fonts'),
                prefixIcon: const Icon(TablerIcons.search, size: 16),
              ),
              onChanged: (v) => setState(() => _q = v),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) Navigator.pop(context, _FontChoice(v.trim()));
              },
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  children: [
                    if (exact) item(typed, subtitle: tr('Google Fonts · baixar esta fonte')),
                    if (widget.allowDefault && q.isEmpty) item(null),
                    if (widget.bundled.any(match)) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 0, 4),
                        child: SectionLabel(tr('No projeto')),
                      ),
                      for (final f in widget.bundled.where(match)) item(f),
                    ],
                    if (google.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 0, 4),
                        child: SectionLabel(tr('Google Fonts')),
                      ),
                      for (final f in google) item(f),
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
