import 'material3.dart' show themeDataArgLists;

/// The app's scrollbar (`scrollbarTheme: ScrollbarThemeData(…)` of every
/// ThemeData of main.dart), as FlutterFlow's Theme › Scrollbar writes it.
class ScrollbarSettings {
  const ScrollbarSettings({
    this.thumbColor,
    this.hoverColor,
    this.dragColor,
    this.thickness = 6,
    this.radius = 16,
    this.minThumbLength = 1,
    this.mainAxisMargin = 2,
    this.crossAxisMargin = 0,
    this.thumbVisible = false,
    this.trackVisible = false,
    this.interactive = true,
  });

  /// ARGB; null = Flutter's default.
  final int? thumbColor;
  final int? hoverColor;
  final int? dragColor;
  final double thickness;
  final double radius;
  final double minThumbLength;
  final double mainAxisMargin;
  final double crossAxisMargin;
  final bool thumbVisible;
  final bool trackVisible;
  final bool interactive;

  ScrollbarSettings copyWith({
    int? thumbColor,
    int? hoverColor,
    int? dragColor,
    bool clearThumb = false,
    bool clearHover = false,
    bool clearDrag = false,
    double? thickness,
    double? radius,
    double? minThumbLength,
    double? mainAxisMargin,
    double? crossAxisMargin,
    bool? thumbVisible,
    bool? trackVisible,
    bool? interactive,
  }) => ScrollbarSettings(
    thumbColor: clearThumb ? null : thumbColor ?? this.thumbColor,
    hoverColor: clearHover ? null : hoverColor ?? this.hoverColor,
    dragColor: clearDrag ? null : dragColor ?? this.dragColor,
    thickness: thickness ?? this.thickness,
    radius: radius ?? this.radius,
    minThumbLength: minThumbLength ?? this.minThumbLength,
    mainAxisMargin: mainAxisMargin ?? this.mainAxisMargin,
    crossAxisMargin: crossAxisMargin ?? this.crossAxisMargin,
    thumbVisible: thumbVisible ?? this.thumbVisible,
    trackVisible: trackVisible ?? this.trackVisible,
    interactive: interactive ?? this.interactive,
  );
}

String _n(double v) => v == v.roundToDouble() ? '${v.toInt()}.0' : '$v';
String _c(int v) => 'Color(0x${v.toRadixString(16).padLeft(8, '0').toUpperCase()})';

int? _color(String? code) {
  if (code == null) return null;
  final t = code.trim();
  if (t.startsWith('0x') || t.startsWith('0X')) return int.tryParse(t.substring(2), radix: 16);
  return int.tryParse(t);
}

/// The `ScrollbarThemeData(…)` code for [s]; [ff] writes FlutterFlow's
/// `MaterialState…` names, plain apps the current `WidgetState…`.
String scrollbarThemeCode(ScrollbarSettings s, {required bool ff}) {
  final st = ff ? 'MaterialState' : 'WidgetState';
  final prop = '${st}Property';
  final colors = s.thumbColor != null || s.hoverColor != null || s.dragColor != null;
  final thumb = !colors
      ? ''
      : 'thumbColor: $prop.resolveWith((states) {'
            '${s.dragColor == null ? '' : 'if (states.contains($st.dragged)) { return ${_c(s.dragColor!)}; }'}'
            '${s.hoverColor == null ? '' : 'if (states.contains($st.hovered)) { return ${_c(s.hoverColor!)}; }'}'
            'return ${s.thumbColor == null ? 'null' : _c(s.thumbColor!)};'
            '}), ';
  return 'ScrollbarThemeData('
      'thumbVisibility: $prop.all(${s.thumbVisible}), '
      'trackVisibility: $prop.all(${s.trackVisible}), '
      'interactive: ${s.interactive}, '
      'thickness: $prop.all(${_n(s.thickness)}), '
      'radius: Radius.circular(${_n(s.radius)}), '
      '$thumb'
      'minThumbLength: ${_n(s.minThumbLength)}, '
      'crossAxisMargin: ${_n(s.crossAxisMargin)}, '
      'mainAxisMargin: ${_n(s.mainAxisMargin)}, '
      ')';
}

/// The settings of the first `scrollbarTheme:` in [mainSource], or null
/// when the app has none (Flutter's default scrollbar).
ScrollbarSettings? scrollbarSettingsOf(String mainSource) {
  final i = mainSource.indexOf('ScrollbarThemeData(');
  if (i < 0) return null;
  // Its text up to the matching parenthesis.
  var depth = 0, end = mainSource.length;
  for (var j = i + 'ScrollbarThemeData'.length; j < mainSource.length; j++) {
    final ch = mainSource[j];
    if (ch == '(') depth++;
    if (ch == ')') {
      depth--;
      if (depth == 0) {
        end = j + 1;
        break;
      }
    }
  }
  final t = mainSource.substring(i, end);
  String? m(String re) => RegExp(re).firstMatch(t)?[1];
  double d(String re, double fallback) => double.tryParse(m(re) ?? '') ?? fallback;
  bool b(String re, bool fallback) => (m(re) ?? '$fallback') == 'true';
  const color = r'Color\(\s*(0x[0-9A-Fa-f]+|\d+)\s*\)';
  return ScrollbarSettings(
    thumbVisible: b(r'thumbVisibility:\s*\w+\.all\((true|false)\)', false),
    trackVisible: b(r'trackVisibility:\s*\w+\.all\((true|false)\)', false),
    interactive: b(r'interactive:\s*(true|false)', true),
    thickness: d(r'thickness:\s*\w+\.all\(([\d.]+)\)', 6),
    radius: d(r'radius:\s*Radius\.circular\(([\d.]+)\)', 16),
    minThumbLength: d(r'minThumbLength:\s*([\d.]+)', 1),
    crossAxisMargin: d(r'crossAxisMargin:\s*([\d.]+)', 0),
    mainAxisMargin: d(r'mainAxisMargin:\s*([\d.]+)', 2),
    dragColor: _color(m(r'dragged\)\)\s*\{?\s*return\s+' + color)),
    hoverColor: _color(m(r'hovered\)\)\s*\{?\s*return\s+' + color)),
    thumbColor: _color(
      RegExp(r'(?:^|[;{}])\s*return\s+' + color + r'\s*;\s*\}\s*\)').firstMatch(t)?[1],
    ),
  );
}

/// [mainSource] with [s] as the scrollbar of every ThemeData (light and
/// dark); null [s] takes it out (Flutter's default scrollbar).
String setScrollbarTheme(String mainSource, ScrollbarSettings? s, {required bool ff}) {
  final edits = <(int, int, String)>[];
  for (final a in themeDataArgLists(mainSource)) {
    final arg = a.args.where((n) => n.name == 'scrollbarTheme').firstOrNull;
    if (s == null) {
      if (arg != null) edits.add((arg.start, arg.endWithComma, ''));
      continue;
    }
    final code = scrollbarThemeCode(s, ff: ff);
    if (arg != null) {
      edits.add((arg.valueStart, arg.end, code));
    } else {
      edits.add((a.open, a.open, a.empty ? 'scrollbarTheme: $code' : 'scrollbarTheme: $code, '));
    }
  }
  var out = mainSource;
  for (final (st, e, t) in edits..sort((x, y) => y.$1.compareTo(x.$1))) {
    out = out.replaceRange(st, e, t);
  }
  return out;
}
