import '../edits/data_binding.dart';

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:path/path.dart' as p;

import '../edits/data_table_codec.dart' show tableColumns;
import '../codec/expr_eval.dart';
import '../theme/icon_packs.dart' show PackGlyph, PackIcon;
import '../model/loom_expr.dart';
import '../edits/responsive.dart' show splitResponsive;
import '../model/loom_node.dart';
import '../parser/dart_parser.dart';
import 'app_widgets/app_calendar.dart';
import 'app_widgets/app_data_table.dart';
import 'app_widgets/app_avatar.dart';
import 'app_widgets/app_carousel.dart';
import 'app_widgets/app_chart.dart';
import 'app_widgets/app_empty_state.dart';
import 'app_widgets/app_signature.dart';
import 'app_widgets/app_checkbox_group.dart';
import 'app_widgets/app_choice_chips.dart';
import 'app_widgets/app_count_controller.dart';
import 'app_widgets/app_dropdown.dart';
import 'app_widgets/app_flip_card.dart';
import 'app_widgets/app_pin_code.dart';
import 'app_widgets/app_radio_group.dart';
import 'app_widgets/app_rating_bar.dart';
import 'app_widgets/app_pressable.dart';
import 'app_widgets/app_skeleton.dart';
import 'app_widgets/app_tab_bar.dart';
import 'app_widgets/app_timer.dart';
import 'app_widgets/app_toggle_icon.dart';
import '../edits/placement.dart' show axesNeeded;
import 'node_marker.dart';
import 'play_runtime.dart';
import 'unbounded_guard.dart';

import '../../app/i18n.dart';

part 'flutter_builders.g.dart';

/// Everything the interpreter needs while building one canvas frame.
class PreviewScope {
  PreviewScope({
    required this.classes,
    required this.registry,
    required this.theme,
    this.projectRoot,
    this.markIds = true,
    this.depth = 0,
    this.cache,
    this.scrollControllers,
    this.visibility = const {},
    this.play,
    EvalEnv? env,
  }) : env = env ?? EvalEnv(theme: theme);

  /// The test being run in the canvas ("Testar"): buttons, fields and
  /// actions work on its simulated state. Null while editing.
  final PlayRuntime? play;

  /// Widgets built in the previous frame keyed by id + source: unchanged
  /// subtrees are returned as the same instances, so Flutter skips them.
  final Map<String, Widget>? cache;

  /// Controllers of the page's scroll views by node id, so the canvas can
  /// scroll them with the mouse wheel (they ignore pointer input).
  final Map<String, ScrollController>? scrollControllers;

  /// "Show in canvas" overrides (node id → shown) from the tree's eye.
  final Map<String, bool> visibility;

  /// Widget classes of the project, by name (for custom widget expansion).
  final Map<String, WidgetClassInfo> classes;
  final MarkerRegistry registry;
  final ThemeData theme;
  final String? projectRoot;

  /// False inside expanded custom widgets: their inner nodes belong to
  /// another class, so clicks select the instance instead.
  final bool markIds;
  final int depth;
  final EvalEnv env;

  PreviewScope child({EvalEnv? env, bool? markIds, int? depth}) => PreviewScope(
    classes: classes,
    registry: registry,
    theme: theme,
    projectRoot: projectRoot,
    markIds: markIds ?? this.markIds,
    depth: depth ?? this.depth,
    env: env ?? this.env,
    cache: env == null || identical(env, this.env) ? cache : null,
    scrollControllers: env == null || identical(env, this.env) ? scrollControllers : null,
    visibility: visibility,
    play: play,
  );
}

/// Interprets [LoomNode] trees into real widgets for the canvas.
class Interpreter {
  const Interpreter();

  /// Tests only: Flutter widgets drawn by the generated builders
  /// (`tool/gen_flutter_builders.dart`).
  @visibleForTesting
  static Iterable<String> get generatedTypes => _flutterBuilders.keys;

  /// Tests only: told each time the canvas can't draw something (a dashed
  /// `Tipo?` box, or a `</>` box with the code), with its label and code.
  @visibleForTesting
  static void Function(String label, String code)? debugOnFallback;

  Widget build(LoomNode n, PreviewScope s) {
    ProjectData.isWidgetType ??= _isWidgetType;
    final cache = s.cache;
    if (cache == null || !s.markIds) return _build(n, s);
    // Hash + length instead of the full source: no big string per node.
    final key = '${n.id}#${n.source.length}#${n.source.hashCode}';
    return cache[key] ??= _build(n, s);
  }

  Widget _build(LoomNode n, PreviewScope s) {
    Widget raw;
    var selfMarked = false;
    try {
      switch (n.kind) {
        case LoomNodeKind.widget:
        case LoomNodeKind.customWidget:
          final b =
              _builders[n.type] ??
              _builders[n.baseType] ??
              _flutterBuilders[n.type] ??
              _flutterBuilders[n.baseType];
          if (b != null) {
            final ctx = _Ctx(this, n, s);
            raw = b(ctx);
            selfMarked = ctx.selfMarked;
          } else if (n.kind == LoomNodeKind.customWidget) {
            raw = _custom(n, s);
          } else {
            raw = _unknown(n, s);
          }
        case LoomNodeKind.helperCall:
          final slot = n.slot('helper');
          final c = slot?.children.firstOrNull;
          raw = c == null ? _codeBox(n.source) : build(c, _helperScope(n, slot!, s));
        case LoomNodeKind.conditional:
          final showThen = _playCondition(n, s) ?? s.visibility[n.id] ?? true;
          final c = showThen
              ? n.slot('then')?.children.firstOrNull
              : n.slot('else')?.children.firstOrNull;
          raw = c == null ? const SizedBox.shrink() : build(c, s);
        case LoomNodeKind.loop:
          final items = loopCopies(n, s);
          raw = items.length == 1
              ? items.single
              : Column(mainAxisSize: MainAxisSize.min, children: items);
        case LoomNodeKind.opaque:
          raw = _opaque(n, s);
      }
    } catch (e) {
      raw = _errorBox(n.type, '$e');
    }
    // A list or field with no limit on a side it fills (a ListView straight
    // in a Row): a fixed size and a red outline instead of an endless
    // layout that would freeze the editor. "Erros" says how to fix it.
    // Only where the side really is open when laid out (else it adds nothing).
    if (raw is! ParentDataWidget && n.kind == LoomNodeKind.widget) {
      final axes = axesNeeded(n);
      if (axes.isNotEmpty) {
        raw = UnboundedGuard(
          width: axes.contains('width') ? 300 : null,
          height: axes.contains('height') ? 200 : null,
          child: raw,
        );
      }
    }
    if (!s.markIds || selfMarked) return raw;
    return mark(n, raw, s);
  }

  /// A helper method's scope: the call's arguments as its parameters, and
  /// the local variables its body sets before the `return`.
  PreviewScope _helperScope(LoomNode n, LoomSlot slot, PreviewScope s) {
    final positional = slot.builderParams ?? const [];
    if (positional.isEmpty && slot.namedParams.isEmpty && slot.prelude.isEmpty) return s;
    final vars = <String, Object?>{};
    final args = callArguments(n.source, s.env);
    for (var i = 0; i < positional.length; i++) {
      if (positional[i] == '_') continue;
      vars[positional[i]] = args != null && i < args.$1.length ? args.$1[i] : unknown;
    }
    for (final name in slot.namedParams) {
      vars[name] = args?.$2[name] ?? unknown;
    }
    var env = vars.isEmpty ? s.env : s.env.child(vars);
    if (slot.prelude.isNotEmpty) env = env.child(runPrelude(slot.prelude, env));
    return s.child(env: env);
  }

  /// While testing: the value of the condition of [n] now (null when it
  /// can't be computed, and outside the test).
  bool? _playCondition(LoomNode n, PreviewScope s) {
    final play = s.play;
    if (play == null || n.kind != LoomNodeKind.conditional) return null;
    final v = play.eval(n.label ?? '', env: s.env);
    return v is bool ? v : null;
  }

  Widget mark(LoomNode n, Widget raw, PreviewScope s) {
    // A ParentDataWidget (Expanded, Positioned...) must stay the direct
    // child of its Flex/Stack; wrapping it would break the layout.
    if (raw is ParentDataWidget) return raw;
    if (raw is PreferredSizeWidget) {
      return PreferredNodeMarker(nodeId: n.id, registry: s.registry, child: raw);
    }
    return NodeMarker(nodeId: n.id, registry: s.registry, label: n.type, child: raw);
  }

  /// Expands a list slot, turning loops into several copies.
  List<Widget> children(LoomSlot? slot, PreviewScope s) {
    if (slot == null) return const [];
    // A builder's statements before its return (`final t = _c.value;`).
    if (slot.prelude.isNotEmpty) s = s.child(env: s.env.child(runPrelude(slot.prelude, s.env)));
    var out = <Widget>[];
    final hidden = _hiddenAlternatives(slot.children);
    for (final c in slot.children) {
      final shown =
          _playCondition(c, s) ??
          s.visibility[c.id] ??
          (!hidden.contains(c) &&
              (c.kind != LoomNodeKind.conditional || _responsiveShown(c.label ?? '', s)));
      if (!shown && c.kind == LoomNodeKind.conditional && c.slot('else') == null) continue;
      if (c.kind == LoomNodeKind.loop) {
        out.addAll(loopCopies(c, s));
      } else if (_spreadItems(_branchOf(c, s), s) case final items?) {
        // `...[a, b]` (alone or under an `if`): its items go into this list.
        out.addAll([for (final w in items) s.markIds ? mark(c, w, s) : w]);
      } else {
        out.add(build(c, s));
      }
    }
    for (final op in slot.listOps) {
      Widget w() => build(op.widget, s.child(markIds: false));
      switch (op.method) {
        case 'divide':
          out = [
            for (var i = 0; i < out.length; i++) ...[if (i > 0) w(), out[i]],
          ];
        case 'addToStart':
          out = [w(), ...out];
        case 'addToEnd':
          out = [...out, w()];
        case 'around':
          out = [w(), ...out, w()];
      }
    }
    return out;
  }

  /// The element an `if` of a list shows (the same choice as [build]);
  /// any other node as it is.
  LoomNode? _branchOf(LoomNode c, PreviewScope s) {
    if (c.kind != LoomNodeKind.conditional) return c;
    final showThen = _playCondition(c, s) ?? s.visibility[c.id] ?? true;
    return (showThen ? c.slot('then') : c.slot('else'))?.children.firstOrNull;
  }

  /// The items of a `...[a, b]` list element, drawn (not selectable on their
  /// own: a click selects the element). Null for anything else.
  List<Widget>? _spreadItems(LoomNode? n, PreviewScope s) {
    if (n == null || n.kind != LoomNodeKind.opaque) return null;
    final slot = _spreadSlot(n.source, s.classes.keys);
    if (slot != null) return children(slot, s.child(markIds: false));
    // `...items.map((e) => Chip(…))`: the widgets the code makes.
    final m = RegExp(r'^\.\.\.\??\s*([\s\S]+)$').firstMatch(n.source.trim());
    if (m == null) return null;
    final v = evalExpr(parseExpression(m[1]!), s.env);
    if (v is! List) return null;
    final out = <Widget>[];
    for (final x in v) {
      final w = x is WidgetCode ? buildCode(x, s) : (x is Widget ? x : null);
      if (w == null) return null;
      out.add(w);
    }
    return out;
  }

  /// A widget written as code ([WidgetCode]), drawn with its variables (not
  /// selectable on its own). Null when the code can't be parsed.
  Widget? buildCode(WidgetCode w, PreviewScope s) {
    final root = _codeRoot(w.source, s.classes.keys);
    if (root == null) return null;
    return build(root, s.child(env: w.env, markIds: false, depth: s.depth + 1));
  }

