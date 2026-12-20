import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:analyzer/dart/analysis/utilities.dart' show parseString;
import 'package:analyzer/dart/ast/ast.dart' as ast;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/i18n.dart';

import '../edits/component_variants.dart' show variantBranchOf;
import '../model/loom_expr.dart';
import '../model/loom_node.dart' show ParsedFile;
import '../parser/dart_parser.dart' show nullAwareParts, parseExpression;
import 'material_icons.dart';
import 'font_awesome_icons.dart';
import '../theme/icon_packs.dart' show projectIconClasses;
import 'material_icons_all.dart';
import 'material_names.dart';

part 'code_eval.dart';

/// The app's translated texts for the preview (`getText('key')`): key →
/// language → text, and the language shown (the editor's language button).
class PreviewTranslations {
  PreviewTranslations._();
  static Map<String, Map<String, String>> texts = const {};
  static String language = '';
  static List<String> languages = const [];

  /// The text of [key] in the language shown (the primary one when empty).
  static String? of(String key) {
    final t = texts[key];
    if (t == null) return null;
    final shown = t[language];
    if (shown != null && shown.isNotEmpty) return shown;
    for (final l in languages) {
      if ((t[l] ?? '').isNotEmpty) return t[l];
    }
    return t.values.where((v) => v.isNotEmpty).firstOrNull ?? '';
  }
}

/// Evaluation environment for [evalExpr].
class EvalEnv {
  const EvalEnv({
    this.theme,
    this.vars = const {},
    this.parent,
    this.screenSize = const Size(390, 844),
    this.flutterFlow,
    this.appColors = const {},
    this.play,
  });

  /// Test mode of the canvas: computes what the design-time preview can't
  /// (state variables, comparisons, conditions), from the code as written.
  /// Returns [unknown] when it can't either.
  final Object? Function(String source, EvalEnv env)? play;

  /// Theme used for `Theme.of(context)`.
  final ThemeData? theme;

  /// Device size used by `MediaQuery.sizeOf(context)`.
  final Size screenSize;

  /// Colors of the project's `FlutterFlowTheme` (FlutterFlow exports).
  final FlutterFlowPalette? flutterFlow;

  /// `AppColors.name` values from lib/theme/app_colors.dart.
  final Map<String, Color> appColors;

  /// Variables bound when expanding custom widgets / builder templates.
  final Map<String, Object?> vars;
  final EvalEnv? parent;

  Object? lookup(String name) {
    if (vars.containsKey(name)) return vars[name];
    return parent?.lookup(name);
  }

  bool has(String name) => vars.containsKey(name) || (parent?.has(name) ?? false);

  EvalEnv child(Map<String, Object?> v) => EvalEnv(
    theme: theme,
    vars: v,
    parent: this,
    screenSize: screenSize,
    flutterFlow: flutterFlow,
    appColors: appColors,
    play: play,
  );

  /// Same context (theme, size, palette) with only [v] as variables.
  EvalEnv fresh(Map<String, Object?> v) => EvalEnv(
    theme: theme,
    vars: v,
    screenSize: screenSize,
    flutterFlow: flutterFlow,
    appColors: appColors,
    play: play,
  );
}

/// `FlutterFlowTheme.of(context)` in the preview: named colors read from
/// `lib/flutter_flow/flutter_flow_theme.dart`, text styles mapped to the
/// Material text theme in the primary text color.
class FlutterFlowPalette {
  const FlutterFlowPalette(this.colors, {this.fonts = const {}});
  final Map<String, Color> colors;

  /// Text style → font family (`bodyMedium` → `Inter`).
  final Map<String, String> fonts;

  static final _colorRe = RegExp(r'late Color (\w+) = (?:const )?Color\((0x[0-9A-Fa-f]{6,8})\)');

  /// Parses the light theme colors from the theme file source ([dark]: the
  /// `DarkModeTheme` ones first, the light ones for the rest).
  static FlutterFlowPalette? fromSource(String source, {bool dark = false}) {
    final colors = <String, Color>{};
    final at = dark ? source.indexOf('class DarkModeTheme ') : -1;
    if (at >= 0) {
      final end = source.indexOf(RegExp(r'\nclass |\nabstract class '), at + 1);
      for (final m in _colorRe.allMatches(source.substring(at, end < 0 ? null : end))) {
        colors.putIfAbsent(m.group(1)!, () => Color(int.parse(m.group(2)!)));
      }
    }
    for (final m in _colorRe.allMatches(source)) {
      colors.putIfAbsent(m.group(1)!, () => Color(int.parse(m.group(2)!)));
    }
    if (colors.isEmpty) return null;
    colors.putIfAbsent('primaryColor', () => colors['primary'] ?? const Color(0xFF000000));
    colors.putIfAbsent('secondaryColor', () => colors['secondary'] ?? const Color(0xFF000000));
    colors.putIfAbsent('tertiaryColor', () => colors['tertiary'] ?? const Color(0xFF000000));
    return FlutterFlowPalette(
      colors,
      fonts: {
        for (final m in RegExp(r"String get (\w+)Family => '([^']+)';").allMatches(source))
          m.group(1)!: m.group(2)!,
      },
    );
  }
}

