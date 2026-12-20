import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keeps the render boxes of every node currently painted in the canvas,
/// by node id (a template rendered several times has several boxes).
class MarkerRegistry extends ChangeNotifier {
  final _boxes = <String, Set<RenderNodeMarker>>{};

  void _add(RenderNodeMarker m) => (_boxes[m.nodeId] ??= {}).add(m);
  void _remove(RenderNodeMarker m) {
    final s = _boxes[m.nodeId];
    s?.remove(m);
    if (s != null && s.isEmpty) _boxes.remove(m.nodeId);
  }

  Iterable<RenderNodeMarker> boxesFor(String id) =>
      (_boxes[id] ?? const <RenderNodeMarker>{}).where((b) => b.attached && b.hasSize);

  /// Called after each canvas frame so overlays repaint.
  void frameChanged() => notifyListeners();
}

/// Marks the subtree of a node so the canvas can hit-test and outline it.
class NodeMarker extends SingleChildRenderObjectWidget {
  const NodeMarker({
    super.key,
    required this.nodeId,
    required this.registry,
    this.label,
    super.child,
  });

  final String nodeId;
  final MarkerRegistry registry;
  final String? label;

  @override
  RenderNodeMarker createRenderObject(BuildContext context) =>
      RenderNodeMarker(nodeId, registry, label);

  @override
  void updateRenderObject(BuildContext context, RenderNodeMarker renderObject) {
    renderObject
      ..nodeId = nodeId
      ..registry = registry
      ..label = label;
  }
}

class RenderNodeMarker extends RenderProxyBox {
  RenderNodeMarker(this._nodeId, this._registry, this.label);

  String _nodeId;
  MarkerRegistry _registry;
  String? label;

  String get nodeId => _nodeId;
  set nodeId(String v) {
    if (v == _nodeId) return;
    if (attached) _registry._remove(this);
    _nodeId = v;
    if (attached) _registry._add(this);
  }

  set registry(MarkerRegistry r) {
    if (r == _registry) return;
    if (attached) _registry._remove(this);
    _registry = r;
    if (attached) _registry._add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _registry._add(this);
  }

  @override
  void detach() {
    _registry._remove(this);
    super.detach();
  }

  /// Every marked node is hittable over its whole area so empty containers
  /// can be selected.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    hitTestChildren(result, position: position);
    result.add(BoxHitTestEntry(this, position));
    return true;
  }
}

/// A [NodeMarker] usable where a [PreferredSizeWidget] is required
/// (`Scaffold.appBar`).
class PreferredNodeMarker extends StatelessWidget implements PreferredSizeWidget {
  const PreferredNodeMarker({
    super.key,
    required this.nodeId,
    required this.registry,
    required this.child,
  });

  final String nodeId;
  final MarkerRegistry registry;
  final PreferredSizeWidget child;

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) =>
      NodeMarker(nodeId: nodeId, registry: registry, child: child);
}

/// Deepest marked node at [globalPosition] inside [root].
RenderNodeMarker? hitMarker(RenderBox root, Offset globalPosition) {
  final result = BoxHitTestResult();
  root.hitTest(result, position: root.globalToLocal(globalPosition));
  for (final e in result.path) {
    final t = e.target;
    if (t is RenderNodeMarker) return t;
  }
  return null;
}

/// All marked nodes at [globalPosition], deepest first.
List<RenderNodeMarker> hitMarkers(RenderBox root, Offset globalPosition) {
  final result = BoxHitTestResult();
  root.hitTest(result, position: root.globalToLocal(globalPosition));
  return [
    for (final e in result.path)
      if (e.target is RenderNodeMarker) e.target as RenderNodeMarker,
  ];
}
