import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;

import '../model/loom_node.dart';

/// Configurações do app › Links diretos: a page opened by a link
/// (`meuapp://app/produto?id=3` or `https://site.com/produto?id=3`).
class DeepLinkConfig {
  const DeepLinkConfig({
    this.enabled = false,
    this.scheme = '',
    this.domain = '',
    this.teamId = '',
    this.sha256 = '',
    this.paths = const {},
  });

  final bool enabled;

  /// The app's own scheme (`meuapp` → `meuapp://app/produto`).
  final String scheme;

  /// The site's domain (`loja.com.br`): https links open the app (Android App
  /// Links, iOS Universal Links). Optional.
  final String domain;

  /// Apple Team ID (iOS universal links).
  final String teamId;

  /// SHA-256 fingerprint of the Android signing certificate (App Links).
  final String sha256;

  /// Page class → path (`DetailsPage` → `/details`).
  final Map<String, String> paths;

  static const file = '.flutteryx/deep_links.json';

  DeepLinkConfig copyWith({
    bool? enabled,
    String? scheme,
    String? domain,
    String? teamId,
    String? sha256,
    Map<String, String>? paths,
  }) => DeepLinkConfig(
    enabled: enabled ?? this.enabled,
    scheme: scheme ?? this.scheme,
    domain: domain ?? this.domain,
    teamId: teamId ?? this.teamId,
    sha256: sha256 ?? this.sha256,
    paths: paths ?? this.paths,
  );

  static DeepLinkConfig read(String root) {
    try {
      final f = File(p.join(root, file));
      if (!f.existsSync()) return const DeepLinkConfig();
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      return DeepLinkConfig(
        enabled: j['enabled'] == true,
        scheme: '${j['scheme'] ?? ''}',
        domain: '${j['domain'] ?? ''}',
        teamId: '${j['teamId'] ?? ''}',
        sha256: '${j['sha256'] ?? ''}',
        paths: {for (final e in (j['paths'] as Map? ?? const {}).entries) '${e.key}': '${e.value}'},
      );
    } catch (_) {
      return const DeepLinkConfig();
    }
  }

  String toJson() => const JsonEncoder.withIndent('  ').convert({
    'enabled': enabled,
    'scheme': scheme,
    'domain': domain,
    'teamId': teamId,
    'sha256': sha256,
    'paths': paths,
  });
}

/// The app's links file (Flutteryx apps; FlutterFlow apps have go_router).
const deepLinksFile = 'lib/deep_links.dart';

/// A scheme Android and iOS accept: lowercase letters, digits, `+ . -`,
/// starting with a letter.
String schemeOf(String text) {
  final s = text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9+.\-]'), '');
  final t = s.replaceFirst(RegExp(r'^[^a-z]+'), '');
  return t.isEmpty ? 'meuapp' : t;
}

/// A bare domain (`https://loja.com/x` → `loja.com`).
String domainOf(String text) {
  var d = text.trim().toLowerCase();
  d = d.replaceFirst(RegExp(r'^[a-z]+://'), '');
  d = d.split('/').first.split('?').first;
  return d;
}

/// `/produto-detalhe` for `ProdutoDetalhePage` (or `…PageWidget`).
String defaultLinkPath(String className) {
  var n = className.replaceFirst(RegExp(r'Widget$'), '').replaceFirst(RegExp(r'Page$'), '');
  if (n.isEmpty) n = className;
  final kebab = n
      .replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => '-${m[1]}')
      .toLowerCase();
  return '/$kebab';
}

/// A path the router accepts: starts with `/`, no spaces or `?`.
String cleanLinkPath(String text) {
  var s = text.trim().split('?').first.replaceAll(RegExp(r'\s+'), '-');
  if (!s.startsWith('/')) s = '/$s';
  return s.length > 1 && s.endsWith('/') ? s.substring(0, s.length - 1) : s;
}

/// The value of [param] read from the link's query (`?id=3`), or null when
/// a link can't give it (a type other than text, number or yes/no).
String? linkArgDart(WidgetParam param) {
  final t = (param.type ?? 'dynamic').replaceAll(' ', '');
  final nullable = t.endsWith('?');
  final base = nullable ? t.substring(0, t.length - 1) : t;
  final q = "q['${param.name}']";
  return switch (base) {
    'String' => nullable ? q : "$q ?? ''",
    'int' => nullable ? 'int.tryParse($q ?? \'\')' : 'int.tryParse($q ?? \'\') ?? 0',
    'double' => nullable ? 'double.tryParse($q ?? \'\')' : 'double.tryParse($q ?? \'\') ?? 0',
    'bool' => "$q == 'true'",
    _ => null,
  };
}

