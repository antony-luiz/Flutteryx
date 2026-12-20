import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/assets/assets_store.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import 'media_player.dart';

import '../../app/i18n.dart';

/// Project assets (images, fonts, animations, other files) under assets/.
class AssetsPage extends ConsumerStatefulWidget {
  const AssetsPage({super.key});

  @override
  ConsumerState<AssetsPage> createState() => _AssetsPageState();
}

class _AssetsPageState extends ConsumerState<AssetsPage> {
  String _q = '';
  AssetKind? _filter;

  static final _labels = {
    AssetKind.image: tr('Imagens'),
    AssetKind.font: tr('Fontes'),
    AssetKind.animation: tr('Animações'),
    AssetKind.audio: tr('Sons'),
    AssetKind.other: tr('Outros'),
  };

  Future<void> _add() async {
    final files = await FilePicker.pickFiles(dialogTitle: tr('Adicionar assets'));
    final paths = files.map((f) => f.path).whereType<String>().toList();
    if (paths.isEmpty) return;
    await ref.read(editorProvider.notifier).addAssets(paths);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    return ValueListenableBuilder<int>(
      valueListenable: ctrl.assetsRevision,
      builder: (context, _, _) {
        final all = ctrl.listProjectAssets();
        final items = all
            .where((a) => _filter == null || a.kind == _filter)
            .where((a) => _q.isEmpty || a.rel.toLowerCase().contains(_q))
            .toList();
        return Container(
          color: c.bg,
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionPageHeader(
                      icon: TablerIcons.photo_video,
                      title: tr('Assets'),
                      subtitle: tr(
                        'Imagens, fontes e outros arquivos da pasta assets/. Os arquivos novos são copiados para '
                        'assets/images, assets/fonts… e declarados no pubspec.yaml.',
                      ),
                      actions: [
                        FilledButton.icon(
                          onPressed: _add,
                          icon: const Icon(TablerIcons.file_upload, size: 16),
                          label: Text(tr('Adicionar arquivos')),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            decoration: InputDecoration(
                              hintText: tr('Buscar asset…'),
                              prefixIcon: Icon(TablerIcons.search, size: 16),
                            ),
                            onChanged: (v) => setState(() => _q = v.toLowerCase()),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SegmentedButton<AssetKind?>(
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(
                              value: null,
                              label: Text(trf('Todos ({0})', [all.length])),
                            ),
                            for (final k in AssetKind.values)
                              ButtonSegment(
                                value: k,
                                label: Text(
                                  '${_labels[k]} (${all.where((a) => a.kind == k).length})',
                                ),
                              ),
                          ],
                          selected: {_filter},
                          onSelectionChanged: (s) => setState(() => _filter = s.first),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: items.isEmpty
                          ? Center(
                              child: Text(
                                all.isEmpty
                                    ? tr('Nenhum asset ainda. Clique em "Adicionar arquivos".')
                                    : tr('Nada encontrado.'),
                                style: TextStyle(color: c.textMuted),
                              ),
                            )
                          : GridView.builder(
                              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 190,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: 0.82,
                              ),
                              itemCount: items.length,
                              itemBuilder: (_, i) => _AssetCard(item: items[i]),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AssetCard extends ConsumerWidget {
  const _AssetCard({required this.item});
  final AssetItem item;

  static String _size(int b) => b < 1024
      ? '$b B'
      : b < 1024 * 1024
      ? '${(b / 1024).toStringAsFixed(1)} KB'
      : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final isRaster = item.kind == AssetKind.image && !item.rel.toLowerCase().endsWith('.svg');
    final media = mediaKindOf(item.path);
    Future<void> play() => showMediaPlayerDialog(context, item.path, subtitle: item.rel);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: media != null
                ? _PlayPreview(
                    icon: media == MediaKind.video ? TablerIcons.movie : TablerIcons.music,
                    tooltip: media == MediaKind.video ? tr('Assistir') : tr('Ouvir'),
                    onTap: play,
                  )
                : Container(
                    color: c.bg,
                    padding: const EdgeInsets.all(8),
                    child: isRaster
                        ? Image.file(
                            File(item.path),
                            fit: BoxFit.contain,
                            cacheWidth: 360,
                            errorBuilder: (_, _, _) =>
                                Icon(TablerIcons.photo_x, color: c.textMuted),
                          )
                        : Icon(
                            switch (item.kind) {
                              AssetKind.image => TablerIcons.photo,
                              AssetKind.font => TablerIcons.typography,
                              AssetKind.animation => TablerIcons.keyframes,
                              AssetKind.audio => TablerIcons.music,
                              AssetKind.other => TablerIcons.file,
                            },
                            size: 40,
                            color: c.textMuted,
                          ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                      ),
                      Text(
                        '${item.rel.substring(0, item.rel.length - item.name.length)} · ${_size(item.size)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  popUpAnimationStyle: LoomMotion.popupStyle,
                  icon: const Icon(TablerIcons.dots_vertical, size: 16),
                  itemBuilder: (_) => [
                    if (item.kind == AssetKind.image && isRaster)
                      PopupMenuItem(value: 'use', height: 30, child: Text(tr('Usar no canvas'))),
                    if (media != null)
                      PopupMenuItem(
                        value: 'play',
                        height: 30,
                        child: Text(media == MediaKind.video ? tr('Assistir') : tr('Ouvir')),
                      ),
                    PopupMenuItem(
                      value: 'code',
                      height: 30,
                      child: Text(tr('Abrir na aba Código')),
                    ),
                    PopupMenuItem(value: 'copy', height: 30, child: Text(tr('Copiar caminho'))),
                    PopupMenuItem(value: 'remove', height: 30, child: Text(tr('Remover'))),
                  ],
                  onSelected: (v) async {
                    switch (v) {
                      case 'use':
                        ctrl.useImageAsset(item.rel);
                      case 'play':
                        await play();
                      case 'code':
                        // Selected in the Code tab's tree, its folders open.
                        ctrl.openCodeFile(item.path);
                      case 'copy':
                        await Clipboard.setData(ClipboardData(text: item.rel));
                      case 'remove':
                        final uses = ctrl.assetUsages(item.rel);
                        final ok = await confirm(
                          context,
                          trf('Remover {0}?', [item.name]),
                          trf('{0}\nUma cópia fica guardada na pasta de backups do Flutteryx.', [
                            uses.isEmpty
                                ? tr('O arquivo não é usado no código.')
                                : trf('Usado em: {0}.', [uses.take(5).join(', ')]),
                          ]),
                        );
                        if (ok) await ctrl.removeAsset(item);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Preview area of a sound or video card: plays it on click; the icon turns
/// into a play button on hover.
class _PlayPreview extends StatefulWidget {
  const _PlayPreview({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_PlayPreview> createState() => _PlayPreviewState();
}

class _PlayPreviewState extends State<_PlayPreview> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Material(
      color: c.bg,
      child: Tooltip(
        message: widget.tooltip,
        child: InkWell(
          onTap: widget.onTap,
          hoverColor: c.hover,
          onHover: (h) => setState(() => _hover = h),
          child: Center(
            child: Icon(
              _hover ? TablerIcons.player_play : widget.icon,
              size: 40,
              color: _hover ? c.text : c.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