/// Marker for values the evaluator can't compute.
const unknown = _Unknown();

class _Unknown {
  const _Unknown();
  @override
  String toString() => '<?>';
}

/// Evaluates [e] to a Flutter value (Color, EdgeInsets, TextStyle, num,
/// String...). Returns [unknown] when not possible.
///
/// [type] is the static type expected by the context; it resolves Dart dot
/// shorthands such as `.center` or `.all(8)`.
Object? evalExpr(LoomExpr? e, EvalEnv env, {String? type}) {
  if (e == null) return unknown;
  try {
    return _eval(e, env, type);
  } catch (_) {
    return unknown;
  }
}

T? evalAs<T>(LoomExpr? e, EvalEnv env, {String? type}) {
  final v = evalExpr(e, env, type: type);
  if (v is T) return v;
  if (T == double && v is num) return v.toDouble() as T;
  if (T == int && v is num) return v.toInt() as T;
  return null;
}

/// Static type of well-known arguments, so dot shorthands can be resolved.
/// [owner] is the widget/constructor (`Row`, `TextStyle`, `Image.network`).
String? expectedTypeFor(String owner, String arg) {
  final base = owner.split('.').first;
  switch (arg) {
    case 'fit':
      return switch (base) {
        'Stack' => 'StackFit',
        'Flexible' => 'FlexFit',
        _ => 'BoxFit',
      };
    case 'decoration':
      return switch (base) {
        'TextStyle' => 'TextDecoration',
        'TextField' || 'TextFormField' => 'InputDecoration',
        _ => 'BoxDecoration',
      };
    case 'alignment':
      return base == 'Wrap' ? 'WrapAlignment' : 'Alignment';
  }
  return _argTypes[arg];
}

const _argTypes = {
  'mainAxisAlignment': 'MainAxisAlignment',
  'crossAxisAlignment': 'CrossAxisAlignment',
  'mainAxisSize': 'MainAxisSize',
  'textBaseline': 'TextBaseline',
  'verticalDirection': 'VerticalDirection',
  'textAlign': 'TextAlign',
  'overflow': 'TextOverflow',
  'scrollDirection': 'Axis',
  'direction': 'Axis',
  'padding': 'EdgeInsets',
  'margin': 'EdgeInsets',
  'contentPadding': 'EdgeInsets',
  'borderRadius': 'BorderRadius',
  'fontWeight': 'FontWeight',
  'fontStyle': 'FontStyle',
  'keyboardType': 'TextInputType',
  'shape': 'BoxShape',
  'begin': 'Alignment',
  'end': 'Alignment',
  'offset': 'Offset',
  'clipBehavior': 'Clip',
  'topLeft': 'Radius',
  'topRight': 'Radius',
  'bottomLeft': 'Radius',
  'bottomRight': 'Radius',
  'top': 'Radius',
  'bottom': 'Radius',
  'color': 'Color',
  'backgroundColor': 'Color',
  'style': 'TextStyle',
  'filter': 'ImageFilter',
  'borderSide': 'BorderSide',
  'labelStyle': 'TextStyle',
  'hintStyle': 'TextStyle',
  'textStyle': 'TextStyle',
};

Object? _eval(LoomExpr e, EvalEnv env, [String? type]) {
  final play = env.play;
  if (play == null) return _evalDesign(e, env, type);
  // Testing: texts with `${…}` and conditions use the live values first.
  if (e is ExprInterpolation || e is ExprConditional) {
    final v = play(e.source, env);
    if (v != unknown) return v;
  }
  final v = _evalDesign(e, env, type);
  if (v != unknown || e is ExprLiteral || e is ExprFunction) return v;
  final live = play(e.source, env);
  if (live != unknown || (e is! ExprRef && e is! ExprProperty)) return live;
  // The project's own data (`progress.level`), after the live values.
  return _evalCode(e.source, env);
}

