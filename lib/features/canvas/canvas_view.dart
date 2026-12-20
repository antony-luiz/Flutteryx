import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart' show LoomSwitchTile, SectionLabel, StatusDot;
import '../../core/codec/dart_writer.dart';
import '../../core/codec/expr_eval.dart';
import '../../core/edits/component_variants.dart' show editingVariantName, variantEnumOf;
import '../../core/edits/wrappers.dart';
import '../../core/model/loom_expr.dart';
import '../../core/model/loom_node.dart';
import '../../core/parser/dart_parser.dart';
import '../../core/preview/interpreter.dart';
import '../../core/preview/node_marker.dart';
import '../../core/preview/play_runtime.dart';
import '../../core/preview/theme_reader.dart';
import '../../core/theme/theme_codec.dart' show ThemeColorEntry;
import '../../core/project/canvas_device.dart';
import '../../core/project/flutter_project.dart';
import '../../core/schema/widget_schema.dart';
import '../editor/drag_payload.dart';
import '../editor/dialogs.dart' show showTextInput;
import '../editor/editor_controller.dart';
import '../editor/editor_shortcuts.dart' show editorFocusNode;
import '../tree/tree_panel.dart' show showNodeMenu;
import '../settings/settings_controller.dart';

import '../../app/i18n.dart';

enum DeviceKind { phone, tablet, desktop, custom }

extension DeviceKindX on DeviceKind {
  String get label => switch (this) {
    DeviceKind.phone => S.phone,
    DeviceKind.tablet => S.tablet,
    DeviceKind.desktop => S.desktop,
    DeviceKind.custom => S.custom,
  };

  IconData get icon => switch (this) {
    DeviceKind.phone => TablerIcons.device_mobile,
    DeviceKind.tablet => TablerIcons.device_ipad,
    DeviceKind.desktop => TablerIcons.device_desktop,
    DeviceKind.custom => TablerIcons.aspect_ratio,
  };
}

class CanvasState {
  const CanvasState({
    this.device = DeviceKind.phone,
    this.customSize = const Size(600, 800),
    this.zoom = 1,
    this.offset = Offset.zero,
    this.fitRequest = 0,
    this.dark = false,
    this.play = false,
  });

  /// "Testar": the page is used like the app (taps, typing, actions).
  final bool play;

  final DeviceKind device;

  /// Preview in the project's dark mode (the sun/moon button).
  final bool dark;
  final Size customSize;
  final double zoom;
  final Offset offset;
  final int fitRequest;

  Size get size => switch (device) {
    DeviceKind.phone => const Size(390, 844),
    DeviceKind.tablet => const Size(820, 1180),
    DeviceKind.desktop => const Size(1440, 900),
    DeviceKind.custom => customSize,
  };

  CanvasState copyWith({
    DeviceKind? device,
    Size? customSize,
    double? zoom,
    Offset? offset,
    int? fitRequest,
    bool? dark,
    bool? play,
  }) => CanvasState(
    dark: dark ?? this.dark,
    play: play ?? this.play,
    device: device ?? this.device,
    customSize: customSize ?? this.customSize,
    zoom: zoom ?? this.zoom,
    offset: offset ?? this.offset,
    fitRequest: fitRequest ?? this.fitRequest,
  );
}

class CanvasController extends Notifier<CanvasState> {
  @override
  CanvasState build() {
    final d = ref.read(settingsProvider).defaultDevice;
    final base = CanvasState(
      device: DeviceKind.values.firstWhere((k) => k.name == d, orElse: () => DeviceKind.phone),
    );
    // Each project opens on the screen size it was left on.
    ref.listen(editorProvider.select((s) => s.root), (_, root) {
      final saved = _savedDevice(root, state);
      if (saved != null) state = saved;
    });
    return _savedDevice(ref.read(editorProvider).root, base) ?? base;
  }

  CanvasState? _savedDevice(String? root, CanvasState from) {
    final f = root == null ? null : CanvasDeviceFile.read(root);
    if (f == null) return null;
    final device = DeviceKind.values.where((k) => k.name == f.device).firstOrNull;
    if (device == null) return null;
    final w = f.width, h = f.height;
    return from.copyWith(
      device: device,
      customSize: w != null && h != null ? Size(w.clamp(200, 4000), h.clamp(200, 4000)) : null,
      fitRequest: from.fitRequest + 1,
    );
  }

  /// Keeps the screen size in the project (`.flutteryx/canvas.json`).
  void saveDevice() {
    final root = ref.read(editorProvider).root;
    if (root == null) return;
    final s = state;
    final custom = s.device == DeviceKind.custom;
    CanvasDeviceFile(
      device: s.device.name,
      width: custom ? s.customSize.width : null,
      height: custom ? s.customSize.height : null,
    ).write(root);
  }

  /// Custom starts from the size on screen, then its handles drag it.
  void setDevice(DeviceKind d) {
    state = state.copyWith(
      device: d,
      customSize: d == DeviceKind.custom && state.device != DeviceKind.custom ? state.size : null,
      fitRequest: state.fitRequest + 1,
    );
    saveDevice();
  }

  /// Dragging a handle of the custom frame (no refit while dragging).
  void resizeCustom(Size s) {
    state = state.copyWith(
      customSize: Size(
        s.width.clamp(200, 4000).roundToDouble(),
        s.height.clamp(200, 4000).roundToDouble(),
      ),
    );
  }

  void setCustomSize(Size s) {
    state = state.copyWith(
      customSize: s,
      device: DeviceKind.custom,
      fitRequest: state.fitRequest + 1,
    );
    saveDevice();
  }

  void setView(double zoom, Offset offset) =>
      state = state.copyWith(zoom: zoom.clamp(0.1, 4), offset: offset);
  void fit() => state = state.copyWith(fitRequest: state.fitRequest + 1);
  void zoomBy(double factor) => state = state.copyWith(zoom: (state.zoom * factor).clamp(0.1, 4));
  void setDark(bool dark) => state = state.copyWith(dark: dark);
  void setPlay(bool play) => state = state.copyWith(play: play);
}

final canvasProvider = NotifierProvider<CanvasController, CanvasState>(CanvasController.new);

/// Request from the shortcuts layer to start inline text editing (F2).
final inlineEditRequest = ValueNotifier<int>(0);

/// Horizontal and vertical scrollbars of the canvas, shown only when the
/// device ([content], in viewport coordinates) doesn't fit in [viewport].
/// Dragging a thumb moves the device by [onPan].
class CanvasScrollbars extends StatelessWidget {
  const CanvasScrollbars({
    super.key,
    required this.viewport,
    required this.content,
    required this.onPan,
    required this.onGrab,
  });
  final Size viewport;
  final Rect content;
  final ValueChanged<Offset> onPan;

  /// Called first when a thumb is pressed (before the canvas sees it).
  final VoidCallback onGrab;

