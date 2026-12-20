import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';

/// Size of a balloon, kept while the app runs (each balloon has its own).
class BalloonSize extends ChangeNotifier {
  BalloonSize(this.width, this.height, {this.minWidth = 380, this.minHeight = 220});
  double width;
  double height;
  final double minWidth;
  final double minHeight;

  /// The corner handle (bottom left): the balloon grows left and down.
  void resize(Offset delta) {
    width = (width - delta.dx).clamp(minWidth, 1600).toDouble();
    height = (height + delta.dy).clamp(minHeight, 1200).toDouble();
    notifyListeners();
  }
}

/// Where [key]'s widget is on screen (a fallback near the top right).
Rect anchorRectOf(BuildContext context, GlobalKey key) {
  final box = key.currentContext?.findRenderObject() as RenderBox?;
  if (box != null && box.hasSize && box.attached) return box.localToGlobal(Offset.zero) & box.size;
  final size = MediaQuery.sizeOf(context);
  return Rect.fromLTWH(size.width - 160, 8, 32, 32);
}

/// Opens [child] in a balloon under the widget of [anchor] (its right edge
/// lined up with it, a notch pointing at it), resizable from the
/// bottom-left corner; a click outside closes it. [onOpen] gets the
/// balloon's context (to close it from code).
Future<void> showAnchoredBalloon(
  BuildContext context, {
  required GlobalKey anchor,
  required BalloonSize size,
  required Widget child,
  ValueChanged<BuildContext>? onOpen,
  Key? resizeKey,
}) {
  final rect = anchorRectOf(context, anchor);
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black12,
    barrierLabel: tr('Fechar'),
    builder: (ctx) {
      onOpen?.call(ctx);
      return AnchoredBalloon(anchor: rect, size: size, resizeKey: resizeKey, child: child);
    },
  );
}

/// The balloon frame: notch, border, shadow and the resize corner.
class AnchoredBalloon extends StatelessWidget {
  const AnchoredBalloon({
    super.key,
    required this.anchor,
    required this.size,
    required this.child,
    this.resizeKey,
  });
  final Rect anchor;
  final BalloonSize size;
  final Widget child;
  final Key? resizeKey;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return ListenableBuilder(
      listenable: size,
      builder: (context, _) {
        final screen = MediaQuery.sizeOf(context);
        final maxW = (screen.width - 24).clamp(size.minWidth, 4000).toDouble();
        final maxH = (screen.height - anchor.bottom - 24).clamp(size.minHeight, 4000).toDouble();
        final w = size.width.clamp(size.minWidth, maxW).toDouble();
        final h = size.height.clamp(size.minHeight, maxH).toDouble();
        final right = (screen.width - anchor.right)
            .clamp(12, (screen.width - w - 12).clamp(12, 4000))
            .toDouble();
        // The notch points at the middle of the anchor.
        final notch = (screen.width - right - anchor.center.dx - 7).clamp(12, w - 26).toDouble();
        return Stack(
          children: [
            Positioned(
              top: anchor.bottom + 2,
              right: right,
              width: w,
              height: h + 8,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.only(right: notch),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: CustomPaint(
                        size: const Size(14, 8),
                        painter: _NotchPainter(fill: c.surface, border: c.borderStrong),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Material(
                      color: c.surface,
                      elevation: 12,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: c.borderStrong),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: [
                          Positioned.fill(child: child),
                          Positioned(
                            left: 0,
                            bottom: 0,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.resizeUpRightDownLeft,
                              child: GestureDetector(
                                key: resizeKey,
                                behavior: HitTestBehavior.opaque,
                                onPanUpdate: (d) => size.resize(d.delta),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CustomPaint(painter: _GripPainter(c.textDim)),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NotchPainter extends CustomPainter {
  _NotchPainter({required this.fill, required this.border});
  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    Path tri() => Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height);
    canvas.drawPath(tri()..close(), Paint()..color = fill);
    canvas.drawPath(
      tri(),
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_NotchPainter old) => old.fill != fill || old.border != border;
}

class _GripPainter extends CustomPainter {
  _GripPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    for (final d in [5.0, 9.0, 13.0]) {
      canvas.drawLine(Offset(3, size.height - d), Offset(d, size.height - 3), p);
    }
  }

  @override
  bool shouldRepaint(_GripPainter old) => old.color != color;
}
