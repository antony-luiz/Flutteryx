import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/app_config.dart';
import 'package:flutterloom/core/project/web_app.dart';

const _index = '''<!DOCTYPE html>
<html>
<head>
  <meta name="apple-mobile-web-app-capable" content="yes">
  <meta name="apple-mobile-web-app-title" content="loja">
  <meta name="theme-color" content="#0175C2">
  <title>loja</title>
  <link rel="manifest" href="manifest.json">
</head>
<body></body>
</html>
''';

const _manifest = '''{
    "name": "loja",
    "short_name": "loja",
    "start_url": ".",
    "display": "standalone",
    "background_color": "#0175C2",
    "theme_color": "#0175C2",
    "description": "A new Flutter project.",
    "orientation": "portrait-primary",
    "prefer_related_applications": false,
    "icons": [{"src": "icons/Icon-192.png", "sizes": "192x192", "type": "image/png"}]
}
''';

/// Configurações do app › Web: reading and writing web/manifest.json and the
/// manifest link of web/index.html (install as an app, PWA).
void main() {
  AppConfigPlan plan(Map<String, String> files) => AppConfigPlan((rel) => files[rel]);

  test('reads the manifest of a flutter create project', () {
    final files = {webIndexFile: _index, webManifestFile: _manifest};
    final cfg = WebAppConfig.read((rel) => files[rel])!;
    expect(cfg.installable, isTrue);
    expect(cfg.name, 'loja');
    expect(cfg.display, WebDisplay.standalone);
    expect(cfg.orientation, WebOrientation.portrait);
    expect(cfg.themeColor, '#0175C2');
    expect(cfg.startUrl, '.');
  });

  test('no web/index.html: no config', () {
    expect(WebAppConfig.read((_) => null), isNull);
  });

  test('saving unchanged values touches nothing', () {
    final files = {webIndexFile: _index, webManifestFile: _manifest};
    final pl = plan(files);
    WebAppConfig.read((rel) => files[rel])!.write(pl);
    expect(pl.changes, isEmpty);
  });

  test('writes the fields and keeps the icons', () {
    final files = {webIndexFile: _index, webManifestFile: _manifest};
    final cfg = WebAppConfig.read((rel) => files[rel])!.copyWith(
      name: 'Minha Loja',
      shortName: 'Loja',
      description: '',
      display: WebDisplay.fullscreen,
      orientation: WebOrientation.any,
      themeColor: '#112233',
      backgroundColor: '#ffffff',
    );
    final pl = plan(files);
    cfg.write(pl);
    final m = jsonDecode(pl.changes[webManifestFile]!) as Map;
    expect(m['name'], 'Minha Loja');
    expect(m['short_name'], 'Loja');
    expect(m.containsKey('description'), isFalse);
    expect(m['display'], 'fullscreen');
    expect(m['orientation'], 'any');
    expect(m['theme_color'], '#112233');
    expect(m['background_color'], '#FFFFFF');
    expect((m['icons'] as List).single['src'], 'icons/Icon-192.png');
    expect(pl.changes[webIndexFile], contains('name="theme-color" content="#112233"'));
    final back = WebAppConfig.read((rel) => pl.changes[rel] ?? files[rel])!;
    expect(back, cfg);
  });

  test('turning install off removes the manifest link, on puts it back', () {
    final files = {webIndexFile: _index, webManifestFile: _manifest};
    final off = plan(files);
    WebAppConfig.read((rel) => files[rel])!.copyWith(installable: false).write(off);
    final html = off.changes[webIndexFile]!;
    expect(html, isNot(contains('rel="manifest"')));
    expect(html, contains('apple-mobile-web-app-capable" content="no"'));
    expect(html, contains('<title>loja</title>\n</head>'));
    // The manifest stays, so the values come back with the switch.
    expect(off.changes.containsKey(webManifestFile), isFalse);
    final offFiles = {...files, webIndexFile: html};
    final read = WebAppConfig.read((rel) => offFiles[rel])!;
    expect(read.installable, isFalse);

    final on = plan(offFiles);
    read.copyWith(installable: true).write(on);
    expect(
      on.changes[webIndexFile],
      contains('  <link rel="manifest" href="manifest.json">\n</head>'),
    );
    expect(on.changes[webIndexFile], contains('apple-mobile-web-app-capable" content="yes"'));
  });

  test('a missing manifest is created with the icons of web/icons', () {
    final files = {webIndexFile: _index.replaceAll(RegExp(r'  <link rel="manifest"[^\n]*\n'), '')};
    final cfg = WebAppConfig.read((rel) => files[rel], fallbackName: 'loja')!;
    expect(cfg.installable, isFalse);
    final pl = plan(files);
    cfg
        .copyWith(installable: true)
        .write(pl, iconFiles: ['Icon-192.png', 'Icon-512.png', 'Icon-maskable-512.png']);
    final m = jsonDecode(pl.changes[webManifestFile]!) as Map;
    expect(m['name'], 'loja');
    expect(
      [for (final i in m['icons'] as List) i['src']],
      ['icons/Icon-192.png', 'icons/Icon-512.png', 'icons/Icon-maskable-512.png'],
    );
  });

  test('validation', () {
    expect(const WebAppConfig(name: 'x').error, isNull);
    expect(const WebAppConfig(name: '').error, isNotNull);
    expect(const WebAppConfig(name: 'x', themeColor: 'blue').error, isNotNull);
  });

  test('link preview: image, title and description in index.html, read back', () {
    final files = {webIndexFile: _index, webManifestFile: _manifest};
    final p = plan(files);
    final cfg = WebAppConfig.read((rel) => files[rel])!.copyWith(
      description: 'Loja "da Ana" & cia',
      siteUrl: 'https://loja.netlify.app/',
      shareImage: 'og-image.png',
    );
    cfg.write(p);
    final html = p.changes[webIndexFile]!;
    expect(
      html,
      contains('<meta property="og:image" content="https://loja.netlify.app/og-image.png">'),
    );
    expect(html, contains('<meta property="og:title" content="loja">'));
    expect(html, contains('content="Loja &quot;da Ana&quot; &amp; cia"'));
    expect(html, contains('<meta name="twitter:card" content="summary_large_image">'));
    expect(html.indexOf('og:image'), lessThan(html.indexOf('</head>')));
    final again = WebAppConfig.read((rel) => p.changes[rel] ?? files[rel])!;
    expect(again.siteUrl, 'https://loja.netlify.app/');
    expect(again.shareImage, 'og-image.png');

    // Saved again: one block. Without the image: none.
    final p2 = plan({...files, ...p.changes});
    again.write(p2);
    final twice = p2.changes[webIndexFile] ?? p.changes[webIndexFile]!;
    expect('og:image'.allMatches(twice).length, 1);
    final p3 = plan({...files, ...p.changes});
    again.copyWith(shareImage: '').write(p3);
    expect(p3.changes[webIndexFile], isNot(contains('og:')));
    expect(p3.changes[webIndexFile], _index);
  });

  test('link preview: the site address must be a web address', () {
    expect(const WebAppConfig(name: 'x', siteUrl: 'loja.com').error, isNotNull);
    expect(const WebAppConfig(name: 'x', siteUrl: 'https://loja.com').error, isNull);
  });
}
