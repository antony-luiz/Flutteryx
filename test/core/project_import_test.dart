import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/project_import.dart';
import 'package:flutterloom/core/project/pubspec_deps.dart';

/// A Flutteryx project (plain Flutter) to import from.
final _plain = <String, String>{
  'main.dart': "import 'package:flutter/material.dart';\nvoid main() {}\n",
  'app_state.dart': '''
import 'package:flutter/foundation.dart';

class AppState extends ChangeNotifier {
  static final AppState _i = AppState._();
  factory AppState() => _i;
  AppState._();

  int _counter = 3;
  int get counter => _counter;
  set counter(int v) => _counter = v;

  List<Product> _cart = [];
  List<Product> get cart => _cart;
  set cart(List<Product> v) => _cart = v;

  void update(VoidCallback f) {
    f();
    notifyListeners();
  }
}
''',
  'pages/home_page.dart': '''
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_state.dart';
import '../components/profile_card.dart';
import '../utils/format.dart';
import 'details_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Image.asset('assets/images/logo.png'),
          ProfileCard(title: money(AppState().counter)),
          Text(DateFormat.y().format(DateTime.now())),
          ElevatedButton(
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const DetailsPage()));
            },
            child: const Text('Ver'),
          ),
        ],
      ),
    );
  }
}
''',
  'pages/details_page.dart': '''
import 'package:flutter/material.dart';

class DetailsPage extends StatelessWidget {
  const DetailsPage({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('Detalhes'));
}
''',
  'components/profile_card.dart': '''
import 'package:flutter/material.dart';

import '../data_types/product.dart';

class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.title, this.product});
  final String title;
  final Product? product;

  @override
  Widget build(BuildContext context) => Card(child: Text(title));
}
''',
  'data_types/product.dart': '''
class Product {
  const Product(this.name);
  final String name;
}
''',
  'utils/format.dart': '''
/// Money text.
String money(int v) => 'R\\\$ \${_two(v)}';

String _two(int v) => v.toStringAsFixed(2);

String unused() => '';
''',
  'custom_code/actions/index.dart': "export 'send_report.dart' show sendReport;\n",
  'custom_code/actions/send_report.dart': '''
Future<void> sendReport() async {}
''',
};

const _plainPubspec = '''
name: source_app
dependencies:
  flutter:
    sdk: flutter
  intl: ^0.19.0
''';

ImportSource _source(Map<String, String> files, {String pubspec = _plainPubspec}) {
  final items = [
    const ImportItem(ImportKind.page, 'HomePage', 'pages/home_page.dart'),
    const ImportItem(ImportKind.page, 'DetailsPage', 'pages/details_page.dart'),
    const ImportItem(ImportKind.component, 'ProfileCard', 'components/profile_card.dart'),
    const ImportItem(ImportKind.action, 'sendReport', 'custom_code/actions/send_report.dart'),
  ];
  return ImportSource(
    root: 'C:/src',
    packageName: 'source_app',
    files: files,
    pubspec: pubspec,
    items: [
      for (final i in items)
        if (files.containsKey(i.file)) i,
    ],
  );
}

ImportTarget _target(
  Map<String, String> files, {
  Map<String, String> classes = const {},
  Set<String> vars = const {},
  bool ff = false,
}) => ImportTarget(
  packageName: 'my_app',
  ff: ff,
  read: (r) => files[r],
  classFiles: classes,
  appStateVars: vars,
  dependencies: {'flutter'},
  assetExists: (_) => false,
);

ImportItem _item(ImportSource s, String name) => s.items.firstWhere((i) => i.name == name);

