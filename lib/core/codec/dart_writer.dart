import 'package:flutter/material.dart';

import 'material_names.dart';

/// Writes Dart source for values edited in the properties panel.
abstract final class DartWriter {
  /// A single-quoted Dart string literal.
  static String string(String value) {
    final b = StringBuffer("'");
    for (final r in value.runes) {
      switch (r) {
        case 0x5C: // \
          b.write(r'\\');
        case 0x27: // '
          b.write(r"\'");
        case 0x24: // $
          b.write(r'\$');
        case 0x0A:
          b.write(r'\n');
        case 0x0D:
          b.write(r'\r');
        case 0x09:
          b.write(r'\t');
        default:
          b.writeCharCode(r);
      }
    }
    b.write("'");
    return b.toString();
  }

  /// `16` instead of `16.0`, `0.5`, `double.infinity`.
  static String number(num value) {
    if (value is double) {
      if (value.isInfinite) return 'double.infinity';
      if (value == value.roundToDouble() && value.abs() < 1e15) {
        return value.toInt().toString();
      }
      var s = value.toStringAsFixed(3);
      s = s.replaceFirst(RegExp(r'0+$'), '');
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
      return s;
    }
    return value.toString();
  }

  static String color(Color c) {
    final named = materialColorName(c);
    if (named != null) return named;
    return 'Color(0x${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()})';
  }

  static String edgeInsets(EdgeInsets e) {
    final l = e.left, t = e.top, r = e.right, b = e.bottom;
    if (l == 0 && t == 0 && r == 0 && b == 0) return 'EdgeInsets.zero';
    if (l == t && t == r && r == b) return 'EdgeInsets.all(${number(l)})';
    if (l == r && t == b) {
      final parts = [if (l != 0) 'horizontal: ${number(l)}', if (t != 0) 'vertical: ${number(t)}'];
      return 'EdgeInsets.symmetric(${parts.join(', ')})';
    }
    final parts = [
      if (l != 0) 'left: ${number(l)}',
      if (t != 0) 'top: ${number(t)}',
      if (r != 0) 'right: ${number(r)}',
      if (b != 0) 'bottom: ${number(b)}',
    ];
    return 'EdgeInsets.only(${parts.join(', ')})';
  }

  /// Uses the const-friendly forms (`BorderRadius.all(Radius.circular(r))`).
  static String borderRadius(BorderRadius br) {
    final tl = br.topLeft.x, tr = br.topRight.x;
    final bl = br.bottomLeft.x, brr = br.bottomRight.x;
    if (tl == tr && tr == bl && bl == brr) {
      if (tl == 0) return 'BorderRadius.zero';
      return 'BorderRadius.all(Radius.circular(${number(tl)}))';
    }
    String r(double v) => 'Radius.circular(${number(v)})';
    final parts = [
      if (tl != 0) 'topLeft: ${r(tl)}',
      if (tr != 0) 'topRight: ${r(tr)}',
      if (bl != 0) 'bottomLeft: ${r(bl)}',
      if (brr != 0) 'bottomRight: ${r(brr)}',
    ];
    return 'BorderRadius.only(${parts.join(', ')})';
  }

  static const _alignNames = {
    'topLeft': Alignment.topLeft,
    'topCenter': Alignment.topCenter,
    'topRight': Alignment.topRight,
    'centerLeft': Alignment.centerLeft,
    'center': Alignment.center,
    'centerRight': Alignment.centerRight,
    'bottomLeft': Alignment.bottomLeft,
    'bottomCenter': Alignment.bottomCenter,
    'bottomRight': Alignment.bottomRight,
  };

  static Map<String, Alignment> get alignments => _alignNames;

  static String alignment(Alignment a) {
    for (final e in _alignNames.entries) {
      if (e.value == a) return 'Alignment.${e.key}';
    }
    return 'Alignment(${number(a.x)}, ${number(a.y)})';
  }

  static String enumValue(String type, String value) => '$type.$value';

  static String icon(String name) => 'Icons.$name';

  static String border(Color color, double width) =>
      'Border.all(color: ${DartWriter.color(color)}, width: ${number(width)})';

  static String boxShadow(Color color, double blur, Offset offset) =>
      '[BoxShadow(color: ${DartWriter.color(color)}, blurRadius: ${number(blur)}, '
      'offset: Offset(${number(offset.dx)}, ${number(offset.dy)}))]';

  static String linearGradient(List<Color> colors, Alignment begin, Alignment end) =>
      'LinearGradient(begin: ${alignment(begin)}, end: ${alignment(end)}, '
      'colors: [${colors.map(color).join(', ')}])';

  static String fontWeight(FontWeight w) {
    if (w == FontWeight.normal) return 'FontWeight.normal';
    if (w == FontWeight.bold) return 'FontWeight.bold';
    return 'FontWeight.w${w.value}';
  }
}
