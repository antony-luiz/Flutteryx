import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Clears an [AppSignature] and gives its drawing as a PNG, from actions.
class AppSignatureController extends ChangeNotifier {
  final List<List<Offset>> _strokes = [];
  Size _size = Size.zero;
  Color _penColor = Colors.black;
  double _penWidth = 3;

  /// Nothing was drawn yet.
  bool get isEmpty => _strokes.every((s) => s.isEmpty);

  void clear() {
    _strokes.clear();
    notifyListeners();
  }

  /// The drawing as PNG bytes (null while it is empty), to upload or save.
  Future<Uint8List?> toPngBytes() async {
    if (isEmpty || _size.isEmpty) return null;
    final recorder = ui.PictureRecorder();
    _paint(Canvas(recorder), _strokes, _penColor, _penWidth);
    final image = await recorder.endRecording().toImage(_size.width.ceil(), _size.height.ceil());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }
}

void _paint(Canvas canvas, List<List<Offset>> strokes, Color color, double width) {
  final pen = Paint()
    ..color = color
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  for (final s in strokes) {
    if (s.length == 1) {
      canvas.drawCircle(s.first, width / 2, Paint()..color = color);
      continue;
    }
    final path = Path()..moveTo(s.first.dx, s.first.dy);
    for (final p in s.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, pen);
  }
}

/// An area to sign with the finger or the mouse (written by Flutteryx; edit
/// it in the Flutteryx panel).
class AppSignature extends StatefulWidget {
  const AppSignature({
    super.key,
    this.controller,
    this.width,
    this.height = 160,
    this.penColor,
    this.penWidth = 3,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 1,
    this.borderRadius = 8,
    this.onChanged,
    this.onSigned,
  });

  final AppSignatureController? controller;
  final double? width;
  final double height;
  final Color? penColor;
  final double penWidth;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderWidth;
  final double borderRadius;

  /// Keeps "something was drawn" in the page (widget state).
  final ValueChanged<bool>? onChanged;

  /// Actions to run each time a stroke ends.
  final Future<void> Function()? onSigned;

  @override
  State<AppSignature> createState() => _AppSignatureState();
}

class _AppSignatureState extends State<AppSignature> {
  late final AppSignatureController _own = AppSignatureController();

  AppSignatureController get _controller => widget.controller ?? _own;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_redraw);
  }

  @override
  void didUpdateWidget(AppSignature old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _own).removeListener(_redraw);
      _controller.addListener(_redraw);
    }
  }

  void _redraw() {
    if (!mounted) return;
    setState(() {});
    if (_controller.isEmpty) widget.onChanged?.call(false);
  }

  @override
  void dispose() {
    _controller.removeListener(_redraw);
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pen = widget.penColor ?? theme.colorScheme.onSurface;
    _controller
      .._penColor = pen
      .._penWidth = widget.penWidth;
    return Container(
      width: widget.width,
      height: widget.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: widget.backgroundColor ?? theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: widget.borderWidth <= 0
            ? null
            : Border.all(
                color: widget.borderColor ?? theme.dividerColor,
                width: widget.borderWidth,
              ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          _controller._size = box.biggest;
          return GestureDetector(
            onPanStart: (d) => setState(() => _controller._strokes.add([d.localPosition])),
            onPanUpdate: (d) => setState(() => _controller._strokes.last.add(d.localPosition)),
            onPanEnd: (_) {
              widget.onChanged?.call(true);
              widget.onSigned?.call();
            },
            child: CustomPaint(
              size: Size.infinite,
              painter: _SignaturePainter(_controller._strokes, pen, widget.penWidth),
            ),
          );
        },
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes, this.color, this.width);
  final List<List<Offset>> strokes;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) => _paint(canvas, strokes, color, width);

  @override
  bool shouldRepaint(_SignaturePainter old) => true;
}
