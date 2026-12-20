// Accessibility and responsiveness hints for a page or component: texts too
// small to read, touch areas too small to hit, icon buttons a screen reader
// can't name, text with little contrast against its background and fixed
// widths that don't fit a phone. Static checks on the widget tree: they
// point at what is written in the code, never at runtime values.

import 'dart:math' as math;

import '../../app/i18n.dart';
import '../model/loom_expr.dart';
import '../model/loom_node.dart';

class AccessibilityIssue {
  const AccessibilityIssue(this.node, this.message);
  final LoomNode node;
  final String message;
}

/// Smallest text size that reads comfortably on a phone.
const minTextSize = 11;

/// Smallest comfortable touch area (Material asks for 48, Apple for 44).
const minTouchSize = 40;

/// Narrowest phone the app should fit without cutting content.
const narrowPhoneWidth = 360;

/// A fixed width above this means the screen was designed for a computer.
const desktopWidth = 700;

/// WCAG contrast below this is hard to read (3 for large text, 4.5 normal).
const minContrast = 3.0;

/// An InkWell / GestureDetector around a single child (a clickable area).
/// Kept here, without the action codecs, so the command-line checker stays
/// free of Flutter.
bool _isClickWrapper(LoomNode n) =>
    (n.type == 'InkWell' || n.type == 'GestureDetector') &&
    n.children.length == 1 &&
    n.children.single.parentSlot == 'child';

num? _number(LoomExpr? e) => e is ExprLiteral && e.value is num ? e.value! as num : null;

LoomExpr? _named(LoomExpr? call, String name) => call is ExprCall ? call.named[name] : null;

/// `Color(0xFF112233)` / `const Color(0xFF112233)` → its ARGB value.
int? _color(LoomExpr? e) {
  final m = RegExp(r'^(?:const\s+)?Color\(0x([0-9A-Fa-f]{8})\)$')
      .firstMatch(e?.source.trim() ?? '');
  return m == null ? null : int.parse(m[1]!, radix: 16);
}

double _luminance(int argb) {
  double channel(int v) {
    final c = v / 255;
    return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel((argb >> 16) & 0xFF) +
      0.7152 * channel((argb >> 8) & 0xFF) +
      0.0722 * channel(argb & 0xFF);
}

/// WCAG contrast ratio between two opaque colors (1 to 21).
double contrastRatio(int a, int b) {
  final la = _luminance(a), lb = _luminance(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// The color painted behind [n]: the nearest ancestor with a solid color
/// written in the code (Container / Card / Material / Scaffold).
int? _backgroundOf(LoomNode n) {
  for (var p = n.parent; p != null; p = p.parent) {
    final direct =
        _color(p.props['color']?.value) ??
        _color(p.props['backgroundColor']?.value) ??
        _color(_named(p.props['decoration']?.value, 'color'));
    if (direct != null) return (direct >> 24) == 0xFF ? direct : null;
  }
  return null;
}

/// What makes [root] harder to use, in the order of the tree.
List<AccessibilityIssue> accessibilityIssues(LoomNode root) {
  final out = <AccessibilityIssue>[];
  final all = [root, ...root.descendants];
  // A screen laid out for a computer (something wider than any phone) is not
  // told that its widths don't fit a phone.
  final desktop = all.any((n) => (_number(n.props['width']?.value) ?? 0) > desktopWidth);
  for (final n in all) {
    if (n.kind != LoomNodeKind.widget) continue;
    final style = n.props['style']?.value;
    if (n.type == 'Text' || n.type == 'SelectableText') {
      final size = _number(_named(style, 'fontSize'));
      if (size != null && size < minTextSize) {
        out.add(
          AccessibilityIssue(
            n,
            trf('texto com {0} px é pequeno demais para ler; use {1} ou mais.', [
              size,
              minTextSize + 1,
            ]),
          ),
        );
      }
      final fg = _color(_named(style, 'color'));
      final bg = _backgroundOf(n);
      if (fg != null && bg != null && (fg >> 24) == 0xFF) {
        final ratio = contrastRatio(fg, bg);
        if (ratio < minContrast) {
          out.add(
            AccessibilityIssue(
              n,
              trf(
                'pouco contraste entre o texto e o fundo ({0}:1); o mínimo para ler bem é '
                '{1}:1.',
                [ratio.toStringAsFixed(1), minContrast.toStringAsFixed(0)],
              ),
            ),
          );
        }
      }
    }
    if (n.type == 'IconButton' && !n.props.containsKey('tooltip')) {
      out.add(
        AccessibilityIssue(
          n,
          tr('botão só com ícone sem `tooltip`: quem usa leitor de tela não sabe o que ele faz.'),
        ),
      );
    }
    // A click wrapper around a small box.
    if (_isClickWrapper(n)) {
      final child = n.children.single;
      final w = _number(child.props['width']?.value);
      final h = _number(child.props['height']?.value);
      if (w != null && h != null && (w < minTouchSize || h < minTouchSize)) {
        out.add(
          AccessibilityIssue(
            child,
            trf('área de toque de {0}x{1} é pequena; use pelo menos 44x44.', [w, h]),
          ),
        );
      }
    }
    final width = _number(n.props['width']?.value);
    if (!desktop && width != null && width > narrowPhoneWidth && n.type != 'Image.network') {
      out.add(
        AccessibilityIssue(
          n,
          trf(
            'largura fixa de {0} não cabe em celulares estreitos ({1}); use % da tela, '
            '"ocupar tudo" ou uma largura máxima.',
            [width, narrowPhoneWidth],
          ),
        ),
      );
    }
  }
  return out;
}