/// Whether a page can be opened by a link: each required value can come
/// from the link (text, number, yes/no).
bool isLinkable(WidgetClassInfo page) =>
    page.params.where((x) => x.isRequired).every((x) => linkArgDart(x) != null);

/// The `?id=…` part of a link to [page] (its required values).
String linkQueryOf(WidgetClassInfo page) {
  final req = page.params.where((x) => x.isRequired && x.name != 'key').toList();
  if (req.isEmpty) return '';
  return '?${req.map((x) => '${x.name}=…').join('&')}';
}

/// One page in `lib/deep_links.dart`.
class DeepLinkPage {
  const DeepLinkPage(this.page, this.importPath, this.path, {this.constCtor = true});
  final WidgetClassInfo page;
  final String importPath;
  final String path;

  /// The page's constructor is `const`.
  final bool constCtor;
}

List<String> _linkArgs(WidgetClassInfo page) => [
  for (final prm in page.params.where((y) => y.isRequired && y.name != 'key'))
    prm.isNamed ? '${prm.name}: ${linkArgDart(prm)}' : linkArgDart(prm)!,
];

/// `lib/deep_links.dart`: `deepLinkRoute` opens the page of a link path
/// (MaterialApp's `onGenerateRoute`); the home page answers `/`.
String deepLinksSource(List<DeepLinkPage> pages) {
  final b = StringBuffer()
    ..writeln('// Links diretos: the page each link opens (Configurações do app › Links')
    ..writeln('// diretos, in Flutteryx). `/produto?id=3` opens ProdutoPage(id: 3).')
    ..writeln("import 'package:flutter/material.dart';")
    ..writeln();
  final imports = {for (final x in pages) x.importPath}.toList()..sort();
  for (final i in imports) {
    b.writeln("import '$i';");
  }
  b
    ..writeln()
    ..writeln('/// The path of each page opened by a link.')
    ..writeln('const deepLinkPaths = <String, String>{');
  for (final x in pages) {
    b.writeln("  '${x.page.name}': '${x.path}',");
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('/// The route of a link (`settings.name` is its path and query); null')
    ..writeln('/// for an unknown path.')
    ..writeln('Route<dynamic>? deepLinkRoute(RouteSettings settings) {')
    ..writeln("  final uri = Uri.parse(settings.name ?? '/');");
  // Read only when a page takes values from the link (`?id=3`).
  if (pages.any((x) => _linkArgs(x.page).isNotEmpty)) {
    b.writeln('  final q = uri.queryParameters;');
  }
  b.writeln('  final Widget? page = switch (uri.path) {');
  for (final x in pages) {
    final args = _linkArgs(x.page);
    final ctor = args.isEmpty
        ? '${x.constCtor ? 'const ' : ''}${x.page.name}()'
        : '${x.page.name}(${args.join(', ')})';
    b.writeln("    '${x.path}' => $ctor,");
  }
  b
    ..writeln('    _ => null,')
    ..writeln('  };')
    ..writeln('  if (page == null) return null;')
    ..writeln('  return MaterialPageRoute(settings: settings, builder: (_) => page);')
    ..writeln('}');
  return '$b';
}

const urlStrategyImport = 'package:flutter_web_plugins/url_strategy.dart';

/// main.dart with the MaterialApp answering links (`onGenerateRoute:
/// deepLinkRoute`) and, with [pathUrls], web addresses without `#`
/// (`usePathUrlStrategy()`). Null when there is no MaterialApp to wire.
String? wireDeepLinksInMain(String main, {required bool pathUrls}) {
  var out = main;
  if (!out.contains('deepLinkRoute')) {
    final open = _materialAppOpen(out);
    if (open == null) return null;
    out = out.replaceRange(open, open, 'onGenerateRoute: deepLinkRoute, ');
    out = _ensureImport(out, 'deep_links.dart');
  }
  if (pathUrls && !out.contains('usePathUrlStrategy()')) {
    final body = _mainBodyOpen(out);
    if (body != null) {
      out = out.replaceRange(body, body, '\n  usePathUrlStrategy();');
      out = _ensureImport(out, urlStrategyImport);
    }
  }
  return out;
}

/// main.dart without what [wireDeepLinksInMain] added.
String unwireDeepLinksInMain(String main) => main
    .replaceAll(RegExp(r'onGenerateRoute:\s*deepLinkRoute,\s*'), '')
    .replaceAll(RegExp(r"import 'deep_links\.dart';\r?\n"), '');

int? _materialAppOpen(String src) {
  final unit = parseString(content: src, throwIfDiagnostics: false).unit;
  int? found;
  void visit(AstNode n) {
    if (found != null) return;
    if (n is InstanceCreationExpression &&
        n.constructorName.type.name.lexeme == 'MaterialApp' &&
        n.constructorName.name == null) {
      found = n.argumentList.leftParenthesis.end;
      return;
    }
    if (n is MethodInvocation && n.target == null && n.methodName.name == 'MaterialApp') {
      found = n.argumentList.leftParenthesis.end;
      return;
    }
    for (final c in n.childEntities) {
      if (c is AstNode) visit(c);
    }
  }

  visit(unit);
  return found;
}

int? _mainBodyOpen(String src) {
  final unit = parseString(content: src, throwIfDiagnostics: false).unit;
  for (final d in unit.declarations) {
    if (d is FunctionDeclaration && d.name.lexeme == 'main') {
      final body = d.functionExpression.body;
      if (body is BlockFunctionBody) return body.block.leftBracket.end;
    }
  }
  return null;
}

String _ensureImport(String src, String uri) {
  if (src.contains("import '$uri'")) return src;
  final eol = src.contains('\r\n') ? '\r\n' : '\n';
  final last = RegExp(r"^import [^\n]*;\r?$", multiLine: true).allMatches(src).lastOrNull;
  if (last == null) return "import '$uri';$eol$src";
  return src.replaceRange(last.end, last.end, "${eol}import '$uri';");
}

// ------------------------------------------------------------------ Android

const _start = 'flutteryx:deep-links';
const _end = '/flutteryx:deep-links';

String _dropBlock(String src, String open, String close) {
  final re = RegExp('[ \\t]*${RegExp.escape(open)}[\\s\\S]*?${RegExp.escape(close)}\\r?\\n?');
  return src.replaceAll(re, '');
}

/// AndroidManifest.xml with the link filters in MainActivity (the app's
/// scheme, and the https domain verified by App Links); without them when
/// [scheme] and [domain] are empty.
String setAndroidDeepLinks(String manifest, {String scheme = '', String domain = ''}) {
  var out = _dropBlock(manifest, '<!-- $_start -->', '<!-- $_end -->');
  if (scheme.isEmpty && domain.isEmpty) return out;
  final act = RegExp(r'<activity[^>]*android:name="\.MainActivity"[\s\S]*?</activity>')
      .firstMatch(out);
  if (act == null) return out;
  final close = out.lastIndexOf('</activity>', act.end);
  final eol = out.contains('\r\n') ? '\r\n' : '\n';
  const i = '            ';
  final meta = out.contains('flutter_deeplinking_enabled')
      ? ''
      : '        <meta-data android:name="flutter_deeplinking_enabled" android:value="true" />$eol';
  String filter(String data, {bool verify = false}) =>
      '        <intent-filter${verify ? ' android:autoVerify="true"' : ''}>$eol'
      '$i<action android:name="android.intent.action.VIEW" />$eol'
      '$i<category android:name="android.intent.category.DEFAULT" />$eol'
      '$i<category android:name="android.intent.category.BROWSABLE" />$eol'
      '$i$data$eol'
      '        </intent-filter>$eol';
  final block = StringBuffer('        <!-- $_start -->$eol')
    ..write(meta)
    ..write(scheme.isEmpty ? '' : filter('<data android:scheme="$scheme" android:host="app" />'))
    ..write(
      domain.isEmpty
          ? ''
          : filter('<data android:scheme="https" android:host="$domain" />', verify: true),
    )
    ..write('        <!-- $_end -->$eol');
  // Right before `</activity>`, at the start of its line.
  final lineStart = out.lastIndexOf('\n', close) + 1;
  return out.replaceRange(lineStart, lineStart, '$block');
}

// ---------------------------------------------------------------------- iOS

/// Info.plist with the app's scheme (CFBundleURLTypes) and Flutter's deep
/// linking on; without them when [scheme] is empty. Left alone when the app
/// already declares URL types of its own.
String setIosDeepLinks(String plist, {String scheme = ''}) {
  var out = _dropBlock(plist, '<!-- $_start -->', '<!-- $_end -->');
  if (scheme.isEmpty || out.contains('CFBundleURLTypes')) return out;
  final end = out.lastIndexOf('</dict>');
  if (end < 0) return out;
  final eol = out.contains('\r\n') ? '\r\n' : '\n';
  final flag = out.contains('FlutterDeepLinkingEnabled')
      ? ''
      : '\t<key>FlutterDeepLinkingEnabled</key>$eol\t<true/>$eol';
  final block =
      '\t<!-- $_start -->$eol'
      '$flag'
      '\t<key>CFBundleURLTypes</key>$eol'
      '\t<array>$eol'
      '\t\t<dict>$eol'
      '\t\t\t<key>CFBundleURLName</key>$eol'
      '\t\t\t<string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>$eol'
      '\t\t\t<key>CFBundleURLSchemes</key>$eol'
      '\t\t\t<array>$eol'
      '\t\t\t\t<string>$scheme</string>$eol'
      '\t\t\t</array>$eol'
      '\t\t</dict>$eol'
      '\t</array>$eol'
      '\t<!-- $_end -->$eol';
  final lineStart = out.lastIndexOf('\n', end) + 1;
  return out.replaceRange(lineStart, lineStart, block);
}

/// Runner.entitlements with the associated domain of universal links
/// (`applinks:loja.com`); [existing] kept for its other keys.
String iosEntitlements(String? existing, String domain) {
  const key = 'com.apple.developer.associated-domains';
  final entry = '\t<key>$key</key>\n\t<array>\n\t\t<string>applinks:$domain</string>\n\t</array>\n';
  if (existing == null || !existing.contains('<dict>')) {
    return '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
        '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
        '<plist version="1.0">\n<dict>\n$entry</dict>\n</plist>\n';
  }
  final cleaned = existing.replaceAll(
    RegExp('\\s*<key>${RegExp.escape(key)}</key>\\s*<array>[\\s\\S]*?</array>'),
    '',
  );
  final end = cleaned.lastIndexOf('</dict>');
  return '${cleaned.substring(0, end).trimRight()}\n$entry${cleaned.substring(end)}';
}

/// project.pbxproj with the Runner target signing with Runner.entitlements.
String pbxprojWithEntitlements(String pbx) {
  if (pbx.contains('CODE_SIGN_ENTITLEMENTS')) return pbx;
  return pbx.replaceAllMapped(
    RegExp(r'([ \t]*)(INFOPLIST_FILE = Runner/Info\.plist;)'),
    (m) => '${m[1]}CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n${m[1]}${m[2]}',
  );
}

/// The iOS bundle id of the Runner target in project.pbxproj.
String? iosBundleId(String pbx) {
  for (final m in RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = "?([^";]+)"?;').allMatches(pbx)) {
    if (!m[1]!.contains('RunnerTests')) return m[1];
  }
  return null;
}

// ---------------------------------------------------------------------- web

/// `.well-known/assetlinks.json`: the site lets [packageId] open its links.
String assetLinksJson(String packageId, String sha256) =>
    const JsonEncoder.withIndent('  ').convert([
      {
        'relation': ['delegate_permission/common.handle_all_urls'],
        'target': {
          'namespace': 'android_app',
          'package_name': packageId,
          'sha256_cert_fingerprints': [sha256.toUpperCase()],
        },
      },
    ]);

/// `.well-known/apple-app-site-association` for [teamId].[bundleId].
String appleAppSiteAssociation(String teamId, String bundleId) =>
    const JsonEncoder.withIndent('  ').convert({
      'applinks': {
        'apps': <String>[],
        'details': [
          {
            'appID': '$teamId.$bundleId',
            'paths': ['*'],
          },
        ],
      },
    });

/// A SHA-256 fingerprint as `AB:CD:…` (32 bytes), or null.
String? normalizeSha256(String text) {
  final hex = text.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
  if (hex.length != 64) return null;
  return [for (var i = 0; i < 64; i += 2) hex.substring(i, i + 2)].join(':');
}