  /// Renders a loop body for sample items (literal lists are honoured).
  List<Widget> loopCopies(LoomNode loop, PreviewScope s) {
    final body = loop.slot('body')?.children.firstOrNull;
    if (body == null) return const [];
    final label = loop.label ?? '';
    final m = RegExp(r'(\w+)\s+in\s+(.+)$').firstMatch(label);
    // `for (var i = 0; i < steps.length; i++)`: i goes over the range.
    final c = RegExp(r'^\s*(?:var|final|int)?\s*(\w+)\s*=\s*([^;]+);\s*\1\s*(<=|<)\s*([^;]+);')
        .firstMatch(label);
    final name = m?.group(1) ?? c?.group(1);
    List<Object?> values = const ['item 1', 'item 2', 'item 3'];
    final max = s.play != null ? 60 : 8;
    if (m != null) {
      final it = evalExpr(parseExpression(m.group(2)!.trim()), s.env);
      if (s.play != null && it is List) {
        // Testing: the real list, even when it is empty.
        values = it.take(60).toList();
      } else if (it is List && it.isNotEmpty) {
        values = it.take(8).toList();
      } else if (it is SampleData) {
        values = [for (var i = 0; i < 3; i++) SampleData(it.name)];
      }
    } else if (c != null) {
      final from = evalExpr(parseExpression(c.group(2)!.trim()), s.env);
      final to = evalExpr(parseExpression(c.group(4)!.trim()), s.env);
      if (from is int && to is int) {
        final end = c.group(3) == '<=' ? to + 1 : to;
        if (end > from || s.play != null) {
          values = [for (var i = from; i < end && i - from < max; i++) i];
        }
      } else if (from is int) {
        values = [for (var i = from; i < from + 3; i++) i];
      }
    }
    List<Widget> copy(Object? v) {
      final scope = s.child(env: s.env.child({?name: v}));
      // `for (...) ...[a, b]`: the items of each turn go into the list.
      final items = _spreadItems(body, scope);
      if (items != null) {
        return [
          for (final w in items)
            !s.markIds || w is ParentDataWidget
                ? w
                : NodeMarker(nodeId: loop.id, registry: s.registry, child: w),
        ];
      }
      final w = build(body, scope);
      // `for (...) Expanded(...)` in a Row: the Expanded stays its direct child.
      if (!s.markIds || w is ParentDataWidget) return [w];
      return [NodeMarker(nodeId: loop.id, registry: s.registry, child: w)];
    }

    return [for (final v in values) ...copy(v)];
  }

  Widget _custom(LoomNode n, PreviewScope s) {
    final cls = s.classes[n.baseType];
    if (cls == null || cls.root == null || s.depth > 4) return _unknown(n, s);
    final vars = <String, Object?>{...classConstants(cls, s.env)};
    var positional = 0;
    for (final param in cls.params) {
      final key = param.isNamed ? param.name : '#${positional++}';
      final slot = n.slot(param.name);
      if (slot != null && slot.children.isNotEmpty) {
        // `icon: Icons.star` parses as a slot (IconButton's `icon` is one);
        // for a non-widget parameter the value is the expression itself.
        final type = param.type?.replaceAll('?', '');
        vars[param.name] = type == null || type == 'Widget'
            ? build(slot.children.first, s)
            : evalExpr(parseExpression(slot.children.first.source), s.env);
        continue;
      }
      final prop = n.props[key];
      // A variant (`XVariant.b`) stays as its name: switches compare it.
      final variantSrc = param.name == 'variant'
          ? (prop?.value.source ?? param.defaultSource)?.trim()
          : null;
      if (variantSrc != null && RegExp(r'^\w+Variant\.\w+$').hasMatch(variantSrc)) {
        vars[param.name] = variantSrc;
      } else if (prop != null) {
        vars[param.name] = evalExpr(prop.value, s.env);
      } else if (param.defaultSource != null) {
        vars[param.name] = evalExpr(parseExpression(param.defaultSource!), s.env);
      } else {
        vars[param.name] = null;
      }
    }
    vars.addAll(runPrelude(cls.buildPrelude, s.env.fresh(vars)));
    final inner = s.child(env: s.env.fresh(vars), markIds: false, depth: s.depth + 1);
    return build(cls.root!, inner);
  }

  Widget _opaque(LoomNode n, PreviewScope s) {
    final e = parseExpression(n.source);
    final v = evalExpr(e, s.env);
    if (v is Widget) return v;
    // A widget kept in a variable (`content`, set by an `if` above).
    if (v is WidgetCode && s.depth < 8) {
      final w = buildCode(v, s);
      if (w != null) return w;
    }
    return _codeBox(n.source);
  }

  Widget _unknown(LoomNode n, PreviewScope s) {
    final builder = n.slot('builder');
    final childSlot = n.slot('child');
    final samples = builder?.builderParams == null
        ? const <String, Object?>{}
        : _builderSamples(n, builder!.builderParams!);
    final kids = builder != null && builder.builderParams != null && childSlot != null
        ? _builderWithChild(n, builder, childSlot, s)
        : [
            for (final slot in n.slots)
              ...children(
                slot,
                identical(slot, builder) && samples.isNotEmpty
                    ? s.child(env: s.env.child(samples))
                    : s,
              ),
          ];
    final label = n.kind == LoomNodeKind.customWidget ? n.type : '${n.type}?';
    if (debugOnFallback != null &&
        !(kids.length == 1 &&
            (kids.single is ParentDataWidget || _transparent.contains(n.baseType)))) {
      debugOnFallback!(label, n.source);
    }
    if (kids.length == 1 && kids.single is ParentDataWidget) return kids.single;
    // Wrappers with no visual effect (PopScope, providers, wrapWithModel...)
    // render their child as is.
    if (kids.length == 1 && _transparent.contains(n.baseType)) return kids.single;
    if (kids.length == 1) {
      return _Dashed(label: label, child: kids.single);
    }
    if (kids.isNotEmpty) {
      return _Dashed(
        label: label,
        child: Column(mainAxisSize: MainAxisSize.min, children: kids),
      );
    }
    return _Dashed(label: label, child: const SizedBox(width: 80, height: 32));
  }

  /// What a data builder's parameters hold in the canvas: a snapshot with
  /// made-up data (`StreamBuilder`, `FutureBuilder`), or made-up data for a
  /// listenable's value (`ValueListenableBuilder`, `Consumer`, `Selector`).
  Map<String, Object?> _builderSamples(LoomNode n, List<String> params) {
    if (params.length < 2 || params[1] == '_') return const {};
    switch (n.baseType) {
      case 'StreamBuilder' || 'FutureBuilder':
        return {params[1]: const SampleSnapshot()};
      case 'ValueListenableBuilder' || 'Consumer' || 'Selector':
        final src = n.props['valueListenable']?.value.source ?? params[1];
        final name = RegExp(r'(\w+)\W*$').firstMatch(src)?[1] ?? params[1];
        return {params[1]: SampleData(name)};
    }
    return const {};
  }

  /// `TweenAnimationBuilder(builder: (_, t, child) => …, child: X)` and the
  /// like: X goes into the builder through its `child` parameter, so only the
  /// builder is drawn (drawing both showed X twice, stacked in a Column with
  /// no height limit, and a `Stack(fit: expand)` inside it froze the editor).
  /// The animated value is the tween's `end` (how the animation finishes).
  List<Widget> _builderWithChild(LoomNode n, LoomSlot builder, LoomSlot childSlot, PreviewScope s) {
    final params = builder.builderParams!;
    final child = children(childSlot, s).firstOrNull;
    final vars = <String, Object?>{..._builderSamples(n, params)};
    final childName = params.contains('child') ? 'child' : params.lastOrNull;
    if (childName != null && childName != '_') vars[childName] = child;
    if (params.length >= 3 && params[1] != '_') {
      final end = RegExp(r'\bend:\s*([^,)]+)')
          .firstMatch(n.props['tween']?.value.source ?? '')
          ?.group(1);
      if (end != null) {
        try {
          vars[params[1]] = evalExpr(parseExpression(end.trim()), s.env);
        } catch (_) {}
      }
    }
    return children(builder, s.child(env: s.env.child(vars)));
  }
}

Widget _codeBox(String source) {
  Interpreter.debugOnFallback?.call('</>', source);
  return _dashedCode(source);
}

Widget _dashedCode(String source) => _Dashed(
  label: '</>',
  child: Padding(
    padding: const EdgeInsets.all(6),
    child: Text(
      source.length > 80 ? '${source.substring(0, 80)}…' : source,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontFamily: 'Consolas', fontSize: 11, color: Color(0xFF64748B)),
    ),
  ),
);

Widget _errorBox(String type, String message) => Container(
  padding: const EdgeInsets.all(6),
  color: const Color(0x22F87171),
  child: Text(
    '$type: $message',
    maxLines: 3,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(fontSize: 10, color: Color(0xFFF87171)),
  ),
);

/// Widgets written as code ([WidgetCode]) parsed into trees, by source
/// (bounded).
final _codeRoots = <String, LoomNode?>{};

LoomNode? _codeRoot(String source, Iterable<String> projectWidgets) {
  if (_codeRoots.length > 300) _codeRoots.clear();
  return _codeRoots.putIfAbsent(source, () {
    final code =
        "import 'package:flutter/material.dart';\n"
        'class FxCode extends StatelessWidget {\n'
        '  Widget build(BuildContext context) => $source;\n'
        '}\n';
    final f = parseDartFile('code.dart', code, projectWidgets: projectWidgets.toSet());
    return f.hasErrors ? null : f.classes.firstOrNull?.root;
  });
}

/// `...[a, b]` parsed as the children of a list, by source (bounded).
final _spreadSlots = <String, LoomSlot?>{};

LoomSlot? _spreadSlot(String source, Iterable<String> projectWidgets) {
  final m = RegExp(r'^\.\.\.\??\s*(?:const\s+)?(?:<[^>]*>\s*)?\[([\s\S]*)\]$')
      .firstMatch(source.trim());
  if (m == null) return null;
  if (_spreadSlots.length > 300) _spreadSlots.clear();
  return _spreadSlots.putIfAbsent(source, () {
    final code =
        "import 'package:flutter/material.dart';\n"
        'class FxSpread extends StatelessWidget {\n'
        '  Widget build(BuildContext context) => Column(children: [${m[1]}]);\n'
        '}\n';
    final f = parseDartFile('spread.dart', code, projectWidgets: projectWidgets.toSet());
    return f.classes.firstOrNull?.root?.slot('children');
  });
}

/// Wrappers that don't change what is drawn.
const _transparent = {
  'AuthRequired',
  'PopScope',
  'WillPopScope',
  'Provider',
  'ChangeNotifierProvider',
  'MultiProvider',
  'Consumer',
  'Selector',
  'KeyedSubtree',
  'Semantics',
  'MergeSemantics',
  'ExcludeSemantics',
  'RepaintBoundary',
  'Directionality',
  'AbsorbPointer',
  'IgnorePointer',
  'Listener',
  'MouseRegion',
  'DefaultTextStyle',
  'Theme',
  'MediaQuery',
  'FocusScope',
  'SelectionArea',
  'ScrollConfiguration',
  'Scrollbar',
  'NotificationListener',
  'AutofillGroup',
  'Form',
  'Hero',
  'Tooltip',
  'Builder',
  'StreamBuilder',
  'FutureBuilder',
  'ValueListenableBuilder',
  'AnimatedBuilder',
  'ListenableBuilder',
  'AnimatedSwitcher',
  'TweenAnimationBuilder',
  'wrapWithModel',
  'KeyboardVisibilityBuilder',
  'Title',
  'Shortcuts',
  'Actions',
  'FocusTraversalGroup',
};

