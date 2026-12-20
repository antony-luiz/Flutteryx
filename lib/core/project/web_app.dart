import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import 'app_config.dart';

/// `web/manifest.json` of the project.
const webManifestFile = 'web/manifest.json';

/// `web/index.html` of the project.
const webIndexFile = 'web/index.html';

final _manifestLink = RegExp(r'''[ \t]*<link\s+rel=["']manifest["'][^>]*>[ \t]*\r?\n?''');
final _appleCapable = RegExp(
  r'''(<meta\s+name=["']apple-mobile-web-app-capable["']\s+content=["'])([^"']*)(["'])''',
);
final _themeMeta = RegExp(
  r'''(<meta\s+name=["']theme-color["'][^>]*?content=["'])([^"']*)(["'])''',
);
final _hexColor = RegExp(r'^#[0-9a-fA-F]{6}$');

/// The link preview tags Flutteryx writes in `index.html` (WhatsApp, social
/// networks), between these comments.
const _ogStart = '<!-- Link preview (Flutteryx) -->';
const _ogEnd = '<!-- /Link preview -->';
final _ogBlock = RegExp(
  '[ \\t]*${RegExp.escape(_ogStart)}[\\s\\S]*?${RegExp.escape(_ogEnd)}[ \\t]*\\r?\\n?',
);

/// Base name of the link preview image in `web/` (`og-image.png`…).
const webShareImageName = 'og-image';

/// How the installed web app opens (`display` of the manifest).
enum WebDisplay {
  /// Its own window, without the browser's address bar.
  standalone('standalone'),

  /// The whole screen, without the system bars.
  fullscreen('fullscreen'),

  /// Its own window with a few browser buttons (back, reload).
  minimalUi('minimal-ui');

  const WebDisplay(this.value);
  final String value;

  static WebDisplay of(String? v) =>
      values.where((d) => d.value == v).firstOrNull ?? WebDisplay.standalone;
}

/// Screen orientation of the installed web app (`orientation`).
enum WebOrientation {
  any('any'),
  portrait('portrait-primary'),
  landscape('landscape-primary');

  const WebOrientation(this.value);
  final String value;

  static WebOrientation of(String? v) {
    if (v == null || v == 'any' || v == 'natural') return WebOrientation.any;
    if (v.startsWith('portrait')) return WebOrientation.portrait;
    if (v.startsWith('landscape')) return WebOrientation.landscape;
    return WebOrientation.any;
  }
}

/// Configurações do app › Web: whether the web app can be installed (PWA)
/// and the fields of `web/manifest.json` the browser uses for it.
class WebAppConfig {
  const WebAppConfig({
    this.installable = true,
    this.name = '',
    this.shortName = '',
    this.description = '',
    this.display = WebDisplay.standalone,
    this.orientation = WebOrientation.any,
    this.themeColor = '#0175C2',
    this.backgroundColor = '#0175C2',
    this.startUrl = '.',
    this.siteUrl = '',
    this.shareImage = '',
  });

  /// `index.html` links the manifest (the browser offers "Install app").
  final bool installable;
  final String name;
  final String shortName;
  final String description;
  final WebDisplay display;
  final WebOrientation orientation;

  /// `#RRGGBB`.
  final String themeColor;

  /// `#RRGGBB`.
  final String backgroundColor;
  final String startUrl;

  /// Address of the published site (`https://meu-app.netlify.app`): link
  /// previews need the image's full address.
  final String siteUrl;

  /// The link preview image, a file in `web/` (`og-image.png`), or ''.
  final String shareImage;

  /// Full address of [shareImage] ([siteUrl] + file), or the file alone.
  String get shareImageUrl {
    final base = siteUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    return base.isEmpty ? shareImage : '$base/$shareImage';
  }

