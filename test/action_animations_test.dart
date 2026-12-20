import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/animation_codec.dart';
import 'package:flutterloom/core/edits/extra_actions.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// A page as FlutterFlow writes it, with an on-load animation and no
/// controllers yet.
const _ff = '''
import 'package:flutter/material.dart';

class CardWidget extends StatefulWidget {
  const CardWidget({super.key});
  @override
  State<CardWidget> createState() => _CardWidgetState();
}

class _CardWidgetState extends State<CardWidget> {
  final animationsMap = <String, AnimationInfo>{};

  @override
  void initState() {
    super.initState();
    animationsMap.addAll({
      'containerOnPageLoadAnimation': AnimationInfo(
        trigger: AnimationTrigger.onPageLoad,
        loop: true,
        reverse: true,
        effectsBuilder: () => [
          ScaleEffect(
            curve: Curves.easeInOut,
            delay: 0.0.ms,
            duration: 800.0.ms,
            begin: Offset(1.0, 1.0),
            end: Offset(1.08, 1.08),
          ),
        ],
      ),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 100,
    ).animateOnPageLoad(animationsMap['containerOnPageLoadAnimation']!);
  }
}
''';

const _key = 'containerOnPageLoadAnimation';

SourceSpan _containerSpan(String src) {
  final start = src.indexOf('return Container(') + 'return '.length;
  return SourceSpan(start, src.indexOf(';', start) - start);
}

