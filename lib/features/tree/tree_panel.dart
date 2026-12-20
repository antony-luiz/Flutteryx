import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../core/codec/expr_eval.dart' show PreviewTranslations;
import '../../app/theme.dart';
import '../code/code_tabs.dart' show openSelectionInCode;
import '../../core/edits/actions_codec.dart';
import '../../core/edits/api_response.dart';
import '../../core/edits/data_binding.dart' show fieldReadBy, readTextBinding;
import '../../core/edits/widget_names.dart';
import '../../core/edits/wrappers.dart';
import '../../core/model/loom_expr.dart';
import '../../core/model/loom_node.dart';
import '../../core/preview/interpreter.dart' show defaultPreviewShown, hasPreviewToggle;
import '../../core/schema/widget_schema.dart';
import '../editor/dialogs.dart';
import '../editor/drag_payload.dart';
import '../editor/editor_controller.dart';
import '../editor/editor_shortcuts.dart' show editorFocusNode;
import '../editor/widget_icons.dart';
import '../editor/widgets.dart' show SearchField;

import '../../app/i18n.dart';

const _rowHeight = 24.0;

/// A spacer row (a `SizedBox` used as a gap) is a thin dashed line.
const _spacerHeight = 14.0;

/// The size of a `SizedBox` used only as a gap (one of width/height, no
/// child), shown in the tree as a dashed line; null for any other node.
String? spacerSize(LoomNode n) {
  if (n.kind != LoomNodeKind.widget || n.type != 'SizedBox' || n.children.isNotEmpty) return null;
  final w = n.props['width'];
  final h = n.props['height'];
  if ((w == null) == (h == null)) return null;
  if (n.props.keys.any((k) => k != 'width' && k != 'height' && k != 'key')) return null;
  return (w ?? h)!.source;
}

/// Children shown in the tree: a button's icon is edited in the button's
/// panel (Ícone), so it is not listed under it.
List<LoomNode> treeChildren(LoomNode n) => [
  for (final k in n.children)
    if (!(n.type == 'AppButton' && k.parentSlot == 'icon')) k,
];

class _Row {
  _Row(this.node, this.depth, this.hasChildren) : spacer = spacerSize(node);
  final LoomNode node;
  final int depth;
  final bool hasChildren;
  final String? spacer;
  double get height => spacer != null ? _spacerHeight : _rowHeight;
}

class TreePanel extends ConsumerStatefulWidget {
  const TreePanel({super.key, this.search = true});

  /// Shows the search field (the Construir panel opens it from its toolbar).
  final bool search;

  @override
  ConsumerState<TreePanel> createState() => _TreePanelState();
}

class _TreePanelState extends ConsumerState<TreePanel> {
  /// Rows variables of the page's queries → their table.
  Map<String, String> _rowVars = const {};
  final _collapsed = <String>{};
  final _scroll = ScrollController();
  String? _lastSelected;
  ({String id, int zone})? _dropHover;
  String _q = '';

  /// Last row clicked and when (a second click soon after opens a component).
  String? _lastTapId;
  DateTime? _lastTap;

