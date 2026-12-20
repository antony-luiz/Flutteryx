/// FlutterFlow theme text styles: `FlutterFlowTheme.of(context).bodyMedium`,
/// optionally changed with `.override(fontSize: …, color: …, lineHeight: …)`.
library;

import '../model/loom_expr.dart';

/// Text styles of the FlutterFlow theme (Material names).
const themeTextStyleNames = [
  'displayLarge',
  'displayMedium',
  'displaySmall',
  'headlineLarge',
  'headlineMedium',
  'headlineSmall',
  'titleLarge',
  'titleMedium',
  'titleSmall',
  'labelLarge',
  'labelMedium',
  'labelSmall',
  'bodyLarge',
  'bodyMedium',
  'bodySmall',
];

/// A theme text style read from code.
class ThemeTextStyle {
  const ThemeTextStyle(this.source, this.base, this.override);

  /// The whole expression.
  final String source;

  /// Theme style it starts from (`headlineSmall`).
  final String base;

  /// The `.override(…)` call, null when the style is used as is.
  final ExprCall? override;

  /// Same style starting from [name] (overrides kept).
  String withBase(String name) => source.replaceFirstMapped(
    RegExp(r'(FlutterFlowTheme\s*\.\s*of\(\s*context\s*\)\s*\.\s*)\w+'),
    (m) => '${m[1]}$name',
  );
}

final _themeRef = RegExp(r'^FlutterFlowTheme\.of\(context\)\.(\w+)$');

/// [e] as a FlutterFlow theme text style, or null.
ThemeTextStyle? readThemeTextStyle(LoomExpr e) {
  String flat(String s) => s.replaceAll(RegExp(r'\s'), '');
  if (e is ExprCall && e.method == 'override' && e.receiver != null) {
    final m = _themeRef.firstMatch(flat(e.receiver!.source));
    if (m != null) return ThemeTextStyle(e.source, m[1]!, e);
  }
  final m = _themeRef.firstMatch(flat(e.source));
  if (m == null || !themeTextStyleNames.contains(m[1])) return null;
  return ThemeTextStyle(e.source, m[1]!, null);
}