/// "Por ação" animations and the "Animar widget" action block.
void main() {
  test('the trigger goes to "Por ação" and back; repeating goes away', () {
    var out = setAnimationTrigger(_ff, _containerSpan(_ff), _key, action: true);
    var a = readAnimations(out)[_key]!;
    expect(a.trigger, 'onActionTrigger');
    expect((a.loop, a.reverse), (false, false));
    expect(a.effects.single.type, 'ScaleEffect');
    expect(out, contains(".animateOnActionTrigger(animationsMap['$_key']!)"));
    expect(out, isNot(contains('animateOnPageLoad')));

    out = setAnimationTrigger(out, _containerSpan(out), _key, action: false);
    a = readAnimations(out)[_key]!;
    expect(a.trigger, 'onPageLoad');
    expect(out, contains(".animateOnPageLoad(animationsMap['$_key']!)"));
  });

  test('FlutterFlow pages get the ticker mixin and setupAnimations once', () {
    var out = ensureFlutterFlowActionAnimations(_ff, '_CardWidgetState');
    expect(out, contains('extends State<CardWidget> with TickerProviderStateMixin {'));
    expect(out, contains('setupAnimations('));
    expect(out.indexOf('setupAnimations('), greaterThan(out.indexOf('animationsMap.addAll(')));
    // Twice changes nothing.
    expect(ensureFlutterFlowActionAnimations(out, '_CardWidgetState'), out);
    // A single-ticker State gets the multi-ticker one.
    out = ensureFlutterFlowActionAnimations(
      _ff.replaceFirst(
        'State<CardWidget> {',
        'State<CardWidget> with SingleTickerProviderStateMixin {',
      ),
      '_CardWidgetState',
    );
    expect(out, contains('with TickerProviderStateMixin {'));
    expect(out, isNot(contains('SingleTicker')));
  });

  test('"Animar widget" is one statement per operation, read back the same', () {
    for (final op in animateOps.keys) {
      final s = ActionStep(StepKind.animate, title: op, field: _key);
      final code = s.toDart();
      expect(code, startsWith(op == 'play' || op == 'reverse' ? 'await ' : 'animationsMap'));
      final back = recogniseExtra(code)!;
      expect((back.kind, back.title, back.field), (StepKind.animate, op, _key));
    }
    expect(
      const ActionStep(StepKind.animate, title: 'play', field: _key).toDart(),
      "await animationsMap['$_key']!.controller.forward(from: 0.0);",
    );
    // No animation chosen yet: nothing is written.
    expect(const ActionStep(StepKind.animate, title: 'play').toDart(), '');
  });

  test('flutteryx-check: an action that plays an on-load animation is flagged', () {
    final playing = _ff.replaceFirst(
      'super.initState();',
      "super.initState();\n    animationsMap['$_key']!.controller.repeat();",
    );
    var issues = checkSources({'lib/card_widget.dart': playing}).issues;
    expect(issues.any((i) => i.level == CheckLevel.warning && i.message.contains(_key)), isTrue);
    final ok = setAnimationTrigger(playing, _containerSpan(playing), _key, action: true);
    issues = checkSources({'lib/card_widget.dart': ok}).issues;
    expect(issues.any((i) => i.message.contains(_key)), isFalse);
  });

  test('a widget animated by a button: trigger, block, then removal leaves no trace', () async {
    final project = copyFixture('nav_app');
    final pub = File(p.join(project.path, 'pubspec.yaml'));
    pub.writeAsStringSync(
      pub.readAsStringSync().replaceFirst(
        RegExp(r'dependencies:\r?\n'),
        'dependencies:\n  flutter_animate: ^4.5.2\n',
      ),
    );
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_aa_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    String file(String rel) =>
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, rel))]!;
    String home() => file('lib/pages/home_page.dart');
    LoomNode first(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);

    const box = 'HomePage/body/child/children.2'; // Container
    await ctrl.addAnimation(box, 'shake');
    const key = 'containerOnPageLoadAnimation';
    expect(ctrl.currentAnimations[key]!.loop, isTrue);
    expect(ctrl.actionAnimations, isEmpty);

    ctrl.setAnimationTrigger(box, key, action: true);
    expect(ctrl.currentAnimations[key]!.trigger, 'onActionTrigger');
    expect(ctrl.currentAnimations[key]!.loop, isFalse);
    expect(home(), contains(".animateOnActionTrigger(animationsMap['$key']!)"));
    // Not a FlutterFlow page: no ticker mixin, the helper makes the controller.
    expect(home(), isNot(contains('setupAnimations')));
    final helper = file('lib/flutteryx_animations.dart');
    expect(helper, contains('Widget animateOnActionTrigger(AnimationInfo animation)'));
    expect(helper, contains('late final AnimationController controller'));
    expect(ctrl.actionAnimations.map((a) => a.$1), [key]);

    // A button plays it, then plays it backwards.
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('ElevatedButton')!.template);
    ctrl.setAction(first('ElevatedButton').id, ActionTrigger.tap, const [
      ActionStep(StepKind.animate, title: 'play', field: key),
      ActionStep(StepKind.animate, title: 'reverse', field: key),
      ActionStep(StepKind.animate, title: 'loop', field: key),
      ActionStep(StepKind.animate, title: 'stop', field: key),
    ]);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    final flat = home().replaceAll(RegExp(r'\s+'), '');
    expect(flat, contains("awaitanimationsMap['$key']!.controller.forward(from:0.0);"));
    expect(flat, contains("animationsMap['$key']!.controller.stop();"));
    final read = parseFlow(actionsOf(first('ElevatedButton'))[ActionTrigger.tap]);
    expect(
      [for (final n in read.nodes) ((n as FlowAction).step.kind, n.step.title)],
      [
        (StepKind.animate, 'play'),
        (StepKind.animate, 'reverse'),
        (StepKind.animate, 'loop'),
        (StepKind.animate, 'stop'),
      ],
    );

    // Back to "Ao carregar" keeps the blocks; removing the animation takes
    // them out too (they would point at nothing).
    final boxId = c
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.animations.any((a) => a.key == key))
        .id;
    ctrl.setAnimationTrigger(boxId, key, action: false);
    expect(
      home().replaceAll(RegExp(r'\s+'), ''),
      contains(".animateOnPageLoad(animationsMap['$key']!,)"),
    );
    ctrl.removeAnimation(boxId, key);
    expect(home(), isNot(contains(key)));
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    await ctrl.closeProject();
  });
}
