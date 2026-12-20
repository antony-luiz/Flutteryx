import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/debug/breakpoint_lines.dart';
import '../../core/edits/action_flow.dart';
import '../../core/edits/actions_codec.dart';
import '../../core/model/loom_expr.dart';
import '../../core/model/loom_node.dart';
import '../debug/action_breakpoints.dart';
import '../editor/editor_controller.dart';
import 'flow_editor.dart';

import '../../app/i18n.dart';

const _gestures = [ActionTrigger.tap, ActionTrigger.doubleTap, ActionTrigger.longPress];

/// Opens the Action Flow Editor with the gesture actions of [node] (the
/// selected widget); [initial] picks the trigger, [adding] starts a new one
/// and [focusLine] selects the block containing that line of code.
void openGestureFlows(
  BuildContext context,
  WidgetRef ref,
  LoomNode node, {
  int initial = 0,
  ActionTrigger? adding,
  String? focusLine,
}) {
  final owner = gestureOwner(node);
  final existing = owner == null ? const <ActionTrigger, ExprFunction?>{} : actionsOf(owner);
  final ctrl = ref.read(editorProvider.notifier);
  // The selection may move when a GestureDetector is added; save against
  // whatever is selected at that moment.
  String target() => ref.read(editorProvider).selectedId ?? node.id;
  FlowEntry entry(ActionTrigger t, ActionFlow flow, {bool isNew = false}) => FlowEntry(
    label: t.label,
    flow: flow,
    isNew: isNew,
    focus: focusLine == null ? null : flowNodeWithLine(flow.nodes, focusLine),
    onSave: (f) => ctrl.setActionFlow(target(), t, f),
    onDelete: () => ctrl.removeAction(target(), t),
  );
  final entries = [
    for (final t in _gestures)
      if (existing.containsKey(t)) entry(t, parseFlow(existing[t])),
    if (adding != null) entry(adding, ActionFlow([]), isNew: true),
  ];
  showFlowEditor(
    context,
    subtitle: node.type,
    entries: entries,
    initial: adding != null ? entries.length - 1 : initial,
    addable: {
      for (final t in _gestures)
        if (!existing.containsKey(t)) t.label: () => entry(t, ActionFlow([]), isNew: true),
    },
  );
}

/// Opens the Action Flow Editor on "Ao carregar" of the current page or
/// component.
void openPageLoadFlow(
  BuildContext context,
  WidgetRef ref, {
  bool isNew = false,
  String? focusLine,
}) {
  final ctrl = ref.read(editorProvider.notifier);
  final fn = ctrl.pageLoad?.callback;
  final cur = ref.read(editorProvider).current;
  final flow = parseFlow(fn);
  showFlowEditor(
    context,
    subtitle: cur?.displayName ?? '',
    entries: [
      FlowEntry(
        label: (cur?.isPage ?? true) ? tr('Ao carregar a página') : tr('Ao carregar o componente'),
        flow: flow,
        isNew: isNew,
        focus: focusLine == null ? null : flowNodeWithLine(flow.nodes, focusLine),
        onSave: ctrl.setPageLoadFlow,
        onDelete: ctrl.removePageLoad,
      ),
    ],
  );
}

/// When [offset] of the current class's file is inside an action (a
/// widget's tap…, or "Ao carregar"), selects the widget and opens that
/// action in the Action Flow Editor on the block of [line]. False otherwise.
bool openFlowAt(BuildContext context, WidgetRef ref, int offset, String line) {
  final s = ref.read(editorProvider);
  final ctrl = ref.read(editorProvider.notifier);
  final pl = ctrl.pageLoad;
  final call = pl?.call;
  if (pl != null && call != null && call.offset <= offset && offset < call.end) {
    openPageLoadFlow(context, ref, focusLine: line);
    return true;
  }
  for (final n in s.current?.root?.descendants ?? const Iterable<LoomNode>.empty()) {
    final owner = gestureOwner(n);
    if (owner == null || (owner != n && n.parent != owner)) continue;
    // A click-only wrapper is shown (and edited) on its child.
    if (owner == n && isGestureWrapper(n)) continue;
    final present = [
      for (final t in _gestures)
        if (actionsOf(owner).containsKey(t)) t,
    ];
    for (var i = 0; i < present.length; i++) {
      final prop = owner.props[eventFor(owner, present[i]) ?? argForTrigger(present[i])];
      if (prop != null && prop.valueSpan.contains(offset)) {
        ctrl.select(n.id);
        openGestureFlows(context, ref, n, initial: i, focusLine: line);
        return true;
      }
    }
  }
  return false;
}

