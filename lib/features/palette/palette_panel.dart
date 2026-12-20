import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/model/loom_node.dart';
import '../../core/schema/widget_schema.dart';
import '../editor/dialogs.dart';
import '../editor/drag_payload.dart';
import '../editor/editor_controller.dart';
import '../editor/widget_icons.dart';

import '../../app/i18n.dart';

final _categoryLabels = {
  WidgetCategory.layout: 'Layout',
  WidgetCategory.basic: tr('Básico'),
  WidgetCategory.input: tr('Botões e entrada'),
  WidgetCategory.scroll: tr('Scroll e listas'),
  WidgetCategory.structure: tr('Estrutura'),
  WidgetCategory.interaction: tr('Interação'),
};

class PalettePanel extends ConsumerStatefulWidget {
  const PalettePanel({super.key, this.onInserted});

  /// After a widget is inserted (clicked or dropped): the Build panel closes
  /// the picker.
  final VoidCallback? onInserted;

  @override
  ConsumerState<PalettePanel> createState() => _PalettePanelState();
}

class _PalettePanelState extends ConsumerState<PalettePanel> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final q = _q.toLowerCase();
    final specs = paletteSpecs
        .where(
          (s) =>
              q.isEmpty ||
              s.name.toLowerCase().contains(q) ||
              s.displayName.toLowerCase().contains(q),
        )
        .toList();
    final s = ref.watch(
      editorProvider.select(
        (s) => (components: s.components, custom: s.customWidgets, current: s.currentClass),
      ),
    );
    bool matches(WidgetClassInfo i) =>
        i.name != s.current &&
        (q.isEmpty || i.displayName.toLowerCase().contains(q) || i.name.toLowerCase().contains(q));
    final comps = s.components.where(matches).toList();
    final custom = s.custom.where(matches).toList();

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 0, 6),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          letterSpacing: 0.6,
          fontWeight: FontWeight.w700,
          color: c.textMuted,
        ),
      ),
    );
    Widget grid(List<Widget> tiles) => LayoutBuilder(
      builder: (context, box) {
        final w = (box.maxWidth - 12) / 3;
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      },
    );
    Widget classTiles(List<WidgetClassInfo> list, IconData icon) => grid([
      for (final i in list)
        _Tile(
          name: i.displayName,
          icon: icon,
          template: () => ref.read(editorProvider.notifier).instanceSource(i.name),
          onInserted: widget.onInserted,
        ),
    ]);
    Widget addButton(String label, VoidCallback onPressed) => Align(
      alignment: Alignment.centerLeft,
      child: TextButton(onPressed: onPressed, child: Text('+ $label')),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            decoration: InputDecoration(
              hintText: S.searchWidgets,
              prefixIcon: const Icon(TablerIcons.search, size: 15),
            ),
            style: const TextStyle(fontSize: 12),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            children: [
              for (final cat in WidgetCategory.values)
                if (specs.any((s) => s.category == cat)) ...[
                  header(_categoryLabels[cat]!),
                  grid([
                    for (final s in specs.where((s) => s.category == cat))
                      _Tile(
                        name: s.displayName,
                        icon: iconNamed(s.icon),
                        template: () => s.template,
                        onInserted: widget.onInserted,
                      ),
                  ]),
                ],
              if (q.isEmpty || comps.isNotEmpty) ...[
                header(S.components),
                classTiles(comps, TablerIcons.components),
                if (q.isEmpty)
                  addButton(S.newComponent, () => createPageOrComponent(context, ref, page: false)),
              ],
              if (q.isEmpty || custom.isNotEmpty) ...[
                header(tr('Custom widgets')),
                classTiles(custom, TablerIcons.puzzle),
                if (q.isEmpty)
                  addButton(tr('Novo custom widget'), () => createCustomWidget(context, ref)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Tile extends ConsumerStatefulWidget {
  const _Tile({required this.name, required this.icon, required this.template, this.onInserted});
  final String name;
  final IconData icon;
  final VoidCallback? onInserted;

  /// Code inserted; read on use so parameters added later are honored.
  final String Function() template;

  @override
  ConsumerState<_Tile> createState() => _TileState();
}

class _TileState extends ConsumerState<_Tile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final tile = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        height: 58,
        decoration: BoxDecoration(
          color: _hover ? c.surface2 : c.bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: _hover ? LoomColors.of(context).accent.withValues(alpha: 0.6) : c.border,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(widget.icon, size: 18, color: LoomColors.of(context).textSecondary),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                widget.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5),
              ),
            ),
          ],
        ),
      ),
    );
    return Tooltip(
      message: trf('{0} — clique para inserir, ou arraste', [widget.name]),
      child: Draggable<DragPayload>(
        data: DragPayload.insert(widget.template(), widget.name),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: DragChip(widget.name),
        onDragCompleted: widget.onInserted,
        child: GestureDetector(
          onTap: () {
            final before = ref.read(editorProvider).buffers;
            ref.read(editorProvider.notifier).insertSmart(widget.template());
            // Closed only when it went in (a refused place keeps the picker).
            if (!identical(ref.read(editorProvider).buffers, before)) widget.onInserted?.call();
          },
          child: tile,
        ),
      ),
    );
  }
}