/// Dashed outline (with a small label) around unsupported widgets. Paints
/// on top without changing the child's layout.
class _Dashed extends StatelessWidget {
  const _Dashed({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(foregroundPainter: _DashPainter(label), child: child);
}

class _DashPainter extends CustomPainter {
  _DashPainter([this.label]);
  final String? label;

  @override
  void paint(Canvas canvas, Size size) {
    if (label != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(fontSize: 9, color: Color(0xFF94A3B8)),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width.clamp(0, 400));
      tp.paint(canvas, const Offset(2, 1));
    }
    final paint = Paint()
      ..color = const Color(0xFF94A3B8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const dash = 4.0;
    void line(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = (b - a) / len;
      for (double d = 0; d < len; d += dash * 2) {
        canvas.drawLine(a + dir * d, a + dir * (d + dash).clamp(0, len), paint);
      }
    }

    final r = Offset.zero & size;
    line(r.topLeft, r.topRight);
    line(r.topRight, r.bottomRight);
    line(r.bottomRight, r.bottomLeft);
    line(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ---------------------------------------------------------------------------

/// Builder helper with typed prop access.
class _Ctx {
  _Ctx(this.it, this.n, this.s);
  final Interpreter it;
  final LoomNode n;
  final PreviewScope s;
  bool selfMarked = false;

  Object? v(String k) {
    final pr = n.props[k];
    if (pr == null) return null;
    final x = evalExpr(pr.value, s.env, type: expectedTypeFor(n.type, k));
    return x == unknown ? null : x;
  }

  bool has(String k) => n.props.containsKey(k);

  /// How many items a builder draws: the number written, or [sample] when
  /// it comes from data (`lista.length`) that is empty or unknown in the
  /// canvas, so the item can still be seen (while testing, the real count).
  int count(String k, int sample) {
    final x = i(k);
    if (s.play != null || !isBound(k) || n.props[k]?.value is ExprLiteral) return x ?? sample;
    return x == null || x <= 0 ? sample : x;
  }

  /// Set from a variable or code, not written out as a list (`const [...]`).
  bool isBound(String k) {
    final e = n.props[k]?.value;
    return e != null && e is! ExprList;
  }

  double? d(String k) {
    final x = v(k);
    return x is num ? x.toDouble() : null;
  }

  int? i(String k) => v(k) is num ? (v(k) as num).toInt() : null;
  bool? b(String k) => v(k) is bool ? v(k) as bool : null;
  T? as<T>(String k) {
    final x = v(k);
    return x is T ? x : null;
  }

  Color? color(String k) => as<Color>(k);
  EdgeInsetsGeometry? edge(String k) => as<EdgeInsetsGeometry>(k);
  AlignmentGeometry? align(String k) => as<AlignmentGeometry>(k);
  TextStyle? style(String k) => as<TextStyle>(k);

  /// Display text for a String-valued argument; falls back to the source
  /// for expressions the evaluator can't compute (e.g. `$_counter`).
  String text(String k) {
    final pr = n.props[k];
    if (pr == null) return '';
    final x = evalExpr(pr.value, s.env);
    if (x is String) return x;
    if (x != unknown && x != null) return '$x';
    final e = pr.value;
    if (e is ExprInterpolation) return _interpolatedDisplay(e, s.env);
    // A text bound to a variable shows its default (or the variable name).
    if (readTextBinding(e.source) case final b?) {
      if (b.fallback.isNotEmpty) return b.fallback;
      return '[${RegExp(r"(\w+)'?\]?$").firstMatch(b.value)?[1] ?? b.value}]';
    }
    // Runtime value (state, query...): a short hint, not the whole code.
    final src = e.source.replaceAll(RegExp(r'\s+'), ' ');
    return src.length <= 24 ? src : '${src.substring(0, 22)}…';
  }

  /// Callback present (so buttons render enabled)?
  VoidCallback? cb(String k) {
    final pr = n.props[k];
    if (pr == null) return null;
    final e = pr.value;
    if (e is ExprLiteral && e.value == null) return null;
    final run = act0(k);
    return run == null ? () {} : () => run();
  }

  /// The code of the callback [k] (`widget.onTap` resolves to the closure
  /// the component was given).
  String? _callbackSource(String k) {
    final e = n.props[k]?.value;
    if (e == null || (e is ExprLiteral && e.value == null)) return null;
    if (e is ExprFunction) return e.source;
    final v = evalExpr(e, s.env);
    return v is ExprFunction ? v.source : null;
  }

  /// While testing: runs the actions of the callback [k]. Null outside the
  /// test or when the widget has no such callback.
  Future<void> Function()? act0(String k) {
    final play = s.play;
    final src = play == null ? null : _callbackSource(k);
    if (play == null || src == null) return null;
    return () => play.run(src, env: s.env);
  }

  /// Same for a callback that receives a value (`onChanged: (value) …`).
  Future<void> Function(T)? act1<T>(String k) {
    final play = s.play;
    final src = play == null ? null : _callbackSource(k);
    if (play == null || src == null) return null;
    return (v) => play.run(src, args: [v], env: s.env);
  }

  /// Lists scroll with the finger only while testing.
  ScrollPhysics? get physics => s.play == null ? const NeverScrollableScrollPhysics() : null;

  /// An object of the page being tested by the code of the argument [k]
  /// (`controller: _model.timerController`).
  T? playObject<T>(String k) => s.play?.objectOf<T>(n.props[k]?.value.source);

  Widget? child([String slot = 'child']) {
    final c = n.slot(slot)?.children.firstOrNull;
    return c == null ? null : it.build(c, s);
  }

  List<Widget> kids([String slot = 'children']) => it.children(n.slot(slot), s);

  /// A widget argument: its slot, or code that makes one (`label: Text(…)`).
  Widget? w(String k) {
    if (n.slot(k) != null) return child(k);
    final x = v(k);
    if (x is Widget) return x;
    if (x is WidgetCode) return it.buildCode(x, s);
    return null;
  }

  /// A list of widgets: its slot, or code that makes them.
  List<Widget> ws(String k) {
    if (n.slot(k) != null) return kids(k);
    final x = v(k);
    if (x is! List) return const [];
    return [
      for (final e in x)
        if (e is Widget) e else if (e is WidgetCode) ?it.buildCode(e, s),
    ];
  }

  /// For ParentDataWidgets: mark the inner child instead of the widget.
  Widget markInner(Widget inner) {
    if (!s.markIds) return inner;
    selfMarked = true;
    return it.mark(n, inner, s);
  }

  T? enumv<T>(String k) => as<T>(k);

  /// A controller for this scroll view (not inside loops/templates, where
  /// one node id is rendered several times).
  ScrollController? scroll() {
    if (s.play != null) return playObject<ScrollController>('controller');
    final m = s.scrollControllers;
    if (m == null || !s.markIds) return null;
    return m.putIfAbsent(n.id, ScrollController.new);
  }

  /// Builder slot template rendered [count] times with `index` bound.
  List<Widget> builderItems(String slot, int count) {
    final sl = n.slot(slot);
    final tmpl = sl?.children.firstOrNull;
    if (tmpl == null) return const [];
    final params = sl!.builderParams ?? const [];
    final indexName = params.length >= 2 ? params[1] : 'index';
    return [
      for (var i = 0; i < count; i++) it.build(tmpl, s.child(env: s.env.child({indexName: i}))),
    ];
  }
}

typedef _Builder = Widget Function(_Ctx c);

/// Types the canvas draws with a builder of its own.
bool _isWidgetType(String type) =>
    _builders.containsKey(type) || _flutterBuilders.containsKey(type);

Widget _flex(_Ctx c, Axis axis) {
  final spacing = c.d('spacing') ?? 0;
  final cross = c.enumv<CrossAxisAlignment>('crossAxisAlignment') ?? CrossAxisAlignment.center;
  return _SafeFlex(
    direction: axis,
    mainAxisAlignment: c.enumv<MainAxisAlignment>('mainAxisAlignment') ?? MainAxisAlignment.start,
    crossAxisAlignment: cross,
    mainAxisSize: c.enumv<MainAxisSize>('mainAxisSize') ?? MainAxisSize.max,
    verticalDirection: c.enumv<VerticalDirection>('verticalDirection') ?? VerticalDirection.down,
    // `baseline` needs a textBaseline; without it the layout fails and the
    // rest of the page disappears from the canvas.
    textBaseline:
        c.enumv<TextBaseline>('textBaseline') ??
        (cross == CrossAxisAlignment.baseline ? TextBaseline.alphabetic : null),
    spacing: spacing,
    children: c.kids(),
  );
}

Widget _button(_Ctx c, String kind) {
  final child = c.child() ?? c.child('label') ?? const SizedBox.shrink();
  final icon = c.child('icon');
  final on = c.cb('onPressed') ?? (c.has('onPressed') ? null : () {});
  final style = c.as<ButtonStyle>('style');
  if (c.n.type.endsWith('.icon') && icon != null) {
    return switch (kind) {
      'filled' => FilledButton.icon(onPressed: on, icon: icon, label: child, style: style),
      'outlined' => OutlinedButton.icon(onPressed: on, icon: icon, label: child, style: style),
      'text' => TextButton.icon(onPressed: on, icon: icon, label: child, style: style),
      _ => ElevatedButton.icon(onPressed: on, icon: icon, label: child, style: style),
    };
  }
  return switch (kind) {
    'filled' => FilledButton(onPressed: on, style: style, child: child),
    'outlined' => OutlinedButton(onPressed: on, style: style, child: child),
    'text' => TextButton(onPressed: on, style: style, child: child),
    _ => ElevatedButton(onPressed: on, style: style, child: child),
  };
}

/// AppButton as it looks at rest (the hover colors show in the app).
Widget _appButton(_Ctx c) {
  final scheme = c.s.theme.colorScheme;
  final fg = c.color('textColor') ?? scheme.onPrimary;
  final border = c.color('borderColor');
  final bw = c.d('borderWidth') ?? 0;
  final icon = c.child('icon');
  final fs = c.d('fontSize') ?? 14;
  final onPressed = c.act0('onPressed');
  return SizedBox(
    width: c.d('width'),
    height: c.d('height') ?? 44,
    child: Material(
      color: c.color('color') ?? scheme.primary,
      elevation: c.d('elevation') ?? 0,
      clipBehavior: onPressed == null ? Clip.none : Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(c.d('borderRadius') ?? 8),
        side: border == null || bw <= 0 ? BorderSide.none : BorderSide(color: border, width: bw),
      ),
      child: _tappable(
        onPressed,
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                IconTheme.merge(
                  data: IconThemeData(color: fg, size: c.d('iconSize') ?? 18),
                  child: icon,
                ),
                if (c.text('text').isNotEmpty) const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  c.text('text'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontSize: fs, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The native table: its columns, and the rows when they are written in
/// the code (sample rows otherwise).
Widget _dataTable(_Ctx c) {
  final cols = tableColumns(c.n);
  if (cols.isEmpty) return const SizedBox(height: 60, child: Center(child: Text('Tabela')));
  // Rows written in the code (`[{'nome': 'Item 1'}, …]`) show as they are;
  // data that only exists at runtime shows sample rows.
  final src = c.n.props['source']?.value;
  final rows = src is ExprCall ? src.named['rows'] : null;
  final pair = RegExp(r'''['"](\w+)['"]\s*:\s*(?:['"]([^'"]*)['"]|([\w.]+))''');
  final written = [
    if (rows is ExprList)
      for (final e in rows.elements)
        {for (final m in pair.allMatches(e.source)) m[1]!: m[2] ?? m[3]},
  ];
  final data = written.isNotEmpty
      ? written
      : [
          for (var i = 1; i <= 3; i++) {for (final col in cols) col.field: '…'},
        ];
  final per = (c.i('rowsPerPage') ?? 10).clamp(1, 50);
  return PaginatedDataTable(
    header: c.child('header'),
    rowsPerPage: per,
    showFirstLastButtons: c.b('showFirstLastButtons') ?? false,
    columnSpacing: c.d('columnSpacing') ?? 56,
    dataRowMinHeight: c.d('dataRowMinHeight') ?? kMinInteractiveDimension,
    columns: [for (final col in cols) DataColumn(label: Text(col.title))],
    source: _PreviewTableSource(data, [for (final col in cols) col.field]),
  );
}

List<String> _strings(LoomExpr? e) => [
  if (e is ExprList)
    for (final x in e.elements)
      if (x is ExprLiteral && x.value is String) x.value! as String,
];

/// The table of Adicionar, as it looks in the app (same widget): rows
/// written in the code, or sample rows when they come from data.
Widget _appDataTable(_Ctx c) {
  final titles = _strings(c.n.props['columns']?.value);
  final fields = _strings(c.n.props['fields']?.value);
  final rowsExpr = c.n.props['rows']?.value;
  final pair = RegExp(r'''['"](\w+)['"]\s*:\s*(?:['"]([^'"]*)['"]|([\w.]+))''');
  final written = [
    if (rowsExpr is ExprList)
      for (final e in rowsExpr.elements)
        {for (final m in pair.allMatches(e.source)) m[1]!: m[2] ?? m[3]},
  ];
  final rows = rowsExpr is ExprList
      ? written
      : [
          for (var i = 1; i <= 3; i++) {for (final f in fields) f: '$f $i'},
        ];
  return AppDataTable(
    columns: titles,
    fields: fields,
    rows: rows,
    rowsPerPage: c.i('rowsPerPage') ?? 10,
    showPagination: c.b('showPagination') ?? true,
    backgroundColor: c.color('backgroundColor'),
    headerColor: c.color('headerColor'),
    headerTextColor: c.color('headerTextColor'),
    textColor: c.color('textColor'),
    stripeColor: c.color('stripeColor'),
    borderColor: c.color('borderColor'),
    dividerColor: c.color('dividerColor'),
    hoverColor: c.color('hoverColor'),
    borderRadius: c.d('borderRadius') ?? 8,
    borderWidth: c.d('borderWidth') ?? 1,
    headerHeight: c.d('headerHeight') ?? 44,
    rowHeight: c.d('rowHeight') ?? 44,
    columnSpacing: c.d('columnSpacing') ?? 16,
    horizontalPadding: c.d('horizontalPadding') ?? 16,
    fontSize: c.d('fontSize') ?? 14,
    headerFontSize: c.d('headerFontSize') ?? 14,
    headerBold: c.b('headerBold') ?? true,
    showDividers: c.b('showDividers') ?? true,
    emptyText: c.has('emptyText') ? c.text('emptyText') : 'Nenhum registro',
    scrollRows: c.b('scrollRows') ?? false,
    rowsHeight: c.d('rowsHeight') ?? 300,
  );
}

/// The calendar of Adicionar, as it looks in the app (same widget).
Widget _appCalendar(_Ctx c) => AppCalendar(
  initialDate: c.as<DateTime>('initialDate'),
  width: c.d('width'),
  backgroundColor: c.color('backgroundColor'),
  headerColor: c.color('headerColor'),
  headerTextColor: c.color('headerTextColor'),
  textColor: c.color('textColor'),
  weekdayColor: c.color('weekdayColor'),
  weekendColor: c.color('weekendColor'),
  selectedColor: c.color('selectedColor'),
  selectedTextColor: c.color('selectedTextColor'),
  todayColor: c.color('todayColor'),
  borderColor: c.color('borderColor'),
  borderRadius: c.d('borderRadius') ?? 12,
  borderWidth: c.d('borderWidth') ?? 1,
  dayRadius: c.d('dayRadius') ?? 20,
  daySize: c.d('daySize') ?? 40,
  fontSize: c.d('fontSize') ?? 14,
  headerFontSize: c.d('headerFontSize') ?? 16,
  padding: c.d('padding') ?? 12,
  showOutsideDays: c.b('showOutsideDays') ?? true,
  highlightToday: c.b('highlightToday') ?? true,
  elevation: c.d('elevation') ?? 0,
);

class _PreviewTableSource extends DataTableSource {
  _PreviewTableSource(this.rows, this.fields);
  final List<Object?> rows;
  final List<String> fields;

  @override
  DataRow? getRow(int index) {
    if (index >= rows.length) return null;
    final r = rows[index];
    return DataRow.byIndex(
      index: index,
      cells: [for (final f in fields) DataCell(Text('${r is Map ? r[f] ?? '' : ''}'))],
    );
  }

  @override
  bool get isRowCountApproximate => false;
  @override
  int get rowCount => rows.length;
  @override
  int get selectedRowCount => 0;
}

Widget _image(_Ctx c, {required bool network}) {
  final src = c.text('#0');
  final w = c.d('width'), h = c.d('height');
  final fit = c.enumv<BoxFit>('fit');
  Widget fallback(_, _, _) => Container(
    width: w ?? 120,
    height: h ?? 90,
    color: const Color(0x1194A3B8),
    alignment: Alignment.center,
    child: const Icon(Icons.image_outlined, color: Color(0xFF94A3B8)),
  );
  if (network) {
    if (!src.startsWith('http')) return fallback(null, null, null);
    return Image.network(src, width: w, height: h, fit: fit, errorBuilder: fallback);
  }
  final root = c.s.projectRoot;
  if (root == null) return fallback(null, null, null);
  return Image.file(File(p.join(root, src)), width: w, height: h, fit: fit, errorBuilder: fallback);
}

Widget _scrollList(_Ctx c, List<Widget> items) => ListView(
  controller: c.scroll(),
  scrollDirection: c.enumv<Axis>('scrollDirection') ?? Axis.vertical,
  padding: c.edge('padding'),
  shrinkWrap: c.b('shrinkWrap') ?? false,
  physics: c.physics,
  children: items,
);

final Map<String, _Builder> _builders = {
  'Container': (c) {
    final deco = c.as<Decoration>('decoration');
    return Container(
      width: c.d('width'),
      height: c.d('height'),
      padding: c.edge('padding'),
      margin: c.edge('margin'),
      alignment: c.align('alignment'),
      color: deco == null ? c.color('color') : null,
      decoration: deco,
      clipBehavior: deco != null && c.has('clipBehavior') ? Clip.antiAlias : Clip.none,
      child: c.child(),
    );
  },
  'Padding': (c) => Padding(padding: c.edge('padding') ?? EdgeInsets.zero, child: c.child()),
  'Center': (c) =>
      Center(widthFactor: c.d('widthFactor'), heightFactor: c.d('heightFactor'), child: c.child()),
  'Align': (c) => Align(alignment: c.align('alignment') ?? Alignment.center, child: c.child()),
  'SizedBox': (c) => SizedBox(width: c.d('width'), height: c.d('height'), child: c.child()),
  'SizedBox.shrink': (c) => SizedBox.shrink(child: c.child()),
  'SizedBox.expand': (c) => SizedBox.expand(child: c.child()),
  'SizedBox.square': (c) => SizedBox.square(dimension: c.d('dimension'), child: c.child()),
  'Expanded': (c) =>
      Expanded(flex: c.i('flex') ?? 1, child: c.markInner(c.child() ?? const SizedBox.shrink())),
  'Flexible': (c) => Flexible(
    flex: c.i('flex') ?? 1,
    fit: c.enumv<FlexFit>('fit') ?? FlexFit.loose,
    child: c.markInner(c.child() ?? const SizedBox.shrink()),
  ),
  'Spacer': (c) => Expanded(flex: c.i('flex') ?? 1, child: c.markInner(const SizedBox.shrink())),
  'Positioned': (c) => Positioned(
    top: c.d('top'),
    left: c.d('left'),
    right: c.d('right'),
    bottom: c.d('bottom'),
    width: c.d('width'),
    height: c.d('height'),
    child: c.markInner(c.child() ?? const SizedBox.shrink()),
  ),
  'Positioned.fill': (c) =>
      Positioned.fill(child: c.markInner(c.child() ?? const SizedBox.shrink())),
  'Row': (c) => _flex(c, Axis.horizontal),
  'Column': (c) => _flex(c, Axis.vertical),
  'Flex': (c) => _flex(c, c.enumv<Axis>('direction') ?? Axis.horizontal),
  'Stack': (c) => _SafeStack(
    alignment: c.align('alignment') ?? AlignmentDirectional.topStart,
    fit: c.enumv<StackFit>('fit') ?? StackFit.loose,
    children: c.kids(),
  ),
  'Wrap': (c) => Wrap(
    spacing: c.d('spacing') ?? 0,
    runSpacing: c.d('runSpacing') ?? 0,
    direction: c.enumv<Axis>('direction') ?? Axis.horizontal,
    alignment: c.enumv<WrapAlignment>('alignment') ?? WrapAlignment.start,
    children: c.kids(),
  ),
  'Card': (c) => Card(
    color: c.color('color'),
    elevation: c.d('elevation'),
    margin: c.edge('margin'),
    child: c.child(),
  ),
  'Divider': (c) =>
      Divider(height: c.d('height'), thickness: c.d('thickness'), color: c.color('color')),
  'VerticalDivider': (c) =>
      VerticalDivider(width: c.d('width'), thickness: c.d('thickness'), color: c.color('color')),
  'AspectRatio': (c) => AspectRatio(aspectRatio: c.d('aspectRatio') ?? 1, child: c.child()),
  'Text': (c) => Text(
    c.text('#0'),
    style: c.style('style'),
    textAlign: c.enumv<TextAlign>('textAlign'),
    maxLines: c.i('maxLines'),
    overflow: c.enumv<TextOverflow>('overflow'),
  ),
  'SelectableText': (c) => Text(c.text('#0'), style: c.style('style')),
  'RichText': (c) {
    final span = c.n.props['text']?.value;
    return Text.rich(
      _span(span, c.s.env) ?? TextSpan(text: 'RichText'),
      textAlign: c.enumv<TextAlign>('textAlign'),
    );
  },
  'Text.rich': (c) =>
      Text.rich(_span(c.n.props['#0']?.value, c.s.env) ?? const TextSpan(text: 'Text.rich')),
  'Icon': (c) => _icon(c),
  'Image.network': (c) => _image(c, network: true),
  'Image.asset': (c) => _image(c, network: false),
  'CircleAvatar': (c) => CircleAvatar(
    radius: c.d('radius'),
    backgroundColor: c.color('backgroundColor'),
    foregroundColor: c.color('foregroundColor'),
    child: c.child(),
  ),
  'Placeholder': (c) => Placeholder(
    fallbackHeight: c.d('fallbackHeight') ?? 400,
    fallbackWidth: c.d('fallbackWidth') ?? 400,
    color: c.color('color') ?? const Color(0xFF455A64),
  ),
  'ElevatedButton': (c) => _button(c, 'elevated'),
  'ElevatedButton.icon': (c) => _button(c, 'elevated'),
  'FilledButton': (c) => _button(c, 'filled'),
  'FilledButton.icon': (c) => _button(c, 'filled'),
  'FilledButton.tonal': (c) => _button(c, 'filled'),
  'OutlinedButton': (c) => _button(c, 'outlined'),
  'OutlinedButton.icon': (c) => _button(c, 'outlined'),
  'TextButton': (c) => _button(c, 'text'),
  'TextButton.icon': (c) => _button(c, 'text'),
  'PaginatedDataTable': _dataTable,
  'AppButton': _appButton,
  'AppDataTable': _appDataTable,
  'AppCalendar': _appCalendar,
  'IconButton': (c) => IconButton(
    onPressed: c.cb('onPressed'),
    icon: c.child('icon') ?? const Icon(Icons.help_outline),
    iconSize: c.d('iconSize'),
    color: c.color('color'),
  ),
  'FloatingActionButton': (c) => FloatingActionButton(
    onPressed: c.cb('onPressed') ?? () {},
    backgroundColor: c.color('backgroundColor'),
    foregroundColor: c.color('foregroundColor'),
    child: c.child(),
  ),
  'FloatingActionButton.extended': (c) => FloatingActionButton.extended(
    onPressed: c.cb('onPressed') ?? () {},
    label: c.child('label') ?? const Text(''),
    icon: c.child('icon'),
  ),
  'TextField': (c) => _textField(c),
  'TextFormField': (c) => _textField(c),
  'Checkbox': (c) =>
      Checkbox(value: c.b('value') ?? false, onChanged: c.act1<bool?>('onChanged') ?? (_) {}),
  'Switch': (c) =>
      Switch(value: c.b('value') ?? false, onChanged: c.act1<bool>('onChanged') ?? (_) {}),
  'Slider': (c) {
    final min = c.d('min') ?? 0, max = c.d('max') ?? 1;
    return Slider(
      value: (c.d('value') ?? min).clamp(min, max),
      min: min,
      max: max,
      onChanged: c.act1<double>('onChanged') ?? (_) {},
    );
  },
  'DropdownButton': (c) {
    final first = c.n.slot('items')?.children.firstOrNull;
    final label = first?.slot('child')?.children.firstOrNull;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) c.it.build(label, c.s.child(markIds: false)) else const Text('…'),
        const Icon(Icons.arrow_drop_down),
      ],
    );
  },
  'SingleChildScrollView': (c) => SingleChildScrollView(
    controller: c.scroll(),
    scrollDirection: c.enumv<Axis>('scrollDirection') ?? Axis.vertical,
    padding: c.edge('padding'),
    physics: c.physics,
    child: c.child(),
  ),
  'ListView': (c) => _scrollList(c, c.kids()),
  'ListView.builder': (c) =>
      _scrollList(c, c.builderItems('itemBuilder', c.count('itemCount', 5).clamp(0, 12))),
  'ListView.separated': (c) {
    final items = c.builderItems('itemBuilder', c.count('itemCount', 5).clamp(0, 12));
    final sep = c.builderItems('separatorBuilder', 1);
    return _scrollList(c, [
      for (var i = 0; i < items.length; i++) ...[if (i > 0 && sep.isNotEmpty) sep.first, items[i]],
    ]);
  },
  'GridView.count': (c) => GridView.count(
    controller: c.scroll(),
    crossAxisCount: c.i('crossAxisCount') ?? 2,
    mainAxisSpacing: c.d('mainAxisSpacing') ?? 0,
    crossAxisSpacing: c.d('crossAxisSpacing') ?? 0,
    childAspectRatio: c.d('childAspectRatio') ?? 1,
    padding: c.edge('padding'),
    shrinkWrap: c.b('shrinkWrap') ?? false,
    scrollDirection: c.enumv<Axis>('scrollDirection') ?? Axis.vertical,
    physics: c.physics,
    children: c.kids(),
  ),
  'PageView': (c) {
    final k = c.kids();
    if (c.s.play != null && k.isNotEmpty) return PageView(children: k);
    return k.isEmpty ? const SizedBox.shrink() : k.first;
  },
  'ExpansionTile': (c) => ExpansionTile(
    // Open in the canvas, so its content can be seen and edited.
    key: ValueKey('${c.n.id}:${c.b('initiallyExpanded')}'),
    initiallyExpanded: c.s.play == null || (c.b('initiallyExpanded') ?? false),
    title: c.child('title') ?? const Text(''),
    subtitle: c.child('subtitle'),
    leading: c.child('leading'),
    backgroundColor: c.color('backgroundColor'),
    collapsedBackgroundColor: c.color('collapsedBackgroundColor'),
    iconColor: c.color('iconColor'),
    textColor: c.color('textColor'),
    tilePadding: c.edge('tilePadding'),
    childrenPadding: c.edge('childrenPadding'),
    children: c.kids(),
  ),
  'Transform.rotate': (c) => Transform.rotate(angle: c.d('angle') ?? 0, child: c.child()),
  'Transform.scale': (c) => Transform.scale(scale: c.d('scale') ?? 1, child: c.child()),
  'InteractiveViewer': (c) => c.child() ?? const SizedBox(),
  // Only the tab that is showing (the first one in the canvas).
  'IndexedStack': (c) {
    final kids = c.kids();
    if (kids.isEmpty) return const SizedBox();
    return kids[(c.i('index') ?? 0).clamp(0, kids.length - 1)];
  },
  // The list it wraps; the pull gesture only exists in the running app.
  'RefreshIndicator': (c) => c.child() ?? const SizedBox(),
  'MouseRegion': (c) => c.child() ?? const SizedBox(),
  'AppRatingBar': (c) => AppRatingBar(
    initialRating: c.d('initialRating') ?? 3,
    itemCount: c.i('itemCount') ?? 5,
    itemSize: c.d('itemSize') ?? 32,
    spacing: c.d('spacing') ?? 2,
    icon: c.as<IconData>('icon') ?? Icons.star_rounded,
    color: c.color('color'),
    unratedColor: c.color('unratedColor'),
    allowHalf: c.b('allowHalf') ?? false,
    readOnly: c.s.play == null || (c.b('readOnly') ?? false),
    onRated: c.act1<double>('onRated'),
  ),
  'AppCountController': (c) => AppCountController(
    initialValue: c.i('initialValue') ?? 0,
    min: c.i('min') ?? 0,
    max: c.i('max') ?? 99,
    step: c.i('step') ?? 1,
    width: c.d('width') ?? 140,
    height: c.d('height') ?? 44,
    iconSize: c.d('iconSize') ?? 22,
    fontSize: c.d('fontSize') ?? 18,
    iconColor: c.color('iconColor'),
    disabledColor: c.color('disabledColor'),
    textColor: c.color('textColor'),
    backgroundColor: c.color('backgroundColor'),
    borderColor: c.color('borderColor'),
    borderWidth: c.d('borderWidth') ?? 1,
    borderRadius: c.d('borderRadius') ?? 8,
    onCountChanged: c.act1<int>('onCountChanged'),
  ),
  'AppPinCode': (c) => IgnorePointer(
    ignoring: c.s.play == null,
    child: AppPinCode(
      length: (c.i('length') ?? 6).clamp(1, 12),
      fieldWidth: c.d('fieldWidth') ?? 44,
      fieldHeight: c.d('fieldHeight') ?? 48,
      spacing: c.d('spacing') ?? 8,
      fontSize: c.d('fontSize') ?? 20,
      borderRadius: c.d('borderRadius') ?? 8,
      borderWidth: c.d('borderWidth') ?? 1.5,
      textColor: c.color('textColor'),
      fillColor: c.color('fillColor'),
      borderColor: c.color('borderColor'),
      activeBorderColor: c.color('activeBorderColor'),
      onCompleted: c.act1<String>('onCompleted'),
    ),
  ),
  'AppChoiceChips': (c) => AppChoiceChips(
    options: _textList(c, 'options', sample: true),
    initialValues: _textList(c, 'initialValues'),
    multiSelect: c.b('multiSelect') ?? false,
    spacing: c.d('spacing') ?? 8,
    runSpacing: c.d('runSpacing') ?? 8,
    fontSize: c.d('fontSize') ?? 13,
    borderRadius: c.d('borderRadius') ?? 16,
    horizontalPadding: c.d('horizontalPadding') ?? 12,
    verticalPadding: c.d('verticalPadding') ?? 8,
    selectedColor: c.color('selectedColor'),
    unselectedColor: c.color('unselectedColor'),
    selectedTextColor: c.color('selectedTextColor'),
    textColor: c.color('textColor'),
    borderColor: c.color('borderColor'),
    onSelected: c.act1<List<String>>('onSelected'),
  ),
  'AppToggleIcon': (c) => AppToggleIcon(
    key: ValueKey('${c.n.id}:${c.b('initialValue')}'),
    initialValue: c.b('initialValue') ?? false,
    onIcon: c.as<IconData>('onIcon') ?? Icons.favorite,
    offIcon: c.as<IconData>('offIcon') ?? Icons.favorite_border,
    size: c.d('size') ?? 28,
    onColor: c.color('onColor'),
    offColor: c.color('offColor'),
    onToggled: c.act1<bool>('onToggled'),
  ),
  'AppRadioGroup': (c) => AppRadioGroup(
    options: _textList(c, 'options', sample: true),
    initialValue: c.as<String>('initialValue'),
    horizontal: c.b('horizontal') ?? false,
    spacing: c.d('spacing') ?? 8,
    radioSize: c.d('radioSize') ?? 20,
    fontSize: c.d('fontSize') ?? 14,
    activeColor: c.color('activeColor'),
    inactiveColor: c.color('inactiveColor'),
    textColor: c.color('textColor'),
    onSelected: c.act1<String>('onSelected'),
  ),
  'AppCheckboxGroup': (c) => AppCheckboxGroup(
    options: _textList(c, 'options', sample: true),
    initialValues: _textList(c, 'initialValues'),
    horizontal: c.b('horizontal') ?? false,
    spacing: c.d('spacing') ?? 4,
    fontSize: c.d('fontSize') ?? 14,
    activeColor: c.color('activeColor'),
    checkColor: c.color('checkColor'),
    borderColor: c.color('borderColor'),
    textColor: c.color('textColor'),
    onSelected: c.act1<List<String>>('onSelected'),
  ),
  'AppDropdown': (c) => IgnorePointer(
    ignoring: c.s.play == null,
    child: AppDropdown(
      options: _textList(c, 'options', sample: true),
      initialValue: c.as<String>('initialValue'),
      hintText: c.text('hintText'),
      width: c.d('width') ?? 220,
      height: c.d('height') ?? 48,
      fontSize: c.d('fontSize') ?? 14,
      borderRadius: c.d('borderRadius') ?? 8,
      borderWidth: c.d('borderWidth') ?? 1,
      horizontalPadding: c.d('horizontalPadding') ?? 12,
      fillColor: c.color('fillColor'),
      textColor: c.color('textColor'),
      hintColor: c.color('hintColor'),
      iconColor: c.color('iconColor'),
      borderColor: c.color('borderColor'),
      menuColor: c.color('menuColor'),
      onSelected: c.act1<String>('onSelected'),
    ),
  ),
  'AppCarousel': (c) => AppCarousel(
    height: c.d('height') ?? 180,
    viewportFraction: c.d('viewportFraction') ?? 1,
    itemSpacing: c.d('itemSpacing') ?? 0,
    // Never plays in the canvas: it would repaint the editor for ever.
    autoPlay: false,
    controller: c.playObject<AppCarouselController>('controller'),
    onPageSelected: c.act1<int>('onPageSelected'),
    showIndicators: c.b('showIndicators') ?? true,
    indicatorSize: c.d('indicatorSize') ?? 8,
    indicatorColor: c.color('indicatorColor'),
    activeIndicatorColor: c.color('activeIndicatorColor'),
    children: c.kids(),
  ),
  'AppTabBar': (c) => AppTabBar(
    tabs: _textList(c, 'tabs', sample: true),
    height: c.d('height'),
    scrollable: c.b('scrollable') ?? false,
    fontSize: c.d('fontSize') ?? 14,
    indicatorWeight: c.d('indicatorWeight') ?? 2,
    labelColor: c.color('labelColor'),
    unselectedLabelColor: c.color('unselectedLabelColor'),
    indicatorColor: c.color('indicatorColor'),
    backgroundColor: c.color('backgroundColor'),
    controller: c.playObject<AppTabBarController>('controller'),
    onTabSelected: c.act1<int>('onTabSelected'),
    children: c.kids(),
  ),
  'AppTimer': (c) => AppTimer(
    key: ValueKey('${c.n.id}:${c.i('initialTimeMs')}'),
    initialTimeMs: c.i('initialTimeMs') ?? 60000,
    countDown: c.b('countDown') ?? true,
    // Stopped in the canvas (it shows the initial time); it runs in the test.
    autoStart: c.s.play != null && (c.b('autoStart') ?? true),
    controller: c.playObject<AppTimerController>('controller'),
    onEnded: c.act0('onEnded'),
    showHours: c.b('showHours') ?? false,
    showMinutes: c.b('showMinutes') ?? true,
    showMilliseconds: c.b('showMilliseconds') ?? false,
    fontSize: c.d('fontSize') ?? 28,
    textColor: c.color('textColor'),
  ),
  'AppFlipCard': (c) => AppFlipCard(
    key: ValueKey('${c.n.id}:${c.b('showBack')}'),
    front: c.child('front') ?? const SizedBox(),
    back: c.child('back') ?? const SizedBox(),
    horizontal: c.b('horizontal') ?? true,
    flipOnTap: c.s.play != null && (c.b('flipOnTap') ?? true),
    onFlipped: c.act1<bool>('onFlipped'),
    showBack: c.b('showBack') ?? false,
  ),
  'AppChart': (c) {
    return AppChart(
      values: _numList(c, 'values'),
      labels: _textList(c, 'labels', sample: true),
      type: c.as<String>('type') ?? 'bar',
      width: c.d('width'),
      height: c.d('height') ?? 220,
      color: c.color('color'),
      textColor: c.color('textColor'),
      gridColor: c.color('gridColor'),
      fontSize: c.d('fontSize') ?? 11,
      barRadius: c.d('barRadius') ?? 4,
      strokeWidth: c.d('strokeWidth') ?? 3,
      showValues: c.b('showValues') ?? true,
      showGrid: c.b('showGrid') ?? true,
      fillLine: c.b('fillLine') ?? true,
      donut: c.b('donut') ?? false,
    );
  },
  'AppSignature': (c) => IgnorePointer(
    ignoring: c.s.play == null,
    child: AppSignature(
      controller: c.playObject<AppSignatureController>('controller'),
      onSigned: c.act0('onSigned'),
      width: c.d('width'),
      height: c.d('height') ?? 160,
      penColor: c.color('penColor'),
      penWidth: c.d('penWidth') ?? 3,
      backgroundColor: c.color('backgroundColor'),
      borderColor: c.color('borderColor'),
      borderWidth: c.d('borderWidth') ?? 1,
      borderRadius: c.d('borderRadius') ?? 8,
    ),
  ),
  'AppEmptyState': (c) => AppEmptyState(
    icon: c.as<IconData>('icon') ?? Icons.inbox_outlined,
    title: c.text('title'),
    message: c.text('message'),
    buttonText: c.text('buttonText'),
    iconSize: c.d('iconSize') ?? 56,
    titleSize: c.d('titleSize') ?? 17,
    messageSize: c.d('messageSize') ?? 13.5,
    spacing: c.d('spacing') ?? 8,
    padding: c.d('padding') ?? 24,
    iconColor: c.color('iconColor'),
    titleColor: c.color('titleColor'),
    messageColor: c.color('messageColor'),
    buttonColor: c.color('buttonColor'),
    buttonTextColor: c.color('buttonTextColor'),
    onPressed: c.act0('onPressed') ?? () async {},
  ),
  // Widgets that need a package in the app: a stand-in in the canvas.
  'AppWebView': (c) => _packageStandIn(c, Icons.public, c.text('url'), c.d('height') ?? 400),
  'AppVideoPlayer': (c) => AspectRatio(
    aspectRatio: 16 / 9,
    child: _packageStandIn(c, Icons.play_circle_fill, c.text('url'), null, dark: true),
  ),
  'AppQrScanner': (c) => _packageStandIn(
    c,
    Icons.qr_code_scanner,
    tr('Câmera (no aparelho)'),
    c.d('height') ?? 280,
    dark: true,
  ),
  'AppMap': (c) => _packageStandIn(
    c,
    Icons.location_pin,
    '${c.d('latitude') ?? 0}, ${c.d('longitude') ?? 0}',
    c.d('height') ?? 260,
  ),
  // Flat in the canvas (no sensor here); tilts in the app.
  'AppTilt': (c) => c.child() ?? const SizedBox(width: 80, height: 80),
  'AppPressable': (c) => AppPressable(
    scale: c.d('scale') ?? 0.95,
    durationMs: c.i('durationMs') ?? 140,
    disabled: c.b('disabled') ?? false,
    onTap: c.act0('onTap'),
    child: c.child() ?? const SizedBox(width: 80, height: 32),
  ),
  'AppSkeleton': (c) => AppSkeleton(
    width: c.d('width'),
    height: c.d('height') ?? 16,
    borderRadius: c.d('borderRadius') ?? 8,
    circle: c.b('circle') ?? false,
    // Still in the canvas.
    animate: false,
    baseColor: c.color('baseColor'),
    highlightColor: c.color('highlightColor'),
  ),
  'AppAvatar': (c) => AppAvatar(
    name: c.text('name'),
    size: c.d('size') ?? 48,
    fontSize: c.d('fontSize'),
    backgroundColor: c.color('backgroundColor'),
    textColor: c.color('textColor'),
    borderColor: c.color('borderColor'),
    borderWidth: c.d('borderWidth') ?? 0,
  ),
  'ListTile': (c) => ListTile(
    title: c.child('title'),
    subtitle: c.child('subtitle'),
    leading: c.child('leading'),
    trailing: c.child('trailing'),
    dense: c.b('dense'),
    tileColor: c.color('tileColor'),
    selected: c.b('selected') ?? false,
    onTap: c.cb('onTap'),
  ),
  'SwitchListTile': (c) => SwitchListTile(
    value: c.b('value') ?? false,
    onChanged: c.act1<bool>('onChanged') ?? (_) {},
    title: c.child('title'),
    subtitle: c.child('subtitle'),
  ),
  'CheckboxListTile': (c) => CheckboxListTile(
    value: c.b('value') ?? false,
    onChanged: c.act1<bool?>('onChanged') ?? (_) {},
    title: c.child('title'),
    subtitle: c.child('subtitle'),
  ),
  'Scaffold': (c) {
    final appBar = c.child('appBar');
    return Scaffold(
      backgroundColor: c.color('backgroundColor'),
      appBar: appBar is PreferredSizeWidget
          ? appBar
          : appBar == null
          ? null
          : PreferredSize(preferredSize: const Size.fromHeight(56), child: appBar),
      body: c.child('body'),
      floatingActionButton: c.child('floatingActionButton'),
      bottomNavigationBar: c.child('bottomNavigationBar'),
      bottomSheet: c.child('bottomSheet'),
    );
  },
  'AppBar': (c) => AppBar(
    title: c.child('title'),
    leading: c.child('leading'),
    actions: c.n.slot('actions') == null ? null : c.kids('actions'),
    backgroundColor: c.color('backgroundColor'),
    foregroundColor: c.color('foregroundColor'),
    centerTitle: c.b('centerTitle'),
    elevation: c.d('elevation'),
    automaticallyImplyLeading: false,
  ),
  'BottomNavigationBar': (c) {
    final items = <BottomNavigationBarItem>[
      for (final it in c.n.slot('items')?.children ?? const <LoomNode>[])
        if (it.type == 'BottomNavigationBarItem')
          BottomNavigationBarItem(
            icon: it.slot('icon')?.children.firstOrNull == null
                ? const Icon(Icons.circle)
                : c.it.build(it.slot('icon')!.children.first, c.s.child(markIds: false)),
            label: _Ctx(c.it, it, c.s).text('label'),
          ),
    ];
    if (items.length < 2) {
      return Container(height: 56, alignment: Alignment.center, child: Text('BottomNavigationBar'));
    }
    return BottomNavigationBar(
      items: items,
      currentIndex: (c.i('currentIndex') ?? 0).clamp(0, items.length - 1),
      backgroundColor: c.color('backgroundColor'),
      selectedItemColor: c.color('selectedItemColor'),
      type: BottomNavigationBarType.fixed,
      onTap: c.act1<int>('onTap'),
    );
  },
  'NavigationBar': (c) {
    final d = c.n.slot('destinations')?.children ?? const <LoomNode>[];
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [for (final x in d) c.it.build(x, c.s)],
    );
  },
  'NavigationDestination': (c) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      c.child('icon') ?? const Icon(Icons.circle),
      Text(c.text('label'), style: const TextStyle(fontSize: 12)),
    ],
  ),
  'Drawer': (c) => Drawer(backgroundColor: c.color('backgroundColor'), child: c.child()),
  'SafeArea': (c) => SafeArea(child: c.child() ?? const SizedBox.shrink()),
  'GestureDetector': (c) {
    final child = c.child() ?? const SizedBox.shrink();
    final tap = c.act0('onTap'), long = c.act0('onLongPress'), twice = c.act0('onDoubleTap');
    if (tap == null && long == null && twice == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      onLongPress: long,
      onDoubleTap: twice,
      child: child,
    );
  },
  'InkWell': (c) => InkWell(
    onTap: c.cb('onTap') ?? () {},
    onLongPress: c.act0('onLongPress'),
    onDoubleTap: c.act0('onDoubleTap'),
    child: c.child(),
  ),
  'Visibility': (c) =>
      (c.s.visibility[c.n.id] ??
          (_responsiveShown(c.n.props['visible']?.source ?? '', c.s) && (c.b('visible') ?? true)))
      ? (c.child() ?? const SizedBox.shrink())
      : const SizedBox.shrink(),
  'Opacity': (c) => Opacity(opacity: (c.d('opacity') ?? 1).clamp(0, 1), child: c.child()),
  'CallbackShortcuts': (c) => c.child() ?? const SizedBox.shrink(),
  'Focus': (c) => c.child() ?? const SizedBox.shrink(),
  'Shortcuts': (c) => c.child() ?? const SizedBox.shrink(),
  'Form': (c) => c.child() ?? const SizedBox.shrink(),
  'Hero': (c) => c.child() ?? const SizedBox.shrink(),
  'Tooltip': (c) => c.child() ?? const SizedBox.shrink(),
  'Builder': (c) => c.child('builder') ?? const SizedBox.shrink(),
  'LayoutBuilder': (c) => c.child('builder') ?? const SizedBox.shrink(),
  'Material': (c) => Material(
    color: c.color('color'),
    elevation: c.d('elevation') ?? 0,
    shape: c.as<ShapeBorder>('shape'),
    borderRadius: c.has('shape') ? null : c.as<BorderRadius>('borderRadius'),
    clipBehavior: c.has('clipBehavior') ? Clip.antiAlias : Clip.none,
    child: c.child(),
  ),
  'Switch.adaptive': (c) =>
      Switch(value: c.b('value') ?? false, onChanged: c.act1<bool>('onChanged') ?? (_) {}),
  'Checkbox.adaptive': (c) =>
      Checkbox(value: c.b('value') ?? false, onChanged: c.act1<bool?>('onChanged') ?? (_) {}),
  'DropdownButtonHideUnderline': (c) => c.child() ?? const SizedBox.shrink(),
  'FaIcon': (c) => _icon(c),
  'FlutterFlowIconButton': (c) {
    final size = c.d('buttonSize') ?? 40;
    final r = c.d('borderRadius') ?? size / 2;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.color('fillColor'),
        borderRadius: BorderRadius.circular(r),
        border: Border.all(
          color: c.color('borderColor') ?? Colors.transparent,
          width: c.d('borderWidth') ?? 0,
        ),
      ),
      alignment: Alignment.center,
      child: c.child('icon'),
    );
  },
  'FlutterFlowDropDown': (c) {
    final style = c.style('textStyle');
    return Container(
      width: c.d('width'),
      height: c.d('height') ?? 48,
      padding: c.edge('margin') ?? const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: c.color('fillColor'),
        borderRadius: BorderRadius.circular(c.d('borderRadius') ?? 8),
        border: Border.all(
          color: c.color('borderColor') ?? Colors.transparent,
          width: c.d('borderWidth') ?? 0,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              c.has('hintText') ? c.text('hintText') : tr('Selecione…'),
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Icon(Icons.keyboard_arrow_down_rounded, color: style?.color),
        ],
      ),
    );
  },
  'FlutterFlowDataTable': (c) =>
      _placeholderPanel(c, Icons.table_rows_outlined, tr('Tabela de dados')),
  'FlutterFlowCalendar': (c) => _placeholderPanel(c, Icons.calendar_month, tr('Calendário')),
  'TableCalendar': (c) => _placeholderPanel(c, Icons.calendar_month, tr('Calendário')),
  'FlutterFlowChoiceChips': (c) => _placeholderPanel(c, Icons.label_outline, 'Choice chips'),
  'FlutterFlowTimer': (c) => Text('00:00', style: c.style('style')),
  'FFButtonWidget': (c) {
    // FlutterFlow button: text + FFButtonOptions.
    final o = c.n.props['options']?.value;
    Object? opt(String k, [String? type]) {
      if (o is! ExprCall || !o.named.containsKey(k)) return null;
      final v = evalExpr(o.named[k], c.s.env, type: type ?? expectedTypeFor('FFButtonOptions', k));
      return v == unknown ? null : v;
    }

    double? d(String k) => opt(k) is num ? (opt(k) as num).toDouble() : null;
    final radius = opt('borderRadius');
    final side = opt('borderSide', 'BorderSide');
    final icon = c.child('icon');
    final label = Text(
      c.text('text'),
      style: opt('textStyle', 'TextStyle') as TextStyle?,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return SizedBox(
      width: d('width'),
      height: d('height') ?? 40,
      child: Material(
        color: opt('color') as Color? ?? c.s.theme.colorScheme.primary,
        elevation: d('elevation') ?? 2,
        shape: RoundedRectangleBorder(
          borderRadius: radius is BorderRadius ? radius : BorderRadius.circular(8),
          side: side is BorderSide ? side : BorderSide.none,
        ),
        child: Padding(
          padding: opt('padding') as EdgeInsetsGeometry? ?? EdgeInsets.zero,
          child: Center(
            child: icon == null
                ? label
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [icon, const SizedBox(width: 8), label],
                  ),
          ),
        ),
      ),
    );
  },
  'BackdropFilter': (c) {
    final f = c.as<ImageFilter>('filter');
    final child = c.child() ?? const SizedBox.shrink();
    return f == null ? child : BackdropFilter(filter: f, child: child);
  },
  'AnimatedContainer': (c) => _builders['Container']!(c),
  'AnimatedOpacity': (c) => Opacity(opacity: (c.d('opacity') ?? 1).clamp(0, 1), child: c.child()),
  'AnimatedAlign': (c) =>
      Align(alignment: c.align('alignment') ?? Alignment.center, child: c.child()),
  'AnimatedPadding': (c) =>
      Padding(padding: c.edge('padding') ?? EdgeInsets.zero, child: c.child()),
  // Animated widgets show how they end (their target values).
  'AnimatedScale': (c) => Transform.scale(scale: c.d('scale') ?? 1, child: c.child()),
  'AnimatedRotation': (c) =>
      Transform.rotate(angle: (c.d('turns') ?? 0) * 2 * math.pi, child: c.child()),
  'AnimatedSlide': (c) =>
      FractionalTranslation(translation: c.as<Offset>('offset') ?? Offset.zero, child: c.child()),
  'AnimatedPositioned': (c) => _builders['Positioned']!(c),
  'AnimatedSize': (c) => c.child() ?? const SizedBox.shrink(),
  'AnimatedDefaultTextStyle': (c) =>
      DefaultTextStyle.merge(style: c.style('style'), child: c.child() ?? const SizedBox.shrink()),
  'AnimatedCrossFade': (c) =>
      (c.n.props['crossFadeState']?.value.source.contains('showSecond') ?? false
          ? c.child('secondChild')
          : c.child('firstChild')) ??
      const SizedBox.shrink(),
  // Driven by a controller: drawn as they are when the animation is at rest.
  'FadeTransition': (c) => c.child() ?? const SizedBox.shrink(),
  'ScaleTransition': (c) => c.child() ?? const SizedBox.shrink(),
  'SlideTransition': (c) => c.child() ?? const SizedBox.shrink(),
  'RotationTransition': (c) => c.child() ?? const SizedBox.shrink(),
  'Transform.translate': (c) =>
      Transform.translate(offset: c.as<Offset>('offset') ?? Offset.zero, child: c.child()),
  'Transform': (c) {
    final m = c.as<Matrix4>('transform');
    final child = c.child() ?? const SizedBox.shrink();
    return m == null
        ? child
        : Transform(transform: m, alignment: c.align('alignment'), child: child);
  },
  // Its shader is code (a callback): the content without it.
  'ShaderMask': (c) => c.child() ?? const SizedBox.shrink(),
  'ClipPath': (c) => c.child() ?? const SizedBox.shrink(),
  'ColorFiltered': (c) {
    final f = c.as<ColorFilter>('colorFilter');
    final child = c.child() ?? const SizedBox.shrink();
    return f == null ? child : ColorFiltered(colorFilter: f, child: child);
  },
  'ImageFiltered': (c) {
    final f = c.as<ImageFilter>('imageFilter');
    final child = c.child() ?? const SizedBox.shrink();
    return f == null ? child : ImageFiltered(imageFilter: f, child: child);
  },
  'Offstage': (c) =>
      (c.b('offstage') ?? true) ? const SizedBox.shrink() : (c.child() ?? const SizedBox.shrink()),
  'LimitedBox': (c) => LimitedBox(
    maxWidth: c.d('maxWidth') ?? double.infinity,
    maxHeight: c.d('maxHeight') ?? double.infinity,
    child: c.child(),
  ),
  'UnconstrainedBox': (c) => c.child() ?? const SizedBox.shrink(),
  'OverflowBox': (c) => c.child() ?? const SizedBox.shrink(),
  'Baseline': (c) => c.child() ?? const SizedBox.shrink(),
  'IntrinsicHeight': (c) => IntrinsicHeight(child: c.child()),
  'IntrinsicWidth': (c) => IntrinsicWidth(child: c.child()),
  'PhysicalModel': (c) => PhysicalModel(
    color: c.color('color') ?? Colors.transparent,
    elevation: c.d('elevation') ?? 0,
    borderRadius: c.as<BorderRadius>('borderRadius'),
    shadowColor: c.color('shadowColor') ?? const Color(0xFF000000),
    child: c.child(),
  ),
  'Ink': (c) => _builders['Container']!(c),
  // Its painter is code: the content, or an empty space of its size (a
  // fill would pile up over backgrounds drawn with paint).
  'CustomPaint': (c) => c.child() ?? SizedBox.fromSize(size: c.as<Size>('size') ?? Size.zero),
  'ColoredBox': (c) => ColoredBox(color: c.color('color') ?? Colors.transparent, child: c.child()),
  'DecoratedBox': (c) => DecoratedBox(
    decoration: c.as<Decoration>('decoration') ?? const BoxDecoration(),
    child: c.child(),
  ),
  'ClipRRect': (c) => ClipRRect(
    borderRadius: c.as<BorderRadius>('borderRadius') ?? BorderRadius.zero,
    child: c.child(),
  ),
  'ClipOval': (c) => ClipOval(child: c.child()),
  'ConstrainedBox': (c) => c.child() ?? const SizedBox.shrink(),
  'FittedBox': (c) => FittedBox(fit: c.enumv<BoxFit>('fit') ?? BoxFit.contain, child: c.child()),
  'FractionallySizedBox': (c) => FractionallySizedBox(
    widthFactor: c.d('widthFactor'),
    heightFactor: c.d('heightFactor'),
    child: c.child(),
  ),
  'LinearProgressIndicator': (c) => LinearProgressIndicator(value: c.d('value') ?? 0.4),
  'CircularProgressIndicator': (c) => CircularProgressIndicator(value: c.d('value') ?? 0.7),
  'Chip': (c) => Chip(label: c.child('label') ?? const Text(''), avatar: c.child('avatar')),
  'ChoiceChip': (c) => ChoiceChip(
    label: c.child('label') ?? const Text(''),
    avatar: c.child('avatar'),
    selected: c.b('selected') ?? false,
    onSelected: (_) {},
  ),
  'FilterChip': (c) => FilterChip(
    label: c.child('label') ?? const Text(''),
    avatar: c.child('avatar'),
    selected: c.b('selected') ?? false,
    onSelected: (_) {},
  ),
  // The group only shares the selected value; the preview shows its child.
  'RadioGroup': (c) => c.child() ?? const SizedBox.shrink(),
  'RadioListTile': (c) => ListTile(
    leading: const Icon(Icons.radio_button_unchecked),
    title: c.child('title'),
    subtitle: c.child('subtitle'),
    trailing: c.child('secondary'),
  ),
  'Badge': (c) => Badge(label: c.child('label'), child: c.child()),
  'MaterialApp': (c) => c.child('home') ?? const SizedBox.shrink(),
};