void main() {
  test('a page brings what it uses and offers the pages it opens', () {
    final src = _source(_plain);
    final target = _target({
      'main.dart': '',
      'utils/format.dart': "String other() => '';\n",
    }, vars: {});
    final plan = planProjectImport(src: src, item: _item(src, 'HomePage'), target: target);

    expect(plan.mainFile, 'pages/home_page.dart');
    expect(
      plan.created.keys,
      containsAll([
        'pages/home_page.dart',
        'pages/details_page.dart',
        'components/profile_card.dart',
        'data_types/product.dart',
      ]),
    );
    expect(plan.pages, {'DetailsPage': 'pages/details_page.dart'});
    // The helper file the project has gets only what's missing (and its
    // private helper), not the rest.
    final format = plan.files['utils/format.dart']!;
    expect(format, contains("String other() => '';"));
    expect(format, contains('String money(int v)'));
    expect(format, contains('String _two(int v)'));
    expect(format, isNot(contains('unused')));
    expect(plan.appState.map((v) => '${v.name}:${v.type}:${v.defaultSource}'), ['counter:int:3']);
    expect(plan.packages.single.name, 'intl');
    expect(plan.packages.single.version, '^0.19.0');
    expect(plan.packages.single.section, DepSection.dependencies);
    expect(plan.assets, ['assets/images/logo.png']);
    expect(plan.files.containsKey('app_state.dart'), isFalse);
    expect(plan.files.containsKey('custom_code/actions/send_report.dart'), isFalse);
  });

  test('a page left out loses its navigation and import', () {
    final src = _source(_plain);
    final plan = planProjectImport(
      src: src,
      item: _item(src, 'HomePage'),
      target: _target({'main.dart': ''}),
      leaveOut: {'DetailsPage'},
    );
    final home = plan.files['pages/home_page.dart']!;
    expect(plan.files.containsKey('pages/details_page.dart'), isFalse);
    expect(home, isNot(contains('details_page.dart')));
    expect(home, isNot(contains('Navigator.push')));
    expect(home, contains('DetailsPage was not imported'));
    // Still offered, unchecked.
    expect(plan.pages.keys, ['DetailsPage']);
  });

  test('what the project already has is used, also from another file', () {
    final src = _source(_plain);
    final plan = planProjectImport(
      src: src,
      item: _item(src, 'HomePage'),
      target: _target(
        {'main.dart': '', 'widgets/profile_card.dart': 'class ProfileCard {}'},
        classes: {'ProfileCard': 'widgets/profile_card.dart'},
        vars: {'counter'},
      ),
    );
    expect(plan.files.containsKey('components/profile_card.dart'), isFalse);
    // Its data type isn't needed either (only the project's card uses it).
    expect(plan.files.containsKey('data_types/product.dart'), isFalse);
    expect(plan.reused, contains('widgets/profile_card.dart'));
    expect(plan.files['pages/home_page.dart'], contains("import '../widgets/profile_card.dart';"));
    expect(plan.appState, isEmpty);
  });

  test('a name the project has: renamed with its file', () {
    final src = _source(_plain);
    final plan = planProjectImport(
      src: src,
      item: _item(src, 'HomePage'),
      target: _target({'main.dart': ''}),
      newName: 'StartPage',
    );
    expect(plan.mainFile, 'pages/start_page.dart');
    expect(plan.mainName, 'StartPage');
    final start = plan.files['pages/start_page.dart']!;
    expect(start, contains('class StartPage extends StatelessWidget'));
    expect(start, contains('const StartPage({super.key})'));
    expect(plan.files.containsKey('pages/home_page.dart'), isFalse);
  });

  test('custom action: export in its index.dart', () {
    final src = _source(_plain);
    final plan = planProjectImport(
      src: src,
      item: _item(src, 'sendReport'),
      target: _target({
        'main.dart': '',
        'custom_code/actions/index.dart': "export 'other.dart' show other;\n",
      }),
    );
    expect(plan.files['custom_code/actions/send_report.dart'], contains('sendReport'));
    expect(
      plan.files['custom_code/actions/index.dart'],
      "export 'other.dart' show other;\nexport 'send_report.dart' show sendReport;\n",
    );
  });

  test('custom action in a file with others the project has: renamed, only it exported', () {
    final files = {
      ..._plain,
      'custom_code/actions/index.dart': "export 'checks.dart' show checkAll;\n",
      'custom_code/actions/checks.dart': '''
Future<void> checkAll() async => checkBattery();
Future<bool> checkBattery() async => true;
''',
    };
    final src = ImportSource(
      root: 'C:/src',
      packageName: 'source_app',
      files: files,
      pubspec: _plainPubspec,
      items: const [
        ImportItem(ImportKind.action, 'checkAll', 'custom_code/actions/checks.dart'),
        ImportItem(ImportKind.action, 'checkBattery', 'custom_code/actions/checks.dart'),
      ],
    );
    final plan = planProjectImport(
      src: src,
      item: src.items.last,
      target: _target({
        'main.dart': '',
        'custom_code/actions/index.dart': "export 'checks.dart' show checkAll;\n",
        'custom_code/actions/checks.dart': 'Future<void> checkAll() async {}\n',
      }),
      newName: 'checkPower',
    );
    expect(plan.mainFile, 'custom_code/actions/check_power.dart');
    expect(plan.files['custom_code/actions/check_power.dart'], contains('checkPower()'));
    expect(
      plan.files['custom_code/actions/index.dart'],
      "export 'checks.dart' show checkAll;\nexport 'check_power.dart' show checkPower;\n",
    );
  });

  test('FlutterFlow: model, action through index, route and translations', () {
    final files = <String, String>{
      'flutter_flow/flutter_flow_theme.dart': '''
class FlutterFlowTheme {
  Color get primary => const Color(0xFF000000);
  Color get borda => const Color(0xFF000000);
}
''',
      'app_state.dart': '''
class FFAppState extends ChangeNotifier {
  String _nome = 'x';
  String get nome => _nome;
  set nome(String v) => _nome = v;
}
''',
      'index.dart': "export '/planos/planos_widget.dart' show PlanosWidget;\n",
      'custom_code/actions/index.dart': "export 'pagar.dart' show pagar;\n",
      'custom_code/actions/pagar.dart': "Future<String> pagar() async => '';\n",
      'flutter_flow/internationalization.dart': '''
final kTranslationsMap = <Map<String, Map<String, String>>>[
  // planos
  {
    'abc123': {
      'pt': 'Planos',
      'en': 'Plans',
    },
  },
].reduce((a, b) => a..addAll(b));
''',
      'flutter_flow/nav/nav.dart': '''
GoRouter createRouter() => GoRouter(
      routes: [
        FFRoute(
          name: PlanosWidget.routeName,
          path: PlanosWidget.routePath,
          builder: (context, params) => PlanosWidget(),
        ),
      ],
    );
''',
      'planos/planos_widget.dart': '''
import '/custom_code/actions/index.dart' as actions;
import '/flutter_flow/flutter_flow_theme.dart';
import 'package:flutter/material.dart';
import 'planos_model.dart';
export 'planos_model.dart';

class PlanosWidget extends StatefulWidget {
  const PlanosWidget({super.key});

  static String routeName = 'planos';
  static String routePath = '/planos';

  @override
  State<PlanosWidget> createState() => _PlanosWidgetState();
}

class _PlanosWidgetState extends State<PlanosWidget> {
  late PlanosModel _model;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: InkWell(
        onTap: () async {
          _model.r = await actions.pagar();
          FFAppState().nome = 'y';
        },
        child: Text(
          FFLocalizations.of(context).getText('abc123'),
          style: TextStyle(color: FlutterFlowTheme.of(context).borda),
        ),
      ),
    );
  }
}
''',
      'planos/planos_model.dart': '''
import 'planos_widget.dart' show PlanosWidget;

class PlanosModel extends FlutterFlowModel<PlanosWidget> {
  String? r;
}
''',
    };
    final src = ImportSource(
      root: 'C:/src',
      packageName: 'source_app',
      files: files,
      pubspec: 'name: source_app\n',
      items: const [
        ImportItem(ImportKind.page, 'PlanosWidget', 'planos/planos_widget.dart'),
        ImportItem(ImportKind.action, 'pagar', 'custom_code/actions/pagar.dart'),
      ],
    );
    final target = _target({
      'flutter_flow/flutter_flow_theme.dart': 'class FlutterFlowTheme { Color get primary; }',
      'index.dart': "export '/home/home_widget.dart' show HomeWidget;\n",
      'custom_code/actions/index.dart': '',
      'flutter_flow/internationalization.dart': 'final kTranslationsMap = <Map<String, Map<String, String>>>[\n].reduce((a, b) => a..addAll(b));\n',
      'flutter_flow/nav/nav.dart': '''
GoRouter createRouter() => GoRouter(
      routes: [
        FFRoute(
          name: HomeWidget.routeName,
          path: HomeWidget.routePath,
          builder: (context, params) => HomeWidget(),
        ),
      ],
    );
''',
    }, ff: true);
    final plan = planProjectImport(src: src, item: src.items.first, target: target);
    expect(
      plan.created.keys,
      containsAll([
        'planos/planos_widget.dart',
        'planos/planos_model.dart',
        'custom_code/actions/pagar.dart',
      ]),
    );
    expect(
      plan.files['custom_code/actions/index.dart'],
      contains("export 'pagar.dart' show pagar;"),
    );
    expect(plan.files['index.dart'], contains('show PlanosWidget;'));
    expect(plan.files['flutter_flow/nav/nav.dart'], contains('name: PlanosWidget.routeName'));
    expect(plan.files['flutter_flow/nav/nav.dart'], contains('name: HomeWidget.routeName'));
    expect(plan.files['flutter_flow/internationalization.dart'], contains("'abc123': {"));
    expect(plan.translations, ['abc123']);
    expect(plan.appState.single.name, 'nome');
    expect(plan.warnings.single, contains('borda'));

    // Renamed: widget, model, files, folder and route.
    final renamed = planProjectImport(
      src: src,
      item: src.items.first,
      target: target,
      newName: 'PrecosWidget',
    );
    expect(renamed.mainFile, 'precos/precos_widget.dart');
    expect(renamed.files['precos/precos_widget.dart'], contains('late PrecosModel _model;'));
    expect(renamed.files['precos/precos_widget.dart'], contains("routeName = 'precos'"));
    expect(renamed.files['precos/precos_model.dart'], contains('class PrecosModel'));
    expect(renamed.files['flutter_flow/nav/nav.dart'], contains('name: PrecosWidget.routeName'));
    expect(renamed.files['index.dart'], contains("'/precos/precos_widget.dart' show PrecosWidget"));
  });

  test('FlutterFlow navigation to a page left out', () {
    const src = '''
void f(BuildContext context) async {
  context.pushNamed(DetalheWidget.routeName, queryParameters: {'a': 'b'});
  await context.goNamedAuth(OutraWidget.routeName, context.mounted);
}
''';
    final out = stripNavigationTo(src, 'DetalheWidget');
    expect(out, isNot(contains('DetalheWidget.routeName')));
    expect(out, contains('OutraWidget'));
  });

  test('declarations of a file', () {
    expect(
      declarationsIn('''
class A {}
abstract class B {}
enum C { x }
Future<void> doIt(int a) async {}
final kMap = <String, int>{};
String money(int v) => '';
typedef F = void Function();
extension E on int {}
'''),
      {'A', 'B', 'C', 'doIt', 'kMap', 'money', 'F', 'E'},
    );
  });
}