  static const _margin = 40.0, _thick = 8.0;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    if (viewport.isEmpty) return const SizedBox.shrink();
    final view = Offset.zero & viewport;
    // Everything that can be reached: the view plus the device and a margin.
    final world = view.expandToInclude(content.inflate(_margin));
    Widget bar({required bool horizontal}) {
      final total = horizontal ? world.width : world.height;
      final seen = horizontal ? viewport.width : viewport.height;
      if (total <= seen + 1) return const SizedBox.shrink();
      final track = seen - 16;
      final thumb = (track * seen / total).clamp(28.0, track);
      final start = ((horizontal ? -world.left : -world.top) / (total - seen)) * (track - thumb);
      return Positioned(
        left: horizontal ? 8 + start : null,
        top: horizontal ? null : 8 + start,
        right: horizontal ? null : 2,
        bottom: horizontal ? 2 : null,
        child: Listener(
          onPointerDown: (_) => onGrab(),
          child: GestureDetector(
            onPanUpdate: (d) {
              // Thumb moves one way, the device the other, scaled to the world.
              final k = (total - seen) / (track - thumb);
              onPan(horizontal ? Offset(-d.delta.dx * k, 0) : Offset(0, -d.delta.dy * k));
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                width: horizontal ? thumb : _thick,
                height: horizontal ? _thick : thumb,
                decoration: BoxDecoration(
                  color: c.textMuted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(_thick),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Stack(children: [bar(horizontal: true), bar(horizontal: false)]);
  }
}

class _DropIndicator {
  const _DropIndicator(this.target, this.rect, {this.line = false});
  final DropTarget target;
  final Rect rect;
  final bool line;
}

class CanvasView extends ConsumerStatefulWidget {
  const CanvasView({super.key});

  @override
  ConsumerState<CanvasView> createState() => _CanvasViewState();
}

class _CanvasViewState extends ConsumerState<CanvasView> {
  final _registry = MarkerRegistry();
  final _contentKey = GlobalKey();
  final _stackKey = GlobalKey();
  Size _viewport = Size.zero;
  int _lastFit = -1;
  bool _panning = false;

  /// The pointer went down on a canvas scrollbar (the canvas ignores it).
  bool _onScrollbar = false;
  Offset? _panStart;
  Offset _panOrigin = Offset.zero;
  _DropIndicator? _drop;

  /// Dragging a widget already on the canvas: pressed node, where, and the
  /// node being moved once the pointer went far enough.
  String? _pressId;
  Offset? _pressAt;
  DragPayload? _moving;
  Offset? _movePos;
  DateTime _lastClick = DateTime(0);
  String? _lastClickId;
  ({String id, Rect rect, TextStyle? style})? _inline;
  final _inlineCtrl = TextEditingController();
  final _inlineFocus = FocusNode();

  /// Dragging a resize handle of the selection: node, axis, where the drag
  /// started and the logical size then.
  ({String id, bool horizontal, Offset start, double base, double last})? _resize;

  /// Handle under the mouse (cursor): true = width, false = height.
  bool? _hoverHandle;

  Widget? _preview;
  Object? _previewKey;

  /// The test being run ("Testar"), and the page it started from.
  PlayRuntime? _play;
  String? _playStart;
  int _playRevision = 0;

  /// The debugger panel of the test is open.
  bool _debugOpen = false;

  /// Subtree cache shared between frames of the same page/theme/device.
  var _widgetCache = <String, Widget>{};
  final _scrollCtrls = <String, ScrollController>{};
  var _nextCache = <String, Widget>{};
  Object? _cacheScope;

  @override
  void initState() {
    super.initState();
    inlineEditRequest.addListener(_onInlineRequest);
    _fontsRevision = _ctrl.fontsRevision..addListener(_onFontsLoaded);
    _inlineFocus.addListener(() {
      if (!_inlineFocus.hasFocus && _inline != null) _commitInline();
    });
  }

  @override
  void dispose() {
    inlineEditRequest.removeListener(_onInlineRequest);
    _fontsRevision.removeListener(_onFontsLoaded);
    _registry.dispose();
    for (final c in _scrollCtrls.values) {
      c.dispose();
    }
    _inlineCtrl.dispose();
    _inlineFocus.dispose();
    _play?.dispose();
    super.dispose();
  }

  /// Starts the test of the open page, or stops it.
  PlayRuntime? _syncPlay(EditorState s, CanvasState cs) {
    final start = cs.play ? s.currentClass : null;
    if (start == null || !s.classes.containsKey(start)) {
      if (_play != null) {
        final old = _play!;
        _play = null;
        _playStart = null;
        // Dispose after the frame: the old preview still holds its controllers.
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      return null;
    }
    if (_play != null && _playStart == start) return _play;
    _play?.dispose();
    _playStart = start;
    final sources = <String, String>{
      for (final e in s.buffers.entries)
        if (e.value != deletedFile && e.key.endsWith('.dart')) e.key: e.value,
    };
    final args = _pageArgs(s, ThemeData());
    return _play =
        PlayRuntime(classes: s.classes, sources: sources, start: start, startParams: args)
          ..buildClass = _buildPlayClass
          ..addListener(() {
            if (!mounted) return;
            setState(() => _playRevision++);
          });
  }

  /// A component drawn by the test (a bottom sheet's content).
  Widget _buildPlayClass(String className, Map<String, Object?> params) {
    final s = ref.read(editorProvider);
    final play = _play;
    final root = s.classes[className]?.root;
    if (play == null || root == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scope = PreviewScope(
      classes: s.classes,
      registry: _registry,
      theme: theme,
      projectRoot: s.root,
      markIds: false,
      play: play,
      env: _withLocals(
        s.classes[className],
        EvalEnv(theme: theme, vars: params, play: play.evalForCanvas),
      ),
    );
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      child: const Interpreter().build(root, scope),
    );
  }

  /// The env plus the local variables the page's `build` sets before its
  /// `return` (`final enabled = …;`, `if (x) content = …;`).
  EvalEnv _withLocals(WidgetClassInfo? cls, EvalEnv env) =>
      cls == null || cls.buildPrelude.isEmpty ? env : env.child(runPrelude(cls.buildPrelude, env));

  EditorController get _ctrl => ref.read(editorProvider.notifier);

  /// Kept here: `ref` can't be read in dispose().
  late final ValueNotifier<int> _fontsRevision;

  /// Project fonts finished loading: redraw the page with them.
  void _onFontsLoaded() {
    if (!mounted) return;
    setState(() {
      _preview = null;
      _cacheScope = null;
    });
  }

  RenderBox? get _contentBox => _contentKey.currentContext?.findRenderObject() as RenderBox?;
  RenderBox? get _stackBox => _stackKey.currentContext?.findRenderObject() as RenderBox?;

  Rect? _rectOf(String id) {
    final stack = _stackBox;
    if (stack == null) return null;
    Rect? r;
    for (final b in _registry.boxesFor(id)) {
      final rr = MatrixUtils.transformRect(b.getTransformTo(stack), Offset.zero & b.size);
      r = r == null ? rr : r.expandToInclude(rr);
      break;
    }
    return r;
  }

  /// Selected node that can be resized from the canvas: it has a width or
  /// height property (Container, SizedBox, Image…), not a Text.
  LoomNode? get _resizable {
    final n = ref.read(editorProvider).selected;
    final a = resizeAxes(n, page: ref.read(editorProvider).current?.isPage ?? false);
    return a.width || a.height ? n : null;
  }

  /// The handle at [global]: true = right edge (width), false = bottom
  /// (height), null = none.
  bool? _handleAt(Offset global) {
    final n = _resizable;
    final stack = _stackBox;
    if (n == null || stack == null) return null;
    final r = _rectOf(n.id);
    if (r == null) return null;
    final p = stack.globalToLocal(global);
    final hs = resizeHandles(r);
    final a = resizeAxes(n, page: ref.read(editorProvider).current?.isPage ?? false);
    if (a.width && hs.$1.inflate(4).contains(p)) return true;
    if (a.height && hs.$2.inflate(4).contains(p)) return false;
    return null;
  }

  String? _hit(Offset global) {
    final box = _contentBox;
    if (box == null) return null;
    final local = box.globalToLocal(global);
    if (!(Offset.zero & box.size).contains(local)) return null;
    return hitMarker(box, global)?.nodeId;
  }

  // ------------------------------------------------------------------ view

  void _fit(CanvasState cs) {
    if (_viewport.isEmpty) return;
    final size = cs.size;
    final z = math
        .min((_viewport.width - 80) / size.width, (_viewport.height - 80) / size.height)
        .clamp(0.1, 1.5);
    final off = Offset((_viewport.width - size.width * z) / 2, 40);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(canvasProvider.notifier).setView(z, off);
    });
  }

  /// Wheel over a Column/Row/list that scrolls (the page inside the
  /// device) scrolls its content, as in the app; anywhere else it zooms
  /// around the cursor (like the action flow editor). Ctrl + wheel always
  /// zooms, Shift + wheel moves sideways.
  void _stopPlay() => ref.read(canvasProvider.notifier).setPlay(false);

  /// Testing: the middle button (or Space + drag) still moves the canvas;
  /// everything else goes to the page.
  void _onPlayDown(PointerDownEvent e, CanvasState cs) {
    final space = HardwareKeyboard.instance.isLogicalKeyPressed(LogicalKeyboardKey.space);
    if (e.buttons == kMiddleMouseButton || (space && e.buttons == kPrimaryMouseButton)) {
      _panning = true;
      _panStart = e.localPosition;
      _panOrigin = cs.offset;
    }
  }

  void _onPlayMove(PointerMoveEvent e, CanvasState cs) {
    final start = _panStart;
    if (!_panning || start == null) return;
    ref.read(canvasProvider.notifier).setView(cs.zoom, _panOrigin + e.localPosition - start);
  }

  void _onPlayUp() {
    if (_panning) setState(() => _panning = false);
    _panStart = null;
  }

  void _onSignal(PointerSignalEvent e, CanvasState cs) {
    if (e is! PointerScrollEvent) return;
    final notifier = ref.read(canvasProvider.notifier);
    final ctrlKey = HardwareKeyboard.instance.isControlPressed;
    if (HardwareKeyboard.instance.isShiftPressed && !_scrollPreview(e)) {
      notifier.setView(cs.zoom, _clampPan(cs.offset + Offset(-e.scrollDelta.dy, 0), cs));
    } else if (HardwareKeyboard.instance.isShiftPressed) {
      return;
    } else if (!ctrlKey && _scrollPreview(e)) {
      return;
    } else if (e.scrollDelta.dy != 0) {
      final factor = e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1;
      final z = (cs.zoom * factor).clamp(0.1, 4.0);
      final local = e.localPosition;
      final off = local - (local - cs.offset) * (z / cs.zoom);
      notifier.setView(z, off);
    }
  }

  /// Wheel over the device: scrolls the innermost scroll view of the page
  /// under the pointer that can move that way. Returns false when nothing
  /// under the pointer scrolls (at the end of its content it still counts,
  /// so the view doesn't zoom by surprise).
  bool _scrollPreview(PointerScrollEvent e) {
    final box = _contentBox;
    if (box == null) return false;
    if (!(Offset.zero & box.size).contains(box.globalToLocal(e.position))) return false;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final zoom = ref.read(canvasProvider).zoom;
    var over = false;
    for (final m in hitMarkers(box, e.position)) {
      final c = _scrollCtrls[m.nodeId];
      if (c == null || !c.hasClients) continue;
      final pos = c.position;
      final horizontal = pos.axis == Axis.horizontal;
      final raw = horizontal ? (shift ? e.scrollDelta.dy : e.scrollDelta.dx) : e.scrollDelta.dy;
      if (raw == 0 || pos.maxScrollExtent <= pos.minScrollExtent) continue;
      over = true;
      final target = (pos.pixels + raw / zoom).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if (target == pos.pixels) continue;
      c.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) => _registry.frameChanged());
      return true;
    }
    return over;
  }

  void _onDown(PointerDownEvent e, CanvasState cs) {
    if (_inline != null || _onScrollbar) return;
    final space = HardwareKeyboard.instance.isLogicalKeyPressed(LogicalKeyboardKey.space);
    if (e.buttons == kMiddleMouseButton || (space && e.buttons == kPrimaryMouseButton)) {
      _panning = true;
      _panStart = e.localPosition;
      _panOrigin = cs.offset;
      return;
    }
    // Pressing outside the device drags the view (as in the action flow).
    final device = cs.offset & (cs.size * cs.zoom);
    if (e.buttons == kPrimaryMouseButton && !device.contains(e.localPosition)) {
      editorFocusNode.requestFocus();
      _ctrl.select(ref.read(editorProvider).currentClass);
      setState(() {
        _panning = true;
        _panStart = e.localPosition;
        _panOrigin = cs.offset;
      });
      return;
    }
    if (e.buttons == kSecondaryMouseButton) {
      final id = _hit(e.position);
      if (id != null) {
        _ctrl.select(id);
        _ctrl.canvasPicked.value++;
        showNodeMenu(context, ref, e.position);
      }
      return;
    }
    if (e.buttons != kPrimaryMouseButton) return;
    editorFocusNode.requestFocus();
    final handle = _handleAt(e.position);
    final sel = _resizable;
    final selRect = sel == null ? null : _rectOf(sel.id);
    if (handle != null && sel != null && selRect != null) {
      final base = (handle ? selRect.width : selRect.height) / cs.zoom;
      setState(
        () => _resize = (
          id: sel.id,
          horizontal: handle,
          start: e.position,
          base: base,
          last: base.roundToDouble(),
        ),
      );
      return;
    }
    final id = _hit(e.position);
    final now = DateTime.now();
    final isDouble =
        id != null && id == _lastClickId && now.difference(_lastClick).inMilliseconds < 400;
    _lastClick = now;
    _lastClickId = id;
    // Dragging moves what was selected when the press lands inside it (select
    // a Container, then drag it by any point); else what is under the mouse.
    final before = ref.read(editorProvider).selectedId;
    _ctrl.select(id ?? ref.read(editorProvider).currentClass);
    if (id != null) _ctrl.canvasPicked.value++;
    // Double click edits a Text in place; on anything else it is still a
    // press that can start a drag.
    final textNode = id == null ? null : ref.read(editorProvider).currentFile?.findNode(id);
    if (isDouble && textNode?.type == 'Text') {
      _startInline(id);
    } else if (id != null) {
      // (The page root, selected by default, doesn't count.)
      final inSelected =
          before != null && before.contains('/') && (id == before || id.startsWith('$before/'));
      _pressId = inSelected ? before : ref.read(editorProvider).selectedId;
      _pressAt = e.position;
    }
  }

  /// Widgets whose label (Text/Icon child) is grabbed with them.
  static const _buttons = {
    'ElevatedButton',
    'OutlinedButton',
    'TextButton',
    'FilledButton',
    'IconButton',
    'FloatingActionButton',
    'FFButtonWidget',
    'FlutterFlowIconButton',
    'Chip',
    'ListTile',
  };

  /// The node a canvas drag moves: click-only InkWell/GestureDetector
  /// wrappers go along with their child (like in the tree).
  LoomNode? _movable(String id) {
    var n = ref.read(editorProvider).currentFile?.findNode(id);
    while (n != null &&
        n.parent != null &&
        (isHiddenWrapper(n.parent!) || _buttons.contains(n.parent!.baseType))) {
      n = n.parent;
    }
    // The page/component root can't move.
    return n == null || n.parent == null ? null : n;
  }

  void _onMove(PointerMoveEvent e, CanvasState cs) {
    final rs = _resize;
    if (rs != null) {
      final d = (e.position - rs.start) / cs.zoom;
      final v = math.max(1.0, rs.base + (rs.horizontal ? d.dx : d.dy)).roundToDouble();
      if (v == rs.last) return;
      _ctrl.setSize(rs.id, width: rs.horizontal ? v : null, height: rs.horizontal ? null : v);
      _resize = (id: rs.id, horizontal: rs.horizontal, start: rs.start, base: rs.base, last: v);
      return;
    }
    if (_panning && _panStart != null) {
      ref
          .read(canvasProvider.notifier)
          .setView(cs.zoom, _clampPan(_panOrigin + (e.localPosition - _panStart!), cs));
      return;
    }
    final press = _pressAt, id = _pressId;
    if (press == null || id == null || e.buttons != kPrimaryMouseButton) return;
    if (_moving == null) {
      if ((e.position - press).distance < 6) return;
      final n = _movable(id);
      if (n == null) {
        _pressAt = null;
        return;
      }
      _moving = DragPayload.move(n.id, n.type);
      if (ref.read(editorProvider).selectedId != n.id) _ctrl.select(n.id);
    }
    final local = _stackBox?.globalToLocal(e.position);
    final drop = _computeDrop(e.position, _moving!);
    setState(() {
      _movePos = local;
      _drop = drop;
    });
  }

  /// Keeps the device on screen while dragging the view: it can go past the
  /// edges only by a little space, never out of sight.
  Offset _clampPan(Offset o, CanvasState cs) {
    final view = (context.findRenderObject() as RenderBox?)?.size;
    if (view == null) return o;
    const slack = 160.0;
    final dev = cs.size * cs.zoom;
    double axis(double v, double viewLen, double devLen) {
      final lo = math.min(0.0, viewLen - devLen) - slack;
      final hi = math.max(0.0, viewLen - devLen) + slack;
      return v.clamp(lo, hi);
    }

    return Offset(axis(o.dx, view.width, dev.width), axis(o.dy, view.height, dev.height));
  }

  void _onUp(PointerUpEvent e) {
    _onScrollbar = false;
    if (_resize != null) setState(() => _resize = null);
    if (_panning) setState(() => _panning = false);
    _panStart = null;
    final moving = _moving, drop = _drop;
    _pressAt = null;
    _pressId = null;
    if (moving != null) {
      setState(() {
        _moving = null;
        _movePos = null;
        _drop = null;
      });
      if (drop != null) performDrop(_ctrl, moving, drop.target);
    }
  }

  void _onHover(PointerHoverEvent e) {
    final handle = _handleAt(e.position);
    if (handle != _hoverHandle) setState(() => _hoverHandle = handle);
    final id = _hit(e.position);
    if (_ctrl.hovered.value != id) _ctrl.hovered.value = id;
  }

  // -------------------------------------------------------------- inline

  void _onInlineRequest() => _startInline(ref.read(editorProvider).selectedId);

  void _startInline(String? id) {
    if (id == null) return;
    final node = ref.read(editorProvider).currentFile?.findNode(id);
    if (node == null || node.type != 'Text') return;
    final data = node.props['#0']?.value;
    if (data is! ExprLiteral || data.value is! String) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Este texto é uma expressão; edite no painel de propriedades.'))),
      );
      return;
    }
    final rect = _rectOf(id);
    if (rect == null) return;
    final cs = ref.read(canvasProvider);
    _inlineCtrl.text = data.value as String;
    setState(() => _inline = (id: id, rect: rect, style: TextStyle(fontSize: 14 * cs.zoom)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inlineFocus.requestFocus();
      _inlineCtrl.selection = TextSelection(baseOffset: 0, extentOffset: _inlineCtrl.text.length);
    });
  }