InputDecoration _inputDecoration(_Ctx c) {
  final d = c.n.props['decoration']?.value;
  if (d is ExprCall) {
    String? str(String k) {
      final v = evalExpr(d.named[k], c.s.env);
      return v is String ? v : null;
    }

    return InputDecoration(
      labelText: str('labelText'),
      hintText: str('hintText'),
      helperText: str('helperText'),
      border: const OutlineInputBorder(),
    );
  }
  return const InputDecoration();
}

TextSpan? _span(LoomExpr? e, EvalEnv env) {
  if (e is! ExprCall || e.type != 'TextSpan') return null;
  final t = evalExpr(e.named['text'], env);
  final style = evalExpr(e.named['style'], env);
  final kids = e.named['children'];
  return TextSpan(
    text: t is String ? t : null,
    style: style is TextStyle ? style : null,
    children: kids is ExprList ? [for (final k in kids.elements) ?_span(k, env)] : null,
  );
}

String _interpolatedDisplay(ExprInterpolation e, EvalEnv env) {
  final v = evalExpr(e, env);
  return v is String ? v : e.display;
}

/// A Flex that tolerates `Expanded`/`Flexible` children when its main axis
/// is unbounded (e.g. a Row inside a horizontal scroll): instead of a layout
/// error that blanks the whole canvas, those children take their natural
/// size. Approximation for the preview only.
class _SafeFlex extends Flex {
  const _SafeFlex({
    required super.direction,
    super.mainAxisAlignment,
    super.mainAxisSize,
    super.crossAxisAlignment,
    super.verticalDirection,
    super.textBaseline,
    super.spacing,
    super.children,
  });

