/// Width/height as pixels, a percentage of the screen
/// (`MediaQuery.sizeOf(context).width * 0.7`, as FlutterFlow writes it) or
/// all the space (`double.infinity`).
///
/// Pure Dart: no Flutter import (flutteryx-check builds with it).
library;

enum SizeUnit { px, percent, infinity }

/// A size read from code.
typedef SizeValue = ({SizeUnit unit, double? value});

/// Reads [source] of a `width:` / `height:` ([axis]). Null when it's some
/// other expression.
SizeValue? readSizeValue(String? source, String axis) {
  final s = source?.trim() ?? '';
  if (s.isEmpty) return (unit: SizeUnit.px, value: null);
  if (s == 'double.infinity') return (unit: SizeUnit.infinity, value: null);
  final n = double.tryParse(s);
  if (n != null) return (unit: SizeUnit.px, value: n);
  final m = RegExp(
    r'^MediaQuery\s*\.\s*(?:sizeOf\(\s*context\s*\)|of\(\s*context\s*\)\s*\.\s*size)'
    r'\s*\.\s*(width|height)(?:\s*\*\s*(\d+(?:\.\d+)?))?$',
  ).firstMatch(s);
  if (m == null || m[1] != axis) return null;
  final f = m[2] == null ? 1.0 : double.parse(m[2]!);
  return (unit: SizeUnit.percent, value: _round(f * 100));
}

/// Dart for [value] in [unit] on [axis]; null removes the argument.
String? sizeValueCode(SizeUnit unit, double? value, String axis) => switch (unit) {
  SizeUnit.infinity => 'double.infinity',
  _ when value == null => null,
  SizeUnit.px => _num(value),
  SizeUnit.percent => 'MediaQuery.sizeOf(context).$axis * ${_factor(value)}',
};

double _round(double v) => (v * 1000).roundToDouble() / 1000;

String _num(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '${_round(v)}';

/// 70 → `0.7`, 100 → `1.0`, 12.5 → `0.125`.
String _factor(double percent) {
  final f = _round(percent) / 100;
  final s = f.toStringAsFixed(5).replaceFirst(RegExp(r'0+$'), '');
  return s.endsWith('.') ? '${s}0' : s;
}
