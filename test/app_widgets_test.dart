import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n_en.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/app_widget_sources.g.dart';
import 'package:flutterloom/core/edits/app_widgets.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/core/schema/widget_schema_extra.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import '../tool/gen_app_widget_sources.dart' as gen;
import 'core/fixture_utils.dart';

/// The widgets added to Adicionar (native Flutter ones and the helper
/// widgets written into the app): inserted, drawn in the canvas, their
/// state and actions wired, and deleted with nothing left behind.
void main() {
  late ProviderContainer c;
  late EditorController ctrl;
  late Directory project;

  Future<void> open() async {
    project = copyFixture('nav_app');
    c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_aw_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
  }

  Future<void> close() async {
    await ctrl.closeProject();
    c.dispose();
  }

  String homePath() => p.normalize(p.join(project.path, 'lib/pages/home_page.dart'));
  String home() => c.read(editorProvider).buffers[homePath()]!;
  LoomNode node(String type) =>
      c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);

  test('generated helper sources are up to date', () {
    final want = gen.generate(Directory.current.path.replaceAll('\\', '/'));
    final have = File('lib/core/edits/app_widget_sources.g.dart')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    expect(have, want, reason: 'run: dart run tool/gen_app_widget_sources.dart');
    for (final w in appWidgets) {
      if (w.inline == null) expect(appWidgetSources[w.fileName], contains('class ${w.name} '));
      expect(w.source, contains('class ${w.name} '));
      expect(w.source, contains('written by Flutteryx'));
      expect(specFor(w.name), isNotNull, reason: w.name);
    }
  });

  test('helper widgets carry no fixed text: what they show comes from their properties', () {
    // Rule 7: nothing in Portuguese or English is baked into the widget, so
    // it follows the app's language (texts are editable, translatable props).
    final literal = RegExp(r"""Text\(\s*['"][A-Za-zÀ-ÿ]""");
    for (final w in appWidgets) {
      expect(literal.hasMatch(w.source), isFalse, reason: w.name);
    }
  });

  test('every new widget is in Adicionar with translated labels', () {
    final palette = {for (final s in paletteSpecs) s.name};
    for (final spec in extraWidgetSpecs) {
      // (the avatar is edited where a project has it, but not offered; the
      // round image is the image's "Circular" switch)
      if (!_notOffered.contains(spec.name)) expect(palette, contains(spec.name));
      expect(enStrings.containsKey(spec.label), isTrue, reason: spec.label);
      for (final ps in spec.props) {
        expect(enStrings.containsKey(ps.label), isTrue, reason: '${spec.name}: ${ps.label}');
      }
    }
    for (final w in appWidgets) {
      final label = w.event?.label;
      if (label != null) expect(enStrings.containsKey(label), isTrue, reason: label);
    }
  });

  // (ClipOval around an image is its hidden "Circular" wrapper: covered in
  // image_options_test.dart)
  for (final spec in extraWidgetSpecs.where((s) => !_hiddenOptions.contains(s.name))) {
    test('${spec.name}: insert, state, action event, delete', () async {
      await open();
      final before = home();
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(spec.template);
      expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
      final n = node(spec.name);
      expect(c.read(editorProvider).selected!.id, n.id);

      final helper = appWidgetOf(spec.name);
      if (helper != null) {
        expect(home(), contains("import '../widgets/${helper.fileName}.dart';"));
        final file = p.normalize(p.join(project.path, helper.file));
        expect(c.read(editorProvider).buffers[file], helper.source);
      }
      // The value it produces is kept in the page, as FlutterFlow does.
      final value = widgetValueOf(spec.name);
      if (value != null) {
        expect(ctrl.valueStateOf(n.id), value.field);
        expect(home(), contains('// State field(s) for ${value.widget} widget.'));
        expect(home(), contains('${value.type} ${value.field};'));
        expect(
          ctrl.flowVariables().map((v) => v.code),
          contains(value.field),
          reason: 'offered in the pickers',
        );
        if (value.prop != null) {
          expect(home(), contains('${value.prop}: ${value.field} ?? ${value.fallback}'));
          expect(ctrl.valueStart(n.id), value.fallback);
        }
      }
      // Its actions run in its own callback, with the value it brings.
      final event = helper?.event;
      if (event != null) {
        expect(eventFor(n, ActionTrigger.tap), event.name);
        ctrl.setAction(n.id, ActionTrigger.tap, const [ActionStep(StepKind.print, text: 'oi')]);
        final written = node(spec.name).props[event.name]!.value.source;
        expect(written, contains("debugPrint('oi')"));
        expect(written, startsWith('(${event.param ?? ''}) async'));
        if (event.param != null) {
          expect(ctrl.eventParamVars(node(spec.name).id).single.code, event.param);
        }
        expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
      }

      // Rule 1: deleting it takes its state and import along.
      ctrl.select(node(spec.name).id);
      ctrl.removeSelected();
      expect(home(), isNot(contains('${spec.name}(')));
      if (value != null) expect(home(), isNot(contains(value.field)));
      if (helper != null) expect(home(), isNot(contains(helper.fileName)));
      expect(home(), isNot(contains('timerController')));
      expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
      // Nothing else was touched (the page became stateful for the state).
      // (pull to refresh came in a box with a height, which stays)
      if (value == null && spec.name != 'RefreshIndicator') expect(home(), before);
      await close();
    });
  }

  test(
    'Envolver com AppPressable: writes its file and import; unwrapping leaves the text',
    () async {
      await open();
      final text = c
          .read(editorProvider)
          .current!
          .root!
          .descendants
          .firstWhere((n) => n.type == 'Text' && n.parent?.type == 'Column');
      ctrl.select(text.id);
      ctrl.wrapSelected('AppPressable');
      expect(home(), contains('AppPressable('));
      expect(home(), contains("import '../widgets/app_pressable.dart';"));
      final helper = appWidgetOf('AppPressable')!;
      final file = p.normalize(p.join(project.path, helper.file));
      expect(c.read(editorProvider).buffers[file], helper.source);
      expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
      ctrl.select(node('AppPressable').id);
      ctrl.unwrapSelected();
      expect(home(), isNot(contains('AppPressable(')));
      expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
      await close();
    },
  );

  test('Adicionar: one image, no IconButton / Card / avatars, names in Portuguese', () {
    final palette = {for (final s in paletteSpecs) s.name};
    expect(palette, contains('Image.network'));
    for (final gone in ['Image.asset', 'IconButton', 'Card', 'CircleAvatar', 'AppAvatar']) {
      expect(palette, isNot(contains(gone)));
      expect(specFor(gone), isNotNull, reason: 'still edited where a project has it');
    }
    // Every name offered has a label (and so a translation).
    for (final s in paletteSpecs) {
      if (s.name == 'Container' || s.name == 'Scaffold') continue;
      expect(s.label, isNotNull, reason: s.name);
    }
  });

  test('image: switches between a URL and an app file, keeping size and fit', () async {
    await open();
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('Image.network')!.template);
    final id = node('Image.network').id;
    ctrl.setProp(id, 'width', '120');
    ctrl.setImageSource(id, asset: true);
    final asset = node('Image.asset');
    expect(c.read(editorProvider).selected!.id, asset.id);
    String flat() => home().replaceAll(RegExp(r'\s+'), '');
    expect(flat(), contains("Image.asset('assets/"));
    expect(home(), contains('width: 120'));
    expect(home(), contains('fit: BoxFit.cover'));
    ctrl.setImageSource(asset.id, asset: false, path: 'https://exemplo.com/a.png');
    expect(flat(), contains("Image.network('https://exemplo.com/a.png'"));
    expect(home(), contains('width: 120'));
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    await close();
  });

  test('widget state reads as the widget and the name given to it', () async {
    await open();
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('AppCountController')!.template);
    String label() => ctrl.flowVariables().firstWhere((v) => v.code == 'countControllerValue').name;
    // No name yet: the widget and its field.
    expect(label(), 'Contador (− / +) · countControllerValue');
    ctrl.setWidgetName(node('AppCountController').id, 'quantidade');
    expect(label(), 'Contador (− / +) · quantidade');
    await close();
  });

  test('helper widgets are not listed as components', () async {
    await open();
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('AppSkeleton')!.template);
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('AppPinCode')!.template);
    final state = c.read(editorProvider);
    expect(state.classes.keys, containsAll(['AppSkeleton', 'AppPinCode']));
    expect(state.components.map((x) => x.name), isNot(contains('AppSkeleton')));
    expect(state.components.map((x) => x.name), isNot(contains('AppPinCode')));
    expect(state.pages.map((x) => x.name), isNot(contains('AppPinCode')));
    await close();
  });

  test('a start value of a wired checkbox / slider is edited without untying it', () async {
    await open();
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('Switch')!.template);
    var n = node('Switch');
    expect(home(), contains('value: switchValue ?? true'));
    ctrl.setValueStart(n.id, 'false');
    expect(home(), contains('value: switchValue ?? false'));
    expect(ctrl.valueStateOf(node('Switch').id), 'switchValue');
    // A second one gets its own field.
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('Switch')!.template);
    expect(home(), contains('bool? switchValue2;'));
    n = node('Switch');
    ctrl.select(n.id);
    ctrl.removeSelected();
    await close();
  });

  test('helper widgets written by hand get their state when the page opens', () async {
    project = copyFixture('nav_app');
    final file = File(p.join(project.path, 'lib/pages/home_page.dart'));
    File(p.join(project.path, 'lib/widgets/app_rating_bar.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync(appWidgetOf('AppRatingBar')!.source);
    file.writeAsStringSync(
      "import '../widgets/app_rating_bar.dart';\n${file.readAsStringSync().replaceFirst('          ],\n        ),\n      ),\n    );', '            AppRatingBar(initialRating: 4),\n          ],\n        ),\n      ),\n    );')}",
    );
    c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_aw_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    ctrl.ensureWidgetStates();
    expect(home(), contains('double? ratingBarValue;'));
    expect(home(), contains('onChanged: (value) => setState(() => ratingBarValue = value)'));
    await close();
  });

  testWidgets('every new widget draws in the canvas without errors', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(open);
    for (final spec in extraWidgetSpecs) {
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(spec.template);
    }
    final cls = c.read(editorProvider).current!;
    final errors = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString().split('\n').first);
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SingleChildScrollView(
              child: const Interpreter().build(
                cls.root!.descendants.firstWhere((n) => n.type == 'Column'),
                PreviewScope(
                  classes: {cls.name: cls},
                  registry: MarkerRegistry(),
                  theme: ThemeData(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    } finally {
      FlutterError.onError = old;
    }
    expect(errors.where((e) => !e.contains('overflowed')), isEmpty);
    // Nothing animates for ever in the canvas (carousel, timer, skeleton).
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.byType(Placeholder), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(close);
  });
}

/// Edited where a project has them but not offered in Adicionar: kinds of
/// another entry ("Tipo") or options of every widget ("Mais opções").
const _notOffered = {
  'AppAvatar',
  'AppRatingBar',
  ..._hiddenOptions,
  'VerticalDivider',
  'LinearProgressIndicator',
  'SelectableText',
  'CheckboxListTile',
  'SwitchListTile',
  'ClipRRect',
  'FittedBox',
  'AppEmptyState',
  'Badge',
};

/// Written with only their option they are hidden wrappers of the widget
/// inside (covered in image_options_test / widget_kinds_test).
const _hiddenOptions = {
  'ClipOval',
  'Tooltip',
  'MouseRegion',
  'Transform.rotate',
  'Transform.scale',
  'InteractiveViewer',
};