Object? _evalDesign(LoomExpr e, EvalEnv env, [String? type]) {
  switch (e) {
    case ExprLiteral():
      return e.value;
    case ExprInterpolation():
      return _interpolate(e.display, env);
    case ExprArithmetic():
      final r = _eval(e.right, env);
      if (e.left == null) return r is num ? -r : unknown;
      final l = _eval(e.left!, env);
      if (l is String && r is String && e.op == '+') return l + r;
      if (l is! num || r is! num) return unknown;
      return switch (e.op) {
        '+' => l + r,
        '-' => l - r,
        '*' => l * r,
        '/' => l / r,
        '~/' => l ~/ r,
        _ => unknown,
      };
    case ExprRef():
      if (e.first == '.') {
        if (type == null) return unknown;
        return _ref([type, ...e.segments.skip(1)], env);
      }
      return _ref(e.segments, env);
    case ExprProperty():
      return _property(_eval(e.target, env), e.name, env);
    case ExprIndex():
      final t = _eval(e.target, env);
      final i = _eval(e.index, env);
      if (t is MaterialColor && i is int) return t[i] ?? unknown;
      if (t is MaterialAccentColor && i is int) return t[i] ?? unknown;
      if (t is List && i is int && i >= 0 && i < t.length) return t[i];
      if (t is SampleData) return SampleData(t.name);
      if (t is Map) return t[i];
      return unknown;
    case ExprList():
      return [for (final x in e.elements) _eval(x, env)];
    case ExprCall():
      return _call(e, env, type);
    case ExprConditional():
      // Unknown conditions show the "else" branch: generated code usually
      // writes `isSelected ? highlight : normal`, and normal is the common
      // state across items.
      final c = _eval(e.condition, env);
      return _eval(c == true ? e.then : e.otherwise, env, type);
    case ExprFunction():
      return e;
    case ExprUnknown():
      // `widget.child!` shows the child; `a ?? b` shows a, or b when a is
      // null or can't be computed (common in code not written in the editor).
      final parts = nullAwareParts(e.source);
      if (parts != null) {
        final a = parseExpression(parts.$1);
        final v = a == null ? unknown : _evalDesign(a, env, type);
        if (parts.$2 == null || (v != unknown && v != null)) return v;
        final b = parseExpression(parts.$2!);
        return b == null ? unknown : _evalDesign(b, env, type);
      }
      // `switch (variant) { … }` of a component: the variant being shown.
      final shown = env.has('variant') ? env.lookup('variant') : null;
      final branch = variantBranchOf(e.source, shown is String ? shown : null);
      if (branch != null) {
        final b = parseExpression(branch);
        if (b != null) return _evalDesign(b, env, type);
      }
      // Comparisons, records, `switch`, list methods…: the code evaluator.
      return _evalCode(e.source, env);
  }
}

String _interpolate(String raw, EvalEnv env) {
  final b = StringBuffer();
  var i = 0;
  while (i < raw.length) {
    final ch = raw[i];
    if (ch == r'\' && i + 1 < raw.length) {
      b.write(raw[i + 1]);
      i += 2;
      continue;
    }
    if (ch != r'$' || i + 1 >= raw.length) {
      b.write(ch);
      i++;
      continue;
    }
    String code;
    if (raw[i + 1] == '{') {
      var depth = 0, j = i + 1;
      for (; j < raw.length; j++) {
        if (raw[j] == '{') depth++;
        if (raw[j] == '}' && --depth == 0) break;
      }
      code = raw.substring(i + 2, j.clamp(i + 2, raw.length));
      i = j + 1;
    } else {
      final m = RegExp(r'[A-Za-z_][A-Za-z0-9_]*').matchAsPrefix(raw, i + 1);
      if (m == null) {
        b.write(ch);
        i++;
        continue;
      }
      code = m.group(0)!;
      i = m.end;
    }
    final key = code.startsWith('widget.') ? code.substring(7) : code;
    Object? v = unknown;
    if (env.has(key)) {
      v = env.lookup(key);
    } else {
      final e = parseExpression(code);
      if (e != null) v = evalExpr(e, env);
    }
    if (v == unknown || v == null) v = genericSample(code);
    b.write(v ?? '…');
  }
  return b.toString();
}

/// An animation as the canvas shows it: finished. `AnimationController`,
/// `CurvedAnimation` and `tween.animate(c)` evaluate to this, and `.value`
/// gives the final value (1.0, or the tween's `end`).
class AnimationAtEnd {
  const AnimationAtEnd(this.value);
  final Object? value;
}

/// A `Tween` (or `ColorTween`…) in the canvas: `transform`, `evaluate`,
/// `lerp` and `animate` give its [end].
class TweenAtEnd {
  const TweenAtEnd(this.end);
  final Object? end;
}

/// The `snapshot` a `StreamBuilder`/`FutureBuilder` builder gets in the
/// canvas: it has data (made-up), so the builder shows its loaded state.
class SampleSnapshot {
  const SampleSnapshot();
}