/// Gesture actions of the selected widget: summaries that open the
/// Action Flow Editor.
class ActionsPanel extends ConsumerWidget {
  const ActionsPanel({super.key, required this.node});
  final LoomNode node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = gestureOwner(node);
    final existing = owner == null ? const <ActionTrigger, ExprFunction?>{} : actionsOf(owner);
    void open(int initial, {ActionTrigger? adding}) =>
        openGestureFlows(context, ref, node, initial: initial, adding: adding);

    final present = [
      for (final t in _gestures)
        if (existing.containsKey(t)) t,
    ];
    final src = owner == null ? null : ref.read(editorProvider).buffers[owner.file];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (present.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              S.noActions,
              style: TextStyle(fontSize: 11, color: LoomColors.of(context).textMuted),
            ),
          ),
        for (var i = 0; i < present.length; i++)
          _TriggerTile(
            title: present[i].label,
            flow: parseFlow(existing[present[i]]),
            onOpen: () => open(i),
            stop: src == null
                ? null
                : _stopDot(owner!.file, gestureActionLines(src, owner, present[i])),
          ),
        AddMenuLink<ActionTrigger>(
          S.addAction,
          itemBuilder: (_) => [
            for (final t in _gestures)
              if (!existing.containsKey(t))
                PopupMenuItem(value: t, height: 30, child: Text(t.label)),
          ],
          onSelected: (t) => open(0, adding: t),
        ),
      ],
    );
  }
}

/// Keyboard shortcuts of the current page (CallbackShortcuts at the root).
class ShortcutsPanel extends ConsumerWidget {
  const ShortcutsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(editorProvider.select((s) => s.revision));
    final s = ref.read(editorProvider);
    final root = s.current?.root;
    final ctrl = ref.read(editorProvider.notifier);
    if (root == null) return const SizedBox.shrink();
    final sc = findShortcutsNode(root);
    final bindings = sc == null
        ? const <ShortcutBinding>[]
        : readBindings(s.buffers[root.file] ?? '', sc).$1;
    final editable = [
      for (final b in bindings)
        if (b.combo != null) b,
    ];
    FlowEntry entry(KeyCombo k, ActionFlow flow, {bool isNew = false}) => FlowEntry(
      label: '⌨ ${k.label}',
      flow: flow,
      isNew: isNew,
      onSave: (f) => ctrl.setShortcutFlow(k, f),
      onDelete: () => ctrl.removeShortcut(k),
    );
    void open(int initial, {KeyCombo? adding}) {
      final entries = [
        for (final b in editable) entry(b.combo!, parseFlow(b.callback)),
        if (adding != null) entry(adding, ActionFlow([]), isNew: true),
      ];
      showFlowEditor(
        context,
        subtitle: S.pageShortcuts,
        entries: entries,
        initial: adding != null ? entries.length - 1 : initial,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < editable.length; i++)
          _TriggerTile(
            title: '⌨ ${editable[i].combo!.label}',
            flow: parseFlow(editable[i].callback),
            onOpen: () => open(i),
          ),
        KeyRecorder(
          onRecorded: (k) {
            final i = editable.indexWhere((b) => b.combo!.label == k.label);
            i >= 0 ? open(i) : open(0, adding: k);
          },
        ),
      ],
    );
  }
}

/// Summary of one trigger; a click opens the flow editor.
/// The "Parar aqui ao depurar" dot of an action, null without its lines.
Widget? _stopDot(String path, ActionLines? lines) =>
    lines == null ? null : BreakpointDot(path: path, lines: lines);

class _TriggerTile extends StatelessWidget {
  const _TriggerTile({required this.title, required this.flow, required this.onOpen, this.stop});
  final String title;
  final ActionFlow flow;
  final VoidCallback onOpen;

  /// [BreakpointDot] of the action.
  final Widget? stop;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final first = flow.nodes.isEmpty ? tr('Nenhum bloco') : flowLabel(flow.nodes.first);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LoomCard(
        onTap: onOpen,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(
                    first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.textMuted),
                  ),
                ],
              ),
            ),
            Text('${flow.actionCount}', style: monoStyle(size: 11, color: c.textMuted)),
            if (stop != null) ...[const SizedBox(width: 4), stop!],
          ],
        ),
      ),
    );
  }
}

/// Click, then press a key combination.
class KeyRecorder extends StatefulWidget {
  const KeyRecorder({super.key, required this.onRecorded});
  final ValueChanged<KeyCombo> onRecorded;

  @override
  State<KeyRecorder> createState() => _KeyRecorderState();
}

class _KeyRecorderState extends State<KeyRecorder> {
  final _focus = FocusNode();
  bool _recording = false;

