import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

ExprFunction fn(String code) => parseExpression(code)! as ExprFunction;

/// The "Repetir para cada item" block, and actions that run when a
/// checkbox / switch / slider changes without untying it from the page.
void main() {
  test('loop: read as a block with its body, written back the same', () {
    final flow = parseFlow(
      fn('''() async {
        for (final item in _model.itens) {
          debugPrint('a');
          if (item == 'x') {
            return;
          }
        }
        debugPrint('fim');
      }'''),
    );
    expect(flow.nodes, hasLength(2));
    final loop = flow.nodes.first as FlowLoop;
    expect(loop.list, '_model.itens');
    expect(loop.item, 'item');
    expect(loop.body, hasLength(2));
    expect(loop.body.last, isA<FlowCondition>());
    expect(flow.actionCount, 5);
    expect(flowLabel(loop), contains('_model.itens'));
    final code = buildFlowClosure(flow).replaceAll(RegExp(r'\s+'), ' ');
    expect(
      code,
      contains("for (final item in _model.itens) { debugPrint('a'); if (item == 'x') {"),
    );
    expect(parseExpression(buildFlowClosure(flow)), isNotNull);
    // A new, empty one still writes valid code.
    final empty = buildFlowClosure(ActionFlow([FlowLoop()]));
    expect(empty, contains('for (final item in const []) {'));
    expect(parseExpression(empty), isNotNull);
    // An index loop is not this block: it stays as code.
    final other = parseFlow(fn('() { for (var i = 0; i < 3; i++) { debugPrint("a"); } }'));
    expect(other.nodes.single, isA<FlowAction>());
  });

  test('the value statement of a checkbox is hidden and kept', () {
    final flow = parseFlow(
      fn('''(value) async {
        setState(() => switchValue = value);
        debugPrint('mudou');
      }'''),
    );
    expect(flow.valueState, 'setState(() => switchValue = value)');
    expect(flow.nodes, hasLength(1));
    final code = buildFlowClosure(flow);
    expect(
      code.indexOf('setState(() => switchValue = value);'),
      lessThan(code.indexOf('debugPrint')),
    );
    // FlutterFlow's spelling too.
    final ff = parseFlow(
      fn('(newValue) async { safeSetState(() => _model.switchValue = newValue!); }'),
    );
    expect(ff.valueState, 'safeSetState(() => _model.switchValue = newValue!)');
    expect(ff.nodes, isEmpty);
    // A plain setState somewhere else is just a block.
    final plain = parseFlow(fn("() { debugPrint('a'); setState(() => x = y); }"));
    expect(plain.valueState, isNull);
  });

  test('scroll, tabs and carousel blocks: controllers are created and removed', () async {
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'lib/pages/lista_page.dart')).writeAsStringSync('''
import 'package:flutter/material.dart';

class ListaPage extends StatelessWidget {
  const ListaPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(child: ListView(children: [Text('a')])),
        ],
      ),
    );
  }
}
''');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_sc_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('ListaPage');
    String page() => c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/lista_page.dart'))]!;
    LoomNode first(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);
    void add(String type) {
      ctrl.select(first('Text').id);
      ctrl.insertSmart(specFor(type)!.template);
    }

    // A scroll view with no controller yet is offered with the name it gets.
    final view = ctrl.pageScrollViews.single;
    expect(view.wired, isFalse);
    expect(view.code, 'listViewScrollController');
    expect(ctrl.pageIndexControllers, isEmpty);
    add('AppButton');
    add('AppTabBar');
    add('AppCarousel');
    expect(page(), contains('final tabBarController = AppTabBarController();'));
    expect(page(), contains('final carouselController = AppCarouselController();'));
    expect(
      ctrl.pageIndexControllers.map((x) => x.$2),
      unorderedEquals(['tabBarController', 'carouselController']),
    );

    ctrl.setAction(first('AppButton').id, ActionTrigger.tap, const [
      ActionStep(StepKind.scroll, title: 'bottom', field: 'listViewScrollController'),
      ActionStep(StepKind.goToIndex, title: 'go', field: 'tabBarController', code: '1'),
      ActionStep(StepKind.goToIndex, title: 'next', field: 'carouselController'),
      ActionStep(StepKind.share, code: "'oi'"),
    ]);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    expect(page(), contains('final listViewScrollController = ScrollController();'));
    expect(page(), contains('controller: listViewScrollController'));
    expect(page(), contains("import 'package:share_plus/share_plus.dart';"));
    expect(ctrl.pageScrollViews.single.wired, isTrue);
    final read = parseFlow(actionsOf(first('AppButton')).values.first);
    expect(
      [for (final n in read.nodes) (n as FlowAction).step.kind],
      [StepKind.scroll, StepKind.goToIndex, StepKind.goToIndex, StepKind.share],
    );

    // Deleting everything takes the controllers along.
    for (final t in ['AppButton', 'AppTabBar', 'AppCarousel']) {
      ctrl.select(first(t).id);
      ctrl.removeSelected();
    }
    expect(page(), isNot(contains('tabBarController')));
    expect(page(), isNot(contains('carouselController')));
    expect(page(), isNot(contains('widgets/app_')));
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    await ctrl.closeProject();
    c.dispose();
  });

  test('pull to refresh runs actions; pick image and upload write their helper', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_up_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    String home() => c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;
    LoomNode first(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('RefreshIndicator')!.template);
    expect(eventFor(first('RefreshIndicator'), ActionTrigger.tap), 'onRefresh');
    ctrl.setAction(first('RefreshIndicator').id, ActionTrigger.tap, const [
      ActionStep(StepKind.pickImage, title: 'gallery', value: 'foto'),
      ActionStep(StepKind.uploadFile, text: 'fotos', code: 'foto', value: 'endereco'),
    ]);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    final flat = home().replaceAll(RegExp(r'\s+'), '');
    expect(flat, contains('onRefresh:()async{'));
    expect(flat, contains('foto=(awaitImagePicker().pickImage(source:ImageSource.gallery'));
    expect(flat, contains("endereco=awaitAppStorage.upload('fotos',foto);"));
    expect(home(), contains("import 'package:image_picker/image_picker.dart';"));
    expect(home(), contains("import '../backend/app_storage.dart';"));
    expect(home(), contains('String? foto;'));
    expect(home(), contains('String? endereco;'));
    final helper = p.normalize(p.join(project.path, 'lib/backend/app_storage.dart'));
    expect(c.read(editorProvider).buffers[helper], contains('class AppStorage'));
    // Not a page or a component.
    expect(c.read(editorProvider).components.map((x) => x.name), isNot(contains('AppStorage')));
    // "Baixar arquivo": its helper is written once, the path is a field.
    ctrl.setAction(first('RefreshIndicator').id, ActionTrigger.tap, const [
      ActionStep(StepKind.downloadFile, code: 'endereco', text: 'foto.jpg', value: 'baixado'),
    ]);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    expect(
      home().replaceAll(RegExp(r'\s+'), ''),
      contains("baixado=awaitAppDownload.download(endereco,fileName:'foto.jpg',);"),
    );
    expect(home(), contains("import '../backend/app_download.dart';"));
    // Formatted (trailing comma), it is still the same block.
    final read = parseFlow(actionsOf(first('RefreshIndicator'))[ActionTrigger.tap]);
    final step = (read.nodes.single as FlowAction).step;
    expect(step.kind, StepKind.downloadFile);
    expect((step.code, step.text, step.value), ('endereco', 'foto.jpg', 'baixado'));
    expect(home(), contains('String? baixado;'));
    final download = p.normalize(p.join(project.path, 'lib/backend/app_download.dart'));
    expect(c.read(editorProvider).buffers[download], contains('class AppDownload'));
    await ctrl.closeProject();
    c.dispose();
  });

  test('play sound and vibrate with the motor write their helpers once', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_snd_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    String home() => c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;
    String? helper(String rel) =>
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, rel))];
    LoomNode first(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('ElevatedButton')!.template);
    ctrl.setAction(first('ElevatedButton').id, ActionTrigger.tap, const [
      ActionStep(StepKind.sound, title: 'play', text: 'assets/sounds/acerto.mp3', extra: '0.5'),
      ActionStep(StepKind.sound, title: 'loop', text: 'assets/sounds/musica.mp3'),
      ActionStep(StepKind.sound, title: 'stop'),
      ActionStep(StepKind.haptic, title: 'heavyImpact', extra: 'motor'),
    ]);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    final flat = home().replaceAll(RegExp(r'\s+'), '');
    expect(flat, contains("AppSound.play('assets/sounds/acerto.mp3',volume:0.5);"));
    expect(flat, contains("AppSound.playLoop('assets/sounds/musica.mp3');"));
    expect(flat, contains('AppSound.stopLoop();'));
    expect(flat, contains('AppVibration.heavy();'));
    // No HapticFeedback left: services.dart isn't needed for it.
    expect(flat, isNot(contains('HapticFeedback')));
    expect(home(), contains("import '../backend/app_sound.dart';"));
    expect(home(), contains("import '../backend/app_vibration.dart';"));
    expect(helper('lib/backend/app_sound.dart'), contains('class AppSound'));
    expect(helper('lib/backend/app_vibration.dart'), contains('class AppVibration'));
    final read = parseFlow(actionsOf(first('ElevatedButton'))[ActionTrigger.tap]);
    expect(
      [for (final n in read.nodes) ((n as FlowAction).step.kind, n.step.title)],
      [
        (StepKind.sound, 'play'),
        (StepKind.sound, 'loop'),
        (StepKind.sound, 'stop'),
        (StepKind.haptic, 'heavyImpact'),
      ],
    );
    await ctrl.closeProject();
    c.dispose();
  });

  test('a Switch gets actions on change and stays tied to its page value', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_lv_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('Switch')!.template);
    LoomNode sw() =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == 'Switch');
    String home() => c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;
    expect(ctrl.valueStateOf(sw().id), 'switchValue');
    // Only keeping the value: no action yet.
    expect(actionsOf(sw()), isEmpty);
    expect(eventFor(sw(), ActionTrigger.tap), 'onChanged');

    ctrl.setAction(sw().id, ActionTrigger.tap, const [ActionStep(StepKind.print, text: 'mudou')]);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    expect(ctrl.valueStateOf(sw().id), 'switchValue', reason: 'still tied');
    expect(home(), contains('setState(() => switchValue = value);'));
    expect(home(), contains("debugPrint('mudou');"));
    final flow = parseFlow(actionsOf(sw())[ActionTrigger.tap]);
    expect(flow.nodes, hasLength(1));
    expect((flow.nodes.single as FlowAction).step.kind, StepKind.print);

    // Editing the flow keeps it; removing the action leaves the value alone.
    ctrl.setActionFlow(
      sw().id,
      ActionTrigger.tap,
      ActionFlow(
        [FlowAction(const ActionStep(StepKind.print, text: 'outra'))],
        params: const ['value'],
      ),
    );
    expect(ctrl.valueStateOf(sw().id), 'switchValue');
    expect(home(), contains("debugPrint('outra');"));
    ctrl.removeAction(sw().id, ActionTrigger.tap);
    expect(home(), isNot(contains('debugPrint')));
    expect(ctrl.valueStateOf(sw().id), 'switchValue');
    expect(actionsOf(sw()), isEmpty);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    await ctrl.closeProject();
    c.dispose();
  });
}