  @override
  void didUpdateWidget(TreePanel old) {
    super.didUpdateWidget(old);
    if (!widget.search && _q.isNotEmpty) _q = '';
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<_Row> _flatten(LoomNode root) {
    final q = _q.trim().toLowerCase();
    if (q.isNotEmpty) return _filtered(root, q);
    final out = <_Row>[];
    void walk(LoomNode n, int depth) {
      if (isHiddenWrapper(n)) return walk(n.children.single, depth);
      final kids = treeChildren(n);
      out.add(_Row(n, depth, kids.isNotEmpty));
      if (_collapsed.contains(n.id)) return;
      for (final k in kids) {
        walk(k, depth + 1);
      }
    }

    walk(root, 0);
    return out;
  }

  /// Search: matching nodes plus their ancestors, fully expanded.
  List<_Row> _filtered(LoomNode root, String q) {
    bool hit(LoomNode n) =>
        '${_nameOf(n) ?? ''} ${nodeTitle(n)} ${nodeHint(n) ?? ''} ${n.parentSlot ?? ''}'
            .toLowerCase()
            .contains(q);
    final out = <_Row>[];
    bool walk(LoomNode n, int depth) {
      if (isHiddenWrapper(n)) return walk(n.children.single, depth);
      final at = out.length;
      final kids = treeChildren(n);
      out.add(_Row(n, depth, kids.isNotEmpty));
      var any = hit(n);
      for (final k in kids) {
        if (walk(k, depth + 1)) any = true;
      }
      if (!any) out.removeRange(at, out.length);
      return any;
    }

    walk(root, 0);
    return out;
  }

  void _ensureVisible(List<_Row> rows, String id) {
    // Expand ancestors.
    var changed = false;
    for (final r in List.of(_collapsed)) {
      if (id.startsWith('$r/')) {
        _collapsed.remove(r);
        changed = true;
      }
    }
    if (changed) {
      setState(() {});
      return;
    }
    final i = rows.indexWhere((r) => r.node.id == id);
    if (i < 0 || !_scroll.hasClients) return;
    final top = rows.take(i).fold(0.0, (t, r) => t + r.height);
    final pos = _scroll.position;
    if (top < pos.pixels || top + rows[i].height > pos.pixels + pos.viewportDimension) {
      _scroll.animateTo(
        (top - pos.viewportDimension / 3).clamp(0, pos.maxScrollExtent),
        duration: LoomMotion.tab,
        curve: LoomMotion.curve,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(editorProvider.select((s) => (s.revision, s.currentClass, s.previewVisibility)));
    _rowVars = ref.read(editorProvider.notifier).queryRowVars;
    var selected = ref.watch(editorProvider.select((s) => s.selectedId));
    final root = ref.read(editorProvider).current?.root;
    if (root == null) return Center(child: Text(S.noPageSelected));
    // A hidden wrapper (click, padding, opacity...) is shown through its child.
    final selNode = ref.read(editorProvider).selected;
    if (selNode != null && isHiddenWrapper(selNode)) selected = visibleNode(selNode).id;
    final rows = _flatten(root);
    final sel = selected;
    if (sel != null && sel != _lastSelected) {
      _lastSelected = sel;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureVisible(_flatten(root), sel);
      });
    }
    final ctrl = ref.read(editorProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.search)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
            child: SearchField(
              hint: tr('Pesquisar na árvore'),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
        Expanded(
          child: ValueListenableBuilder<String?>(
            valueListenable: ctrl.hovered,
            builder: (context, hovered, _) => ListView.builder(
              controller: _scroll,
              itemExtentBuilder: (i, _) => i < rows.length ? rows[i].height : null,
              itemCount: rows.length,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemBuilder: (context, i) => _buildRow(rows[i], selected, hovered),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRow(_Row r, String? selected, String? hovered) {
    final c = LoomColors.of(context);
    final n = r.node;
    final ctrl = ref.read(editorProvider.notifier);
    final isSel = n.id == selected;
    final isHover = n.id == hovered;
    final owner = gestureOwner(n);
    final viewRoot = isViewRoot(n);
    // The page itself has no click actions (hide keyboard is a setting).
    final hasAction = !viewRoot && owner != null && actionsOf(owner).isNotEmpty;
    final drop = _dropHover?.id == n.id ? _dropHover!.zone : null;
    final condition = wrapperOf(n, WrapperKind.condition);
    final opacity = wrapperOf(n, WrapperKind.opacity);
    final elevation = wrapperOf(n, WrapperKind.elevation);
    final query = widgetQueryWrapper(n);
    BuildContext? rowContext;

    final row = Container(
      decoration: BoxDecoration(
        color: isSel
            ? c.selected
            : isHover
            ? c.hover
            : null,
        border: Border(
          top: BorderSide(
            color: drop == 0 ? LoomColors.of(context).accent : Colors.transparent,
            width: 2,
          ),
          bottom: BorderSide(
            color: drop == 2 ? LoomColors.of(context).accent : Colors.transparent,
            width: 2,
          ),
          // Selection is the filled row only (no accent bar).
          left: const BorderSide(color: Colors.transparent, width: 2),
        ),
      ),
      foregroundDecoration: drop == 1
          ? BoxDecoration(border: Border.all(color: LoomColors.of(context).accent, width: 1.5))
          : null,
      padding: EdgeInsets.only(left: 4.0 + (r.depth * 10).clamp(0, 150).toDouble()),
      child: r.spacer != null
          ? Tooltip(
              message: trf('Espaço de {0}', [r.spacer!]),
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  CustomPaint(
                    size: const Size(14, 1),
                    painter: _DashPainter(isSel ? c.accent : c.borderStrong),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    r.spacer!,
                    style: monoStyle(
                      size: 10,
                      color: isSel ? c.accent : c.textMuted,
                    ).copyWith(height: 1),
                  ),
                ],
              ),
            )
          : Row(
              children: [
                SizedBox(
                  width: 16,
                  child: r.hasChildren
                      ? InkWell(
                          onTap: () => setState(() {
                            _collapsed.contains(n.id)
                                ? _collapsed.remove(n.id)
                                : _collapsed.add(n.id);
                          }),
                          child: Icon(
                            _collapsed.contains(n.id)
                                ? TablerIcons.chevron_right
                                : TablerIcons.chevron_down,
                            size: 14,
                            color: c.textMuted,
                          ),
                        )
                      : null,
                ),
                Icon(
                  viewRoot ? TablerIcons.device_mobile : iconForNode(n),
                  size: 14,
                  color: viewRoot ? c.text : _kindColor(n),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: viewRoot
                      ? Text(
                          ref.read(editorProvider).current?.displayName ?? nodeTitle(n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textStrong,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : _label(n, c),
                ),
                if (query != null || (viewRoot && isDataQuery(outerNode(n))))
                  Tooltip(
                    message: tr('Tem consulta ao banco'),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(TablerIcons.database, size: 13, color: c.textMuted),
                    ),
                  ),
                if (elevation != null)
                  Tooltip(
                    message: trf('Elevação {0}', [elevation.props['elevation']?.source ?? '']),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(TablerIcons.stack_2, size: 13, color: c.textMuted),
                    ),
                  ),
                if (opacity != null)
                  Tooltip(
                    message: trf('Opacidade {0}', [opacity.props['opacity']?.source ?? '']),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(TablerIcons.droplet, size: 13, color: c.textMuted),
                    ),
                  ),
                if (condition != null)
                  Tooltip(
                    message: trf('Visível só quando: {0}', [
                      condition.label ?? condition.props['visible']?.source ?? '',
                    ]),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(TablerIcons.route, size: 13, color: c.textMuted),
                    ),
                  ),
                if (n.animations.isNotEmpty)
                  Tooltip(
                    message: tr('Tem animação'),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(TablerIcons.player_play, size: 14, color: c.accent),
                    ),
                  ),
                if (viewRoot && (ctrl.pageLoad?.call != null))
                  Tooltip(
                    message: tr('Tem ações ao carregar'),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(TablerIcons.rocket, size: 13, color: c.textMuted),
                    ),
                  ),
                if (hasAction)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      TablerIcons.bolt,
                      size: 13,
                      color: LoomColors.of(context).textMuted,
                    ),
                  ),
                if (hasPreviewToggle(n))
                  _eye(n, c)
                else if (condition != null && hasPreviewToggle(condition))
                  _eye(condition, c),
              ],
            ),
    );

    return MouseRegion(
      onEnter: (_) => ctrl.hovered.value = n.id,
      onExit: (_) {
        if (ctrl.hovered.value == n.id) ctrl.hovered.value = null;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          ctrl.select(n.id);
          editorFocusNode.requestFocus();
          // Double click on a component (or page) instance opens it.
          final now = DateTime.now();
          final again =
              _lastTapId == n.id &&
              _lastTap != null &&
              now.difference(_lastTap!) < const Duration(milliseconds: 400);
          _lastTapId = n.id;
          _lastTap = now;
          final s = ref.read(editorProvider);
          if (again && s.classes.containsKey(n.type) && n.type != s.currentClass) {
            ctrl.openClass(n.type);
          }
        },
        onSecondaryTapDown: (d) {
          ctrl.select(n.id);
          showNodeMenu(context, ref, d.globalPosition);
        },
        child: DragTarget<DragPayload>(
          onWillAcceptWithDetails: (d) => !isInside(n.id, d.data.moveId),
          onMove: (d) {
            final box = rowContext?.findRenderObject() as RenderBox?;
            final zone = _zoneFor(n, box, d.offset);
            if (_dropHover?.id != n.id || _dropHover?.zone != zone) {
              setState(() => _dropHover = (id: n.id, zone: zone));
            }
          },
          onLeave: (_) => setState(() => _dropHover = null),
          onAcceptWithDetails: (d) {
            final zone = _dropHover?.zone ?? 1;
            setState(() => _dropHover = null);
            final t = _targetFor(n, zone);
            if (t != null) performDrop(ctrl, d.data, t);
          },
          builder: (context, _, _) {
            rowContext = context;
            return viewRoot
                ? row
                : Draggable<DragPayload>(
                    // Dragging a clickable widget takes its hidden wrapper along.
                    data: DragPayload.move(_outer(n).id, n.type),
                    dragAnchorStrategy: pointerDragAnchorStrategy,
                    feedback: DragChip(n.type),
                    childWhenDragging: Opacity(opacity: 0.4, child: row),
                    child: row,
                  );
          },
        ),
      ),
    );
  }

  /// Eye: show/hide a conditional widget in the canvas (code unchanged).
  Widget _eye(LoomNode n, LoomColors c) {
    final shown = ref.read(editorProvider).previewVisibility[n.id] ?? defaultPreviewShown(n);
    final ternary = n.kind == LoomNodeKind.conditional && n.slot('else') != null;
    return Tooltip(
      message: ternary
          ? (shown
                ? tr('Canvas mostra o "então" — clique para o "senão"')
                : tr('Canvas mostra o "senão" — clique para o "então"'))
          : (shown
                ? tr('Visível no canvas — clique para esconder')
                : tr('Escondido no canvas — clique para mostrar')),
      child: InkWell(
        onTap: () => ref.read(editorProvider.notifier).setPreviewVisibility(n.id, !shown),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Icon(
            shown ? TablerIcons.eye : TablerIcons.eye_off,
            size: 14,
            color: shown ? LoomColors.of(context).accent : c.textMuted,
          ),
        ),
      ),
    );
  }

  /// 0 = before, 1 = inside, 2 = after.
  int _zoneFor(LoomNode n, RenderBox? box, Offset global) {
    if (box == null) return 1;
    // The DragTarget wraps one row; find this row's position by index.
    final h = box.size.height;
    final y = box.globalToLocal(global).dy.clamp(0.0, h);
    final canInside = ref.read(editorProvider.notifier).acceptsChild(n) != null;
    if (!canInside) return y < h / 2 ? 0 : 2;
    if (y < h * 0.25) return 0;
    if (y > h * 0.75) return 2;
    return 1;
  }

  /// [n] plus the hidden wrappers around it.
  LoomNode _outer(LoomNode n) => outerNode(n);

  DropTarget? _targetFor(LoomNode inner, int zone) {
    final ctrl = ref.read(editorProvider.notifier);
    if (zone == 1) return ctrl.acceptsChild(inner);
    final n = _outer(inner);
    final parent = n.parent;
    final slot = parent?.slot(n.parentSlot ?? '');
    if (parent == null || slot == null || !slot.multi || slot.listSpan == null) {
      return ctrl.acceptsChild(n);
    }
    return DropTarget(parent.id, slot.name, n.indexInParent + (zone == 2 ? 1 : 0));
  }

  String? _nameOf(LoomNode n) {
    if (n.kind != LoomNodeKind.widget && n.kind != LoomNodeKind.customWidget) return null;
    final src = ref.read(editorProvider).buffers[n.file];
    return src == null ? null : widgetNameOf(n, src);
  }

  // Neutral icons (DESIGN.md: color is reserved for selection and status).
  Color _kindColor(LoomNode n) => switch (n.kind) {
    LoomNodeKind.widget => LoomColors.of(context).textMuted,
    LoomNodeKind.customWidget => LoomColors.of(context).textSecondary,
    LoomNodeKind.helperCall => LoomColors.of(context).textMuted,
    LoomNodeKind.conditional => Loom.warning,
    LoomNodeKind.loop => Loom.warning,
    LoomNodeKind.opaque => LoomColors.of(context).textDim,
  };

  Widget _label(LoomNode n, LoomColors c) {
    // A named widget shows its name (like "colunaPrincipal"), not its type.
    final name = _nameOf(n);
    // A text showing a database column: its table and column.
    final read = n.type == 'Text' ? fieldReadBy(n.props['#0']?.source ?? '') : null;
    final table = read == null ? null : _rowVars[read.variable];
    // A text showing a field of an API response (FlutterFlow's API query).
    final api = n.type == 'Text' && table == null
        ? apiFieldRead(n.props['#0']?.source ?? '')
        : null;
    final hint = table != null || api != null || name != null ? null : nodeHint(n);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: name ?? nodeTitle(n),
            style: TextStyle(color: c.text, fontSize: 12),
          ),
          if (table != null) ...[
            const TextSpan(text: '  '),
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Tooltip(
                message: tr('Mostra um dado do banco'),
                child: Icon(TablerIcons.database, size: 12, color: c.accent),
              ),
            ),
            TextSpan(
              text: ' $table.${read!.field}',
              style: monoStyle(size: 11, color: c.textMuted),
            ),
          ],
          if (api != null) ...[
            const TextSpan(text: '  '),
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Tooltip(
                message: tr('Mostra um dado de uma API'),
                child: Icon(TablerIcons.cloud_download, size: 12, color: c.accent),
              ),
            ),
            TextSpan(
              text: ' ${apiCallLabel(api.call)}.${api.field}',
              style: monoStyle(size: 11, color: c.textMuted),
            ),
          ],
          if (hint != null)
            TextSpan(
              text: '  $hint',
              style: TextStyle(color: c.textMuted, fontSize: 11),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

String nodeTitle(LoomNode n) => switch (n.kind) {
  LoomNodeKind.conditional =>
    n.type == '?:' ? trf('Se {0} ?', [n.label]) : trf('Se {0}', [n.label]),
  LoomNodeKind.loop => trf('Para cada {0}', [n.label]),
  LoomNodeKind.opaque => tr('</> código'),
  LoomNodeKind.helperCall => n.type,
  _ => specFor(n.type)?.displayName ?? n.type,
};

String? nodeHint(LoomNode n) {
  if (n.parent?.kind == LoomNodeKind.conditional) {
    return n.parentSlot == 'then' ? tr('(então)') : tr('(senão)');
  }
  if (n.kind == LoomNodeKind.opaque) {
    final s = n.source.replaceAll(RegExp(r'\s+'), ' ');
    return s.length > 40 ? '${s.substring(0, 40)}…' : s;
  }
  final v = n.props['#0']?.value;
  if (n.type == 'Text') {
    if (v is ExprLiteral && v.value is String) {
      final t = v.value as String;
      return '"${t.length > 30 ? '${t.substring(0, 30)}…' : t}"';
    }
    // A bound text shows the value it reads, not `valueOrDefault<String>(`.
    final src = v?.source;
    // A translated text (FlutterFlow's FFLocalizations) shows its text.
    // FlutterFlow writes `getText('b6lzhg6y' /* Historico de acessos */)`.
    final keyMatch = RegExp(
      r'''getText\(\s*['"]([^'"]+)['"]\s*(?:/\*\s*([\s\S]*?)\s*\*/)?\s*,?\s*\)''',
    ).firstMatch(src ?? '');
    final key = keyMatch?[1];
    final fromKey = key == null ? null : PreviewTranslations.of(key);
    final comment = keyMatch?.group(2);
    final translated = (fromKey == null || fromKey.isEmpty) ? comment : fromKey;
    final variable = RegExp(r'''getVariableText\([\s\S]*?\w+Text:\s*['"]((?:[^'"\\]|\\.)*)['"]''')
        .firstMatch(src ?? '')?[1];
    final shown = translated ?? variable;
    if (shown != null) return '"${shown.length > 30 ? '${shown.substring(0, 30)}…' : shown}"';
    final bound = src == null ? null : readTextBinding(src)?.value;
    return (bound ?? src)?.replaceAll(RegExp(r'\s+'), '');
  }
  if (n.type == 'Icon' && v is ExprRef) return v.last;
  return null;
}

/// Context menu for the selected node (tree and canvas).
Future<void> showNodeMenu(BuildContext context, WidgetRef ref, Offset position) async {
  final ctrl = ref.read(editorProvider.notifier);
  final n = ref.read(editorProvider).selected;
  if (n == null) return;
  final inList = n.parent?.slot(n.parentSlot ?? '')?.multi ?? false;
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  PopupMenuItem<String> item(
    String v,
    String label,
    IconData icon, {
    String? shortcut,
    bool enabled = true,
  }) => PopupMenuItem(
    value: v,
    enabled: enabled,
    height: 30,
    child: Row(
      children: [
        Icon(icon, size: 15),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
        if (shortcut != null)
          Text(shortcut, style: TextStyle(fontSize: 11, color: LoomColors.of(context).textMuted)),
      ],
    ),
  );
  final editable = n.kind == LoomNodeKind.widget || n.kind == LoomNodeKind.customWidget;
  final choice = await showMenu<String>(
    popUpAnimationStyle: LoomMotion.popupStyle,
    context: context,
    position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & overlay.size),
    items: [
      item('wrap', S.wrapWith, TablerIcons.text_wrap, shortcut: 'Ctrl+Shift+W'),
      item('unwrap', S.unwrap, TablerIcons.fold, enabled: editable),
      item('duplicate', S.duplicate, TablerIcons.copy, shortcut: 'Ctrl+D', enabled: inList),
      const PopupMenuDivider(height: 6),
      item('copy', S.copy, TablerIcons.copy, shortcut: 'Ctrl+C'),
      item('cut', S.cut, TablerIcons.cut, shortcut: 'Ctrl+X', enabled: n.parent != null),
      item('paste', S.paste, TablerIcons.clipboard, shortcut: 'Ctrl+V'),
      const PopupMenuDivider(height: 6),
      item('up', S.moveUp, TablerIcons.arrow_up, shortcut: 'Ctrl+↑', enabled: inList),
      item('down', S.moveDown, TablerIcons.arrow_down, shortcut: 'Ctrl+↓', enabled: inList),
      item(
        'parent',
        S.selectParent,
        TablerIcons.arrow_up_left,
        shortcut: 'Esc',
        enabled: n.parent != null,
      ),
      const PopupMenuDivider(height: 6),
      item('code', S.editCode, TablerIcons.code),
      item('remove', S.remove, TablerIcons.trash, shortcut: 'Delete', enabled: n.parent != null),
    ],
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'wrap':
      await showWrapDialog(context, ref);
    case 'unwrap':
      ctrl.unwrapSelected();
    case 'duplicate':
      ctrl.duplicateSelected();
    case 'copy':
      ctrl.copySelected();
    case 'cut':
      ctrl.copySelected(cut: true);
    case 'paste':
      await ctrl.paste();
    case 'up':
      ctrl.moveSibling(-1);
    case 'down':
      ctrl.moveSibling(1);
    case 'parent':
      ctrl.selectParent();
    case 'code':
      openSelectionInCode(ref);
    case 'remove':
      ctrl.removeSelected();
  }
}

/// Wrapper names for the menu, in the order shown.
List<String> get wrapperNames => wrapperSlots.keys.toList();

/// The 14px dashed line of a spacer row.
class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 4) {
      canvas.drawLine(Offset(x, 0.5), Offset(x + 2, 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}
