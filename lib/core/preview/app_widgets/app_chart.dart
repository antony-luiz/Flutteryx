import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A bar, line or pie chart drawn with plain Flutter (written by Flutteryx;
/// edit it in the Flutteryx panel). [values] are the numbers and [labels]
/// their names, in the same order.
class AppChart extends StatelessWidget {
  const AppChart({
    super.key,
    required this.values,
    this.labels = const [],
    this.type = 'bar',
    this.width,
    this.height = 220,
    this.color,
    this.colors = const [],
    this.textColor,
    this.gridColor,
    this.fontSize = 11,
    this.barRadius = 4,
    this.strokeWidth = 3,
    this.showValues = true,
    this.showGrid = true,
    this.fillLine = true,
    this.donut = false,
  });

  final List<num> values;
  final List<String> labels;

  /// `bar`, `line` or `pie`.
  final String type;
  final double? width;
  final double height;

  /// Color of the bars / the line.
  final Color? color;

  /// Colors of the pie slices (and of each bar, when given).
  final List<Color> colors;
  final Color? textColor;
  final Color? gridColor;
  final double fontSize;
  final double barRadius;
  final double strokeWidth;

  /// Numbers written on the bars, points or slices.
  final bool showValues;
  final bool showGrid;

  /// Line chart: the area under the line is tinted.
  final bool fillLine;

  /// Pie chart with a hole in the middle.
  final bool donut;

  static const _palette = [
    Color(0xFF3B82F6),
    Color(0xFF22C55E),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFF8B5CF6),
    Color(0xFF06B6D4),
    Color(0xFFEC4899),
    Color(0xFF84CC16),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        size: Size.infinite,
        painter: _ChartPainter(
          values: [for (final v in values) v.toDouble()],
          labels: labels,
          type: type,
          color: color ?? scheme.primary,
          colors: colors.isEmpty ? _palette : colors,
          eachBarColored: colors.isNotEmpty,
          textColor: textColor ?? scheme.onSurfaceVariant,
          gridColor: gridColor ?? scheme.outlineVariant,
          fontSize: fontSize,
          barRadius: barRadius,
          strokeWidth: strokeWidth,
          showValues: showValues,
          showGrid: showGrid,
          fillLine: fillLine,
          donut: donut,
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.values,
    required this.labels,
    required this.type,
    required this.color,
    required this.colors,
    required this.eachBarColored,
    required this.textColor,
    required this.gridColor,
    required this.fontSize,
    required this.barRadius,
    required this.strokeWidth,
    required this.showValues,
    required this.showGrid,
    required this.fillLine,
    required this.donut,
  });

  final List<double> values;
  final List<String> labels;
  final String type;
  final Color color;
  final List<Color> colors;
  final bool eachBarColored;
  final Color textColor;
  final Color gridColor;
  final double fontSize;
  final double barRadius;
  final double strokeWidth;
  final bool showValues;
  final bool showGrid;
  final bool fillLine;
  final bool donut;

  String _number(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  TextPainter _text(String s, {Color? c, double? maxWidth}) => TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontSize: fontSize, color: c ?? textColor),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth ?? double.infinity);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.isEmpty) return;
    type == 'pie' ? _pie(canvas, size) : _axes(canvas, size);
  }

  void _pie(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (a, b) => a + (b > 0 ? b : 0));
    if (total <= 0) return;
    final hasLabels = labels.isNotEmpty;
    final legendWidth = hasLabels ? math.min(size.width * 0.42, 150.0) : 0.0;
    final area = Size(size.width - legendWidth, size.height);
    final radius = math.min(area.width, area.height) / 2 - 4;
    final center = Offset(area.width / 2, area.height / 2);
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final sweep = values[i] / total * 2 * math.pi;
      final paint = Paint()..color = colors[i % colors.length];
      if (donut) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.42;
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius * 0.79),
          start,
          sweep,
          false,
          paint,
        );
      } else {
        canvas.drawArc(Rect.fromCircle(center: center, radius: radius), start, sweep, true, paint);
      }
      if (showValues && sweep > 0.35) {
        final mid = start + sweep / 2;
        final at = center + Offset(math.cos(mid), math.sin(mid)) * radius * (donut ? 0.79 : 0.62);
        final t = _text('${(values[i] / total * 100).round()}%', c: Colors.white);
        t.paint(canvas, at - Offset(t.width / 2, t.height / 2));
      }
      start += sweep;
    }
    // Legend on the right.
    final rowHeight = fontSize + 8;
    var y = math.max(0.0, (size.height - rowHeight * math.min(labels.length, values.length)) / 2);
    for (var i = 0; i < math.min(labels.length, values.length); i++) {
      final x = area.width + 6;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y + 2, fontSize, fontSize),
          const Radius.circular(3),
        ),
        Paint()..color = colors[i % colors.length],
      );
      _text(
        labels[i],
        maxWidth: legendWidth - fontSize - 14,
      ).paint(canvas, Offset(x + fontSize + 6, y));
      y += rowHeight;
    }
  }

  void _axes(Canvas canvas, Size size) {
    final maxValue = math.max(values.reduce(math.max), 0.0);
    final minValue = math.min(values.reduce(math.min), 0.0);
    final span = (maxValue - minValue) == 0 ? 1.0 : maxValue - minValue;
    final bottom = labels.isEmpty ? 4.0 : fontSize + 8;
    final top = showValues ? fontSize + 6 : 4.0;
    final chart = Rect.fromLTRB(0, top, size.width, size.height - bottom);
    double y(double v) => chart.bottom - (v - minValue) / span * chart.height;

    if (showGrid) {
      final grid = Paint()
        ..color = gridColor
        ..strokeWidth = 1;
      for (var i = 0; i <= 4; i++) {
        final gy = chart.top + chart.height * i / 4;
        canvas.drawLine(Offset(chart.left, gy), Offset(chart.right, gy), grid);
      }
    }
    final n = values.length;
    final slot = chart.width / n;
    void label(int i) {
      if (i >= labels.length) return;
      final t = _text(labels[i], maxWidth: slot - 2);
      t.paint(canvas, Offset(slot * i + (slot - t.width) / 2, chart.bottom + 4));
    }

    if (type == 'line') {
      final points = [for (var i = 0; i < n; i++) Offset(slot * i + slot / 2, y(values[i]))];
      final line = Path()..moveTo(points.first.dx, points.first.dy);
      for (final p in points.skip(1)) {
        line.lineTo(p.dx, p.dy);
      }
      if (fillLine && n > 1) {
        final area = Path.from(line)
          ..lineTo(points.last.dx, chart.bottom)
          ..lineTo(points.first.dx, chart.bottom)
          ..close();
        canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.15));
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      for (var i = 0; i < n; i++) {
        canvas.drawCircle(points[i], strokeWidth + 1, Paint()..color = color);
        if (showValues) {
          final t = _text(_number(values[i]));
          t.paint(canvas, points[i] - Offset(t.width / 2, t.height + strokeWidth + 3));
        }
        label(i);
      }
      return;
    }
    final barWidth = slot * 0.62;
    for (var i = 0; i < n; i++) {
      final left = slot * i + (slot - barWidth) / 2;
      final zero = y(0);
      final vy = y(values[i]);
      final rect = Rect.fromLTRB(left, math.min(vy, zero), left + barWidth, math.max(vy, zero));
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          rect,
          topLeft: Radius.circular(barRadius),
          topRight: Radius.circular(barRadius),
        ),
        Paint()..color = eachBarColored ? colors[i % colors.length] : color,
      );
      if (showValues) {
        final t = _text(_number(values[i]));
        t.paint(canvas, Offset(left + (barWidth - t.width) / 2, rect.top - t.height - 2));
      }
      label(i);
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.values.toString() != values.toString() ||
      old.labels.toString() != labels.toString() ||
      old.type != type ||
      old.color != color ||
      old.colors != colors ||
      old.textColor != textColor ||
      old.gridColor != gridColor ||
      old.fontSize != fontSize ||
      old.barRadius != barRadius ||
      old.strokeWidth != strokeWidth ||
      old.showValues != showValues ||
      old.showGrid != showGrid ||
      old.fillLine != fillLine ||
      old.donut != donut;
}