  void _commitInline({bool cancel = false}) {
    final edit = _inline;
    if (edit == null) return;
    setState(() => _inline = null);
    if (cancel) return;
    final node = ref.read(editorProvider).currentFile?.findNode(edit.id);
    final old = node?.props['#0']?.value;
    if (old is ExprLiteral && old.value == _inlineCtrl.text) return;
    _ctrl.setProp(edit.id, '#0', DartWriter.string(_inlineCtrl.text));
  }

  // ---------------------------------------------------------------- drop

  _DropIndicator? _computeDrop(Offset global, DragPayload payload) {
    final box = _contentBox;
    final file = ref.read(editorProvider).currentFile;
    if (box == null || file == null) return null;
    final markers = hitMarkers(box, global);
    final stack = _stackBox!;
    final local = stack.globalToLocal(global);
    for (final m in markers) {
      final node = file.findNode(m.nodeId);
      if (node == null || isInside(node.id, payload.moveId)) continue;
      final rect = _rectOf(node.id);
      if (rect == null) continue;
      final inside = _ctrl.acceptsChild(node);
      final parent = node.parent;
      final parentSlot = parent?.slot(node.parentSlot ?? '');
      final canSibling =
          parent != null && parentSlot != null && parentSlot.multi && parentSlot.listSpan != null;
      // Near the edges of a node in a list → before/after.
      if (canSibling) {
        final axis = childAxis(parent);
        final pos = axis == Axis.horizontal ? local.dx : local.dy;
        final start = axis == Axis.horizontal ? rect.left : rect.top;
        final extent = axis == Axis.horizontal ? rect.width : rect.height;
        final edge = inside == null ? extent / 2 : math.min(12.0, extent / 4);
        if (pos < start + edge || pos > start + extent - edge) {
          final after = pos > start + extent / 2;
          final i = node.indexInParent + (after ? 1 : 0);
          final lineRect = axis == Axis.horizontal
              ? Rect.fromLTWH(after ? rect.right - 1 : rect.left - 1, rect.top, 3, rect.height)
              : Rect.fromLTWH(rect.left, after ? rect.bottom - 1 : rect.top - 1, rect.width, 3);
          return _DropIndicator(DropTarget(parent.id, parentSlot.name, i), lineRect, line: true);
        }
      }
      if (inside != null) {
        var index = inside.index;
        final slot = node.slot(inside.slot);
        if (slot != null && slot.multi && slot.children.isNotEmpty) {
          final axis = childAxis(node);
          index = slot.children.length;
          for (var i = 0; i < slot.children.length; i++) {
            final r = _rectOf(slot.children[i].id);
            if (r == null) continue;
            final center = axis == Axis.horizontal ? r.center.dx : r.center.dy;
            if ((axis == Axis.horizontal ? local.dx : local.dy) < center) {
              index = i;
              break;
            }
          }
        }
        return _DropIndicator(DropTarget(inside.parentId, inside.slot, index), rect);
      }
    }
    return null;
  }

