import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Placements that would break the app are refused with a message that says
/// why, and the new action blocks are written into a real page with what
/// they need (imports, outputs, the Scaffold key).
void main() {
  late ProviderContainer c;
  late EditorController ctrl;
  late Directory project;

  setUp(() async {
    project = copyFixture('nav_app');
    // A page whose content scrolls.
    File(p.join(project.path, 'lib/pages/scroll_page.dart')).writeAsStringSync('''
import 'package:flutter/material.dart';

class ScrollPage extends StatelessWidget {
  const ScrollPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            Text('a'),
            Container(height: 300, child: Column(children: [Text('b')])),
            Stack(children: [Text('c')]),
          ],
        ),
      ),
    );
  }
}
''');
    c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_pl_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
  });

  tearDown(() async {
    await ctrl.closeProject();
    c.dispose();
  });

  String src(String rel) => c.read(editorProvider).buffers[p.normalize(p.join(project.path, rel))]!;
  List<LoomNode> all() {
    final root = c.read(editorProvider).current!.root!;
    return [root, ...root.descendants];
  }

  LoomNode first(String type) => all().firstWhere((n) => n.type == type);

  /// Tries to insert [type] with [into] selected: the refusal message, or
  /// null when it went in.
  String? insert(String type, LoomNode into) {
    final before = c.read(editorProvider).buffers.values.join();
    ctrl.lastMessage = null;
    ctrl.select(into.id);
    ctrl.insertSmart(specFor(type)!.template);
    final changed = c.read(editorProvider).buffers.values.join() != before;
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    if (changed) return null;
    expect(ctrl.lastMessage, isNotNull, reason: 'a refusal always says why');
    return ctrl.lastMessage;
  }

  test('Spacer in a scrolling Column is refused; in a sized one it goes in', () {
    ctrl.openClass('ScrollPage');
    final columns = all().where((n) => n.type == 'Column').toList();
    final why = insert('Spacer', columns.first.children.first);
    expect(why, contains('Não é possível'));
    expect(why, contains('rola'));
    // The inner Column sits in a Container with a height: fine.
    expect(insert('Spacer', columns.last.children.first), isNull);
    expect(src('lib/pages/scroll_page.dart'), contains('Spacer()'));
  });

  test('Positioned outside a Stack is refused; inside it goes in', () {
    ctrl.openClass('ScrollPage');
    final column = first('Column');
    final why = insert('Positioned', column.children.first);
    expect(why, contains('Stack'));
    expect(insert('Positioned', first('Stack').children.first), isNull);
  });

  test('expanding a widget of a scrolling Column is refused', () {
    ctrl.openClass('ScrollPage');
    final text = first('Text');
    final before = src('lib/pages/scroll_page.dart');
    ctrl.lastMessage = null;
    ctrl.setWrapperFlex(text.id, 'Expanded');
    expect(src('lib/pages/scroll_page.dart'), before);
    expect(ctrl.lastMessage, contains('Não é possível'));
  });

  test('moving a Spacer into a scrolling Column is refused', () {
    ctrl.openClass('ScrollPage');
    final columns = all().where((n) => n.type == 'Column').toList();
    expect(insert('Spacer', columns.last.children.first), isNull);
    final spacer = first('Spacer');
    final before = src('lib/pages/scroll_page.dart');
    ctrl.lastMessage = null;
    ctrl.moveTo(spacer.id, DropTarget(columns.first.id, 'children', 0));
    expect(src('lib/pages/scroll_page.dart'), before);
    expect(ctrl.lastMessage, contains('rola'));
  });

  test('a PageView in a Column comes inside a box with a height', () {
    ctrl.openClass('ScrollPage');
    expect(insert('PageView', first('Column').children.first), isNull);
    expect(
      src('lib/pages/scroll_page.dart').replaceAll(RegExp(r'\s+'), ''),
      contains('SizedBox(height:200,child:PageView('),
    );
    expect(ctrl.lastMessage, contains('tamanho definido'));
  });

  test('a Scaffold is never nested; app bar and drawer go to the page Scaffold', () {
    ctrl.openClass('ScrollPage');
    expect(insert('Scaffold', first('Column').children.first), contains('Scaffold'));
    // Wherever the selection is, the drawer lands in `drawer:`.
    expect(insert('Drawer', first('Text')), isNull);
    expect(first('Scaffold').slot('drawer')!.children.single.type, 'Drawer');
    expect(insert('Drawer', first('Text')), isNull);
    expect(first('Scaffold').slot('endDrawer')!.children.single.type, 'Drawer');
    // Both places taken.
    expect(insert('Drawer', first('Text')), contains('já tem'));
    expect(insert('AppBar', first('Text')), isNull);
    expect(first('Scaffold').slot('appBar')!.children.single.type, 'AppBar');
    expect(insert('AppBar', first('Text')), contains('já tem'));
  });

  test('flutteryx-check warns about placements written by hand', () {
    const page = '''
import 'package:flutter/material.dart';

class BadPage extends StatelessWidget {
  const BadPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            Container(child: Positioned(top: 0, child: Text('a'))),
            Expanded(child: Text('b')),
            Flexible(child: Text('c')),
            if (true) Spacer(),
          ],
        ),
      ),
    );
  }
}
''';
    final issues = checkSources({'lib/bad_page.dart': page}).issues.map((i) => i.message).toList();
    expect(issues.where((m) => m.contains('Stack')), hasLength(1));
    // Expanded and the Spacer under the `if`; the Flexible is fine.
    expect(issues.where((m) => m.contains('rola')), hasLength(2));
    // The page's own Scaffold is never reported.
    expect(issues.where((m) => m.contains('Scaffold dentro')), isEmpty);
  });

  test('drawer block: needs a drawer, gives the Scaffold its key', () {
    ctrl.openClass('ScrollPage');
    expect(ctrl.pageHasDrawer, isFalse);
    expect(insert('Drawer', first('Text')), isNull);
    expect(ctrl.pageHasDrawer, isTrue);
    expect(insert('AppButton', first('Text')), isNull);
    final button = first('AppButton');
    ctrl.setAction(button.id, ActionTrigger.tap, const [
      ActionStep(StepKind.drawer, title: 'openDrawer', field: 'scaffoldKey.currentState!'),
    ]);
    final page = src('lib/pages/scroll_page.dart');
    expect(page, contains('final scaffoldKey = GlobalKey<ScaffoldState>();'));
    expect(page, contains('key: scaffoldKey'));
    expect(page, contains('scaffoldKey.currentState!.openDrawer();'));
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
  });

  test('blocks on a page: imports, outputs as fields, read back as blocks', () {
    ctrl.openClass('ScrollPage');
    expect(insert('AppButton', first('Text')), isNull);
    expect(insert('TextFormField', first('Text')), isNull);
    expect(insert('AppTimer', first('Text')), isNull);
    final field = ctrl.pageTextFields.single;
    final timer = ctrl.pageTimers.single.$2;
    expect(field.focusNode, isNotNull);
    final steps = [
      ActionStep(StepKind.confirmDialog, title: 'Apagar', text: 'Certeza?', value: 'confirmou'),
      const ActionStep(StepKind.datePicker, title: 'date', value: 'dataEscolhida'),
      const ActionStep(StepKind.datePicker, title: 'time', value: 'horaEscolhida'),
      ActionStep(StepKind.fieldText, title: 'set', field: field.controller, code: "'oi'"),
      ActionStep(StepKind.focus, field: field.focusNode!),
      ActionStep(StepKind.clipboard, code: '${field.controller}.text'),
      const ActionStep(StepKind.haptic, title: 'heavyImpact'),
      const ActionStep(StepKind.hideSnackbar),
      ActionStep(StepKind.timer, title: 'reset', field: timer),
      const ActionStep(StepKind.contact, title: 'tel', text: '+5551999999999'),
    ];
    ctrl.setAction(first('AppButton').id, ActionTrigger.tap, steps);
    final page = src('lib/pages/scroll_page.dart');
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    expect(page, contains("import 'package:flutter/services.dart';"));
    expect(page, contains("import 'package:url_launcher/url_launcher.dart';"));
    expect(page, contains('bool? confirmou;'));
    expect(page, contains('DateTime? dataEscolhida;'));
    expect(page, contains('TimeOfDay? horaEscolhida;'));
    expect(page.replaceAll(RegExp(r'\s+'), ''), contains('confirmou=awaitshowDialog<bool>('));
    expect(page, contains('$timer.reset();'));
    // Offered afterwards in the pickers.
    expect(ctrl.flowVariables().map((v) => v.code), containsAll(['confirmou', 'dataEscolhida']));
    // And the editor reads the same blocks back.
    final read = parseFlow(actionsOf(first('AppButton')).values.first);
    expect([for (final n in read.nodes) (n as FlowAction).step.kind], steps.map((s) => s.kind));
  });
}