  static final _names = <LogicalKeyboardKey, String>{
    for (var i = 0; i < 26; i++)
      LogicalKeyboardKey(LogicalKeyboardKey.keyA.keyId + i): 'key${String.fromCharCode(65 + i)}',
    for (var i = 0; i < 10; i++) LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + i): 'digit$i',
    LogicalKeyboardKey.f1: 'f1',
    LogicalKeyboardKey.f2: 'f2',
    LogicalKeyboardKey.f3: 'f3',
    LogicalKeyboardKey.f4: 'f4',
    LogicalKeyboardKey.f5: 'f5',
    LogicalKeyboardKey.f6: 'f6',
    LogicalKeyboardKey.f7: 'f7',
    LogicalKeyboardKey.f8: 'f8',
    LogicalKeyboardKey.f9: 'f9',
    LogicalKeyboardKey.f10: 'f10',
    LogicalKeyboardKey.f11: 'f11',
    LogicalKeyboardKey.f12: 'f12',
    LogicalKeyboardKey.enter: 'enter',
    LogicalKeyboardKey.escape: 'escape',
    LogicalKeyboardKey.space: 'space',
    LogicalKeyboardKey.tab: 'tab',
    LogicalKeyboardKey.backspace: 'backspace',
    LogicalKeyboardKey.delete: 'delete',
    LogicalKeyboardKey.insert: 'insert',
    LogicalKeyboardKey.home: 'home',
    LogicalKeyboardKey.end: 'end',
    LogicalKeyboardKey.pageUp: 'pageUp',
    LogicalKeyboardKey.pageDown: 'pageDown',
    LogicalKeyboardKey.arrowUp: 'arrowUp',
    LogicalKeyboardKey.arrowDown: 'arrowDown',
    LogicalKeyboardKey.arrowLeft: 'arrowLeft',
    LogicalKeyboardKey.arrowRight: 'arrowRight',
  };

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Focus(
      focusNode: _focus,
      onFocusChange: (f) => setState(() => _recording = f),
      onKeyEvent: (node, e) {
        if (!_recording || e is! KeyDownEvent) return KeyEventResult.ignored;
        final name = _names[e.logicalKey];
        if (name == null) return KeyEventResult.handled; // modifiers alone
        final hw = HardwareKeyboard.instance;
        widget.onRecorded(
          KeyCombo(
            name,
            control: hw.isControlPressed,
            shift: hw.isShiftPressed,
            alt: hw.isAltPressed,
            meta: hw.isMetaPressed,
          ),
        );
        _focus.unfocus();
        return KeyEventResult.handled;
      },
      child: _recording
          ? InkWell(
              onTap: () => _focus.requestFocus(),
              child: Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: c.surface2,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: LoomColors.of(context).accent),
                ),
                child: Row(
                  children: [
                    Icon(TablerIcons.keyboard, size: 15, color: c.textSecondary),
                    const SizedBox(width: 8),
                    Text(S.recordShortcut, style: TextStyle(fontSize: 12, color: c.text)),
                  ],
                ),
              ),
            )
          : AddLink(S.addShortcut, onPressed: () => _focus.requestFocus()),
    );
  }
}

/// "Ao carregar a página" (FlutterFlow "On Page Load"): actions run once
/// after the page first draws, in the State's initState.
class PageLoadPanel extends ConsumerWidget {
  const PageLoadPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(editorProvider.select((s) => (s.revision, s.currentClass)));
    final ctrl = ref.read(editorProvider.notifier);
    final pl = ctrl.pageLoad;
    final c = LoomColors.of(context);
    if (pl == null) return const SizedBox.shrink();
    if (!pl.isStateful) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'Precisa de estado (StatefulWidget). O Flutteryx converte '
              'mantendo o mesmo visual.',
            ),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
          const SizedBox(height: 6),
          OutlinedButton(
            onPressed: ctrl.convertCurrentToStateful,
            child: Text(tr('Converter em StatefulWidget')),
          ),
        ],
      );
    }
    final fn = pl.callback;
    final loadLabel = (ref.read(editorProvider).current?.isPage ?? true)
        ? tr('Ao carregar a página')
        : tr('Ao carregar o componente');
    void open({required bool isNew}) => openPageLoadFlow(context, ref, isNew: isNew);

    if (fn == null) {
      return AddLink(S.addAction, onPressed: () => open(isNew: true));
    }
    final cur = ref.read(editorProvider).current;
    final src = cur == null ? null : ref.read(editorProvider).buffers[cur.file];
    return _TriggerTile(
      title: loadLabel,
      flow: parseFlow(fn),
      onOpen: () => open(isNew: false),
      stop: src == null ? null : _stopDot(cur!.file, pageLoadLines(ctrl, src)),
    );
  }
}
