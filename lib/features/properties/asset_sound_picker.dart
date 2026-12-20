import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/assets/assets_store.dart';
import '../editor/editor_controller.dart';

/// The sound file of "Tocar som": the sounds already in the project, or one
/// brought from the computer (copied into `assets/sounds/` and declared in
/// pubspec.yaml). Returns the path used in code (`assets/sounds/x.mp3`).
Future<String?> showAssetSoundPicker(BuildContext context, {String current = ''}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _AssetSoundPicker(current: current),
    );

class _AssetSoundPicker extends ConsumerStatefulWidget {
  const _AssetSoundPicker({required this.current});
  final String current;

  @override
  ConsumerState<_AssetSoundPicker> createState() => _AssetSoundPickerState();
}

class _AssetSoundPickerState extends ConsumerState<_AssetSoundPicker> {
  String _query = '';
  bool _busy = false;

  Future<void> _import() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: tr('Importar sons do computador'),
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'wav', 'ogg', 'm4a', 'aac'],
    );
    final files = picked.map((f) => f.path).whereType<String>().toList();
    if (files.isEmpty) return;
    setState(() => _busy = true);
    try {
      final added = await ref.read(editorProvider.notifier).addAssets(files);
      // One sound brought in: it is the one wanted.
      if (added.length == 1 && mounted) Navigator.pop(context, added.single);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.pubspec));
    final all = ref
        .read(editorProvider.notifier)
        .listProjectAssets()
        .where((a) => a.kind == AssetKind.audio)
        .toList();
    final q = _query.toLowerCase();
    final shown = q.isEmpty ? all : all.where((a) => a.rel.toLowerCase().contains(q)).toList();
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Sons do app'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                tr('Arquivos .mp3, .wav, .ogg ou .m4a da pasta assets do app.'),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: tr('Buscar'),
                        prefixIcon: const Icon(TablerIcons.search, size: 16),
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _busy ? null : _import,
                    icon: const Icon(TablerIcons.file_upload, size: 16),
                    label: Text(tr('Importar do computador')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: shown.isEmpty
                    ? Center(
                        child: Text(
                          all.isEmpty
                              ? tr(
                                  'O app ainda não tem sons. Importe do computador: eles vão '
                                  'para assets/sounds e ficam declarados no pubspec.yaml.',
                                )
                              : tr('Nenhum som com esse nome.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.textMuted, fontSize: 12),
                        ),
                      )
                    : ListView(
                        children: [
                          for (final a in shown)
                            ListTile(
                              dense: true,
                              selected: a.rel == widget.current,
                              leading: Icon(TablerIcons.music, size: 16, color: c.textSecondary),
                              minLeadingWidth: 16,
                              title: Text(a.name, style: const TextStyle(fontSize: 13)),
                              subtitle: Text(
                                a.rel,
                                overflow: TextOverflow.ellipsis,
                                style: monoStyle(size: 11, color: c.textMuted),
                              ),
                              onTap: () => Navigator.pop(context, a.rel),
                            ),
                        ],
                      ),
              ),
              if (_busy) const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