  @override
  RenderFlex createRenderObject(BuildContext context) => _RenderSafeFlex(
    direction: direction,
    mainAxisAlignment: mainAxisAlignment,
    mainAxisSize: mainAxisSize,
    crossAxisAlignment: crossAxisAlignment,
    textDirection: getEffectiveTextDirection(context),
    verticalDirection: verticalDirection,
    textBaseline: textBaseline,
    clipBehavior: clipBehavior,
    spacing: spacing,
  );
}

class _RenderSafeFlex extends RenderFlex {
  _RenderSafeFlex({
    super.direction,
    super.mainAxisAlignment,
    super.mainAxisSize,
    super.crossAxisAlignment,
    super.textDirection,
    super.verticalDirection,
    super.textBaseline,
    super.clipBehavior,
    super.spacing,
  });

  @override
  void performLayout() {
    final unbounded = direction == Axis.horizontal
        ? !constraints.hasBoundedWidth
        : !constraints.hasBoundedHeight;
    if (unbounded) {
      var child = firstChild;
      while (child != null) {
        final pd = child.parentData! as FlexParentData;
        if ((pd.flex ?? 0) > 0) pd.flex = 0;
        child = pd.nextSibling;
      }
    }
    // `stretch` on an unbounded cross axis would force infinite sizes
    // (happens once a parent's Expanded was neutralised above).
    _noStretch = direction == Axis.horizontal
        ? !constraints.hasBoundedHeight
        : !constraints.hasBoundedWidth;
    super.performLayout();
  }

