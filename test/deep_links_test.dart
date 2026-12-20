import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/project/deep_links.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

const _manifest = '''<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="app">
        <activity
            android:name=".MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''';

const _plist = '''<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
	<key>CFBundleName</key>
	<string>app</string>
</dict>
</plist>
''';

WidgetClassInfo _page(String name, List<WidgetParam> params) => WidgetClassInfo(
  name: name,
  file: 'lib/pages/x.dart',
  isStateful: false,
  span: const SourceSpan(0, 0),
  params: params,
);

/// Configurações do app › Links diretos: the routes of a Flutteryx app, the
/// Android filters, the iOS scheme / associated domain and the site files;
/// turned off, everything goes and the project stays clean.
void main() {
  test('paths, values from the link and the routes file', () {
    expect(defaultLinkPath('ProdutoDetalhePage'), '/produto-detalhe');
    expect(defaultLinkPath('HomePageWidget'), '/home');
    expect(cleanLinkPath(' produto/ '), '/produto');
    expect(schemeOf('Meu App!'), 'meuapp');
    expect(domainOf('https://Loja.com.br/x?y'), 'loja.com.br');
    expect(normalizeSha256('ab' * 32), List.filled(32, 'AB').join(':'));
    expect(normalizeSha256('12'), isNull);

    final produto = _page('ProdutoPage', [
      const WidgetParam('key'),
      const WidgetParam('id', isRequired: true, type: 'int'),
      const WidgetParam('nome', isRequired: true, type: 'String?'),
    ]);
    final mapa = _page('MapaPage', [
      const WidgetParam('pontos', isRequired: true, type: 'List<LatLng>'),
    ]);
    expect(isLinkable(produto), isTrue);
    expect(isLinkable(mapa), isFalse);
    expect(linkQueryOf(produto), '?id=…&nome=…');
    final src = deepLinksSource([DeepLinkPage(produto, 'pages/produto_page.dart', '/produto')]);
    expect(
      src,
      contains("'/produto' => ProdutoPage(id: int.tryParse(q['id'] ?? '') ?? 0, nome: q['nome'])"),
    );
    expect(src, contains('Route<dynamic>? deepLinkRoute(RouteSettings settings)'));
  });

  test('main.dart answers links; turned off it goes back', () {
    const main =
        "import 'package:flutter/material.dart';\n\nvoid main() {\n  runApp(const MaterialApp(home: Home()));\n}\n";
    final wired = wireDeepLinksInMain(main, pathUrls: true)!;
    expect(wired, contains('MaterialApp(onGenerateRoute: deepLinkRoute, home: Home())'));
    expect(wired, contains("import 'deep_links.dart';"));
    expect(wired, contains('usePathUrlStrategy();'));
    expect(wireDeepLinksInMain(wired, pathUrls: true), wired);
    final back = unwireDeepLinksInMain(wired);
    expect(back, isNot(contains('deepLinkRoute')));
    expect(back, isNot(contains('deep_links.dart')));
  });

  test('Android, iOS and the site files', () {
    final on = setAndroidDeepLinks(_manifest, scheme: 'meuapp', domain: 'loja.com');
    expect(on, contains('<data android:scheme="meuapp" android:host="app" />'));
    expect(on, contains('android:autoVerify="true"'));
    expect(on, contains('<data android:scheme="https" android:host="loja.com" />'));
    expect(on, contains('flutter_deeplinking_enabled'));
    expect(on.indexOf('flutteryx:deep-links'), lessThan(on.indexOf('</activity>')));
    // Applied again: one block.
    final again = setAndroidDeepLinks(on, scheme: 'meuapp', domain: 'loja.com');
    expect('flutter_deeplinking_enabled'.allMatches(again).length, 1);
    expect(setAndroidDeepLinks(on), _manifest);

    final ios = setIosDeepLinks(_plist, scheme: 'meuapp');
    expect(ios, contains('<string>meuapp</string>'));
    expect(ios, contains('FlutterDeepLinkingEnabled'));
    expect(setIosDeepLinks(ios), _plist);

    final ent = iosEntitlements(null, 'loja.com');
    expect(ent, contains('<string>applinks:loja.com</string>'));
    expect(iosEntitlements(ent, 'nova.com'), isNot(contains('loja.com')));
    const pbx =
        '\t\t\t\tINFOPLIST_FILE = Runner/Info.plist;\n\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.x.app;\n';
    expect(
      pbxprojWithEntitlements(pbx),
      contains('CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;'),
    );
    expect(iosBundleId(pbx), 'com.x.app');
    expect(assetLinksJson('com.x.app', 'ab:cd'), contains('"package_name": "com.x.app"'));
    expect(appleAppSiteAssociation('TEAM', 'com.x.app'), contains('"appID": "TEAM.com.x.app"'));
  });

  test('applied to a project and turned off with it clean', () async {
    final project = copyFixture('nav_app');
    final manifest =
        File(p.join(project.path, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'))
          ..createSync(recursive: true)
          ..writeAsStringSync(_manifest);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('dl').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.homePageClass, 'HomePage');
    final n = await ctrl.applyDeepLinks(
      const DeepLinkConfig(enabled: true, scheme: 'navapp', paths: {'DetailsPage': '/detalhes'}),
    );
    expect(n, greaterThan(0));
    final links = File(p.join(project.path, deepLinksFile)).readAsStringSync();
    expect(links, contains("'/detalhes' =>"));
    expect(links, isNot(contains("'/home'")), reason: 'the home page answers /');
    expect(
      File(p.join(project.path, 'lib', 'main.dart')).readAsStringSync(),
      contains('deepLinkRoute'),
    );
    expect(manifest.readAsStringSync(), contains('android:scheme="navapp"'));
    expect(ctrl.deepLinkConfig.scheme, 'navapp');
    Future<void> analyzeClean() async {
      final r = await Process.run(
        'flutter',
        ['analyze', '--no-pub', 'lib'],
        workingDirectory: project.path,
        runInShell: true,
      );
      expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}${r.stderr}');
    }

    await analyzeClean();

    await ctrl.applyDeepLinks(ctrl.deepLinkConfig.copyWith(enabled: false));
    expect(File(p.join(project.path, deepLinksFile)).existsSync(), isFalse);
    expect(
      File(p.join(project.path, 'lib', 'main.dart')).readAsStringSync(),
      isNot(contains('deepLinkRoute')),
    );
    expect(manifest.readAsStringSync(), _manifest);
    await analyzeClean();
    await ctrl.closeProject();
    c.dispose();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
