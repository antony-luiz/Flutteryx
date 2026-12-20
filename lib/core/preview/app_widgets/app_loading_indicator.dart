import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Kind of the app's loading indicator (Configurações do app ›
/// Indicador de carregamento in Flutteryx).
const appLoadingType = 'circular';

/// Size (diameter) of the indicator.
const appLoadingSize = 50.0;

/// ARGB color of the indicator; null uses the theme's primary color.
const int? appLoadingColor = null;

/// What the app shows while something loads (written by Flutteryx; change
/// it in Configurações do app › Indicador de carregamento). Plain Flutter:
/// circular, linear, threeBounce, pulse, foldingCube, wave, fadingCircle,
/// doubleBounce, ring.
class AppLoadingIndicator extends StatefulWidget {
  const AppLoadingIndicator({super.key, this.type, this.size, this.color});

  final String? type;
  final double? size;
  final Color? color;

  @override
  State<AppLoadingIndicator> createState() => _AppLoadingIndicatorState();
}

class _AppLoadingIndicatorState extends State<AppLoadingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type ?? appLoadingType;
    final size = widget.size ?? appLoadingSize;
    final color =
        widget.color ??
        (appLoadingColor == null
            ? Theme.of(context).colorScheme.primary
            : Color(appLoadingColor ?? 0));
    if (type == 'circular') {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: SizedBox(
            width: size * 0.7,
            height: size * 0.7,
            child: CircularProgressIndicator(color: color, strokeWidth: size / 14),
          ),
        ),
      );
    }
    if (type == 'linear') {
      return SizedBox(
        width: size * 3,
        child: LinearProgressIndicator(color: color, minHeight: size / 12),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(painter: _LoadingPainter(type, _c.value, color)),
      ),
    );
  }
}

class _LoadingPainter extends CustomPainter {
  _LoadingPainter(this.type, this.t, this.color);

  final String type;
  final double t;
  final Color color;

  /// 0 → 1 → 0 over the cycle, starting at [delay] (0..1).
  double _wave(double delay) {
    final x = (t - delay) % 1.0;
    return math.sin(x * math.pi).clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = size.center(Offset.zero);
    final paint = Paint()..color = color;
    switch (type) {
      case 'threeBounce':
        final r = s / 7;
        for (var i = 0; i < 3; i++) {
          final k = _wave(i * 0.16);
          canvas.drawCircle(
            Offset(center.dx + (i - 1) * r * 2.6, center.dy),
            r * (0.4 + 0.6 * k),
            paint,
          );
        }
      case 'pulse':
        canvas.drawCircle(center, s / 2 * t, paint..color = color.withValues(alpha: 1 - t));
      case 'doubleBounce':
        final k = _wave(0);
        canvas.drawCircle(center, s / 2 * k, paint..color = color.withValues(alpha: 0.6));
        canvas.drawCircle(center, s / 2 * (1 - k), Paint()..color = color.withValues(alpha: 0.6));
      case 'foldingCube':
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(math.pi / 4);
        final half = s / 2 * 0.72;
        for (var i = 0; i < 4; i++) {
          final k = _wave(i * 0.12);
          canvas.save();
          canvas.rotate(i * math.pi / 2);
          final rect = Rect.fromLTWH(-half, -half, half, half);
          canvas.drawRect(rect.deflate(1), Paint()..color = color.withValues(alpha: 0.3 + 0.7 * k));
          canvas.restore();
        }
        canvas.restore();
      case 'wave':
        final w = s / 9;
        for (var i = 0; i < 5; i++) {
          final k = _wave(i * 0.1);
          final h = s * (0.35 + 0.65 * k);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(center.dx + (i - 2) * w * 1.7, center.dy),
                width: w,
                height: h,
              ),
              Radius.circular(w / 2),
            ),
            paint,
          );
        }
      case 'fadingCircle':
        final r = s / 2 * 0.8;
        for (var i = 0; i < 12; i++) {
          final a = i * math.pi / 6;
          final k = ((t * 12 - i) % 12) / 12;
          canvas.drawCircle(
            center + Offset(math.cos(a), math.sin(a)) * r,
            s / 14,
            Paint()..color = color.withValues(alpha: 1 - k),
          );
        }
      case 'ring':
      default:
        final stroke = s / 10;
        final rect = Rect.fromCircle(center: center, radius: s / 2 - stroke);
        canvas.drawArc(
          rect,
          t * 2 * math.pi,
          math.pi * 1.2,
          false,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _LoadingPainter old) =>
      old.t != t || old.type != type || old.color != color;
}
