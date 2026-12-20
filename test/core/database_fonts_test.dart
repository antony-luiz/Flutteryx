import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/database/firebase_codec.dart';
import 'package:flutterloom/core/database/supabase_gen.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/supabase/supabase_codec.dart';
import 'package:flutterloom/core/theme/font_codec.dart';

void main() {
  group('fonts', () {
    test('ThemeData fontFamily: add, replace, remove', () {
      const t = 'ThemeData(colorSchemeSeed: Colors.blue)';
      final a = setThemeFontFamily(t, 'Poppins')!;
      expect(a, "ThemeData(fontFamily: 'Poppins', colorSchemeSeed: Colors.blue)");
      expect(themeFontFamily(a), 'Poppins');
      final b = setThemeFontFamily(a, 'Inter')!;
      expect(themeFontFamily(b), 'Inter');
      expect(setThemeFontFamily(b, null), 'ThemeData(colorSchemeSeed: Colors.blue)');
      expect(setThemeFontFamily('ThemeData()', 'Lato'), "ThemeData(fontFamily: 'Lato')");
      expect(themeFontFamily('ThemeData.dark().copyWith()'), isNull);
      expect(setThemeFontFamily('ThemeData.dark()', 'Lato'), isNull);
    });

    test('darkTheme fontFamily: ThemeData.dark becomes ThemeData with dark brightness', () {
      expect(
        setDarkThemeFontFamily('ThemeData.dark(useMaterial3: true)', 'Lato'),
        "ThemeData(fontFamily: 'Lato', brightness: Brightness.dark, useMaterial3: true)",
      );
      expect(
        setDarkThemeFontFamily('ThemeData.dark()', 'Lato'),
        "ThemeData(fontFamily: 'Lato', brightness: Brightness.dark)",
      );
      expect(setDarkThemeFontFamily('ThemeData.dark()', null), 'ThemeData.dark()');
      const seeded = 'ThemeData(colorSchemeSeed: Colors.teal, brightness: Brightness.dark)';
      final a = setDarkThemeFontFamily(seeded, 'Inter')!;
      expect(themeFontFamily(a), 'Inter');
      expect(setDarkThemeFontFamily(a, null), seeded);
      expect(setDarkThemeFontFamily('ThemeData.dark().copyWith()', 'Lato'), isNull);
    });

    test('FlutterFlow typography: titles and texts groups', () {
      const src = '''
class ThemeTypography extends Typography {
  String get displayLargeFamily => 'Urbanist';
  bool get displayLargeIsCustom => false;
  TextStyle get displayLarge => GoogleFonts.urbanist(
        color: theme.primaryText,
        fontSize: 64.0,
      );
  String get bodyMediumFamily => 'Plus Jakarta Sans';
  bool get bodyMediumIsCustom => false;
  TextStyle get bodyMedium => GoogleFonts.plusJakartaSans(
        color: theme.primaryText,
      );
}
''';
      expect(flutterFlowFont(src, titles: true), 'Urbanist');
      expect(flutterFlowFont(src, titles: false), 'Plus Jakarta Sans');
      final g = setFlutterFlowFont(src, titles: true, family: 'Poppins', custom: false);
      expect(g, contains("String get displayLargeFamily => 'Poppins';"));
      expect(g, contains("TextStyle get displayLarge => GoogleFonts.getFont('Poppins',"));
      expect(g, contains('GoogleFonts.plusJakartaSans('), reason: 'texts untouched');
      final c = setFlutterFlowFont(g, titles: true, family: 'Minha', custom: true);
      expect(c, contains("TextStyle get displayLarge => TextStyle(fontFamily: 'Minha',"));
      expect(c, contains('bool get displayLargeIsCustom => true;'));
      final back = setFlutterFlowFont(c, titles: true, family: 'Inter', custom: false);
      expect(back, contains("TextStyle get displayLarge => GoogleFonts.getFont('Inter',"));
      expect(flutterFlowFontsByStyle(back), {
        'displayLarge': 'Inter',
        'bodyMedium': 'Plus Jakarta Sans',
      });
    });

    test('pubspec fonts: add, replace, remove', () {
      const pub = 'name: app\nflutter:\n  uses-material-design: true\n';
      final a = setPubspecFont(pub, 'Poppins', const [
        FontFile('assets/fonts/poppins/Poppins-400.ttf'),
        FontFile('assets/fonts/poppins/Poppins-700.ttf', weight: 700),
      ]);
      final fonts = readPubspecFonts(a);
      expect(fonts.single.family, 'Poppins');
      expect(fonts.single.files.map((f) => f.weight), [400, 700]);
      final b = setPubspecFont(a, 'Lato', const [FontFile('assets/fonts/lato/Lato.ttf')]);
      final c = setPubspecFont(b, 'Poppins', const [FontFile('assets/fonts/poppins/P.ttf')]);
      expect(readPubspecFonts(c).map((f) => f.family), ['Poppins', 'Lato']);
      expect(readPubspecFonts(c).first.files.single.asset, 'assets/fonts/poppins/P.ttf');
      expect(readPubspecFonts(removePubspecFont(c, 'Poppins')).map((f) => f.family), ['Lato']);
      expect(readPubspecFonts(removePubspecFont(removePubspecFont(c, 'Poppins'), 'Lato')), isEmpty);
      expect(readPubspecFonts('name: app\n'), isEmpty);
      expect(
        readPubspecFonts(setPubspecFont('name: app\n', 'X', const [FontFile('a.ttf')])),
        hasLength(1),
      );
    });

    test('weights from file names', () {
      expect(weightFromFileName('Poppins-SemiBold.ttf'), 600);
      expect(weightFromFileName('Inter-ExtraLight.otf'), 200);
      expect(weightFromFileName('Lato-Bold.ttf'), 700);
      expect(weightFromFileName('Font-300.ttf'), 300);
      expect(weightFromFileName('Font-Regular.ttf'), 400);
      expect(italicFromFileName('Lato-BoldItalic.ttf'), isTrue);
      expect(fontSlug('Plus Jakarta Sans'), 'plus_jakarta_sans');
    });
  });

  group('supabase', () {
    test('projects and keys from the Management API', () {
      final ps = parseSupabaseProjects(
        '[{"id":"zz","name":"Loja","region":"sa-east-1","status":"ACTIVE_HEALTHY"},'
        '{"id":"aa","name":"App"}]',
      );
      expect(ps.map((p) => p.name), ['App', 'Loja']);
      expect(ps.last.url, 'https://zz.supabase.co');
      expect(
        pickAnonKey('[{"name":"service_role","api_key":"s"},{"name":"anon","api_key":"a"}]'),
        'a',
      );
      expect(pickAnonKey('[{"name":"x","type":"publishable","api_key":"sb_p"}]'), 'sb_p');
      expect(pickAnonKey('[]'), isNull);
    });

    test('generated table code parses and names are valid', () {
      expect(tableClassBase('ordens de serviço'), 'OrdensDeServico');
      expect(tableClassBase('1tabela'), 'N1tabela');
      expect(columnGetter('created_at'), 'createdAt');
      expect(columnGetter('class'), 'classValue');
      expect(columnGetter('data'), 'dataValue');
      expect(supabaseTableFile('ordens_servico'), 'lib/database/supabase/ordens_servico.dart');
      const t = SupaTable(
        name: 'ordens_servico',
        columns: [
          SupaColumn(name: 'id', pgType: 'int8', dartType: 'int', isPrimaryKey: true),
          SupaColumn(name: 'valor', pgType: 'numeric', dartType: 'double'),
          SupaColumn(name: 'tags', pgType: 'text[]', dartType: 'List<String>'),
        ],
      );
      final src = supabaseTableSource(t);
      expect(parseDartFile('x.dart', src).syntaxErrors, isEmpty);
      expect(src, contains('class OrdensServicoRow'));
      expect(src, contains("static const tableName = 'ordens_servico';"));
      expect(src, contains("_table.delete().eq('id', id)"));
      expect(src, contains('double? get valor'));
      final noPk = supabaseTableSource(
        const SupaTable(
          name: 'log',
          columns: [SupaColumn(name: 'msg', pgType: 'text', dartType: 'String')],
        ),
      );
      expect(noPk, isNot(contains('byId')));
    });
  });

  group('firebase', () {
    test('web snippet, google-services.json and plist', () {
      final web = parseFirebaseConfig('''
const firebaseConfig = {
  apiKey: "AIza",
  authDomain: "demo.firebaseapp.com",
  projectId: "demo",
  storageBucket: "demo.appspot.com",
  messagingSenderId: "123",
  appId: "1:123:web:ab",
};''')!;
      expect(web.$1, 'web');
      expect(web.$2.isComplete, isTrue);
      expect(web.$2.projectId, 'demo');

      final android = parseFirebaseConfig('''
{"project_info": {"project_number": "123", "project_id": "demo", "storage_bucket": "demo.appspot.com"},
 "client": [
  {"client_info": {"mobilesdk_app_id": "1:123:android:other", "android_client_info": {"package_name": "com.other"}}, "api_key": [{"current_key": "K1"}]},
  {"client_info": {"mobilesdk_app_id": "1:123:android:mine", "android_client_info": {"package_name": "com.mine"}}, "api_key": [{"current_key": "K2"}]}
 ]}''', androidPackage: 'com.mine')!;
      expect(android.$1, 'android');
      expect(android.$2.values['appId'], '1:123:android:mine');
      expect(android.$2.values['apiKey'], 'K2');

      final ios = parseFirebaseConfig('''
<plist><dict>
<key>API_KEY</key><string>KI</string>
<key>GCM_SENDER_ID</key><string>123</string>
<key>PROJECT_ID</key><string>demo</string>
<key>GOOGLE_APP_ID</key><string>1:123:ios:cd</string>
<key>BUNDLE_ID</key><string>com.mine</string>
</dict></plist>''')!;
      expect(ios.$1, 'ios');
      expect(ios.$2.values['iosBundleId'], 'com.mine');

      expect(parseFirebaseConfig('nada aqui'), isNull);

      final src = firebaseOptionsSource({'web': web.$2, 'android': android.$2, 'ios': ios.$2});
      expect(parseDartFile('o.dart', src).syntaxErrors, isEmpty);
      final back = readFirebaseOptions(src);
      expect(back.keys, containsAll(firebasePlatforms));
      expect(back['android']!.values['appId'], '1:123:android:mine');
      expect(back['windows']!.values['appId'], '1:123:web:ab', reason: 'falls back to web');
      expect(back['macos']!.values['iosBundleId'], 'com.mine', reason: 'macOS uses the iOS app');
    });

    test('main() initializes Firebase once', () {
      const main =
          "import 'package:flutter/material.dart';\n\nvoid main() {\n  runApp(const MyApp());\n}\n";
      final out = wireFirebaseInMain(main)!;
      expect(out, contains('Future<void> main() async {'));
      expect(out, contains('WidgetsFlutterBinding.ensureInitialized();'));
      expect(
        out,
        contains('await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);'),
      );
      expect(out, contains("import 'firebase_options.dart';"));
      expect(wireFirebaseInMain(out), out);
      // After an existing ensureInitialized (e.g. Supabase already wired).
      final both = wireFirebaseInMain(wireSupabaseInMain(main)!)!;
      expect('WidgetsFlutterBinding.ensureInitialized();'.allMatchesIn(both), 1);
      expect(parseDartFile('m.dart', both).syntaxErrors, isEmpty);
    });

    test('Firestore collection code round-trips', () {
      final c = FirestoreCollection('produtos', [
        FirestoreField(firestoreFieldName('Preço unitário'), 'double'),
        const FirestoreField('tags', 'List<String>'),
        const FirestoreField('criadoEm', 'DateTime'),
      ]);
      expect(c.recordClass, 'ProdutosRecord');
      expect(c.fileRel, 'lib/database/firestore/produtos.dart');
      expect(firestoreFieldName('id'), 'idValue');
      final src = firestoreCollectionSource(c);
      expect(parseDartFile('p.dart', src).syntaxErrors, isEmpty);
      final back = readFirestoreCollections({'/p/lib/database/firestore/produtos.dart': src})
          .single;
      expect(back.name, 'produtos');
      expect(back.fields.map((f) => '${f.name}:${f.type}'), [
        'precoUnitario:double',
        'tags:List<String>',
        'criadoEm:DateTime',
      ]);
    });
  });
}

extension on String {
  int allMatchesIn(String s) => RegExp(RegExp.escape(this)).allMatches(s).length;
}