/// Made-up data of unknown shape (`snapshot.data`, a listenable's value):
/// any field is more made-up data, lists have 3 items, and it reads as a
/// sample by its field name (`snapshot.data!.name` → "Nome").
class SampleData {
  const SampleData(this.name);
  final String name;

  @override
  String toString() => '${genericSample(name) ?? name}';
}

/// A made-up value for data the canvas can't know (a provider, the
/// database, an API) shown inside a text: chosen by the name of the field,
/// so `Nível ${progress.level}` reads `Nível 1` and `${items.length} itens`
/// reads `3 itens` instead of `…`. Null for code that is not a plain field
/// path (calls, math), which keeps showing `…`.
Object? genericSample(String code) {
  final path = code.trim().replaceAll(RegExp(r'[!?]'), '');
  if (!RegExp(r'^[A-Za-z_$][\w$]*(\.[A-Za-z_$][\w$]*)*$').hasMatch(path)) return null;
  final last = path.split('.').last;
  final name = last.replaceAll(RegExp(r'^_+'), '').toLowerCase();
  bool has(List<String> words) => words.any(name.contains);
  if (has(['length', 'count', 'total', 'quantity', 'qty', 'quantidade', 'qtd'])) return 3;
  if (has(['level', 'nivel', 'number', 'numero', 'index', 'indice', 'page', 'pagina', 'step'])) {
    return 1;
  }
  if (has(['tier', 'round', 'rodada', 'stage', 'fase', 'wave', 'turn'])) return 1;
  if (has(['price', 'preco', 'valor', 'amount', 'cost', 'custo', 'balance', 'saldo'])) {
    return '9,90';
  }
  if (has([
    'score',
    'best',
    'record',
    'points',
    'pontos',
    'coins',
    'moedas',
    'xp',
    'stars',
    'estrelas',
    'age',
    'idade',
    'percent',
    'progress',
  ])) {
    return 120;
  }
  if (has(['email'])) return 'email@exemplo.com';
  if (has(['phone', 'telefone', 'celular'])) return '(11) 99999-9999';
  if (has(['date', 'data', 'time', 'hora'])) return '01/01/2027';
  if (has(['title', 'titulo'])) return tr('Título');
  if (has(['name', 'nome', 'user', 'usuario'])) return tr('Nome');
  if (has(['description', 'descricao', 'subtitle', 'text', 'texto', 'message', 'mensagem'])) {
    return tr('Texto de exemplo');
  }
  // Any other field: its own name in words (`rapidBest` → `Rapid best`).
  final words = last
      .replaceAll(RegExp(r'^_+'), '')
      .replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => ' ${m[1]!.toLowerCase()}')
      .replaceAll('_', ' ')
      .trim();
  if (words.isEmpty) return null;
  return words[0].toUpperCase() + words.substring(1);
}

Object? _ref(List<String> s, EvalEnv env) {
  final first = s.first;
  if (s.length == 1) {
    if (env.has(first)) return env.lookup(first);
    // The project's own top-level variables, classes and enums, and the
    // State's getters (while testing, the live values come first).
    if (env.play != null) return unknown;
    try {
      return _Code(env, _Budget()).ident(first);
    } catch (_) {
      return unknown;
    }
  }
  if (first == 'widget' && s.length == 2 && env.has(s[1])) {
    return env.lookup(s[1]);
  }
  if (first == 'Colors') {
    final c = materialColors[s[1]];
    if (c == null) return unknown;
    if (s.length == 2) return c;
    if (s.length == 3 && s[2].startsWith('shade')) {
      final n = int.tryParse(s[2].substring(5));
      if (n != null && c is MaterialColor) return c[n] ?? unknown;
      if (n != null && c is MaterialAccentColor) return c[n] ?? unknown;
    }
    return unknown;
  }
  if (first == 'AppColors' && s.length == 2) return env.appColors[s[1]] ?? unknown;
  if (first == 'FontAwesomeIcons' && s.length == 2) return allFontAwesomeIcons[s[1]] ?? unknown;
  if (first == 'Icons' && s.length == 2) {
    return allMaterialIcons[s[1]] ?? materialIcons[s[1]] ?? unknown;
  }
  if (first == 'double' && s.length == 2) {
    if (s[1] == 'infinity') return double.infinity;
    if (s[1] == 'maxFinite') return double.maxFinite;
  }
  if (s.length == 2) {
    final en = flutterEnums[first];
    if (en != null) return en[s[1]] ?? unknown;
    // A project icon pack: `TablerIcons.home`, `MyIcons.logo`.
    final pack = projectIconClasses[first];
    if (pack != null) return pack[s[1]] ?? unknown;
  }
  // Property chain on a value.
  Object? v = _ref(s.sublist(0, s.length - 1), env);
  if (v == unknown) return unknown;
  return _property(v, s.last, env);
}

