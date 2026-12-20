import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Gives a list, page view or field the limit its place in the page doesn't
/// (a ListView straight in a Row has no width): without Flutter's checks
/// the canvas would lay out an endless size and stop responding. The widget
/// shows in a fixed size with a red outline; the problem is listed in
/// "Erros" (see `unboundedLayouts`).
class UnboundedGuard extends SingleChildRenderObjectWidget {
  const UnboundedGuard({super.key, required this.width, required this.height, super.child});

  /// Size used where the side has no limit (null: that side is fine).
  final double? width;
  final double? height;

  @override
  RenderUnboundedGuard createRenderObject(BuildContext context) =>
      RenderUnboundedGuard(width, height);

  @override
  void updateRenderObject(BuildContext context, RenderUnboundedGuard renderObject) {
    renderObject
      ..fallbackWidth = width
      ..fallbackHeight = height;
  }
}

class RenderUnboundedGuard extends RenderProxyBox {
  RenderUnboundedGuard(this._w, this._h);

  double? _w, _h;
  set fallbackWidth(double? v) {
    if (v == _w) return;
    _w = v;
    markNeedsLayout();
  }

  set fallbackHeight(double? v) {
    if (v == _h) return;
    _h = v;
    markNeedsLayout();
  }

  bool _clamped = false;

  BoxConstraints _limit(BoxConstraints c) {
    final w = !c.hasBoundedWidth && _w != null;
    final h = !c.hasBoundedHeight && _h != null;
    _clamped = w || h;
    if (!_clamped) return c;
    return BoxConstraints(
      minWidth: w ? 0 : c.minWidth,
      maxWidth: w ? _w! : c.maxWidth,
      minHeight: h ? 0 : c.minHeight,
      maxHeight: h ? _h! : c.maxHeight,
    );
  }

  @override
  void performLayout() {
    final c = _limit(constraints);
    if (child == null) {
      size = constraints.constrain(Size(_w ?? 0, _h ?? 0));
      return;
    }
    child!.layout(c, parentUsesSize: true);
    size = constraints.constrain(child!.size);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final c = _limit(constraints);
    return constraints.constrain(child?.getDryLayout(c) ?? Size.zero);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (!_clamped) return;
    context.canvas.drawRect(
      (offset & size).deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFFE5484D),
    );
  }
}