  bool _noStretch = false;

  @override
  CrossAxisAlignment get crossAxisAlignment {
    final a = super.crossAxisAlignment;
    return _noStretch && a == CrossAxisAlignment.stretch ? CrossAxisAlignment.center : a;
  }
}

/// A Stack that, with `fit: StackFit.expand` and no limit on a side, lays
/// out as `loose`: expanding to an endless size froze the editor (release
/// builds skip Flutter's check that would throw instead).
class _SafeStack extends Stack {
  const _SafeStack({super.alignment, super.fit, super.children});

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderSafeStack(
    alignment: alignment,
    textDirection: textDirection ?? Directionality.maybeOf(context),
    fit: fit,
    clipBehavior: clipBehavior,
  );
}

class _RenderSafeStack extends RenderStack {
  _RenderSafeStack({super.alignment, super.textDirection, super.fit, super.clipBehavior});

  /// The limits of the layout running now (null outside a layout).
  BoxConstraints? _laying;

  @override
  StackFit get fit {
    final c = _laying;
    final f = super.fit;
    if (c == null || f != StackFit.expand) return f;
    return c.hasBoundedWidth && c.hasBoundedHeight ? f : StackFit.loose;
  }

  @override
  void performLayout() {
    _laying = constraints;
    try {
      super.performLayout();
    } finally {
      _laying = null;
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final old = _laying;
    _laying = constraints;
    try {
      return super.computeDryLayout(constraints);
    } finally {
      _laying = old;
    }
  }
}

/// Consecutive `if (...)` list elements that are runtime alternatives:
/// * complementary pairs (`if (sel) A` + `if (!sel) B`, `x == 1` + `x != 1`)
///   show the negated one ("normal" state);
/// * state machines (`if (s == 1) A`, `if (s == 2) B`...) show the first.
/// Default canvas visibility of conditional/visibility nodes (for the eye
/// icon): true = shown (for `?:` / if-else: the "then" branch).
bool defaultPreviewShown(LoomNode n) {
  if (n.type == 'Visibility') {
    final v = n.props['visible']?.value;
    return !(v is ExprLiteral && v.value == false);
  }
  if (n.kind != LoomNodeKind.conditional) return true;
  if (n.type == 'if' && n.slot('else') == null) {
    final parent = n.parent;
    final slot = parent?.slot(n.parentSlot ?? '');
    if (slot == null) return true;
    return !_hiddenAlternatives(slot.children).contains(n);
  }
  return true;
}

/// Nodes that get the eye icon in the tree.
bool hasPreviewToggle(LoomNode n) => n.kind == LoomNodeKind.conditional || n.type == 'Visibility';

Set<LoomNode> _hiddenAlternatives(List<LoomNode> nodes) {
  final hidden = <LoomNode>{};
  final conds = {for (final n in nodes) n: _ifCondition(n)};
  // 1. Complementary pairs anywhere among consecutive `if` elements.
  for (var i = 0; i < nodes.length; i++) {
    final a = conds[nodes[i]];
    if (a == null) continue;
    for (var j = i + 1; j < nodes.length && conds[nodes[j]] != null; j++) {
      final b = conds[nodes[j]]!;
      if (b.subject == a.subject && b.value == a.value && b.negated != a.negated) {
        hidden.add(a.negated ? nodes[j] : nodes[i]);
      }
    }
  }
  // 2. Runs of positive `subject == value` with different values.
  var i = 0;
  while (i < nodes.length) {
    final a = conds[nodes[i]];
    if (a == null || a.negated || a.value.isEmpty || hidden.contains(nodes[i])) {
      i++;
      continue;
    }
    var j = i + 1;
    while (j < nodes.length) {
      final b = conds[nodes[j]];
      if (b == null || b.subject != a.subject || b.negated || b.value.isEmpty) break;
      if (!hidden.contains(nodes[j])) hidden.add(nodes[j]);
      j++;
    }
    i = j;
  }
  return hidden;
}

/// Condition of an `if` element without `else`: `subject == value`,
/// `subject != value` (negated) or a boolean `subject` / `!subject`.
({String subject, String value, bool negated})? _ifCondition(LoomNode n) {
  if (n.kind != LoomNodeKind.conditional || n.type != 'if' || n.slot('else') != null) {
    return null;
  }
  String unwrap(String c) {
    var x = c;
    while (x.startsWith('(') && x.endsWith(')')) {
      x = x.substring(1, x.length - 1);
    }
    return x;
  }

  var c = unwrap((n.label ?? '').replaceAll(RegExp(r'\s+'), ''));
  var negated = false;
  if (c.startsWith('!') && !c.startsWith('!=')) {
    negated = true;
    c = unwrap(c.substring(1));
  }
  final ne = c.indexOf('!=');
  final eq = c.indexOf('==');
  if (ne > 0 && (eq < 0 || ne < eq)) {
    return (subject: c.substring(0, ne), value: c.substring(ne + 2), negated: !negated);
  }
  if (eq > 0) return (subject: c.substring(0, eq), value: c.substring(eq + 2), negated: negated);
  return (subject: c, value: '', negated: negated);
}

/// While testing: [child] answers taps with [onTap] (as it is otherwise).
Widget _tappable(Future<void> Function()? onTap, Widget child) =>
    onTap == null ? child : InkWell(onTap: onTap, child: child);

Widget _textField(_Ctx c) {
  final deco = c.as<InputDecoration>('decoration') ?? _inputDecoration(c);
  final play = c.s.play;
  final changed = c.act1<String>('onChanged');
  final submitted = c.act1<String>('onFieldSubmitted') ?? c.act1<String>('onSubmitted');
  final field = TextField(
    // Testing: what is typed stays in the page's controller, so texts and
    // actions that read it see the value.
    controller: play?.controllerOf(c.n.props['controller']?.value.source ?? ''),
    onChanged: play == null ? null : (v) => changed == null ? play.touch() : changed(v),
    onSubmitted: submitted,
    decoration: deco,
    style: c.style('style'),
    obscureText: c.b('obscureText') ?? false,
    textAlign: c.enumv<TextAlign>('textAlign') ?? TextAlign.start,
    maxLines: (c.b('obscureText') ?? false) ? 1 : (c.i('maxLines') ?? 1),
  );
  // In a Row (no width limit) a TextField can't lay out and throws on every
  // frame, freezing the editor: give it a width there instead.
  return LayoutBuilder(
    builder: (context, box) => box.maxWidth.isFinite ? field : SizedBox(width: 220, child: field),
  );
}

/// Neutral stand-in for complex runtime widgets (tables, calendars...).
Widget _placeholderPanel(_Ctx c, IconData icon, String label) {
  final color = c.s.env.flutterFlow?.colors['secondaryText'] ?? const Color(0xFF94A3B8);
  return Container(
    width: c.d('width'),
    height: c.d('height') ?? 160,
    constraints: const BoxConstraints(minWidth: 120, minHeight: 80),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.4)),
    ),
    alignment: Alignment.center,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color),
        const SizedBox(height: 6),
        Text(label, style: TextStyle(fontSize: 12, color: color)),
      ],
    ),
  );
}