Object? _property(Object? v, String name, [EvalEnv? env]) {
  final m = _memberOf(v, name, env ?? const EvalEnv());
  if (!identical(m, _missing)) return m;
  if (v is AnimationAtEnd) {
    return switch (name) {
      'value' => v.value,
      'isCompleted' => true,
      'isAnimating' || 'isDismissed' => false,
      'status' => AnimationStatus.completed,
      _ => unknown,
    };
  }
  if (v is TweenAtEnd) return name == 'end' ? v.end : unknown;
  if (v is SampleSnapshot) {
    return switch (name) {
      'hasData' => true,
      'hasError' => false,
      'data' || 'requireData' => const SampleData('data'),
      'error' => null,
      'connectionState' => ConnectionState.done,
      _ => unknown,
    };
  }
  if (v is SampleData) {
    return switch (name) {
      'length' => 3,
      'isEmpty' => false,
      'isNotEmpty' => true,
      'first' || 'last' || 'single' => SampleData(v.name),
      _ => SampleData(name),
    };
  }
  if (v is FlutterFlowPalette) {
    final c = v.colors[name];
    if (c != null) return c;
    final t = env?.theme ?? ThemeData();
    final style = textThemeRole(ThemeData.localize(t, t.typography.englishLike).textTheme, name);
    if (style != null) {
      return style.copyWith(color: v.colors['primaryText'], fontFamily: v.fonts[name]);
    }
    // `bodyMediumFamily` (FlutterFlow's `.override(fontFamily: …)`).
    if (name.endsWith('Family')) return v.fonts[name.substring(0, name.length - 6)] ?? unknown;
    return unknown;
  }
  if (v is ThemeData) {
    return switch (name) {
      'colorScheme' => v.colorScheme,
      'textTheme' => v.textTheme,
      'primaryColor' => v.primaryColor,
      'scaffoldBackgroundColor' => v.scaffoldBackgroundColor,
      'cardColor' => v.cardColor,
      'dividerColor' => v.dividerColor,
      'canvasColor' => v.canvasColor,
      'disabledColor' => v.disabledColor,
      'hintColor' => v.hintColor,
      _ => unknown,
    };
  }
  if (v is ColorScheme) return colorSchemeRole(v, name) ?? unknown;
  if (v is TextTheme) return textThemeRole(v, name) ?? unknown;
  if (v is MaterialColor && name.startsWith('shade')) {
    return v[int.tryParse(name.substring(5)) ?? -1] ?? unknown;
  }
  if (v is TextStyle) {
    return switch (name) {
      'fontSize' => v.fontSize,
      'color' => v.color,
      'fontWeight' => v.fontWeight,
      _ => unknown,
    };
  }
  if (v is Size) {
    return switch (name) {
      'width' => v.width,
      'height' => v.height,
      _ => unknown,
    };
  }
  if (v is String && name == 'length') return v.length;
  if (v is List && name == 'length') return v.length;
  return unknown;
}

double? _d(Object? v) => v is num ? v.toDouble() : null;

