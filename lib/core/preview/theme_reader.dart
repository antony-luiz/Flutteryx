import 'package:flutter/material.dart';

import '../codec/expr_eval.dart';
import '../model/loom_expr.dart';
import '../parser/dart_parser.dart';

/// Builds a ThemeData approximating the project's `MaterialApp(theme: ...)`.
/// [appColors] resolve `AppColors.x` (lib/theme/app_colors.dart).
ThemeData readProjectTheme(String? themeSource, {Map<String, Color> appColors = const {}}) {
  if (themeSource == null) return ThemeData(useMaterial3: true);
  final e = parseExpression(themeSource);
  return _theme(e, EvalEnv(appColors: appColors)) ?? ThemeData(useMaterial3: true);
}

ThemeData? _theme(LoomExpr? e, EvalEnv env) {
  if (e is! ExprCall) return null;
  switch (e.qualifiedName) {
    case 'ThemeData.dark':
      return ThemeData.dark(useMaterial3: true);
    case 'ThemeData.light':
      return ThemeData.light(useMaterial3: true);
    case 'ThemeData':
      final seed = evalAs<Color>(e.named['colorSchemeSeed'], env);
      final m3 = evalAs<bool>(e.named['useMaterial3'], env) ?? true;
      final brightness = _brightness(e.named['brightness']);
      final scheme = _scheme(e.named['colorScheme'], env);
      final scaffold = evalAs<Color>(e.named['scaffoldBackgroundColor'], env);
      final primary = evalAs<Color>(e.named['primaryColor'], env);
      final swatch = evalAs<MaterialColor>(e.named['primarySwatch'], env);
      final font = evalAs<String>(e.named['fontFamily'], env);
      return ThemeData(
        fontFamily: font,
        useMaterial3: m3,
        colorSchemeSeed: scheme == null ? seed : null,
        colorScheme: scheme,
        brightness: scheme == null ? brightness : null,
        scaffoldBackgroundColor: scaffold,
        primaryColor: primary,
        primarySwatch: scheme == null && seed == null ? swatch : null,
      );
    default:
      // ThemeData.dark().copyWith(...) and friends.
      if (e.method == 'copyWith' && e.receiver != null) return _theme(e.receiver, env);
      return null;
  }
}

Brightness? _brightness(LoomExpr? e) {
  if (e is ExprRef && e.segments.length == 2 && e.first == 'Brightness') {
    return e.last == 'dark' ? Brightness.dark : Brightness.light;
  }
  return null;
}

ColorScheme? _scheme(LoomExpr? e, EvalEnv env) {
  if (e is! ExprCall) return null;
  if (e.qualifiedName == 'ColorScheme.fromSeed') {
    final seed = evalAs<Color>(e.named['seedColor'], env);
    if (seed == null) return null;
    return ColorScheme.fromSeed(
      seedColor: seed,
      brightness: _brightness(e.named['brightness']) ?? Brightness.light,
    );
  }
  if (e.qualifiedName == 'ColorScheme.light') return const ColorScheme.light();
  if (e.qualifiedName == 'ColorScheme.dark') return const ColorScheme.dark();
  return null;
}
