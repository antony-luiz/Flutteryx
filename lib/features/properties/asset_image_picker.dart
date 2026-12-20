import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/assets/assets_store.dart';
import '../editor/editor_controller.dart';

/// "Arquivo do app" of an image: the pictures already in the project, or
/// one brought from the computer (copied into `assets/images/` and declared
/// in pubspec.yaml). Returns the path used in code (`assets/images/x.png`).
Future<String?> showAssetImagePicker(BuildContext context, {String current = ''}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _AssetImagePicker(current: current),
    );

class _AssetImagePicker extends ConsumerStatefulWidget {
  const _AssetImagePicker({required this.current});
  final String current;

  @override
  ConsumerState<_AssetImagePicker> createState() => _AssetImagePickerState();
}

class _AssetImagePickerState extends ConsumerState<_AssetImagePicker> {
  String _query = '';
  bool _busy = false;

  Future<void> _import() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: tr('Importar imagens do computador'),
      type: FileType.image,
    );
    final files = picked.map((f) => f.path).whereType<String>().toList();
    if (files.isEmpty) return;
    setState(() => _busy = true);
    try {
      final added = await ref.read(editorProvider.notifier).addAssets(files);
      // One picture brought in: it is the one wanted.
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
        .where((a) => a.kind == AssetKind.image)
        .toList();
    final q = _query.toLowerCase();
    final shown = q.isEmpty ? all : all.where((a) => a.rel.toLowerCase().contains(q)).toList();
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Imagens do app'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: tr('Pesquisar imagem'),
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
              const SizedBox(height: 12),
              Expanded(
                child: shown.isEmpty
                    ? Center(
                        child: Text(
                          all.isEmpty
                              ? tr(
                                  'O app ainda não tem imagens. Importe do computador: elas vão '
                                  'para assets/images e ficam declaradas no pubspec.yaml.',
                                )
                              : tr('Nenhuma imagem com esse nome.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.textMuted, fontSize: 12.5),
                        ),
                      )
                    : GridView.builder(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 150,
                          mainAxisExtent: 150,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: shown.length,
                        itemBuilder: (context, i) {
                          final a = shown[i];
                          return _AssetTile(
                            asset: a,
                            selected: a.rel == widget.current,
                            onTap: () => Navigator.pop(context, a.rel),
                          );
                        },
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

class _AssetTile extends StatelessWidget {
  const _AssetTile({required this.asset, required this.selected, required this.onTap});
  final AssetItem asset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Material(
      color: selected ? c.selected : c.surface2,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: selected ? c.accent : c.border, width: selected ? 1.5 : 1),
          ),
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              Expanded(
                child: asset.rel.toLowerCase().endsWith('.svg')
                    ? Center(child: Icon(TablerIcons.photo, color: c.textMuted))
                    : Image.file(
                        File(asset.path),
                        fit: BoxFit.contain,
                        cacheWidth: 260,
                        errorBuilder: (context, error, stack) =>
                            Center(child: Icon(TablerIcons.photo_x, color: c.textMuted)),
                      ),
              ),
              const SizedBox(height: 4),
              Text(
                asset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(size: 10.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