/// Icon / FaIcon with Material, Font Awesome or project icon pack data.
Widget _icon(_Ctx c) {
  final v = c.v('#0');
  if (v is PackGlyph) return PackIcon(v, size: c.d('size'), color: c.color('color'));
  if (v is FaIconData) return FaIcon(v, size: c.d('size'), color: c.color('color'));
  return Icon(v is IconData ? v : Icons.help_outline, size: c.d('size'), color: c.color('color'));
}

/// Values of a class' static constants (`static const width = 330.0`) and
/// of its State's starting values (`int _level = 1`), so they resolve in
/// its build method.
Map<String, Object?> classConstants(WidgetClassInfo cls, EvalEnv env) {
  // `this`: the State's getters and methods (`_rapidLevel`, `_format(x)`).
  final out = <String, Object?>{'this': SelfRef(cls.stateClassName ?? cls.name)};
  // The State's starting values: only plain data (numbers, texts, lists…);
  // animations show finished; other controllers and objects stay unknown.
  cls.stateValues.forEach((name, src) {
    final e = parseExpression(src);
    if (e == null) return;
    final v = evalExpr(e, env.fresh(out));
    if (v is num ||
        v is String ||
        v is bool ||
        v is List ||
        v is Map ||
        v is Color ||
        v is AnimationAtEnd ||
        v is TweenAtEnd ||
        v is DataObject ||
        v is EnumValue ||
        v is RecordValue) {
      out[name] = v;
    }
  });
  cls.constants.forEach((name, src) {
    final v = evalExpr(parseExpression(src), env.fresh(out));
    if (!identical(v, unknown)) out[name] = v;
  });
  return out;
}

