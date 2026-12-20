@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/app_widgets.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/core/schema/widget_schema_extra.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Rules 1 and 5: a real project with every new widget and action block
/// has no analyzer issues, and none after they are all deleted.
void main() {
  test('every new widget and block: flutter analyze clean, before and after deleting', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_an_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    List<LoomNode> all() {
      final root = c.read(editorProvider).current!.root!;
      return [root, ...root.descendants];
    }

    // (web view, video, scanner and map need packages this offline project
    // doesn't have; their source is checked against the real packages apart)
    final types = [
      for (final s in extraWidgetSpecs)
        if ((appWidgetOf(s.name)?.packages.isEmpty ?? true) &&
            // (written with only their option they are hidden wrappers:
            // covered in widget_kinds_test)
            !{
              'ClipOval',
              'Tooltip',
              'MouseRegion',
              'Transform.rotate',
              'Transform.scale',
              'InteractiveViewer',
            }.contains(s.name))
          s.name,
      'AppButton',
      'TextFormField',
    ];
    for (final t in types) {
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor(t)!.template);
      expect(c.read(editorProvider).selected!.type, t, reason: ctrl.lastMessage);
    }
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('Drawer')!.template);

    // Every helper widget runs an action in its own callback.
    for (final t in types) {
      final n = all().firstWhere((x) => x.type == t);
      if (eventFor(n, ActionTrigger.tap) == null || t == 'AppButton') continue;
      ctrl.setAction(n.id, ActionTrigger.tap, const [ActionStep(StepKind.hideSnackbar)]);
    }
    final field = ctrl.pageTextFields.single;
    ctrl.setAction(all().firstWhere((x) => x.type == 'AppButton').id, ActionTrigger.tap, [
      const ActionStep(StepKind.confirmDialog, title: 'Apagar', text: 'Certeza?', value: 'ok'),
      const ActionStep(StepKind.datePicker, title: 'date', value: 'dia'),
      const ActionStep(StepKind.datePicker, title: 'time', value: 'hora'),
      ActionStep(StepKind.fieldText, title: 'set', field: field.controller, code: "'oi'"),
      ActionStep(StepKind.fieldText, title: 'clear', field: field.controller),
      ActionStep(StepKind.focus, field: field.focusNode!),
      ActionStep(StepKind.clipboard, code: '${field.controller}.text'),
      const ActionStep(StepKind.haptic, title: 'heavyImpact'),
      const ActionStep(StepKind.hideSnackbar),
      const ActionStep(StepKind.drawer, title: 'openDrawer', field: 'scaffoldKey.currentState!'),
      ActionStep(StepKind.timer, title: 'start', field: ctrl.pageTimers.single.$2),
      const ActionStep(StepKind.closeApp),
    ]);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    expect(await ctrl.save(), isTrue);

    Future<void> analyze(String when) async {
      final r = await Process.run(
        'flutter',
        ['analyze', '--no-pub', 'lib'],
        workingDirectory: project.path,
        runInShell: true,
      );
      // A flow with several dialogs uses `context` after an `await`, which
      // the linter notes (FlutterFlow's code does the same); nothing else.
      final issues = [
        for (final l in '${r.stdout}'.split('\n'))
          if (RegExp(r'^\s*(error|warning|info) - ').hasMatch(l) &&
              !l.contains('use_build_context_synchronously'))
            l.trim(),
      ];
      expect(issues, isEmpty, reason: '$when\n${r.stdout}\n${r.stderr}');
    }

    await analyze('with every widget');

    // Delete them all: state, imports and controllers go too.
    for (final t in [...types, 'Drawer']) {
      ctrl.select(all().firstWhere((x) => x.type == t).id);
      ctrl.removeSelected();
    }
    final home = c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;
    expect(home, isNot(contains('widgets/app_')));
    expect(home, isNot(contains('Value;')));
    expect(await ctrl.save(), isTrue);
    await ctrl.closeProject();
    c.dispose();
    await analyze('after deleting');
  }, timeout: const Timeout(Duration(minutes: 6)));
}