  WebAppConfig copyWith({
    bool? installable,
    String? name,
    String? shortName,
    String? description,
    WebDisplay? display,
    WebOrientation? orientation,
    String? themeColor,
    String? backgroundColor,
    String? startUrl,
    String? siteUrl,
    String? shareImage,
  }) => WebAppConfig(
    installable: installable ?? this.installable,
    name: name ?? this.name,
    shortName: shortName ?? this.shortName,
    description: description ?? this.description,
    display: display ?? this.display,
    orientation: orientation ?? this.orientation,
    themeColor: themeColor ?? this.themeColor,
    backgroundColor: backgroundColor ?? this.backgroundColor,
    startUrl: startUrl ?? this.startUrl,
    siteUrl: siteUrl ?? this.siteUrl,
    shareImage: shareImage ?? this.shareImage,
  );

  @override
  bool operator ==(Object other) =>
      other is WebAppConfig &&
      other.installable == installable &&
      other.name == name &&
      other.shortName == shortName &&
      other.description == description &&
      other.display == display &&
      other.orientation == orientation &&
      other.themeColor.toUpperCase() == themeColor.toUpperCase() &&
      other.backgroundColor.toUpperCase() == backgroundColor.toUpperCase() &&
      other.startUrl == startUrl &&
      other.siteUrl == siteUrl &&
      other.shareImage == shareImage;

  @override
  int get hashCode => Object.hash(
    installable,
    name,
    shortName,
    description,
    display,
    orientation,
    themeColor.toUpperCase(),
    backgroundColor.toUpperCase(),
    startUrl,
    siteUrl,
    shareImage,
  );

  static Map<String, dynamic> _manifest(String? text) {
    if (text == null) return {};
    try {
      final j = jsonDecode(text);
      return j is Map<String, dynamic> ? j : {};
    } catch (_) {
      return {};
    }
  }

  /// Reads the config from the web files ([file]: relative path → text);
  /// null when the project has no `web/index.html`.
  static WebAppConfig? read(String? Function(String rel) file, {String fallbackName = ''}) {
    final index = file(webIndexFile);
    if (index == null) return null;
    final m = _manifest(file(webManifestFile));
    String str(String key, String def) {
      final v = m[key];
      return v is String && v.trim().isNotEmpty ? v : def;
    }

    String color(String key) {
      final v = str(key, '#0175C2');
      return _hexColor.hasMatch(v) ? v.toUpperCase() : '#0175C2';
    }

    final name = str('name', fallbackName);
    // The link preview block: the site's address and the image.
    final og = _ogBlock.firstMatch(index)?[0] ?? '';
    String meta(String property) =>
        RegExp('property="${RegExp.escape(property)}"\\s+content="([^"]*)"').firstMatch(og)?[1] ??
        '';
    final image = meta('og:image');
    final imageFile = image.isEmpty ? '' : image.split('/').last;
    return WebAppConfig(
      installable: _manifestLink.hasMatch(index) && file(webManifestFile) != null,
      name: name,
      shortName: str('short_name', name),
      description: str('description', ''),
      display: WebDisplay.of(m['display']?.toString()),
      orientation: WebOrientation.of(m['orientation']?.toString()),
      themeColor: color('theme_color'),
      backgroundColor: color('background_color'),
      startUrl: str('start_url', '.'),
      siteUrl: _unescape(meta('og:url')),
      shareImage: _unescape(imageFile),
    );
  }

  /// Null when the config can be saved, else the reason.
  String? get error {
    if (name.trim().isEmpty) return tr('Dê um nome ao app.');
    if (!_hexColor.hasMatch(themeColor) || !_hexColor.hasMatch(backgroundColor)) {
      return tr('Cores no formato #RRGGBB.');
    }
    final url = siteUrl.trim();
    if (url.isNotEmpty && !RegExp(r'^https?://[^\s/$.?#].[^\s]*$').hasMatch(url)) {
      return tr('Endereço do site no formato https://meu-app.com.');
    }
    return null;
  }