/// Whether the responsive part of a widget's condition (FlutterFlow's
/// `responsiveVisibility(…)`) shows it on the canvas' device width.
bool _responsiveShown(String condition, PreviewScope s) {
  if (!condition.contains('responsiveVisibility')) return true;
  return splitResponsive(condition).responsive.shownAt(s.env.screenSize.width);
}

/// The texts of a `['A', 'B']` argument (what can't be computed is skipped).
List<String> _textList(_Ctx c, String k, {bool sample = false}) {
  final v = c.v(k);
  final list = v is List
      ? [
          for (final x in v)
            if (x is String) x,
        ]
      : const <String>[];
  // A list from a variable (App State, a query…) has no items in the
  // canvas: example ones, so the colors and sizes can be seen.
  if (sample && c.s.play == null && list.isEmpty && c.isBound(k)) {
    return [
      for (var i = 1; i <= 3; i++) trf('Opção {0}', [i]),
    ];
  }
  return list;
}

/// Numbers of a chart, or example ones when they come from a variable.
List<num> _numList(_Ctx c, String k) {
  final v = c.v(k);
  final list = v is List
      ? [
          for (final x in v)
            if (x is num) x,
        ]
      : const <num>[];
  if (c.s.play == null && list.isEmpty && c.isBound(k)) return const [12, 19, 7, 15];
  return list;
}

/// What the canvas shows for a widget drawn by a package the editor doesn't
/// have (web view, video, scanner, map): its place, icon and main value.
Widget _packageStandIn(_Ctx c, IconData icon, String text, double? height, {bool dark = false}) {
  final scheme = c.s.theme.colorScheme;
  final fg = dark ? Colors.white70 : scheme.onSurfaceVariant;
  return Container(
    width: c.d('width'),
    height: height,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: dark ? const Color(0xFF16181C) : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(c.d('borderRadius') ?? 0),
    ),
    alignment: Alignment.center,
    padding: const EdgeInsets.all(12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 36, color: fg),
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: fg),
            ),
          ),
      ],
    ),
  );
}