Object? _call(ExprCall e, EvalEnv env, [String? type]) {
  String? qn = e.qualifiedName;
  if (e.type == '.') {
    if (type == null) return unknown;
    qn = e.constructor == 'new' ? type : '$type.${e.constructor}';
  }
  final owner = qn;
  Object? n(String k) => e.named.containsKey(k)
      ? _eval(e.named[k]!, env, owner == null ? null : expectedTypeFor(owner, k))
      : null;
  Object? p(int i) => i < e.positional.length
      ? _eval(e.positional[i], env, owner == 'BorderRadius.all' ? 'Radius' : null)
      : null;
  double? nd(String k) => _d(n(k));
  T? nt<T>(String k) {
    final v = n(k);
    return v is T ? v : null;
  }

  if (e.type == null) {
    // Method call on a value.
    final recv = e.receiver == null ? unknown : _eval(e.receiver!, env);
    switch (e.method) {
      case 'withOpacity':
        final o = _d(p(0));
        if (recv is Color && o != null) return recv.withValues(alpha: o);
      case 'withValues':
        if (recv is Color) {
          return recv.withValues(alpha: nd('alpha'));
        }
      case 'withAlpha':
        final a = p(0);
        if (recv is Color && a is int) return recv.withAlpha(a);
      case 'valueOrDefault':
        if (e.receiver == null && e.positional.length == 2) {
          final v = _eval(e.positional[0], env, type);
          return v == unknown || v == null || v == '' ? _eval(e.positional[1], env, type) : v;
        }
      case 'copyWith':
      case 'override':
        if (recv is TextStyle) return _textStyle(e, env, base: recv);
        if (recv == null) return unknown;
      case 'toString':
        if (recv != unknown) return '$recv';
      // FFLocalizations / AppTranslations.of(context).getText('key')
      case 'getText':
        final k = e.positional.firstOrNull;
        if (k is ExprLiteral && k.value is String) {
          return PreviewTranslations.of(k.value as String) ?? unknown;
        }
      // Animations in the canvas are finished (see [AnimationAtEnd]).
      case 'transform' || 'evaluate' || 'lerp':
        if (recv is TweenAtEnd) return recv.end;
        // `Curves.x.transform(t)`: at the end of an animation t is 1 and
        // every curve gives 1; any other t is returned as it is.
        final t = p(0);
        if (t is num) return t;
        if (t is AnimationAtEnd) return t.value;
      case 'animate':
        if (recv is TweenAtEnd) return AnimationAtEnd(recv.end);
      case 'drive':
        final t = p(0);
        if (recv is AnimationAtEnd && t is TweenAtEnd) return AnimationAtEnd(t.end);
      case 'chain':
        if (recv is TweenAtEnd) return recv;
      case 'toUpperCase':
        if (recv is String) return recv.toUpperCase();
      case 'toLowerCase':
        if (recv is String) return recv.toLowerCase();
    }
    return _evalCode(e.source, env);
  }

  switch (qn) {
    case 'AnimationController' || 'AnimationController.unbounded':
      return AnimationAtEnd(nd('upperBound') ?? 1.0);
    case 'CurvedAnimation' || 'ReverseAnimation' || 'AlwaysStoppedAnimation':
      final v = p(0);
      return AnimationAtEnd(qn == 'AlwaysStoppedAnimation' && v != unknown ? v : 1.0);
    case 'Tween' ||
        'ColorTween' ||
        'IntTween' ||
        'SizeTween' ||
        'RectTween' ||
        'AlignmentTween' ||
        'BorderRadiusTween' ||
        'DecorationTween' ||
        'EdgeInsetsTween' ||
        'TextStyleTween' ||
        'OffsetTween':
      return TweenAtEnd(n('end'));
    case 'ConstantTween':
      return TweenAtEnd(p(0));
    case 'CurveTween':
      return const TweenAtEnd(1.0);
    case 'Color':
      final v = p(0);
      if (v is int) return Color(v);
    case 'Color.fromARGB':
      final a = [p(0), p(1), p(2), p(3)];
      if (a.every((x) => x is int)) {
        return Color.fromARGB(a[0] as int, a[1] as int, a[2] as int, a[3] as int);
      }
    case 'Color.fromRGBO':
      final a = [p(0), p(1), p(2), p(3)];
      if (a.every((x) => x is num)) {
        return Color.fromRGBO(a[0] as int, a[1] as int, a[2] as int, (a[3] as num).toDouble());
      }
    case 'EdgeInsets.all':
      final v = _d(p(0));
      if (v != null) return EdgeInsets.all(v);
    case 'EdgeInsets.symmetric':
      return EdgeInsets.symmetric(horizontal: nd('horizontal') ?? 0, vertical: nd('vertical') ?? 0);
    case 'EdgeInsets.only':
      return EdgeInsets.only(
        left: nd('left') ?? 0,
        top: nd('top') ?? 0,
        right: nd('right') ?? 0,
        bottom: nd('bottom') ?? 0,
      );
    case 'EdgeInsets.fromLTRB':
      final a = [p(0), p(1), p(2), p(3)].map(_d).toList();
      if (a.every((x) => x != null)) {
        return EdgeInsets.fromLTRB(a[0]!, a[1]!, a[2]!, a[3]!);
      }
    case 'EdgeInsetsDirectional.only':
      return EdgeInsets.only(
        left: nd('start') ?? 0,
        top: nd('top') ?? 0,
        right: nd('end') ?? 0,
        bottom: nd('bottom') ?? 0,
      );
    case 'Radius.circular':
      final v = _d(p(0));
      if (v != null) return Radius.circular(v);
    case 'BorderRadius.circular':
      final v = _d(p(0));
      if (v != null) return BorderRadius.circular(v);
    case 'BorderRadius.all':
      final r = p(0);
      if (r is Radius) return BorderRadius.all(r);
    case 'BorderRadius.only':
      return BorderRadius.only(
        topLeft: nt<Radius>('topLeft') ?? Radius.zero,
        topRight: nt<Radius>('topRight') ?? Radius.zero,
        bottomLeft: nt<Radius>('bottomLeft') ?? Radius.zero,
        bottomRight: nt<Radius>('bottomRight') ?? Radius.zero,
      );
    case 'BorderRadius.vertical':
      return BorderRadius.vertical(
        top: nt<Radius>('top') ?? Radius.zero,
        bottom: nt<Radius>('bottom') ?? Radius.zero,
      );
    case 'BorderRadius.horizontal':
      return BorderRadius.horizontal(
        left: nt<Radius>('left') ?? Radius.zero,
        right: nt<Radius>('right') ?? Radius.zero,
      );
    case 'Border.all':
      return Border.all(
        color: nt<Color>('color') ?? const Color(0xFF000000),
        width: nd('width') ?? 1,
      );
    case 'BorderSide':
      return BorderSide(
        color: nt<Color>('color') ?? const Color(0xFF000000),
        width: nd('width') ?? 1,
      );
    case 'Border':
      return Border(
        top: nt<BorderSide>('top') ?? BorderSide.none,
        bottom: nt<BorderSide>('bottom') ?? BorderSide.none,
        left: nt<BorderSide>('left') ?? BorderSide.none,
        right: nt<BorderSide>('right') ?? BorderSide.none,
      );
    case 'Offset':
      final a = _d(p(0)), b = _d(p(1));
      if (a != null && b != null) return Offset(a, b);
    case 'Size':
      final a = _d(p(0)), b = _d(p(1));
      if (a != null && b != null) return Size(a, b);
    case 'Alignment':
      final a = _d(p(0)), b = _d(p(1));
      if (a != null && b != null) return Alignment(a, b);
    case 'BoxShadow':
      return BoxShadow(
        color: nt<Color>('color') ?? const Color(0x33000000),
        blurRadius: nd('blurRadius') ?? 0,
        spreadRadius: nd('spreadRadius') ?? 0,
        offset: nt<Offset>('offset') ?? Offset.zero,
      );
    case 'LinearGradient':
      final colors = n('colors');
      if (colors is List && colors.every((c) => c is Color)) {
        final stops = n('stops');
        return LinearGradient(
          colors: colors.cast<Color>(),
          stops: stops is List && stops.length == colors.length && stops.every((s) => s is num)
              ? [for (final s in stops) (s as num).toDouble()]
              : null,
          begin: nt<Alignment>('begin') ?? Alignment.centerLeft,
          end: nt<Alignment>('end') ?? Alignment.centerRight,
        );
      }
    case 'BoxDecoration':
      final shadows = n('boxShadow');
      return BoxDecoration(
        color: nt<Color>('color'),
        borderRadius: nt<BorderRadius>('borderRadius'),
        border: nt<BoxBorder>('border'),
        boxShadow: shadows is List ? shadows.whereType<BoxShadow>().toList() : null,
        gradient: nt<Gradient>('gradient'),
        shape: nt<BoxShape>('shape') ?? BoxShape.rectangle,
      );
    case 'TextStyle':
      return _textStyle(e, env);
    case 'InputDecoration':
      String? str(String k) => n(k) is String ? n(k) as String : null;
      return InputDecoration(
        labelText: str('labelText'),
        hintText: str('hintText'),
        helperText: str('helperText'),
        labelStyle: nt<TextStyle>('labelStyle'),
        hintStyle: nt<TextStyle>('hintStyle'),
        filled: n('filled') == true,
        fillColor: nt<Color>('fillColor'),
        isDense: n('isDense') == true,
        contentPadding: nt<EdgeInsetsGeometry>('contentPadding'),
        border: nt<InputBorder>('border'),
        enabledBorder: nt<InputBorder>('enabledBorder') ?? nt<InputBorder>('border'),
        focusedBorder: nt<InputBorder>('focusedBorder'),
      );
    case 'OutlineInputBorder':
      return OutlineInputBorder(
        borderSide: nt<BorderSide>('borderSide') ?? const BorderSide(),
        borderRadius:
            nt<BorderRadius>('borderRadius') ?? const BorderRadius.all(Radius.circular(4)),
      );
    case 'UnderlineInputBorder':
      return UnderlineInputBorder(borderSide: nt<BorderSide>('borderSide') ?? const BorderSide());
    case 'InputBorder.none':
      return InputBorder.none;
    case 'ElevatedButton.styleFrom':
    case 'FilledButton.styleFrom':
    case 'OutlinedButton.styleFrom':
    case 'TextButton.styleFrom':
      final bg = nt<Color>('backgroundColor');
      final fg = nt<Color>('foregroundColor');
      final pad = n('padding');
      final shape = nt<OutlinedBorder>('shape');
      final side = nt<BorderSide>('side');
      final elev = nd('elevation');
      final min = nt<Size>('minimumSize');
      final overlay = nt<Color>('overlayColor');
      return ButtonStyle(
        backgroundColor: bg == null ? null : WidgetStatePropertyAll(bg),
        foregroundColor: fg == null ? null : WidgetStatePropertyAll(fg),
        padding: pad is EdgeInsets ? WidgetStatePropertyAll(pad) : null,
        shape: shape == null ? null : WidgetStatePropertyAll(shape),
        side: side == null ? null : WidgetStatePropertyAll(side),
        elevation: elev == null ? null : WidgetStatePropertyAll(elev),
        minimumSize: min == null ? null : WidgetStatePropertyAll(min),
        overlayColor: overlay == null ? null : WidgetStatePropertyAll(overlay),
      );
    case 'IconData':
      // FlutterFlow writes raw code points; map them back to the const
      // icons (so the canvas shows the real glyph).
      final code = p(0);
      if (code is! int) return unknown;
      final family = n('fontFamily');
      if (family is String && family.startsWith('FontAwesome')) {
        return faByCode('$family:$code')?.data ?? unknown;
      }
      return materialByCode(code) ?? unknown;
    case 'FaIconData':
      final data = p(0);
      if (data is IconData) return faByCode('${data.fontFamily}:${data.codePoint}') ?? unknown;
    case 'Theme.of':
      // Like Theme.of: text styles get their sizes from the typography.
      final t = env.theme ?? ThemeData();
      return ThemeData.localize(t, t.typography.englishLike);
    case 'MediaQuery.sizeOf':
      return env.screenSize;
    case 'MediaQuery.of':
      return MediaQueryData(size: env.screenSize);
    case 'FlutterFlowTheme.of' || 'AppTheme.of':
      return env.flutterFlow ?? unknown;
    case 'ImageFilter.blur':
      return ImageFilter.blur(sigmaX: nd('sigmaX') ?? 0, sigmaY: nd('sigmaY') ?? 0);
    case 'AlignmentDirectional':
      final a = _d(p(0)), b = _d(p(1));
      if (a != null && b != null) return Alignment(a, b);
    case 'EdgeInsetsDirectional.fromSTEB':
      final a = [p(0), p(1), p(2), p(3)].map(_d).toList();
      if (a.every((x) => x != null)) return EdgeInsets.fromLTRB(a[0]!, a[1]!, a[2]!, a[3]!);
    case 'EdgeInsetsDirectional.all':
      final v = _d(p(0));
      if (v != null) return EdgeInsets.all(v);
    case 'EdgeInsetsDirectional.symmetric':
      return EdgeInsets.symmetric(horizontal: nd('horizontal') ?? 0, vertical: nd('vertical') ?? 0);
    case 'BorderRadiusDirectional.circular':
      final v = _d(p(0));
      if (v != null) return BorderRadius.circular(v);
    case 'RoundedRectangleBorder':
      return RoundedRectangleBorder(
        borderRadius: nt<BorderRadius>('borderRadius') ?? BorderRadius.zero,
        side: nt<BorderSide>('side') ?? BorderSide.none,
      );
    case 'FontWeight.lerp':
      return unknown;
  }
  // A class of the project, a Flutter call it can't compute here…
  return _evalCode(e.source, env);
}

