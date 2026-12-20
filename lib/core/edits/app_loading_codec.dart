// The loading indicator of Flutteryx apps (lib/widgets/app_loading_indicator.dart,
// plain Flutter) and of FlutterFlow projects (flutter_spinkit, as FlutterFlow
// writes it in every "loading" builder). Pure Dart.

const appLoadingFile = 'lib/widgets/app_loading_indicator.dart';

/// Kinds offered (Flutteryx names) and their label key.
const loadingTypes = <String, String>{
  'circular': 'Circular',
  'linear': 'Linear',
  'ring': 'Anel',
  'threeBounce': 'Três pontos',
  'pulse': 'Pulso',
  'doubleBounce': 'Pulso duplo',
  'foldingCube': 'Cubo dobrável',
  'wave': 'Ondas',
  'fadingCircle': 'Círculo de pontos',
};

/// FlutterFlow (flutter_spinkit) widget of each kind.
const ffLoadingWidgets = <String, String>{
  'circular': 'CircularProgressIndicator',
  'linear': 'LinearProgressIndicator',
  'ring': 'SpinKitRing',
  'threeBounce': 'SpinKitThreeBounce',
  'pulse': 'SpinKitPulse',
  'doubleBounce': 'SpinKitDoubleBounce',
  'foldingCube': 'SpinKitFoldingCube',
  'wave': 'SpinKitWave',
  'fadingCircle': 'SpinKitFadingCircle',
};

/// The indicator's settings.
class LoadingSettings {
  const LoadingSettings({this.type = 'circular', this.size = 50, this.color});
  final String type;
  final double size;

  /// Plain apps: ARGB (null = the theme's primary). FlutterFlow: the color
  /// expression (`FlutterFlowTheme.of(context).alternate`) in [colorCode].
  final int? color;

  LoadingSettings copyWith({String? type, double? size, int? color, bool clearColor = false}) =>
      LoadingSettings(
        type: type ?? this.type,
        size: size ?? this.size,
        color: clearColor ? null : (color ?? this.color),
      );
}

/// Settings written in the helper's constants.
LoadingSettings loadingSettingsOf(String helperSource) {
  final type = RegExp(r"const appLoadingType = '(\w+)';").firstMatch(helperSource)?[1];
  final size = RegExp(r'const appLoadingSize = ([\d.]+);').firstMatch(helperSource)?[1];
  final color = RegExp(r'const int\? appLoadingColor = (0x[0-9A-Fa-f]+|null);')
      .firstMatch(helperSource)?[1];
  return LoadingSettings(
    type: type ?? 'circular',
    size: double.tryParse(size ?? '') ?? 50,
    color: color == null || color == 'null' ? null : int.tryParse(color.substring(2), radix: 16),
  );
}

String _num(double v) => v == v.roundToDouble() ? '${v.toInt()}.0' : '$v';

/// [helperSource] with [s] in its constants.
String setLoadingSettings(String helperSource, LoadingSettings s) => helperSource
    .replaceFirst(RegExp(r"const appLoadingType = '\w+';"), "const appLoadingType = '${s.type}';")
    .replaceFirst(
      RegExp(r'const appLoadingSize = [\d.]+;'),
      'const appLoadingSize = ${_num(s.size)};',
    )
    .replaceFirst(
      RegExp(r'const int\? appLoadingColor = (0x[0-9A-Fa-f]+|null);'),
      'const int? appLoadingColor = '
      '${s.color == null ? 'null' : '0x${s.color!.toRadixString(16).padLeft(8, '0').toUpperCase()}'};',
    );

/// Code of the indicator where something loads: the app's
/// `AppLoadingIndicator()`, or FlutterFlow's spinner of [ffType].
String loadingIndicatorCode({
  required bool ff,
  String ffType = 'foldingCube',
  String? ffColor,
  double size = 50,
}) {
  if (!ff) return 'const AppLoadingIndicator()';
  final w = ffLoadingWidgets[ffType] ?? 'SpinKitFoldingCube';
  final color = ffColor ?? 'FlutterFlowTheme.of(context).primary';
  if (w == 'CircularProgressIndicator' || w == 'LinearProgressIndicator') {
    return 'SizedBox(width: ${_num(size)}, height: ${_num(size)}, child: $w(color: $color))';
  }
  return 'SizedBox(width: ${_num(size)}, height: ${_num(size)}, '
      'child: $w(color: $color, size: ${_num(size)}))';
}

/// FlutterFlow: the spinner the project uses now (the first one written in
/// a loading builder) as (kind, color code, size).
({String type, String color, double size})? ffLoadingOf(String source) {
  final m = RegExp(r'(SpinKit\w+)\(\s*color:\s*([^,]+?),\s*size:\s*([\d.]+),?\s*\)')
      .firstMatch(source);
  if (m == null) return null;
  final type = ffLoadingWidgets.entries.where((e) => e.value == m[1]).firstOrNull?.key;
  return (type: type ?? 'foldingCube', color: m[2]!.trim(), size: double.tryParse(m[3]!) ?? 50);
}

/// FlutterFlow: every spinner of [source] (and the 50×50 box around it)
/// switched to [type] / [color] / [size]. Returns the source unchanged when
/// it has none.
String ffApplyLoading(String source, String type, String color, double size) {
  final w = ffLoadingWidgets[type] ?? 'SpinKitFoldingCube';
  final spinner = w == 'CircularProgressIndicator' || w == 'LinearProgressIndicator'
      ? '$w(color: $color)'
      : '$w(color: $color, size: ${_num(size)})';
  return source.replaceAllMapped(
    RegExp(
      r'width:\s*[\d.]+,\s*height:\s*[\d.]+,\s*child:\s*SpinKit\w+\(\s*color:\s*[^,]+?,\s*size:\s*[\d.]+,?\s*\)',
    ),
    (_) => 'width: ${_num(size)}, height: ${_num(size)}, child: $spinner',
  );
}

/// The helper written into the app (same code as the preview's copy).
const appLoadingSource = r'''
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
''';