  // ---------------------------------------------------------------- build

  Widget _buildPreview(EditorState s, CanvasState cs) {
    final play = _syncPlay(s, cs);
    // Dark preview only while the project has a dark mode.
    final dark = (play?.dark ?? cs.dark) && _ctrl.darkModeEnabled;
    final key = (
      s.revision,
      s.currentClass,
      cs.device,
      cs.customSize,
      s.previewVisibility,
      dark,
      play == null ? -1 : _playRevision,
    );
    if (_preview != null && _previewKey == key) return _preview!;
    final playing = play == null ? null : s.classes[play.page.className];
    final root = play == null ? s.current?.root : playing?.root;
    final entry = findAppEntry(s.parsed.values);
    final appColors = <String, Color>{
      for (final c in _ctrl.appColors?.colors ?? const <ThemeColorEntry>[]) c.name: Color(c.value),
    };
    final theme = dark
        ? (_ctrl.isFlutterFlowProject
              ? ThemeData(brightness: Brightness.dark, useMaterial3: false)
              : readProjectTheme(entry.darkThemeSource, appColors: appColors))
        : readProjectTheme(entry.themeSource, appColors: appColors);
    final scopeKey = (
      s.currentClass,
      entry.themeSource,
      dark,
      cs.device,
      cs.customSize,
      s.widgetNames.length,
      s.previewVisibility,
      // Texts drawn in another language (or edited translations): drawn again.
      PreviewTranslations.language,
      identityHashCode(PreviewTranslations.texts),
    );
    if (scopeKey != _cacheScope) {
      _cacheScope = scopeKey;
      _widgetCache = {};
      // Old scroll views are gone after this frame; drop their controllers.
      final old = [..._scrollCtrls.values];
      _scrollCtrls.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in old) {
          c.dispose();
        }
      });
    }
    // Keep only entries used by this frame (bounded memory).
    _nextCache = {};
    // The project's own classes, enums and top-level variables.
    ProjectData.use(s.parsed.values);
    Widget content;
    if (root == null) {
      content = Center(child: Text(tr('Sem build() interpretável.')));
    } else if (play != null) {
      final scope = PreviewScope(
        classes: s.classes,
        registry: _registry,
        theme: theme,
        projectRoot: s.root,
        markIds: false,
        play: play,
        env: _withLocals(
          playing,
          EvalEnv(
            theme: theme,
            vars: {
              if (playing != null) ...classConstants(playing, EvalEnv(theme: theme)),
              ...play.page.params,
            },
            screenSize: cs.size,
            flutterFlow: _flutterFlowPalette(s, dark: dark),
            appColors: appColors,
            play: play.evalForCanvas,
          ),
        ),
      );
      final page = const Interpreter().build(root, scope);
      // Its own navigator: dialogs and sheets of the test open in the device.
      content = playHost(play, page);
    } else {
      final scope = PreviewScope(
        classes: s.classes,
        registry: _registry,
        theme: theme,
        projectRoot: s.root,
        env: _withLocals(
          s.current,
          EvalEnv(
            theme: theme,
            vars: {
              if (s.current != null) ...classConstants(s.current!, EvalEnv(theme: theme)),
              ..._pageArgs(s, theme),
              // A component with variants shows the one picked (the first).
              if (_ctrl.variantsOf(s.currentClass ?? '') case final vs when vs.isNotEmpty)
                'variant':
                    editingVariantName.value ?? '${variantEnumOf(s.currentClass!)}.${vs.first}',
            },
            screenSize: cs.size,
            flutterFlow: _flutterFlowPalette(s, dark: dark),
            appColors: appColors,
          ),
        ),
        cache: _CacheView(_widgetCache, _nextCache),
        scrollControllers: _scrollCtrls,
        visibility: s.previewVisibility,
      );
      content = const Interpreter().build(root, scope);
      _widgetCache = _nextCache;
    }
    final size = cs.size;
    // The widgets speak the app's language (calendar, pickers…), not the
    // editor's: the one picked for the preview, else the app's primary one.
    final locale = _ctrl.previewLocale;
    if (locale != null && GlobalMaterialLocalizations.delegate.isSupported(locale)) {
      content = Localizations.override(
        context: context,
        locale: locale,
        delegates: GlobalMaterialLocalizations.delegates,
        child: content,
      );
    }
    _preview = MediaQuery(
      data: MediaQueryData(size: size, devicePixelRatio: 1, textScaler: TextScaler.noScaling),
      child: Theme(
        data: theme,
        child: ScaffoldMessenger(
          child: DefaultTextStyle(
            style: theme.textTheme.bodyMedium ?? const TextStyle(),
            child: Material(type: MaterialType.transparency, child: content),
          ),
        ),
      ),
    );
    _previewKey = key;
    return _preview!;
  }

  /// Colors of `lib/flutter_flow/flutter_flow_theme.dart`, if present.
  FlutterFlowPalette? _flutterFlowPalette(EditorState s, {bool dark = false}) {
    for (final e in s.buffers.entries) {
      final n = e.key.replaceAll('\\', '/');
      if ((n.endsWith('/flutter_flow/flutter_flow_theme.dart') ||
              n.endsWith('/lib/theme/app_theme.dart')) &&
          e.value != deletedFile) {
        return FlutterFlowPalette.fromSource(e.value, dark: dark);
      }
    }
    return null;
  }

  /// Literal arguments the page is created with somewhere in the project
  /// (e.g. `home: MyHomePage(title: 'Demo')`), so `widget.title` previews.
  Map<String, Object?> _pageArgs(EditorState s, ThemeData theme) {
    final cls = s.current;
    if (cls == null || cls.params.isEmpty) return const {};
    ExprCall? found;
    void scan(LoomExpr e) {
      if (found != null) return;
      if (e is ExprCall) {
        if (e.type == cls.name && e.constructor == null) {
          found = e;
          return;
        }
        e.named.values.forEach(scan);
        e.positional.forEach(scan);
      }
    }

    for (final f in s.parsed.values) {
      for (final c in f.classes) {
        for (final n in c.root?.descendants ?? const Iterable<LoomNode>.empty()) {
          for (final p in n.props.values) {
            scan(p.value);
          }
        }
      }
    }
    final call = found;
    final vars = <String, Object?>{};
    var positional = 0;
    for (final param in cls.params) {
      final arg = param.isNamed
          ? call?.named[param.name]
          : (call != null && positional < call.positional.length
                ? call.positional[positional++]
                : null);
      final src =
          arg ?? (param.defaultSource == null ? null : parseExpression(param.defaultSource!));
      final v = evalExpr(src, EvalEnv(theme: theme));
      if (v != unknown) vars[param.name] = v;
    }
    return vars;
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final cs = ref.watch(canvasProvider);
    ref.watch(editorProvider.select((s) => (s.revision, s.currentClass, s.previewVisibility)));
    final s = ref.read(editorProvider);
    final hasErrors = s.currentFile?.hasErrors ?? false;

    if (cs.fitRequest != _lastFit && !_viewport.isEmpty) {
      _lastFit = cs.fitRequest;
      _fit(cs);
    }
    final preview = _buildPreview(s, cs);
    WidgetsBinding.instance.addPostFrameCallback((_) => _registry.frameChanged());
    final size = cs.size;
    final radius = cs.device == DeviceKind.desktop ? 8.0 : 28.0;

    return LayoutBuilder(
      builder: (context, box) {
        final vp = Size(box.maxWidth, box.maxHeight);
        if (vp != _viewport) {
          final first = _viewport.isEmpty;
          _viewport = vp;
          if (first) {
            _lastFit = cs.fitRequest;
            _fit(cs);
          }
        }
        return DragTarget<DragPayload>(
          onMove: (d) {
            final drop = _computeDrop(d.offset, d.data);
            if (drop?.target != _drop?.target || drop?.rect != _drop?.rect) {
              setState(() => _drop = drop);
            }
          },
          onLeave: (_) => setState(() => _drop = null),
          onAcceptWithDetails: (d) {
            final drop = _computeDrop(d.offset, d.data);
            setState(() => _drop = null);
            if (drop != null) performDrop(_ctrl, d.data, drop.target);
          },
          builder: (context, _, _) => Listener(
            behavior: HitTestBehavior.opaque,
            onPointerSignal: (e) {
              // Testing: the wheel scrolls the page; Ctrl + wheel zooms.
              if (_play != null && !HardwareKeyboard.instance.isControlPressed) return;
              _onSignal(e, cs);
            },
            onPointerDown: (e) => _play != null ? _onPlayDown(e, cs) : _onDown(e, cs),
            onPointerMove: (e) => _play != null ? _onPlayMove(e, cs) : _onMove(e, cs),
            onPointerUp: (e) => _play != null ? _onPlayUp() : _onUp(e),
            onPointerHover: _play != null ? null : _onHover,
            child: MouseRegion(
              onExit: (_) => _ctrl.hovered.value = null,
              cursor: _panning || _moving != null
                  ? SystemMouseCursors.grabbing
                  : switch (_resize?.horizontal ?? _hoverHandle) {
                      true => SystemMouseCursors.resizeLeftRight,
                      false => SystemMouseCursors.resizeUpDown,
                      null => SystemMouseCursors.basic,
                    },
              child: ClipRect(
                child: Stack(
                  key: _stackKey,
                  children: [
                    // Its own layer: selecting or hovering doesn't repaint the dots.
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: ColoredBox(
                          color: c.canvas,
                          child: CustomPaint(painter: _GridPainter(c.canvasDot)),
                        ),
                      ),
                    ),
                    Positioned(
                      left: cs.offset.dx,
                      top: cs.offset.dy,
                      child: Transform.scale(
                        scale: cs.zoom,
                        alignment: Alignment.topLeft,
                        child: Container(
                          width: size.width,
                          height: size.height,
                          decoration: BoxDecoration(
                            // Components without Scaffold show the editor
                            // background instead of white.
                            color: c.bg,
                            borderRadius: BorderRadius.circular(radius),
                            border: Border.all(color: c.borderStrong, width: 1),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x55000000),
                                blurRadius: 24,
                                offset: Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(radius - 3),
                            child: IgnorePointer(
                              ignoring: _play == null,
                              child: RepaintBoundary(
                                child: KeyedSubtree(key: _contentKey, child: preview),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Scrollbars when part of the device is out of view.
                    Positioned.fill(
                      child: CanvasScrollbars(
                        viewport: _viewport,
                        content: Rect.fromLTWH(
                          cs.offset.dx,
                          cs.offset.dy,
                          size.width * cs.zoom,
                          size.height * cs.zoom,
                        ),
                        onPan: (d) => ref
                            .read(canvasProvider.notifier)
                            .setView(cs.zoom, ref.read(canvasProvider).offset + d),
                        onGrab: () => _onScrollbar = true,
                      ),
                    ),
                    // Custom size: drag the right/bottom edge or the corner.
                    if (cs.device == DeviceKind.custom && _play == null) ..._frameHandles(cs, size),
                    if (_play == null)
                      Positioned.fill(
                        // Its own layer: the selection box repaints alone.
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: _Overlay(
                              registry: _registry,
                              stackKey: _stackKey,
                              hovered: _ctrl.hovered,
                              drop: _drop,
                            ),
                          ),
                        ),
                      ),
                    if (_inline != null) _inlineEditor(),
                    if (_play != null)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: _PlayBar(
                            play: _play!,
                            onExit: _stopPlay,
                            debugOpen: _debugOpen,
                            onDebug: () => setState(() => _debugOpen = !_debugOpen),
                          ),
                        ),
                      ),
                    if (_play != null && (_debugOpen || _play!.pausedAt != null))
                      Positioned(
                        top: 52,
                        right: 12,
                        bottom: 36,
                        width: 330,
                        child: PlayDebugPanel(
                          play: _play!,
                          onClose: () {
                            _play!.setStepping(false);
                            setState(() => _debugOpen = false);
                          },
                        ),
                      ),
                    if (_moving != null && _movePos != null)
                      Positioned(
                        left: _movePos!.dx + 14,
                        top: _movePos!.dy + 10,
                        child: IgnorePointer(child: DragChip(_moving!.label)),
                      ),
                    Positioned(
                      left: 14,
                      bottom: 12,
                      child: Listener(
                        onPointerDown: (_) => _onScrollbar = true,
                        child: MouseRegion(
                          cursor: cs.device == DeviceKind.custom
                              ? SystemMouseCursors.click
                              : MouseCursor.defer,
                          child: GestureDetector(
                            onTap: cs.device == DeviceKind.custom ? () => _typeSize(cs) : null,
                            child: Text(
                              '${size.width.toInt()} × ${size.height.toInt()} · ${(cs.zoom * 100).round()}%'
                              '${s.lastEditMs == null ? '' : ' · edição ${s.lastEditMs!.toStringAsFixed(1)} ms'}',
                              style: monoStyle(
                                size: 11,
                                color: cs.device == DeviceKind.custom ? c.accent : c.textDim,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (hasErrors)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: Container(
                          color: Loom.error.withValues(alpha: 0.15),
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            S.fileHasErrors,
                            style: TextStyle(color: Loom.error, fontSize: 12),
                          ),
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

  /// The exact width × height of the custom frame, typed.
  Future<void> _typeSize(CanvasState cs) async {
    final v = await showTextInput(
      context,
      S.custom,
      initial: '${cs.customSize.width.toInt()}x${cs.customSize.height.toInt()}',
      hint: '600x800',
    );
    final m = RegExp(r'(\d+)\s*[x×]\s*(\d+)').firstMatch(v ?? '');
    if (m != null) {
      ref
          .read(canvasProvider.notifier)
          .setCustomSize(Size(double.parse(m.group(1)!), double.parse(m.group(2)!)));
    }
  }

  /// Handles on the right edge, bottom edge and corner of the custom frame
  /// (like a Container's): dragging changes its size, in screen pixels / zoom.
  List<Widget> _frameHandles(CanvasState cs, Size size) {
    final c = LoomColors.of(context);
    final r = Rect.fromLTWH(
      cs.offset.dx,
      cs.offset.dy,
      size.width * cs.zoom,
      size.height * cs.zoom,
    );
    Widget handle({
      required double left,
      required double top,
      required double width,
      required double height,
      required MouseCursor cursor,
      required bool dx,
      required bool dy,
      required String key,
    }) => Positioned(
      key: ValueKey('frame-handle-$key'),
      left: left,
      top: top,
      width: width,
      height: height,
      child: Listener(
        onPointerDown: (_) => _onScrollbar = true,
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) {
              final ctrl = ref.read(canvasProvider.notifier);
              final now = ref.read(canvasProvider);
              ctrl.resizeCustom(
                Size(
                  now.customSize.width + (dx ? d.delta.dx / now.zoom : 0),
                  now.customSize.height + (dy ? d.delta.dy / now.zoom : 0),
                ),
              );
            },
            // The size goes with the project once the drag ends.
            onPanEnd: (_) => ref.read(canvasProvider.notifier).saveDevice(),
            child: Center(
              child: Container(
                width: dx && dy ? 12 : (dx ? 6 : 36),
                height: dx && dy ? 12 : (dy ? 6 : 36),
                decoration: BoxDecoration(
                  color: c.accent,
                  borderRadius: BorderRadius.circular(dx && dy ? 3 : 3),
                  border: Border.all(color: c.bg, width: 1.5),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return [
      handle(
        key: 'right',
        left: r.right - 8,
        top: r.top + 16,
        width: 16,
        height: math.max(r.height - 32, 16),
        cursor: SystemMouseCursors.resizeLeftRight,
        dx: true,
        dy: false,
      ),
      handle(
        key: 'bottom',
        left: r.left + 16,
        top: r.bottom - 8,
        width: math.max(r.width - 32, 16),
        height: 16,
        cursor: SystemMouseCursors.resizeUpDown,
        dx: false,
        dy: true,
      ),
      handle(
        key: 'corner',
        left: r.right - 10,
        top: r.bottom - 10,
        width: 20,
        height: 20,
        cursor: SystemMouseCursors.resizeDownRight,
        dx: true,
        dy: true,
      ),
    ];
  }

  Widget _inlineEditor() {
    final e = _inline!;
    return Positioned(
      left: e.rect.left - 2,
      top: e.rect.top - 2,
      width: math.max(e.rect.width + 40, 120),
      child: Material(
        color: Colors.transparent,
        child: KeyboardListener(
          focusNode: FocusNode(skipTraversal: true),
          onKeyEvent: (k) {
            if (k is KeyDownEvent && k.logicalKey == LogicalKeyboardKey.escape) {
              _commitInline(cancel: true);
            }
          },
          child: TextField(
            controller: _inlineCtrl,
            focusNode: _inlineFocus,
            style: e.style?.copyWith(color: Colors.black),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: LoomColors.of(context).accent, width: 2),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: LoomColors.of(context).accent, width: 2),
              ),
            ),
            onSubmitted: (_) => _commitInline(),
          ),
        ),
      ),
    );
  }
}

/// Selection (solid cyan) and hover (dashed violet) outlines with labels.
class _Overlay extends ConsumerWidget {
  const _Overlay({
    required this.registry,
    required this.stackKey,
    required this.hovered,
    this.drop,
  });
  final MarkerRegistry registry;
  final GlobalKey stackKey;
  final ValueNotifier<String?> hovered;
  final _DropIndicator? drop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(editorProvider.select((s) => s.selectedId));
    final file = ref.read(editorProvider).currentFile;
    final sel = selected == null ? null : file?.findNode(selected);
    final resizable = resizeAxes(sel, page: ref.read(editorProvider).current?.isPage ?? false);
    String? label(String? id) {
      if (id == null) return null;
      final n = file?.findNode(id);
      if (n == null) return null;
      return n.type;
    }

    return CustomPaint(
      painter: _OverlayPainter(
        registry: registry,
        stackKey: stackKey,
        selected: selected,
        selectedLabel: label(selected),
        hovered: hovered,
        hoveredLabel: label,
        drop: drop,
        resizable: resizable,
        accent: LoomColors.of(context).accent,
        onAccent: LoomColors.of(context).onAccent,
        repaint: Listenable.merge([registry, hovered]),
      ),
    );
  }
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter({
    required this.registry,
    required this.stackKey,
    required this.selected,
    required this.selectedLabel,
    required this.hovered,
    required this.hoveredLabel,
    required this.drop,
    required this.resizable,
    required this.accent,
    required this.onAccent,
    required Listenable repaint,
  }) : super(repaint: repaint);

  /// Which width/height handles to draw on the selection.
  final ({bool width, bool height}) resizable;

  final Color accent;
  final Color onAccent;
  final MarkerRegistry registry;
  final GlobalKey stackKey;
  final String? selected;
  final String? selectedLabel;
  final ValueNotifier<String?> hovered;
  final String? Function(String?) hoveredLabel;
  final _DropIndicator? drop;

  Iterable<Rect> _rects(String id, RenderBox stack) sync* {
    for (final b in registry.boxesFor(id)) {
      yield MatrixUtils.transformRect(b.getTransformTo(stack), Offset.zero & b.size);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final stack = stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stack == null || !stack.attached) return;
    final h = hovered.value;
    if (h != null && h != selected) {
      final paint = Paint()
        ..color = accent.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      for (final r in _rects(h, stack)) {
        _dashedRect(canvas, r, paint);
      }
    }
    if (selected != null) {
      final paint = Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      var first = true;
      for (final r in _rects(selected!, stack)) {
        canvas.drawRect(r, paint);
        if (first && selectedLabel != null) _label(canvas, r, selectedLabel!);
        if (first && (resizable.width || resizable.height)) {
          final (right, bottom) = resizeHandles(r);
          final fill = Paint()..color = onAccent;
          final border = Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5;
          for (final h in [if (resizable.width) right, if (resizable.height) bottom]) {
            final rr = RRect.fromRectAndRadius(h, const Radius.circular(3));
            canvas.drawRRect(rr, fill);
            canvas.drawRRect(rr, border);
          }
        }
        first = false;
      }
    }
    final d = drop;
    if (d != null) {
      if (d.line) {
        canvas.drawRect(d.rect, Paint()..color = accent);
      } else {
        canvas.drawRect(d.rect, Paint()..color = accent.withValues(alpha: 0.10));
        canvas.drawRect(
          d.rect,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
  }

  void _label(Canvas canvas, Rect r, String text) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: loomMono,
          fontFamilyFallback: loomMonoFallback,
          fontSize: 10.5,
          color: onAccent,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final h = tp.height + 6;
    final top = r.top - h < 0 ? r.top : r.top - h;
    final bg = Rect.fromLTWH(r.left - 0.75, top, tp.width + 14, h);
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        bg,
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      ),
      Paint()..color = accent,
    );
    tp.paint(canvas, Offset(bg.left + 7, bg.top + 3));
  }

  void _dashedRect(Canvas canvas, Rect r, Paint p) {
    const dash = 4.0;
    void line(Offset a, Offset b) {
      final len = (b - a).distance;
      if (len == 0) return;
      final dir = (b - a) / len;
      for (double s = 0; s < len; s += dash * 2) {
        canvas.drawLine(a + dir * s, a + dir * math.min(s + dash, len), p);
      }
    }

    line(r.topLeft, r.topRight);
    line(r.topRight, r.bottomRight);
    line(r.bottomRight, r.bottomLeft);
    line(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) =>
      old.selected != selected || old.drop != drop || old.selectedLabel != selectedLabel;
}

/// Which sizes of [n] the canvas handles change: only its own `width` /
/// `height` properties (none for a Text). The root of a component (its main
/// Container) has them too; the root of a page ([page]) never.
({bool width, bool height}) resizeAxes(LoomNode? n, {bool page = false}) {
  if (n == null || n.kind != LoomNodeKind.widget || (page && isViewRoot(n))) {
    return (width: false, height: false);
  }
  final spec = specFor(n.type);
  return (width: spec?.prop('width') != null, height: spec?.prop('height') != null);
}

/// Width (right edge) and height (bottom edge) handles of [r], like
/// FlutterFlow's.
(Rect, Rect) resizeHandles(Rect r) {
  final v = math.min(22.0, math.max(8.0, r.height * 0.4));
  final h = math.min(22.0, math.max(8.0, r.width * 0.4));
  return (
    Rect.fromCenter(center: Offset(r.right, r.center.dy), width: 6, height: v),
    Rect.fromCenter(center: Offset(r.center.dx, r.bottom), width: h, height: 6),
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // One call for all the dots (one drawCircle each was slow to draw).
    final p = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    const step = 18.0;
    final points = <Offset>[
      for (double x = step / 2; x < size.width; x += step)
        for (double y = step / 2; y < size.height; y += step) Offset(x, y),
    ];
    canvas.drawPoints(PointMode.points, points, p);
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) => old.color != color;
}

/// Reads from the previous frame's cache and records what this frame uses.
class _CacheView extends MapBase<String, Widget> {
  _CacheView(this.previous, this.next);
  final Map<String, Widget> previous;
  final Map<String, Widget> next;

  @override
  Widget? operator [](Object? key) {
    final w = next[key] ?? previous[key];
    if (w != null) next[key as String] = w;
    return w;
  }

  @override
  void operator []=(String key, Widget value) => next[key] = value;

  @override
  void clear() => next.clear();

  @override
  Iterable<String> get keys => next.keys;

  @override
  Widget? remove(Object? key) => next.remove(key);
}

/// Over the canvas while testing: the screen being shown, back, restart,
/// exit, and what the last action did.
class _PlayBar extends StatelessWidget {
  const _PlayBar({
    required this.play,
    required this.onExit,
    required this.debugOpen,
    required this.onDebug,
  });
  final PlayRuntime play;
  final VoidCallback onExit;
  final bool debugOpen;
  final VoidCallback onDebug;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final last = play.log.lastOrNull;
    final skipped = play.log.where((e) => e.skipped).length;
    Widget button(IconData icon, String tip, VoidCallback? onTap) => Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: SizedBox(
          width: 28,
          height: 26,
          child: Icon(icon, size: 16, color: onTap == null ? c.textDim : c.textSecondary),
        ),
      ),
    );
    return Container(
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.borderStrong),
        boxShadow: const [
          BoxShadow(color: Color(0x44000000), blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const StatusDot(size: 7),
          const SizedBox(width: 8),
          Text(tr('Testando'), style: TextStyle(fontSize: 12, color: c.textStrong)),
          const SizedBox(width: 8),
          Text(play.page.className, style: monoStyle(size: 12, color: c.accent)),
          const SizedBox(width: 6),
          button(TablerIcons.arrow_left, tr('Voltar'), play.canGoBack ? play.back : null),
          button(TablerIcons.reload, tr('Reiniciar o teste'), play.restart),
          Tooltip(
            message: tr('Depurar as ações (passo a passo, variáveis)'),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: onDebug,
              child: SizedBox(
                width: 28,
                height: 26,
                child: Icon(
                  TablerIcons.bug,
                  size: 16,
                  color: debugOpen ? c.accent : c.textSecondary,
                ),
              ),
            ),
          ),
          if (last != null) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Tooltip(
                message: [for (final e in play.log.reversed.take(12)) e.text].join('\n'),
                child: Text(
                  last.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: last.skipped ? Loom.warning : c.textMuted,
                  ),
                ),
              ),
            ),
          ],
          if (skipped > 0) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: tr('Ações que só rodam no app (banco de dados, API, câmera…)'),
              child: Text('$skipped', style: monoStyle(size: 11, color: Loom.warning)),
            ),
          ],
          const SizedBox(width: 6),
          TextButton(onPressed: onExit, child: Text(tr('Sair do teste'))),
        ],
      ),
    );
  }
}

/// The action debugger of the test: each block run, what it changed, the
/// variables now, and "passo a passo" (stops before each block).
class PlayDebugPanel extends StatelessWidget {
  const PlayDebugPanel({super.key, required this.play, required this.onClose});
  final PlayRuntime play;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final vars = play.variables;
    final paused = play.pausedAt;
    return Material(
      color: c.surface,
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: c.borderStrong),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
              child: Row(
                children: [
                  Icon(TablerIcons.bug, size: 16, color: c.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Depurador de ações'),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: c.textStrong,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Fechar'),
                    iconSize: 16,
                    onPressed: onClose,
                    icon: const Icon(TablerIcons.x),
                  ),
                ],
              ),
            ),
            LoomSwitchTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              value: play.stepping,
              onChanged: play.setStepping,
              title: Text(tr('Passo a passo'), style: const TextStyle(fontSize: 12.5)),
              subtitle: Text(
                tr('Para antes de cada bloco até você clicar em Próximo.'),
                style: TextStyle(fontSize: 11, color: c.textMuted),
              ),
            ),
            if (paused != null)
              Container(
                margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: c.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: c.accent.withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Parado antes de:'),
                      style: TextStyle(fontSize: 11, color: c.textMuted),
                    ),
                    Text(paused, style: monoStyle(size: 12, color: c.textStrong)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        FilledButton(onPressed: play.next, child: Text(tr('Próximo'))),
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: play.resume, child: Text(tr('Continuar'))),
                      ],
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: SectionLabel(tr('Variáveis')),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: vars.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: Text(
                        tr('Esta tela não tem variáveis.'),
                        style: TextStyle(fontSize: 11.5, color: c.textMuted),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (final e in vars.entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1.5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    e.key,
                                    style: monoStyle(size: 11.5, color: c.textSecondary),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    playValueText(e.value),
                                    textAlign: TextAlign.end,
                                    style: monoStyle(size: 11.5, color: c.accent),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            const Divider(height: 14),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: Row(
                children: [
                  Expanded(child: SectionLabel(tr('Blocos executados'))),
                  Text('${play.log.length}', style: monoStyle(size: 11, color: c.textMuted)),
                ],
              ),
            ),
            Expanded(
              child: play.log.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        tr('Clique num botão da tela: cada bloco que rodar aparece aqui.'),
                        style: TextStyle(fontSize: 11.5, color: c.textMuted),
                      ),
                    )
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      itemCount: play.log.length,
                      itemBuilder: (context, i) {
                        final e = play.log[play.log.length - 1 - i];
                        return Padding(
                          padding: EdgeInsets.only(
                            left: 12.0 * e.depth.clamp(0, 6),
                            top: 3,
                            bottom: 3,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5, right: 6),
                                    child: StatusDot(
                                      size: 6,
                                      color: e.skipped ? Loom.warning : Loom.success,
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      e.text,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: e.skipped ? Loom.warning : c.textStrong,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              for (final ch in e.changes)
                                Padding(
                                  padding: const EdgeInsets.only(left: 12),
                                  child: Text(ch, style: monoStyle(size: 11, color: c.accent)),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