TextStyle _textStyle(ExprCall e, EvalEnv env, {TextStyle? base}) {
  Object? n(String k) =>
      e.named.containsKey(k) ? _eval(e.named[k]!, env, expectedTypeFor('TextStyle', k)) : null;
  final style = TextStyle(
    fontSize: _d(n('fontSize')),
    color: n('color') is Color ? n('color') as Color : null,
    fontWeight: n('fontWeight') is FontWeight ? n('fontWeight') as FontWeight : null,
    fontStyle: n('fontStyle') is FontStyle ? n('fontStyle') as FontStyle : null,
    height: _d(n('height')),
    letterSpacing: _d(n('letterSpacing')),
    decoration: n('decoration') is TextDecoration ? n('decoration') as TextDecoration : null,
    fontFamily: n('fontFamily') is String ? n('fontFamily') as String : null,
  );
  return base == null ? style : base.merge(style);
}

Map<String, FaIconData>? _faByCode;
Map<int, IconData>? _materialByCode;

/// Font Awesome icon for `family:codePoint` (e.g. `FontAwesomeSolid:61671`).
FaIconData? faByCode(String key) => (_faByCode ??= {
  for (final i in allFontAwesomeIcons.values) '${i.fontFamily}:${i.codePoint}': i,
})[key];

/// Material icon for a code point of the MaterialIcons font.
IconData? materialByCode(int code) =>
    (_materialByCode ??= {for (final i in allMaterialIcons.values) i.codePoint: i})[code];
