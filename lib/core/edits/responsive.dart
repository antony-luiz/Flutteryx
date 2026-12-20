/// Responsive visibility, as FlutterFlow's "Visibility › Responsive":
/// `responsiveVisibility(context: context, phone: false, tablet: false)` in
/// the widget's condition (`if (…)` in a list, `Visibility(visible: …)`
/// elsewhere), next to an ordinary condition with `&&`. Pure Dart.
library;

/// FlutterFlow's breakpoints (`kBreakpointSmall` / `Medium` / `Large`).
const responsiveBreakpoints = (small: 479.0, medium: 767.0, large: 991.0);

/// On which screen sizes a widget shows.
class Responsive {
  const Responsive({
    this.phone = true,
    this.tablet = true,
    this.tabletLandscape = true,
    this.desktop = true,
  });

  final bool phone;
  final bool tablet;
  final bool tabletLandscape;
  final bool desktop;

  /// Shown everywhere (no responsive code needed).
  bool get all => phone && tablet && tabletLandscape && desktop;

  Responsive copyWith({bool? phone, bool? tablet, bool? tabletLandscape, bool? desktop}) =>
      Responsive(
        phone: phone ?? this.phone,
        tablet: tablet ?? this.tablet,
        tabletLandscape: tabletLandscape ?? this.tabletLandscape,
        desktop: desktop ?? this.desktop,
      );

  /// Whether it shows on a screen [width] pixels wide.
  bool shownAt(double width) {
    final b = responsiveBreakpoints;
    if (width < b.small) return phone;
    if (width < b.medium) return tablet;
    if (width < b.large) return tabletLandscape;
    return desktop;
  }

  /// The call, with only the sizes it is hidden on (as FlutterFlow writes).
  String get code {
    final args = [
      'context: context',
      if (!phone) 'phone: false',
      if (!tablet) 'tablet: false',
      if (!tabletLandscape) 'tabletLandscape: false',
      if (!desktop) 'desktop: false',
    ].join(', ');
    return 'responsiveVisibility($args)';
  }
}

/// Splits [code] at its top-level `&&`.
List<String> _andTerms(String code) {
  final out = <String>[];
  var depth = 0, start = 0;
  String? quote;
  for (var i = 0; i < code.length; i++) {
    final ch = code[i];
    if (quote != null) {
      if (ch == r'\') {
        i++;
      } else if (ch == quote) {
        quote = null;
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      quote = ch;
    } else if ('([{'.contains(ch)) {
      depth++;
    } else if (')]}'.contains(ch)) {
      depth--;
    } else if (depth == 0 && code.startsWith('&&', i)) {
      out.add(code.substring(start, i).trim());
      start = i + 2;
      i++;
    }
  }
  out.add(code.substring(start).trim());
  return out.where((t) => t.isNotEmpty).toList();
}

/// The responsive part of a condition, or null when it has none.
Responsive? responsiveOf(String call) {
  final m = RegExp(r'^responsiveVisibility\s*\(([\s\S]*)\)$').firstMatch(call.trim());
  if (m == null) return null;
  bool flag(String name) => RegExp('\\b$name\\s*:\\s*false\\b').firstMatch(m[1]!) == null;
  return Responsive(
    phone: flag('phone'),
    tablet: flag('tablet'),
    tabletLandscape: flag('tabletLandscape'),
    desktop: flag('desktop'),
  );
}

/// A widget's condition as its responsive part and the rest (the ordinary
/// condition, '' when none).
({Responsive responsive, String rest}) splitResponsive(String condition) {
  var resp = const Responsive();
  final rest = <String>[];
  for (final t in _andTerms(condition.trim())) {
    final r = responsiveOf(t);
    if (r != null) {
      resp = r;
    } else {
      rest.add(t);
    }
  }
  var joined = rest.join(' && ');
  // `(a || b)` written back around the responsive call: drop the parentheses.
  if (rest.length == 1 && joined.startsWith('(') && joined.endsWith(')')) {
    final inner = joined.substring(1, joined.length - 1);
    if (_balanced(inner)) joined = inner;
  }
  return (responsive: resp, rest: joined);
}

bool _balanced(String s) {
  var d = 0;
  for (final ch in s.split('')) {
    if (ch == '(') d++;
    if (ch == ')') d--;
    if (d < 0) return false;
  }
  return d == 0;
}

/// The condition for [responsive] and [rest]; null when the widget always
/// shows (no condition at all).
String? joinResponsive(Responsive responsive, String rest) {
  final r = rest.trim();
  final parts = [
    if (!responsive.all) responsive.code,
    if (r.isNotEmpty) _andTerms(r).length == 1 && !_hasTopOr(r) ? r : '($r)',
  ];
  return parts.isEmpty ? null : parts.join(' && ');
}

bool _hasTopOr(String code) {
  var depth = 0;
  for (var i = 0; i < code.length - 1; i++) {
    final ch = code[i];
    if ('([{'.contains(ch)) depth++;
    if (')]}'.contains(ch)) depth--;
    if (depth == 0 && code.startsWith('||', i)) return true;
  }
  return false;
}

/// Flutteryx apps get the same function FlutterFlow has (plain Flutter).
const appResponsiveFile = 'lib/widgets/app_responsive.dart';

const appResponsiveSource = '''
import 'package:flutter/widgets.dart';

// Responsive visibility (written by Flutteryx): the sizes a widget shows on,
// set in Visibilidade › Responsiva.
const kBreakpointSmall = 479.0;
const kBreakpointMedium = 767.0;
const kBreakpointLarge = 991.0;

bool responsiveVisibility({
  required BuildContext context,
  bool phone = true,
  bool tablet = true,
  bool tabletLandscape = true,
  bool desktop = true,
}) {
  final width = MediaQuery.sizeOf(context).width;
  if (width < kBreakpointSmall) {
    return phone;
  } else if (width < kBreakpointMedium) {
    return tablet;
  } else if (width < kBreakpointLarge) {
    return tabletLandscape;
  } else {
    return desktop;
  }
}
''';