  /// Writes the manifest and `index.html` into [plan]. The manifest keeps
  /// the keys it already had (icons, ids...); without one it is created with
  /// the icons in `web/icons` ([iconFiles]: file names found there).
  void write(AppConfigPlan plan, {List<String> iconFiles = const []}) {
    final index = plan.text(webIndexFile);
    if (index == null) return;
    final current = plan.text(webManifestFile);
    final m = _manifest(current);
    final fresh = current == null;
    m['name'] = name.trim();
    m['short_name'] = shortName.trim().isEmpty ? name.trim() : shortName.trim();
    m['start_url'] = startUrl.trim().isEmpty ? '.' : startUrl.trim();
    m['display'] = display.value;
    m['background_color'] = backgroundColor.toUpperCase();
    m['theme_color'] = themeColor.toUpperCase();
    if (description.trim().isEmpty) {
      m.remove('description');
    } else {
      m['description'] = description.trim();
    }
    m['orientation'] = orientation.value;
    m.putIfAbsent('prefer_related_applications', () => false);
    if (fresh || m['icons'] is! List) m['icons'] = _icons(iconFiles);
    final out = '${const JsonEncoder.withIndent('    ').convert(m)}\n';
    // Untouched values keep the file as it was (spacing, key order).
    final before = _manifest(current);
    if (current == null || jsonEncode(before) != jsonEncode(m)) plan.set(webManifestFile, out);

    var html = index;
    if (installable && !_manifestLink.hasMatch(html)) {
      html = _insertInHead(html, '<link rel="manifest" href="manifest.json">');
    } else if (!installable) {
      html = html.replaceAll(_manifestLink, '');
    }
    html = html.replaceAllMapped(
      _appleCapable,
      (x) => '${x[1]}${installable ? 'yes' : 'no'}${x[3]}',
    );
    html = html.replaceAllMapped(_themeMeta, (x) => '${x[1]}${themeColor.toUpperCase()}${x[3]}');
    html = html.replaceAll(_ogBlock, '');
    final og = linkPreviewTags();
    if (og != null) {
      final crlf = html.contains('\r\n');
      html = _insertInHead(html, crlf ? og.replaceAll('\n', '\r\n') : og);
    }
    plan.set(webIndexFile, html);
  }

  /// The link preview tags (Open Graph and Twitter) for `index.html`; null
  /// without an image.
  String? linkPreviewTags() {
    if (shareImage.isEmpty) return null;
    final title = _escape(name.trim());
    final desc = _escape(description.trim());
    final url = siteUrl.trim();
    final image = _escape(shareImageUrl);
    return [
      _ogStart,
      '  <meta property="og:type" content="website">',
      if (title.isNotEmpty) '  <meta property="og:title" content="$title">',
      if (desc.isNotEmpty) '  <meta property="og:description" content="$desc">',
      if (url.isNotEmpty) '  <meta property="og:url" content="${_escape(url)}">',
      '  <meta property="og:image" content="$image">',
      '  <meta name="twitter:card" content="summary_large_image">',
      '  <meta name="twitter:image" content="$image">',
      '  $_ogEnd',
    ].join('\n');
  }

  static String _escape(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;');

  static String _unescape(String s) =>
      s.replaceAll('&lt;', '<').replaceAll('&quot;', '"').replaceAll('&amp;', '&');

  static List<Map<String, String>> _icons(List<String> files) {
    final out = <Map<String, String>>[];
    for (final size in [192, 512]) {
      final plain = 'Icon-$size.png';
      final maskable = 'Icon-maskable-$size.png';
      if (files.contains(plain)) {
        out.add({'src': 'icons/$plain', 'sizes': '${size}x$size', 'type': 'image/png'});
      }
      if (files.contains(maskable)) {
        out.add({
          'src': 'icons/$maskable',
          'sizes': '${size}x$size',
          'type': 'image/png',
          'purpose': 'maskable',
        });
      }
    }
    return out;
  }

  static String _insertInHead(String html, String tag) {
    final at = html.indexOf(RegExp('</head>', caseSensitive: false));
    if (at < 0) return html;
    final nl = html.contains('\r\n') ? '\r\n' : '\n';
    return '${html.substring(0, at)}  $tag$nl${html.substring(at)}';
  }
}

/// File names in `web/icons` of [root].
List<String> webIconFiles(String root) {
  final d = Directory(p.join(root, 'web', 'icons'));
  if (!d.existsSync()) return const [];
  return [for (final f in d.listSync().whereType<File>()) p.basename(f.path)];
}
