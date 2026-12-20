import 'dart:io';

import 'package:flutter/painting.dart' show Alignment, Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/backup/backup_service.dart';
import 'package:flutterloom/core/codec/expr_eval.dart' show EvalEnv, evalAs;
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/animation_codec.dart' show msOf, staggerStepMs;
import 'package:flutterloom/core/edits/code_formatter.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/schema/widget_schema.dart' show specFor;
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/api/api_codec.dart';
import 'package:flutterloom/core/database/firebase_codec.dart';
import 'package:flutterloom/core/supabase/supabase_codec.dart';
import 'package:flutterloom/core/history/undo_stack.dart';
import 'package:flutterloom/core/project/app_animations.dart';
import 'package:flutterloom/core/project/flutter_project.dart' show findAppEntry;
import 'package:flutterloom/core/project/project_scanner.dart';
import 'package:flutterloom/core/project/settings.dart';
import 'package:flutterloom/core/theme/font_codec.dart' show themeFontFamily;
import 'package:flutterloom/core/theme/icon_packs.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Controller-level tests on temp copies of the fixtures (no UI).
void main() {
  group('project', projectTests);
  group('units', unitTests);
  group('conditions', conditionTests);
}

void projectTests() {
  late Directory project;
  late Directory appData;
  late ProviderContainer container;
  late EditorController ctrl;

  EditorState st() => container.read(editorProvider);
  String fileOf(String rel) => p.normalize(p.join(project.path, rel));

  setUp(() async {
    project = copyFixture('nav_app');
    appData = Directory(manualSaveAppData('loom_ctrl_'));
    container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    ctrl = container.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
  });

  tearDown(() async {
    await ctrl.closeProject();
    container.dispose();
    for (final d in [project, appData]) {
      for (var i = 0; i < 10; i++) {
        try {
          d.deleteSync(recursive: true);
          break;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
    }
  });

  test('an action output becomes a State field used later in the page', () {
    ctrl.openClass('HomePage');
    ctrl.setActionFlow(
      'HomePage/body/child/children.0',
      ActionTrigger.tap,
      ActionFlow([
        FlowAction(
          const ActionStep(StepKind.supabase, title: 'select', field: 'clientes', value: 'linhas'),
        ),
        FlowAction(const ActionStep(StepKind.print, text: 'ok')),
      ], isAsync: true),
    );
    final home = st().buffers[fileOf('lib/pages/home_page.dart')]!;
    expect(home, contains('class _HomePageState extends State<HomePage>'));
    expect(
      home,
      contains(
        '  // Stores action output result for [Backend Call - Query Rows - clientes] action.\n'
        '  List<Map<String, dynamic>>? linhas;',
      ),
    );
    expect(home, contains('linhas = await Supabase.instance.client'));
    final out = ctrl.flowVariables().singleWhere((v) => v.name == 'linhas');
    expect(out.group, VarGroup.output);
    expect(out.code, 'linhas');
    // A second save keeps a single field.
    ctrl.setActionFlow(
      'HomePage/body/child/children.0',
      ActionTrigger.tap,
      ActionFlow([
        FlowAction(
          const ActionStep(StepKind.supabase, title: 'select', field: 'clientes', value: 'linhas'),
        ),
      ], isAsync: true),
    );
    expect(
      RegExp(r'\? linhas;').allMatches(st().buffers[fileOf('lib/pages/home_page.dart')]!).length,
      1,
    );
  });

  test('Supabase authentication: turn on, pages, blocks and user values', () async {
    File(fileOf('lib/supabase_config.dart')).writeAsStringSync(
      "const supabaseUrl = 'https://abc.supabase.co';\nconst supabaseAnonKey = 'k';\n",
    );
    await ctrl.closeProject();
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.authEnabled, isFalse);
    expect(ctrl.flowVariables().where((v) => v.group == VarGroup.auth), isEmpty);

    expect(ctrl.enableAuth(entry: 'SettingsPage', loggedIn: 'HomePage'), isTrue);
    expect(ctrl.authEnabled, isTrue);
    expect(st().buffers[fileOf('lib/auth/supabase_auth.dart')], contains('class AuthGate'));
    final main = st().buffers[fileOf('lib/main.dart')]!;
    expect(main, contains('loggedIn: const HomePage(),'));
    expect(main, contains('loggedOut: const SettingsPage(),'));
    expect(main, contains("import 'auth/supabase_auth.dart';"));
    expect(ctrl.authPages, (entry: 'SettingsPage', loggedIn: 'HomePage'));
    expect(ctrl.homeClass, 'SettingsPage');

    ctrl.setAuthPages(entry: 'DetailsPage', loggedIn: 'HomePage');
    expect(ctrl.authPages.entry, 'DetailsPage');

    expect(
      ctrl.flowVariables().where((v) => v.group == VarGroup.auth).map((v) => v.code),
      contains('currentUserUid'),
    );
    ctrl.openClass('HomePage');
    ctrl.setActionFlow(
      'HomePage/body/child/children.0',
      ActionTrigger.tap,
      ActionFlow([FlowAction(const ActionStep(StepKind.auth, title: 'signOut'))], isAsync: true),
    );
    final home = st().buffers[fileOf('lib/pages/home_page.dart')]!;
    expect(home, contains('await authManager.signOut();'));
    expect(home, contains("import '../auth/supabase_auth.dart';"));
  });

  test('Blur (BackdropFilter) from the palette, with its options', () {
    final file = fileOf('lib/pages/home_page.dart');
    String src() => st().buffers[file]!;
    ctrl.openClass('HomePage');
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('BackdropFilter')!.template);
    expect(st().parsed[file]!.hasErrors, isFalse, reason: src());
    expect(src(), contains("import 'dart:ui';"));
    final blur = st().selected!;
    expect(blur.type, 'BackdropFilter');
    expect(specFor(blur.type)!.displayName, 'Blur');
    expect(wrapperOf(blur, WrapperKind.blurClip)!.type, 'ClipRRect');

    ctrl.setProp(blur.id, 'filter', 'ImageFilter.blur(sigmaX: 40, sigmaY: 40)');
    expect(src(), contains('ImageFilter.blur(sigmaX: 40, sigmaY: 40)'));
    ctrl.setBlurRadius(st().selected!.id, 16);
    expect(src(), contains('borderRadius: BorderRadius.circular(16)'));
    expect(st().parsed[file]!.hasErrors, isFalse);
  });

  test('a component on a FlutterFlow page gets wrapWithModel and its model', () async {
    void write(String rel, String src) =>
        (File(fileOf(rel))..createSync(recursive: true)).writeAsStringSync(src);
    write('lib/flutter_flow/flutter_flow_theme.dart', 'class FlutterFlowTheme {}\n');
    write('lib/painel/painel_model.dart', '''
import 'package:flutter/material.dart';

class PainelModel {
  int? tela = 0;

  void initState(BuildContext context) {}

  void dispose() {}
}
''');
    write('lib/painel/painel_widget.dart', '''
import 'package:flutter/material.dart';
import 'painel_model.dart';

class PainelWidget extends StatefulWidget {
  const PainelWidget({super.key});
  @override
  State<PainelWidget> createState() => _PainelWidgetState();
}

class _PainelWidgetState extends State<PainelWidget> {
  late PainelModel _model;
  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Column(children: [Text('a')]));
  }
}
''');
    write('lib/components/cartao_model.dart', 'class CartaoModel {}\n');
    write('lib/components/cartao_widget.dart', '''
import 'package:flutter/material.dart';
export 'cartao_model.dart';

class CartaoWidget extends StatelessWidget {
  const CartaoWidget({super.key});
  @override
  Widget build(BuildContext context) => Container();
}
''');
    await ctrl.closeProject();
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.isFlutterFlowProject, isTrue);
    ctrl.openClass('PainelWidget');
    ctrl.select('PainelWidget/body/children.0');
    ctrl.insertSmart(ctrl.instanceSource('CartaoWidget'));
    ctrl.insertSmart(ctrl.instanceSource('CartaoWidget'));
    final page = st().buffers[fileOf('lib/painel/painel_widget.dart')]!;
    expect(page, contains('model: _model.cartaoModel,'));
    expect(page, contains('model: _model.cartaoModel1,'));
    expect(page, contains('updateCallback: () => safeSetState(() {})'));
    final model = st().buffers[fileOf('lib/painel/painel_model.dart')]!;
    expect(model, contains('  // Model for cartao component.\n  late CartaoModel cartaoModel;'));
    expect(model, contains('late CartaoModel cartaoModel1;'));
    expect(model, contains('cartaoModel = createModel(context, () => CartaoModel());'));
    expect(model, contains('cartaoModel1.dispose();'));
    expect(model, contains("import '/components/cartao_widget.dart';"));
    // The tree shows the component, not wrapWithModel.
    expect(st().selected!.type, 'CartaoWidget');

    // Deleting an instance removes its model; the other one keeps its own.
    String modelSrc() => st().buffers[fileOf('lib/painel/painel_model.dart')]!;
    ctrl.removeSelected();
    expect(modelSrc(), isNot(contains('cartaoModel1')));
    expect(modelSrc(), contains('late CartaoModel cartaoModel;'));
    final other = st().current!.root!.descendants.firstWhere((x) => x.type == 'CartaoWidget');
    ctrl.select(other.id);
    ctrl.removeSelected();
    expect(modelSrc(), isNot(contains('cartaoModel')));
    expect(modelSrc(), isNot(contains('Model for cartao')));
    expect(modelSrc(), contains('void dispose() {'));
  });

  test('theme colors of a Flutteryx app: AppTheme light/dark, picker codes, follow device', () {
    expect(ctrl.flutterFlowTheme, isNull);
    ctrl.createAppTheme();
    final theme = ctrl.flutterFlowTheme!;
    expect(theme.modes.keys, ['Tema claro']);
    expect(ctrl.projectColors.keys, contains('AppTheme.of(context).primary'));
    ctrl.setDarkModeEnabled(true);
    expect(ctrl.flutterFlowTheme!.modes.keys, ['Tema claro', 'Tema escuro']);
    expect(
      ctrl.projectDarkColors['AppTheme.of(context).primaryBackground'],
      const Color(0xFF1D2428),
    );
    expect(ctrl.followsDevice, isTrue);
    ctrl.setFollowsDevice(false);
    expect(ctrl.followsDevice, isFalse);
    ctrl.openClass('HomePage');
    ctrl.setProp('HomePage/body/child/children.2', 'color', 'AppTheme.of(context).primary');
    final home = st().buffers[fileOf('lib/pages/home_page.dart')]!;
    expect(home, contains("import '../theme/app_theme.dart';"));
    ctrl.setDarkModeEnabled(false);
    expect(ctrl.flutterFlowTheme!.modes.keys, ['Tema claro']);
  });

  test('old AppColors are converted to the theme colors', () async {
    File(fileOf('lib/theme/app_colors.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        "import 'package:flutter/material.dart';\n\nclass AppColors {\n  AppColors._();\n"
        '  static const Color text = Color(0xFF111111);\n}\n',
      );
    final home = fileOf('lib/pages/home_page.dart');
    File(home).writeAsStringSync(
      File(home)
          .readAsStringSync()
          .replaceFirst(
            'style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)',
            'style: TextStyle(fontSize: 22, color: AppColors.text)',
          )
          .replaceFirst(
            "import 'details_page.dart';",
            "import 'details_page.dart';\nimport '../theme/app_colors.dart';",
          ),
    );
    await ctrl.closeProject();
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.migrateAppColorsToTheme(), 0);
    expect(st().buffers[fileOf('lib/theme/app_colors.dart')], deletedFile);
    final src = st().buffers[home]!;
    expect(src, contains('color: AppTheme.of(context).primaryText'));
    expect(src, contains("import '../theme/app_theme.dart';"));
    expect(src, isNot(contains('app_colors.dart')));
    expect(st().parsed[home]!.hasErrors, isFalse);
    expect(ctrl.flutterFlowTheme!.modes['Tema claro']!.map((c) => c.name), contains('primaryText'));
  });

  test('dark mode of a Flutteryx app: on, action, off', () async {
    expect(ctrl.darkModeEnabled, isFalse);
    ctrl.setDarkModeEnabled(true);
    expect(ctrl.darkModeEnabled, isTrue);
    expect(st().buffers[fileOf('lib/theme/app_theme_mode.dart')], contains('class AppThemeMode'));
    final main = st().buffers[fileOf('lib/main.dart')]!;
    expect(main, contains('themeMode: AppThemeMode.mode.value'));
    expect(
      main.replaceAll(RegExp(r'\s+'), ''),
      contains('darkTheme:ThemeData(colorSchemeSeed:Colors.teal'),
    );
    expect(main, contains('ListenableBuilder(listenable: AppThemeMode.mode'));
    expect(main, contains("import 'theme/app_theme_mode.dart';"));
    expect(findAppEntry(st().parsed.values).darkThemeSource, contains('Brightness.dark'));

    ctrl.openClass('HomePage');
    ctrl.setActionFlow(
      'HomePage/body/child/children.0',
      ActionTrigger.tap,
      ActionFlow([FlowAction(const ActionStep(StepKind.themeMode, title: 'dark'))]),
    );
    final home = st().buffers[fileOf('lib/pages/home_page.dart')]!;
    expect(home, contains('AppThemeMode.set(ThemeMode.dark);'));
    expect(home, contains("import '../theme/app_theme_mode.dart';"));
    for (final f in st().parsed.values) {
      expect(f.hasErrors, isFalse, reason: f.path);
    }

    ctrl.setDarkModeEnabled(false);
    expect(ctrl.darkModeEnabled, isFalse);
    final off = st().buffers[fileOf('lib/main.dart')]!;
    expect(off, isNot(contains('darkTheme:')));
    expect(off, contains('runApp(const NavApp())'));
  });

  test('opens on the MaterialApp home page and lists pages', () {
    expect(st().currentClass, 'HomePage');
    expect(st().pages.map((c) => c.name), ['DetailsPage', 'HomePage', 'SettingsPage']);
    expect(st().components, isEmpty); // main.dart (NavApp) is code-only
    expect(ctrl.homeClass, 'HomePage');
  });

  test('create, rename and delete a page, with undo', () async {
    final cls = ctrl.createPage('Perfil do usuário');
    expect(cls, 'PerfilDoUsuarioPage');
    final file = fileOf('lib/pages/perfil_do_usuario_page.dart');
    expect(st().buffers[file], contains('class PerfilDoUsuarioPage extends StatefulWidget'));
    expect(st().currentClass, cls);
    expect(st().current!.isPage, isTrue);

    ctrl.renamePage('DetailsPage', 'Sobre');
    final renamed = fileOf('lib/pages/sobre_page.dart');
    expect(st().buffers[renamed], contains('class SobrePage'));
    expect(st().buffers[fileOf('lib/pages/details_page.dart')], deletedFile);
    final home = st().buffers[fileOf('lib/pages/home_page.dart')]!;
    expect(home, contains("import 'sobre_page.dart';"));
    expect(home, contains('const SobrePage()'));
    expect(home, isNot(contains('DetailsPage')));

    await ctrl.save();
    expect(File(renamed).existsSync(), isTrue);
    expect(File(fileOf('lib/pages/details_page.dart')).existsSync(), isFalse);
    expect(File(file).existsSync(), isTrue);

    // Still opened from HomePage: deleting it would break the app.
    expect(ctrl.deletePage('SettingsPage'), isFalse);
    expect(st().classes.containsKey('SettingsPage'), isTrue);
    expect(ctrl.usesOfPage('SettingsPage'), ['home_page.dart']);
    // The start page can't go either.
    expect(ctrl.deletePage('HomePage'), isFalse);
    // A page nobody opens goes, with its import, and nothing breaks.
    final extra = ctrl.createPage('Extra')!;
    expect(ctrl.deletePage(extra), isTrue);
    expect(st().classes.containsKey(extra), isFalse);
    for (final f in st().parsed.values) {
      expect(f.hasErrors, isFalse, reason: f.path);
    }
    ctrl.undo();
    expect(st().classes.containsKey(extra), isTrue);
  });

  test('create a component (plain Flutter and FlutterFlow)', () async {
    final cls = ctrl.createComponent('Card de produto');
    expect(cls, 'CardDeProduto');
    final file = fileOf('lib/components/card_de_produto.dart');
    expect(st().buffers[file], contains('class CardDeProduto extends StatefulWidget'));
    expect(st().buffers[file], contains('class _CardDeProdutoState extends State<CardDeProduto>'));
    expect(st().components.map((c) => c.name), contains('CardDeProduto'));
    expect(st().currentClass, 'CardDeProduto');
    expect(st().parsed[file]!.hasErrors, isFalse);
    expect(ctrl.createComponent('card de produto'), isNull, reason: 'duplicate');

    // A FlutterFlow project gets the widget + model pair.
    File(fileOf('lib/flutter_flow/flutter_flow_theme.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('class FlutterFlowTheme {}\n');
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.createComponent('Aviso Widget'), 'AvisoWidget');
    final widget = st().buffers[fileOf('lib/components/aviso_widget.dart')]!;
    final model = st().buffers[fileOf('lib/components/aviso_model.dart')]!;
    expect(widget, contains("export 'aviso_model.dart';"));
    expect(widget, contains('_model = createModel(context, () => AvisoModel());'));
    expect(model, contains('class AvisoModel extends FlutterFlowModel<AvisoWidget>'));
    expect(st().components.map((c) => c.name), contains('AvisoWidget'));
    // The model is not listed as a component.
    expect(st().components.map((c) => c.name), isNot(contains('AvisoModel')));
  });

  test('persisted App State in a non-FlutterFlow project', () async {
    expect(ctrl.enableAppState(), isTrue);
    expect(ctrl.appStateCanPersist('String'), isTrue);
    expect(ctrl.appStateCanPersist('Color'), isFalse);
    ctrl.appStateAdd('usuario', 'String', "'Ana'", persisted: true);
    ctrl.appStateAdd('tema', 'bool', 'false', persisted: true);
    final app = st().buffers[fileOf('lib/app_state.dart')]!;
    expect(app, contains("import 'package:shared_preferences/shared_preferences.dart';"));
    expect(app, contains('late SharedPreferences prefs;'));
    expect(app, contains("_usuario = prefs.getString('ff_usuario') ?? _usuario;"));
    expect(app, contains("prefs.setString('ff_usuario', value);"));
    expect(app, contains("_tema = prefs.getBool('ff_tema') ?? _tema;"));
    expect(st().parsed[fileOf('lib/app_state.dart')]!.hasErrors, isFalse);
    final main = st().buffers[fileOf('lib/main.dart')]!;
    expect(main, contains('Future<void> main() async {'));
    expect(main, contains('await AppState().initializePersistedState();'));
    expect(main, contains('WidgetsFlutterBinding.ensureInitialized();'));
    expect(ctrl.appState!.vars.where((v) => v.persisted).map((v) => v.name), ['usuario', 'tema']);
  });

  test('hidden wrappers: padding, opacity, expansion, condition, page settings', () {
    final file = fileOf('lib/pages/home_page.dart');
    String src() => st().buffers[file]!;
    void ok() => expect(st().parsed[file]!.hasErrors, isFalse, reason: src());
    LoomNode text() => visibleNode(st().currentFile!.findNode('HomePage/body/child/children.0')!);

    // Padding around the first Text, hidden in the tree, edited on the Text.
    ctrl.setWrapperPadding(text().id, 'const EdgeInsets.all(8)');
    ok();
    expect(src(), contains('EdgeInsets.all(8)'));
    expect(text().type, 'Text');
    expect(wrapperOf(text(), WrapperKind.padding), isNotNull);
    expect(st().selected!.type, 'Text', reason: 'selection goes to the visible widget');
    ctrl.setWrapperPadding(text().id, null);
    ok();
    expect(wrapperOf(text(), WrapperKind.padding), isNull);

    // Opacity: below 1 wraps, 1 removes.
    ctrl.setWrapperOpacity(text().id, 0.5);
    ok();
    expect(src(), contains('opacity: 0.5'));
    ctrl.setWrapperOpacity(text().id, 1);
    expect(src(), isNot(contains('Opacity(')));

    // Elevation (FlutterFlow): a transparent Material, rounded like the
    // Container, hidden in the tree; 0 removes it.
    LoomNode box() => visibleNode(st().currentFile!.findNode('HomePage/body/child/children.2')!);
    expect(box().type, 'Container');
    ctrl.setWrapperElevation(box().id, 6);
    ok();
    expect(src(), contains('color: Colors.transparent'));
    expect(src(), contains('elevation: 6'));
    expect(
      src().replaceAll(RegExp(r'\s+'), ''),
      contains('shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)'),
    );
    expect(box().type, 'Container');
    expect(wrapperOf(box(), WrapperKind.elevation)!.type, 'Material');
    ctrl.setWrapperElevation(box().id, 10);
    expect(src(), contains('elevation: 10'));
    ctrl.setWrapperElevation(box().id, 0);
    ok();
    expect(src(), isNot(contains('Material(')));

    // Alignment in the parent: a hidden Align, edited on the widget.
    ctrl.setWrapperAlign(box().id, Alignment.topCenter);
    ok();
    expect(src(), contains('alignment: Alignment.topCenter'));
    expect(box().type, 'Container');
    expect(wrapperOf(box(), WrapperKind.align)!.type, 'Align');
    ctrl.setWrapperAlign(box().id, Alignment.bottomRight);
    expect(src(), contains('alignment: Alignment.bottomRight'));
    ctrl.setWrapperAlign(box().id, null);
    ok();
    expect(src(), isNot(contains('Align(')));

    // Expansion inside the Column: Expanded → Flexible → none.
    ctrl.setWrapperFlex(text().id, 'Expanded');
    ok();
    expect(wrapperOf(text(), WrapperKind.flex)!.type, 'Expanded');
    ctrl.setWrapperFlex(text().id, 'Flexible', flex: 2);
    ok();
    expect(wrapperOf(text(), WrapperKind.flex)!.type, 'Flexible');
    ctrl.setWrapperFlex(text().id, null);
    ok();
    expect(wrapperOf(text(), WrapperKind.flex), isNull);

    // Condition: an `if` in the list, hidden in the tree.
    ctrl.setWrapperCondition(text().id, 'true');
    ok();
    expect(src(), contains(RegExp(r'if \(true\)\s+(const )?Text\(')));
    ctrl.setWrapperCondition(text().id, 'DateTime.now().hour > 12');
    ok();
    expect(src(), contains('if (DateTime.now().hour > 12)'));
    ctrl.setWrapperCondition(text().id, null);
    ok();
    expect(src(), isNot(contains('if (DateTime')));

    // Page settings on the Scaffold.
    expect(ctrl.pageSafeArea, isFalse);
    ctrl.setPageSafeArea(true);
    ok();
    expect(src(), contains('SafeArea('));
    expect(ctrl.pageSafeArea, isTrue);
    ctrl.setPageHidesKeyboard(true);
    ok();
    expect(src(), contains('FocusScope.of(context).unfocus()'));
    expect(ctrl.pageHidesKeyboard, isTrue);
    // The tree's top is still the Scaffold (the page), wrappers hidden.
    final root = st().currentFile!.findNode('HomePage')!;
    expect(visibleNode(root).baseType, 'Scaffold');
    expect(isViewRoot(visibleNode(root)), isTrue);
    // Android back button (PopScope) and keyboard resize, hidden in the tree.
    ctrl.setPageBlocksBackButton(true);
    ok();
    expect(src(), contains('PopScope('));
    expect(src(), contains('canPop: false'));
    expect(ctrl.pageBlocksBackButton, isTrue);
    expect(ctrl.pageHidesKeyboard, isTrue, reason: 'GestureDetector › PopScope › Scaffold');
    ctrl.setPageKeepsSizeWithKeyboard(true);
    ok();
    expect(src(), contains('resizeToAvoidBottomInset: false'));
    expect(ctrl.pageKeepsSizeWithKeyboard, isTrue);
    expect(visibleNode(st().currentFile!.findNode('HomePage')!).baseType, 'Scaffold');
    ctrl.setPageBlocksBackButton(false);
    ctrl.setPageKeepsSizeWithKeyboard(false);
    ok();
    expect(src(), isNot(contains('PopScope')));
    expect(src(), isNot(contains('resizeToAvoidBottomInset')));
    expect(ctrl.pageBlocksBackButton, isFalse);
    ctrl.setPageSafeArea(false);
    ctrl.setPageHidesKeyboard(false);
    ok();
    expect(src(), isNot(contains('SafeArea(')));
    expect(src(), isNot(contains('unfocus')));
  });

  test('page route and "Exige login" in a Flutteryx app', () async {
    File(fileOf('lib/supabase_config.dart')).writeAsStringSync(
      "const supabaseUrl = 'https://abc.supabase.co';\nconst supabaseAnonKey = 'k';\n",
    );
    await ctrl.closeProject();
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('DetailsPage');
    // Without login the switch is not offered.
    expect(ctrl.canRequireLogin, isFalse);

    // Route = the page's path in Links diretos.
    expect(ctrl.pageRoute, '/details');
    expect(ctrl.pageRouteEditable, isTrue);
    expect(await ctrl.setPageRoute('produto detalhe'), isNull);
    expect(ctrl.deepLinkConfig.paths['DetailsPage'], '/produto-detalhe');
    expect(ctrl.pageRoute, '/produto-detalhe');
    expect(await ctrl.setPageRoute('/settings'), isNotNull, reason: 'SettingsPage has it');
    expect(await ctrl.setPageRoute('a?b'), isNull, reason: 'the query is dropped');
    expect(await ctrl.setPageRoute('ação!'), isNotNull);

    expect(ctrl.enableAuth(entry: 'SettingsPage', loggedIn: 'HomePage'), isTrue);
    ctrl.openClass('SettingsPage');
    expect(ctrl.canRequireLogin, isFalse, reason: 'the entry page');
    ctrl.openClass('DetailsPage');
    expect(ctrl.canRequireLogin, isTrue);
    final file = fileOf('lib/pages/details_page.dart');
    String src() => st().buffers[file]!;
    ctrl.setPageRequiresLogin(true);
    expect(st().parsed[file]!.hasErrors, isFalse, reason: src());
    expect(src(), contains('AuthRequired('));
    expect(src(), contains("import '../auth/supabase_auth.dart';"));
    expect(ctrl.pageRequiresLogin, isTrue);
    expect(st().buffers[fileOf('lib/auth/supabase_auth.dart')], contains('class AuthRequired'));
    expect(visibleNode(st().currentFile!.findNode('DetailsPage')!).baseType, 'Scaffold');
    // With the other page settings around it, all still hidden.
    ctrl.setPageBlocksBackButton(true);
    ctrl.setPageHidesKeyboard(true);
    expect(ctrl.pageRequiresLogin, isTrue);
    expect(ctrl.pageBlocksBackButton, isTrue);
    expect(ctrl.pageHidesKeyboard, isTrue);
    ctrl.setPageRequiresLogin(false);
    expect(src(), isNot(contains('AuthRequired')));
    expect(ctrl.pageRequiresLogin, isFalse);
    expect(st().parsed[file]!.hasErrors, isFalse, reason: src());
  });

  test('page route and "Exige login" in a FlutterFlow app (nav.dart)', () async {
    void write(String rel, String src) =>
        (File(fileOf(rel))..createSync(recursive: true)).writeAsStringSync(src);
    write('lib/flutter_flow/flutter_flow_theme.dart', 'class FlutterFlowTheme {}\n');
    write('lib/auth/supabase_auth/auth_util.dart', 'String get currentUserUid => "";\n');
    write('lib/area/area_widget.dart', '''
import 'package:flutter/material.dart';

class AreaWidget extends StatefulWidget {
  const AreaWidget({super.key});

  static String routeName = 'area';
  static String routePath = '/area';

  @override
  State<AreaWidget> createState() => _AreaWidgetState();
}

class _AreaWidgetState extends State<AreaWidget> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Text('a'));
  }
}
''');
    write('lib/flutter_flow/nav/nav.dart', '''
final routes = [
        FFRoute(
          name: '_initialize',
          path: '/',
          builder: (context, _) =>
              appStateNotifier.loggedIn ? AreaWidget() : HomePage(),
        ),
        FFRoute(
          name: AreaWidget.routeName,
          path: AreaWidget.routePath,
          builder: (context, params) => AreaWidget(),
        ),
];
''');
    await ctrl.closeProject();
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.isFlutterFlowProject, isTrue);
    ctrl.openClass('AreaWidget');
    expect(ctrl.pageRoute, '/area');
    expect(await ctrl.setPageRoute('areaTESTES'), isNull);
    expect(
      st().buffers[fileOf('lib/area/area_widget.dart')],
      contains("routePath = '/areaTESTES';"),
    );
    expect(ctrl.pageRoute, '/areaTESTES');

    final nav = fileOf('lib/flutter_flow/nav/nav.dart');
    expect(ctrl.canRequireLogin, isTrue);
    ctrl.setPageRequiresLogin(true);
    expect(
      st().buffers[nav],
      contains(
        '          path: AreaWidget.routePath,\n'
        '          requireAuth: true,\n'
        '          builder: (context, params) => AreaWidget(),',
      ),
    );
    expect(ctrl.pageRequiresLogin, isTrue);
    ctrl.setPageRequiresLogin(false);
    expect(st().buffers[nav], isNot(contains('requireAuth')));
    expect(
      st().buffers[nav],
      contains('path: AreaWidget.routePath,\n          builder: (context, params)'),
    );
  });

  test('bottom sheet imports its component; required params can become optional', () async {
    File(fileOf('lib/components/cartao.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
import 'package:flutter/material.dart';

class Cartao extends StatelessWidget {
  const Cartao({super.key, required this.titulo, required this.cor});
  final String titulo;
  final Color cor;
  @override
  Widget build(BuildContext context) => Text(titulo);
}
''');
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    ctrl.setActionFlow(
      'HomePage/body/child/children.0',
      ActionTrigger.tap,
      ActionFlow([
        FlowAction(const ActionStep(StepKind.bottomSheet, page: 'Cartao', code: "titulo: 'Oi'")),
      ], isAsync: true),
    );
    final home = st().buffers[fileOf('lib/pages/home_page.dart')]!;
    expect(home, contains("import '../components/cartao.dart';"));
    expect(home, contains("Cartao(titulo: 'Oi')"));

    // FlutterFlow-like: the parameter becomes optional in the component.
    expect(ctrl.makeParamOptional('Cartao', 'titulo'), isTrue);
    final cartao = st().buffers[fileOf('lib/components/cartao.dart')]!;
    expect(cartao, contains("this.titulo = ''"));
    expect(
      st().classes['Cartao']!.params.firstWhere((w) => w.name == 'titulo').isRequired,
      isFalse,
    );
    // No simple default for a Color: refused, code unchanged.
    expect(ctrl.makeParamOptional('Cartao', 'cor'), isFalse);
    expect(st().buffers[fileOf('lib/components/cartao.dart')], cartao);

    // New sheets use the app animation: the helper file comes along.
    expect(home, contains('sheetAnimationStyle: loomSheetAnimation'));
    expect(home, contains('LoomSheetIn('));
    expect(home, contains("import '../flutteryx_animations.dart';"));
    expect(st().buffers[fileOf('lib/flutteryx_animations.dart')], contains('class LoomSheetIn'));
  });

  test('AI guide: written on open, user text kept, removal turns it off', () async {
    // Opening wrote it (setting on by default) — wait for the async write.
    for (var i = 0; i < 20 && !ctrl.hasAiGuide; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(ctrl.hasAiGuide, isTrue);
    final guide = File(fileOf('.flutteryx/GUIDE.md')).readAsStringSync();
    expect(guide, contains('`HomePage`'));
    expect(guide.toLowerCase(), isNot(contains('flutterflow')));
    File(fileOf('CLAUDE.md'))
        .writeAsStringSync('# Regras\n\n${File(fileOf('CLAUDE.md')).readAsStringSync()}');
    ctrl.createPage('Contato');
    // Saving refreshes the guide by itself.
    await ctrl.save();
    expect(File(fileOf('.flutteryx/GUIDE.md')).readAsStringSync(), contains('ContatoPage'));
    expect(File(fileOf('CLAUDE.md')).readAsStringSync(), startsWith('# Regras\n'));
    expect(await ctrl.writeAiGuide(), 0);

    await ctrl.removeAiGuide();
    expect(File(fileOf('CLAUDE.md')).readAsStringSync(), '# Regras\n');
    expect(File(fileOf('AGENTS.md')).existsSync(), isFalse);
    expect(ctrl.aiGuideOptedOut, isTrue);
    expect(await ctrl.writeAiGuide(), 0);
    expect(await ctrl.writeAiGuide(force: true), greaterThan(0));
    expect(ctrl.aiGuideOptedOut, isFalse);
  });

  test('add an on-load animation to any widget, then remove it', () async {
    // Without the SDK (tests) the package can't be added: refused.
    const box = 'HomePage/body/child/children.2'; // Container
    final before = st().buffers[fileOf('lib/pages/home_page.dart')];
    await ctrl.addAnimation(box, 'fade');
    expect(st().buffers[fileOf('lib/pages/home_page.dart')], before);
    // With flutter_animate in the project.
    final pub = File(fileOf('pubspec.yaml'));
    pub.writeAsStringSync(
      pub.readAsStringSync().replaceFirst(
        RegExp(r'dependencies:\r?\n'),
        'dependencies:\n  flutter_animate: ^4.5.2\n',
      ),
    );
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    await ctrl.addAnimation(box, 'fade');
    final home = fileOf('lib/pages/home_page.dart');
    var src = st().buffers[home]!;
    expect(src, contains("animateOnPageLoad(animationsMap['containerOnPageLoadAnimation']!)"));
    expect(src, contains('final animationsMap = <String, AnimationInfo>{'));
    expect(src, contains('FadeEffect('));
    expect(src, contains("import 'package:flutter_animate/flutter_animate.dart';"));
    expect(src, contains("import '../flutteryx_animations.dart';"));
    expect(
      st().buffers[fileOf('lib/flutteryx_animations.dart')],
      contains('extension LoomAnimateWidget on Widget'),
    );
    final n = st().currentFile!.findNode(box)!;
    expect(n.type, 'Container');
    expect(n.animations.single.key, 'containerOnPageLoadAnimation');
    expect(
      ctrl.currentAnimations['containerOnPageLoadAnimation']!.effects.single.type,
      'FadeEffect',
    );

    // A second one gets its own key.
    await ctrl.addAnimation('HomePage/body/child/children.0', 'slide');
    expect(ctrl.currentAnimations.keys, hasLength(2));

    // Pulse repeats back and forth; "Repetir" turns it off and on.
    await ctrl.addAnimation('HomePage/body/child/children.0', 'pulse');
    final pulseKey = ctrl.currentAnimations.keys.last;
    var pulse = ctrl.currentAnimations[pulseKey]!;
    expect(pulse.effects.single.type, 'ScaleEffect');
    expect((pulse.loop, pulse.reverse), (true, true));
    ctrl.setAnimationRepeat(pulseKey, loop: false, reverse: true);
    pulse = ctrl.currentAnimations[pulseKey]!;
    expect((pulse.loop, pulse.reverse), (false, false));
    ctrl.setAnimationRepeat(pulseKey, loop: true, reverse: false);
    pulse = ctrl.currentAnimations[pulseKey]!;
    expect((pulse.loop, pulse.reverse), (true, false));
    ctrl.removeAnimation('HomePage/body/child/children.0', pulseKey);
    expect(ctrl.currentAnimations.keys, hasLength(2));

    ctrl.removeAnimation(box, 'containerOnPageLoadAnimation');
    src = st().buffers[home]!;
    expect(src, isNot(contains('containerOnPageLoadAnimation')));
    expect(st().currentFile!.findNode(box)!.animations, isEmpty);
    expect(ctrl.currentAnimations.keys, hasLength(1));
    // "Itens em sequência": the other children of the Column surge one
    // after the other (80 ms apart); the animated one keeps its own.
    const column = 'HomePage/body/child';
    final kids = ctrl.staggerChildren(column);
    expect(kids.length, greaterThan(2));
    await ctrl.addStaggeredAnimation(column);
    for (var i = 0; i < kids.length; i++) {
      final n = st().currentFile!.findNode(kids[i].id)!;
      expect(n.animations, hasLength(1), reason: n.id);
      final a = ctrl.currentAnimations[n.animations.single.key]!;
      if (i == 0) continue;
      expect(a.effects.map((e) => e.type), ['FadeEffect', 'MoveEffect']);
      expect(msOf(a.effects.first.args['delay']!.source), i * staggerStepMs);
    }
    expect(st().parsed.values.any((f) => f.hasErrors), isFalse);
  });

  test('Tema › Fonte: font files bundled in pubspec and set in ThemeData', () async {
    final font = File(r'C:\Windows\Fonts\segoeuib.ttf');
    final tmp = Directory.systemTemp.createTempSync('loom_font_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final file = p.join(tmp.path, 'Marca-Bold.ttf');
    if (font.existsSync()) {
      font.copySync(file);
    } else {
      File(file).writeAsBytesSync([0, 1, 0, 0]);
    }
    expect(await ctrl.addFontFiles('Marca', [file]), isNull);
    expect(File(fileOf('assets/fonts/marca/Marca-Bold.ttf')).existsSync(), isTrue);
    final fonts = ctrl.projectFonts;
    expect(fonts.single.family, 'Marca');
    expect(fonts.single.files.single.weight, 700);
    expect(ctrl.setProjectFont('Marca'), isNull);
    expect(ctrl.projectFont(), 'Marca');
    expect(st().buffers[fileOf('lib/main.dart')], contains("fontFamily: 'Marca'"));
    ctrl.undo();
    expect(ctrl.projectFont(), isNull);
    // Dark mode on: the font goes to darkTheme too, before and after.
    ctrl.setDarkModeEnabled(true);
    expect(ctrl.setProjectFont('Marca'), isNull);
    var entry = findAppEntry(st().parsed.values);
    expect(themeFontFamily(entry.themeSource!), 'Marca');
    expect(themeFontFamily(entry.darkThemeSource!), 'Marca');
    ctrl.setDarkModeEnabled(false);
    ctrl.setDarkModeEnabled(true);
    entry = findAppEntry(st().parsed.values);
    expect(themeFontFamily(entry.darkThemeSource!), 'Marca');
    expect(ctrl.setProjectFont(null), isNull);
    entry = findAppEntry(st().parsed.values);
    expect(themeFontFamily(entry.darkThemeSource!), isNull);
    ctrl.setDarkModeEnabled(false);
    await ctrl.removeFont('Marca');
    expect(ctrl.projectFonts, isEmpty);
    expect(Directory(fileOf('assets/fonts/marca')).existsSync(), isFalse);
  });

  test('Tema › Ícones: icon font with a generated class, picked, refused and removed', () async {
    final tmp = Directory.systemTemp.createTempSync('loom_icons_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final ttf = p.join(tmp.path, 'brand.ttf');
    File(ttf).writeAsBytesSync([0, 1, 0, 0]);
    final config = p.join(tmp.path, 'config.json');
    File(config).writeAsStringSync(
      '{"name":"brand","glyphs":[{"css":"logo-full","code":59392},{"css":"cart","code":59393}]}',
    );
    expect(await ctrl.addIconFont(ttf, 'nope.txt', 'x'), isNotNull, reason: 'missing map file');
    expect(await ctrl.addIconFont(ttf, config, 'brand'), isNull);
    final cls = fileOf('lib/theme/icons/brand_icons.dart');
    expect(st().buffers[cls], contains('static const IconData logoFull = IconData(0xe800'));
    expect(File(fileOf('assets/fonts/brandicons/brand.ttf')).existsSync(), isTrue);
    final pack = ctrl.iconPacks.single;
    expect(pack.id, 'BrandIcons');
    expect(pack.count, 2);
    // The canvas loads the font from the project's own copy.
    expect(pack.fonts.single.family, 'BrandIcons');
    expect(pack.fonts.single.files.single, fileOf('assets/fonts/brandicons/brand.ttf'));
    // An icon font is not a text font.
    expect(ctrl.projectFonts.single.family, 'BrandIcons');
    expect(ctrl.iconFontFamilies, {'BrandIcons'});
    // The canvas reads the glyph.
    expect(
      evalAs<Object>(parseExpression('BrandIcons.cart'), const EvalEnv()),
      const PackGlyph(0xe801, fontFamily: 'BrandIcons'),
    );
    expect(await ctrl.addIconFont(ttf, config, 'brand'), isNotNull, reason: 'name taken');

    // Picking one of its icons imports the class.
    ctrl.openClass('HomePage');
    final icon = st().currentFile!
        .findNode('HomePage')!
        .descendants
        .firstWhere((n) => n.baseType == 'Icon');
    ctrl.setIcon(icon.id, 'BrandIcons.cart');
    final home = fileOf('lib/pages/home_page.dart');
    expect(st().buffers[home], contains('Icon(BrandIcons.cart'));
    final import = "import 'package:${st().pubspec!.name}/theme/icons/brand_icons.dart';";
    expect(st().buffers[home], contains(import));

    // Another icon library: the pack's import leaves with its last icon.
    ctrl.setIcon(icon.id, 'Icons.star');
    expect(st().buffers[home], isNot(contains(import)));
    ctrl.undo(); // one step: the icon and its import come back together
    expect(st().buffers[home], contains(import));
    expect(st().buffers[home], contains('Icon(BrandIcons.cart'));

    // Deleting the Icon widget takes the import too.
    ctrl.select(icon.id);
    ctrl.removeSelected();
    expect(st().buffers[home], isNot(contains('BrandIcons')));
    ctrl.undo();
    expect(st().buffers[home], contains(import));

    // The icon itself can't be cleared: `Icon(size: 48)` doesn't compile.
    ctrl.setProp(icon.id, '#0', null);
    expect(st().buffers[home], contains('Icon(BrandIcons.cart'));

    // Removing is refused while a page uses it.
    expect(ctrl.iconPackUsers(pack), ['lib/pages/home_page.dart']);
    expect(await ctrl.removeIconPack(pack), isNotNull);
    expect(ctrl.iconPacks, hasLength(1));

    // Back to a Material icon: the pack leaves with its import, class and font.
    ctrl.setIcon(icon.id, 'Icons.explore');
    expect(await ctrl.removeIconPack(ctrl.iconPacks.single), isNull);
    expect(st().buffers[home], isNot(contains('brand_icons.dart')));
    expect(st().buffers[cls] ?? deletedFile, deletedFile);
    expect(ctrl.iconPacks, isEmpty);
    expect(ctrl.projectFonts, isEmpty);
    expect(File(fileOf('pubspec.yaml')).readAsStringSync(), isNot(contains('BrandIcons')));
    expect(Directory(fileOf('assets/fonts/brandicons')).existsSync(), isFalse);
    expect(projectIconClasses, isEmpty);
  });

  test('Banco de dados: Supabase table code, Firebase and Firestore collections', () async {
    const table = SupaTable(
      name: 'clientes',
      columns: [
        SupaColumn(name: 'id', pgType: 'int8', dartType: 'int', isPrimaryKey: true),
        SupaColumn(name: 'nome', pgType: 'text', dartType: 'String'),
      ],
    );
    expect(ctrl.hasSupabaseTableCode(table), isFalse);
    ctrl.generateSupabaseCode([table]);
    expect(ctrl.hasSupabaseTableCode(table), isTrue);
    expect(
      st().buffers[fileOf('lib/database/supabase/clientes.dart')],
      contains('class ClientesTable'),
    );

    expect(ctrl.firebaseProjectId, isNull);
    final e = await ctrl.connectFirebase([
      'const firebaseConfig = { apiKey: "AIza", projectId: "demo", messagingSenderId: "1", '
          'appId: "1:1:web:a" };',
    ], const {});
    expect(e, isNull);
    expect(ctrl.firebaseProjectId, 'demo');
    expect(st().buffers[fileOf('lib/main.dart')], contains('Firebase.initializeApp('));
    expect(await ctrl.connectFirebase(['lixo'], const {}), isNotNull);

    expect(
      ctrl.saveFirestoreCollection(
        const FirestoreCollection('pedidos', [FirestoreField('total', 'double')]),
      ),
      isNull,
    );
    final col = ctrl.firestoreCollections.single;
    expect(col.fields.single.name, 'total');
    // Renamed: the old file goes away.
    ctrl.saveFirestoreCollection(
      const FirestoreCollection('vendas', [FirestoreField('total', 'double')]),
      old: col,
    );
    expect(ctrl.firestoreCollections.map((c) => c.name), ['vendas']);
    expect(
      ctrl.saveFirestoreCollection(const FirestoreCollection('vendas', []), old: null),
      isNotNull,
      reason: 'duplicate name',
    );
    ctrl.deleteFirestoreCollection(ctrl.firestoreCollections.single);
    expect(ctrl.firestoreCollections, isEmpty);
  });

  test('API tab: calls saved to lib/api with the HTTP helper; edit and remove', () {
    expect(ctrl.apiCalls, isEmpty);
    expect(ctrl.apiCallsPath, fileOf('lib/api/api_calls.dart'));
    const call = ApiCallDef(
      name: 'buscarClientes',
      url: 'https://x.com/clientes?q=[busca]',
      variables: [ApiVariable('busca', defaultValue: "''")],
    );
    expect(ctrl.saveApiCall(call), isNull);
    expect(st().buffers[fileOf('lib/api/api_manager.dart')], contains('class ApiManager'));
    final saved = ctrl.apiCalls.single;
    expect(saved.url, 'https://x.com/clientes?q=[busca]');
    expect(ctrl.saveApiCall(const ApiCallDef(name: 'buscarClientes', url: 'https://y')), isNotNull);
    expect(ctrl.saveApiCall(saved.copyWith(method: 'POST', body: '{"q": "<busca>"}')), isNull);
    expect(ctrl.apiCalls.single.method, 'POST');
    expect(ctrl.apiCalls.single.body, '{"q": "<busca>"}');
    ctrl.deleteApiCall(ctrl.apiCalls.single);
    expect(ctrl.apiCalls, isEmpty);
  });

  test('add and remove page parameters (optional by default)', () {
    ctrl.createPage('Detalhe');
    final file = st().classes['DetalhePage']!.file;
    expect(ctrl.addClassParam('DetalhePage', 'idProduto', 'int'), isTrue);
    expect(st().buffers[file], contains('this.idProduto'));
    expect(st().buffers[file], contains('final int? idProduto;'));
    final w = st().classes['DetalhePage']!.params.single;
    expect((w.name, w.isRequired, w.type), ('idProduto', false, 'int?'));
    expect(ctrl.addClassParam('DetalhePage', 'idProduto', 'int'), isFalse);
    expect(ctrl.addClassParam('DetalhePage', 'Mau Nome', 'int'), isFalse);
    expect(ctrl.removeClassParam('DetalhePage', 'idProduto'), isTrue);
    expect(st().buffers[file], isNot(contains('idProduto')));
    expect(st().classes['DetalhePage']!.params, isEmpty);
  });

  test('Animações: page transition hooked into MaterialApp, sheets updated', () async {
    // An existing sheet written before the setting.
    File(fileOf('lib/components/cartao.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
import 'package:flutter/material.dart';

class Cartao extends StatelessWidget {
  const Cartao({super.key});
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => showModalBottomSheet(context: context, builder: (context) => const Text('x')),
    child: const Text('abrir'),
  );
}
''');
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.readAppAnimations().page, 'platform');
    expect(ctrl.ffPageTransitions, isFalse);
    final n = await ctrl.setAppAnimations(
      const AppAnimations(page: 'slideLeft', pageMs: 400, sheet: 'fade', sheetMs: 200),
      existingSheets: true,
    );
    expect(n, 3);
    final main = File(fileOf('lib/main.dart')).readAsStringSync();
    expect(main, contains('pageTransitionsTheme: loomPageTransitions'));
    expect(main, contains("import 'flutteryx_animations.dart';"));
    final cartao = File(fileOf('lib/components/cartao.dart')).readAsStringSync();
    expect(cartao, contains('sheetAnimationStyle: loomSheetAnimation'));
    expect(cartao, contains("LoomSheetIn(child: const Text('x'))"));
    expect(cartao, contains("import '../flutteryx_animations.dart';"));
    final a = ctrl.readAppAnimations();
    expect((a.page, a.pageMs, a.sheet, a.sheetMs), ('slideLeft', 400, 'fade', 200));
    // Saving again doesn't hook twice.
    await ctrl.setAppAnimations(a.copyWith(page: 'fade'));
    final again = File(fileOf('lib/main.dart')).readAsStringSync();
    expect(
      'loomPageTransitions'.allMatches(again).length,
      'loomPageTransitions'.allMatches(main).length,
    );
  });

  test('set home page edits MaterialApp and adds the import', () {
    ctrl.createPage('Inicio');
    ctrl.setHomePage('InicioPage');
    final main = st().buffers[fileOf('lib/main.dart')]!;
    expect(main, contains('home: const InicioPage()'));
    expect(main, contains("import 'pages/inicio_page.dart';"));
    expect(ctrl.homeClass, 'InicioPage');
  });

  test('Adicionar: components and custom widgets go into the tree with their import', () {
    ctrl.createComponent('Card de produto');
    expect(ctrl.instanceSource('CardDeProduto'), 'CardDeProduto()');
    ctrl.openClass('HomePage');
    final home = st().current!.file;
    final before = st().buffers[home]!;
    ctrl.select('HomePage/body/child'); // Column
    ctrl.insertSmart(ctrl.instanceSource('CardDeProduto'));
    expect(st().selected!.type, 'CardDeProduto');
    expect(st().selected!.kind, LoomNodeKind.customWidget);
    expect(st().buffers[home], contains("components/card_de_produto.dart';"));
    ctrl.undo(); // instance and import in one step
    expect(st().buffers[home], before);

    // Código do projeto › Widget: a custom widget, listed in Adicionar.
    final file = ctrl.createCustomWidget('Mapa de lojas')!;
    expect(file, fileOf('lib/custom_code/widgets/mapa_de_lojas.dart'));
    expect(st().buffers[file], contains('class MapaDeLojas extends StatefulWidget'));
    expect(
      st().buffers[fileOf('lib/custom_code/widgets/index.dart')],
      contains("export 'mapa_de_lojas.dart' show MapaDeLojas;"),
    );
    expect(st().parsed[file]!.hasErrors, isFalse);
    expect(st().customWidgets.map((c) => c.name), ['MapaDeLojas']);
    expect(st().components.map((c) => c.name), isNot(contains('MapaDeLojas')));
    expect(ctrl.createCustomWidget('mapa de lojas'), isNull, reason: 'duplicate');
    final src = ctrl.instanceSource('MapaDeLojas');
    expect(src, 'MapaDeLojas(width: double.infinity, height: 200.0)');
    ctrl.openClass('HomePage');
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(src);
    expect(st().selected!.type, 'MapaDeLojas');
    expect(st().buffers[home], contains("custom_code/widgets/mapa_de_lojas.dart';"));

    // FlutterFlow style: `custom_widgets.X(...)` is a project widget too.
    final ff = parseDartFile(
      'a.dart',
      'import "package:flutter/widgets.dart";\n'
          'class A extends StatelessWidget {\n'
          '  Widget build(BuildContext c) => custom_widgets.MapaDeLojas(width: 1);\n'
          '}\n',
      projectWidgets: {'A', 'MapaDeLojas'},
    );
    final node = ff.classes.single.root!;
    expect(node.kind, LoomNodeKind.customWidget);
    expect(node.baseType, 'MapaDeLojas');
  });

  test('new colors always get a valid Dart name', () {
    // New colors go to the theme colors (created on the first one).
    expect(ctrl.themeAddColor('1 azul', 0xFF0000FF), 'AppTheme.of(context).n1Azul');
    expect(ctrl.themeAddColor('default', 0xFF00FF00), 'AppTheme.of(context).defaultValue');
    expect(ctrl.themeAddColor('Vermelho ×2!', 0xFFFF0000), 'AppTheme.of(context).vermelho2');
    final src = st().buffers[ctrl.modeThemePath]!;
    expect(parseDartFile('app_theme.dart', src).hasErrors, isFalse);
    expect(
      ctrl.flutterFlowTheme!.modes['Tema claro']!.map((c) => c.name),
      containsAll(['n1Azul', 'defaultValue', 'vermelho2']),
    );
    expect(ctrl.appColors, isNull);
    expect(ctrl.createComponent('2 card'), 'N2Card');
  });

  test('smart insert: as child, else as sibling after the selection', () {
    ctrl.select('HomePage/body/child/children.0'); // Text: no slot
    ctrl.insertSmart("Text('irmão')");
    expect(st().selectedId, 'HomePage/body/child/children.1');
    ctrl.select('HomePage/body/child'); // Column
    ctrl.insertSmart('Divider()');
    expect(st().selected!.type, 'Divider');
    expect(st().selectedId, 'HomePage/body/child/children.7');
  });

  test('typing into one property coalesces into one undo step', () {
    final id = 'HomePage/body/child/children.0';
    for (final t in ['O', 'Ol', 'Olá']) {
      ctrl.setProp(id, '#0', "'$t'");
    }
    expect(st().selectedId, id);
    ctrl.undo();
    expect(st().buffers[fileOf('lib/pages/home_page.dart')], contains("'Bem-vindo ao Nav App'"));
    expect(st().canUndo, isFalse);
  });

  test('edits after format-on-save use the formatted offsets', () async {
    // Big files are not formatted per edit, only on save.
    final f = fileOf('lib/pages/big_page.dart');
    final filler = [for (var i = 0; i < 700; i++) "  'linha de texto $i',"].join('\n');
    File(f).writeAsStringSync('''
import 'package:flutter/material.dart';

const filler = [
$filler
];

class BigPage extends StatelessWidget {
  const BigPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('DEMO', style: TextStyle(fontSize: 22)),
        ],
      ),
    );
  }
}
''');
    expect(await ctrl.openProject(project.path), isTrue);
    // Written as the formatter would, so the file counts as formatted.
    final lang = st().pubspec?.languageVersion;
    File(f).writeAsStringSync(CodeFormatter(lang).tryFormat(File(f).readAsStringSync())!);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(st().formatted[f], isTrue);
    ctrl.openClass('BigPage');
    const id = 'BigPage/body/children.0';
    ctrl.setProp(id, 'style.color', 'Color(0xFF5593C4)');
    ctrl.setProp(id, 'style.letterSpacing', '1.5');
    await ctrl.save();
    ctrl.setProp(id, 'style.color', 'Colors.red');
    final out = st().buffers[f]!;
    expect(st().parsed[f]!.hasErrors, isFalse, reason: out);
    expect(out, contains('color: Colors.red'));
    expect(out, isNot(contains('0xFF5593C4')));
  });

  test('app settings: rename project and remove a platform', () async {
    final web = Directory(fileOf('web'))..createSync();
    File(p.join(web.path, 'index.html')).writeAsStringSync('<title>nav_app</title>');
    expect(await ctrl.openProject(project.path), isTrue);
    expect(ctrl.hasPlatform('web'), isTrue);
    expect(ctrl.hasPlatform('android'), isFalse);

    expect(await ctrl.renameProject('novo_app'), greaterThan(0));
    expect(File(fileOf('pubspec.yaml')).readAsStringSync(), contains('name: novo_app'));
    expect(File(fileOf('web/index.html')).readAsStringSync(), '<title>novo_app</title>');
    expect(st().pubspec?.name, 'novo_app');
    expect(ctrl.readAppConfig()!.name, 'novo_app');

    expect(await ctrl.removePlatform('web'), isTrue);
    expect(web.existsSync(), isFalse);
    expect(ctrl.hasPlatform('web'), isFalse);
    final moved = Directory(appData.path)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('index.html'));
    expect(moved, isNotEmpty);
  });

  test('an edit that would break the code is refused', () {
    final f = fileOf('lib/pages/home_page.dart');
    final before = st().buffers[f];
    ctrl.setProp('HomePage/body/child/children.0', '#0', "'sem fim");
    expect(st().buffers[f], before);
    expect(st().canUndo, isFalse);
  });

  test('external change reloads clean files', () async {
    final f = fileOf('lib/pages/details_page.dart');
    final text = File(f).readAsStringSync().replaceAll("'Versão'", "'Versão externa'");
    File(f).writeAsStringSync(text);
    for (var i = 0; i < 40 && st().buffers[f] != text; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(st().buffers[f], text);
    expect(st().conflicts, isEmpty);
  });

  test('external change on a dirty file raises a conflict', () async {
    ctrl.setProp('HomePage/appBar', 'centerTitle', 'false');
    final f = fileOf('lib/pages/home_page.dart');
    File(f).writeAsStringSync('${File(f).readAsStringSync()}\n// externo\n');
    for (var i = 0; i < 40 && st().conflicts.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(st().conflicts.single.file, f);
    ctrl.resolveConflict(st().conflicts.single, reload: true);
    expect(st().buffers[f], contains('// externo'));
    expect(st().isDirty, isFalse);
  });

  test('files with syntax errors block visual edits', () async {
    final f = fileOf('lib/pages/details_page.dart');
    File(f)
        .writeAsStringSync('class X extends StatelessWidget { Widget build(c) { return Text(; } }');
    for (var i = 0; i < 40 && !(st().parsed[f]?.hasErrors ?? false); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    ctrl.openClass('X');
    expect(ctrl.apply('x', (c) => throw StateError('should not run')), isFalse);
    expect(ctrl.syntaxProblems, isNotEmpty);
  });
}

/// Small pure units that don't need a project.
void conditionTests() {
  test('editing the condition of a conditional widget rewrites only the condition', () async {
    final project = copyFixture('messy_app');
    final appData = Directory.systemTemp.createTempSync('loom_cond_');
    final container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = container.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('DashboardPage');
    final root = container.read(editorProvider).current!.root!;
    final ifNode = root.descendants.firstWhere((n) => n.type == 'if' && n.conditionSpan != null);
    expect(ifNode.label, '_loading');
    ctrl.setNodeCondition(ifNode.id, '_loading && _selected > 0');
    final src = container.read(editorProvider).buffers[ifNode.file]!;
    expect(src, contains('if (_loading && _selected > 0)'));
    final ternary = container
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.type == '?:' && n.label == '_selected > 0');
    ctrl.setNodeCondition(ternary.id, '_selected >= 1');
    expect(
      container.read(editorProvider).buffers[ifNode.file]!,
      contains("_selected >= 1 ? const Text('Selecionado')"),
    );
    await ctrl.closeProject();
    container.dispose();
  });
}

void unitTests() {
  test('flutter create project: the page in main.dart is listed', () async {
    final project = copyFixture('counter_app');
    final appData = Directory.systemTemp.createTempSync('loom_ctrl_');
    final container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = container.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    final st = container.read(editorProvider);
    expect(st.pages.map((c) => c.name), ['MyHomePage']);
    expect(st.components, isEmpty); // MyApp (MaterialApp) is code-only
    expect(st.currentClass, 'MyHomePage');
    await ctrl.closeProject();
    container.dispose();
  });

  test('code-only files are not pages/components; code files are grouped', () {
    final base = p.join('C:', 'p', 'lib');
    String f(String rel) => p.join(base, rel);
    final st = EditorState(
      buffers: {
        f('main.dart'): '',
        f('app_state.dart'): '',
        f(p.join('flutter_flow', 'custom_functions.dart')): '',
        f(p.join('custom_code', 'actions', 'abrir.dart')): '',
        f(p.join('custom_code', 'actions', 'index.dart')): '',
        f(p.join('home', 'home_widget.dart')): '',
      },
    );
    expect(st.isDesignFile(f(p.join('home', 'home_widget.dart'))), isTrue);
    for (final rel in [
      'main.dart',
      'app_state.dart',
      p.join('flutter_flow', 'flutter_flow_widgets.dart'),
      p.join('custom_code', 'widgets', 'x.dart'),
    ]) {
      expect(st.isDesignFile(f(rel)), isFalse, reason: rel);
    }
    final g = st.codeFiles;
    expect(g.keys, containsAll(['App', 'Custom functions', 'Custom actions']));
    expect(g['Custom actions'], [f(p.join('custom_code', 'actions', 'abrir.dart'))]);
  });

  group('backup', () {
    test('keeps 20 sessions and never writes inside the project', () async {
      final project = copyFixture('counter_app');
      final base = Directory.systemTemp.createTempSync('loom_bk_');
      for (var i = 0; i < 23; i++) {
        final b = BackupService(
          projectRoot: project.path,
          projectName: 'counter_app',
          baseDir: base.path,
          sessionStart: DateTime(2026, 1, 1, 0, 0, i),
        );
        final out = await b.backupBeforeWrite(p.join(project.path, 'lib', 'main.dart'));
        expect(out, isNotNull);
        expect(await b.backupBeforeWrite(p.join(project.path, 'lib', 'main.dart')), isNull);
      }
      final dirs = Directory(base.path).listSync().whereType<Directory>().single.listSync();
      expect(dirs, hasLength(20));
      expect(readProjectInfo(project.path)!.name, 'counter_app');
    });
  });

  test('undo stack', () {
    final u = UndoStack(maxChars: 100);
    u.push(HistoryEntry(label: 'a', before: {'f': 'x' * 30}, after: {'f': 'y' * 30}));
    u.push(HistoryEntry(label: 'b', before: {'f': 'y' * 30}, after: {'f': 'z' * 30}));
    expect(u.length, 1); // oldest dropped by memory cap
    expect(u.undo()!.label, 'b');
    expect(u.redo()!.label, 'b');
  });

  test('settings round-trip', () async {
    final dir = Directory.systemTemp.createTempSync('loom_set_');
    final store = SettingsStore(dir.path);
    await store.save(const Settings(autoSave: true).withRecent(r'C:\a\b', 'b'));
    final s = store.load();
    expect(s.autoSave, isTrue);
    expect(s.recent.single.name, 'b');
  });

  test('hidden project folders: hide, saved, show again', () async {
    final dir = Directory.systemTemp.createTempSync('loom_set_');
    final store = SettingsStore(dir.path);
    var s = const Settings().withHidden(r'C:\proj\a', true).withHidden(r'C:\proj\b', true);
    expect(s.isHidden(r'c:\proj\a'), isTrue);
    await store.save(s);
    s = store.load();
    expect(s.hiddenProjects, [r'C:\proj\a', r'C:\proj\b']);
    s = s.withHidden(r'C:\proj\a', false);
    expect(s.hiddenProjects, [r'C:\proj\b']);
    expect(s.isHidden(r'C:\proj\a'), isFalse);
  });
}
