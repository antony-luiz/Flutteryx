import 'dart:io';
import 'dart:math' show max, min;
import 'dart:ui' show Color;

import 'package:path/path.dart' as p;

import '../codec/material_names.dart' show materialColors;
import '../edits/app_splash_codec.dart';
import 'app_config.dart';

/// The launch screen a project shows, read from its files without opening
/// it (start screen miniatures): its background and image.
class ProjectSplash {
  const ProjectSplash({this.color, this.image, this.size});

  /// Background (null: it couldn't be worked out, e.g. a variable).
  final Color? color;

  /// Absolute path of the image, when it has one that exists.
  final String? image;

  /// Image size as a share of the screen, when the project sets one.
  final double? size;
}

/// The launch screen in use in the project at [root], the one seen last
/// before the app: FlutterFlow's launch image, else the launch screen drawn
/// by Flutter (AppSplash), else the native splash. Null when it has none.
ProjectSplash? readProjectSplash(String root) {
  String? read(String rel) {
    final f = File(p.join(root, rel));
    try {
      return f.existsSync() ? f.readAsStringSync() : null;
    } catch (_) {
      return null;
    }
  }

  String? image(String? asset) {
    if (asset == null || asset.isEmpty) return null;
    final f = p.normalize(p.join(root, asset));
    return File(f).existsSync() ? f : null;
  }

  final theme = _themeColors(read);
  final main = read('lib/main.dart');

  // FlutterFlow: the image of the loading branch in nav.dart.
  final ff = FfSplash.read(main ?? '', read('lib/flutter_flow/nav/nav.dart'));
  if (ff != null && (ff.image != null || ff.color != null)) {
    return ProjectSplash(
      color: _colorOf(ff.color, theme, main),
      image: image(ff.image),
      size: ff.size,
    );
  }

  // The launch screen drawn by Flutter.
  final app = read(appSplashFile);
  if (app != null) {
    final s = appSplashSettingsOf(app);
    return ProjectSplash(
      color: _colorOf(s.color, theme, main),
      image: image(s.image),
      size: s.size,
    );
  }

  // The native splash (flutter_native_splash).
  final ns = NativeSplash.read(read, hasPackage: true);
  if (ns != null && (ns.color != null || ns.image != null)) {
    return ProjectSplash(color: _colorOf(ns.color, theme, main), image: image(ns.image));
  }
  return null;
}

/// [color] when it shows against [background], for drawing the generic
/// screen in a launch screen's color; null when it would vanish (e.g. black
/// on a dark miniature), so the usual gray outline stays.
Color? splashTint(Color? color, Color background) {
  if (color == null) return null;
  final a = color.computeLuminance();
  final b = background.computeLuminance();
  return (max(a, b) + 0.05) / (min(a, b) + 0.05) < 1.6 ? null : color;
}

/// Light theme colors by name (`primaryBackground` → color), from the
/// FlutterFlow theme or the app's AppTheme (`late Color x = const Color(…)`
/// in LightModeTheme).
Map<String, Color> _themeColors(String? Function(String) read) {
  for (final rel in ['lib/flutter_flow/flutter_flow_theme.dart', 'lib/theme/app_theme.dart']) {
    final src = read(rel);
    if (src == null) continue;
    final at = src.indexOf('class LightModeTheme');
    if (at < 0) continue;
    final end = src.indexOf('\nclass ', at + 1);
    final body = src.substring(at, end < 0 ? src.length : end);
    return {
      for (final m in RegExp(
        r'late Color (\w+) = (?:const )?Color\(0x([0-9a-fA-F]{8})\)',
      ).allMatches(body))
        m[1]!: Color(int.parse(m[2]!, radix: 16)),
    };
  }
  return const {};
}

/// The color of [code]: `#RRGGBB`, `Color(0xAARRGGBB)`, `Colors.x`, a theme
/// color (`FlutterFlowTheme.of(context).x`, `AppTheme.of(context).x`,
/// `LightModeTheme().x`) or the app's scaffold background.
Color? _colorOf(String? code, Map<String, Color> theme, String? main, [int depth = 0]) {
  if (code == null || depth > 3) return null;
  final c = code.replaceAll(RegExp(r'\s'), '');
  final hex = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(c);
  if (hex != null) return Color(0xFF000000 | int.parse(hex[1]!, radix: 16));
  final argb = RegExp(r'^(?:const)?Color\(0x([0-9a-fA-F]{8})\)$').firstMatch(c);
  if (argb != null) return Color(int.parse(argb[1]!, radix: 16));
  final named = RegExp(r'^Colors\.(\w+)$').firstMatch(c);
  if (named != null) return materialColors[named[1]];
  if (c == 'Theme.of(context).scaffoldBackgroundColor' && main != null) {
    final m = RegExp(r'scaffoldBackgroundColor:\s*([^,\n]+)').firstMatch(main);
    if (m == null) return null;
    // The last argument takes the calls' closing parens along: drop them.
    var v = m[1]!.trim().replaceFirst(RegExp(r';$'), '');
    while (v.endsWith(')') && ')'.allMatches(v).length > '('.allMatches(v).length) {
      v = v.substring(0, v.length - 1).trim();
    }
    return _colorOf(v, theme, main, depth + 1);
  }
  final themed = RegExp(r'^(?:\w+\.of\(context\)|LightModeTheme\(\))\.(\w+)$').firstMatch(c);
  if (themed != null) return theme[themed[1]];
  return null;
}
