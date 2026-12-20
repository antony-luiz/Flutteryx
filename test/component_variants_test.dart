@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/codec/expr_eval.dart';
import 'package:flutterloom/core/edits/component_variants.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Component variants: an enum in the component's file, a `variant`
/// parameter, properties that change written as `switch (variant)`.
void main() {
  test('switch helpers', () {
    const e = 'BotaoVariant';
    final code = setVariantValue(
      old: 'Colors.blue',
      enumName: e,
      subject: 'variant',
      variants: const ['padrao', 'perigo'],
      variant: 'perigo',
      value: 'Colors.red',
    );
    expect(
      code,
      'switch (variant) { BotaoVariant.padrao => Colors.blue, BotaoVariant.perigo => Colors.red }',
    );
    expect(readVariantSwitch(code, e), {'padrao': 'Colors.blue', 'perigo': 'Colors.red'});
    expect(variantBranchOf(code!, 'BotaoVariant.perigo'), 'Colors.red');
    expect(variantBranchOf(code, null), 'Colors.blue');
    // Same value again for every variant: back to a plain value.
    expect(
      setVariantValue(
        old: code,
        enumName: e,
        subject: 'variant',
        variants: const ['padrao', 'perigo'],
        variant: 'perigo',
        value: 'Colors.blue',
      ),
      'Colors.blue',
    );
    // The preview evaluates the branch of the variant shown.
    final env = EvalEnv(vars: const {'variant': 'BotaoVariant.perigo'});
    expect(evalExpr(parseExpression(code), env), Colors.red);
    expect(evalExpr(parseExpression(code), const EvalEnv()), Colors.blue);
  });

  testWidgets('in the editor: add, edit one variant, use, rename, remove; analyze clean', (
    tester,
  ) async {
    late Directory project;
    late ProviderContainer c;
    late EditorController ctrl;
    await tester.runAsync(() async {
      project = copyFixture('nav_app');
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(
            Directory.systemTemp.createTempSync('loom_var_').path,
          ),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      ctrl = c.read(editorProvider.notifier);
      expect(await ctrl.openProject(project.path), isTrue);
    });
    final cls = ctrl.createComponent('Aviso')!;
    final file = c.read(editorProvider).classes[cls]!.file;
    String src() => c.read(editorProvider).buffers[file]!;
    bool errors() => c.read(editorProvider).parsed.values.any((f) => f.hasErrors);

    expect(
      ctrl.setVariants(cls, const [(from: null, to: 'padrao'), (from: null, to: 'perigo')]),
      isTrue,
    );
    expect(errors(), isFalse);
    expect(src(), contains('enum AvisoVariant { padrao, perigo }'));
    expect(src(), contains('this.variant = AvisoVariant.padrao'));
    expect(src(), contains('final AvisoVariant variant;'));
    expect(ctrl.variantsOf(cls), ['padrao', 'perigo']);

    // Editing "perigo": only it changes.
    final root = c.read(editorProvider).classes[cls]!.root!;
    ctrl.setEditingVariant('perigo');
    ctrl.setProp(root.id, 'color', 'Colors.red');
    expect(errors(), isFalse);
    expect(src(), contains('AvisoVariant.perigo => Colors.red'));
    expect(src(), matches(RegExp(r'switch \((widget\.)?variant\)')));
    // "Todas": a plain edit replaces every variant.
    ctrl.setEditingVariant(null);
    expect(editingVariantName.value, isNull);

    // Drawn for each variant.
    Future<Color?> colorShown(String? variant) async {
      final s = c.read(editorProvider);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: const Interpreter().build(
              s.classes[cls]!.root!,
              PreviewScope(
                classes: s.classes,
                registry: MarkerRegistry(),
                theme: ThemeData(),
                markIds: false,
                env: EvalEnv(vars: {'variant': ?variant}),
              ),
            ),
          ),
        ),
      );
      final box = tester.widgetList<Container>(find.byType(Container)).first;
      return (box.decoration as BoxDecoration?)?.color ?? box.color;
    }

    expect(await colorShown('AvisoVariant.perigo'), Colors.red);
    expect(await colorShown('AvisoVariant.padrao'), isNot(Colors.red));

    // Used on a page with a variant.
    ctrl.openClass('HomePage');
    final home = c.read(editorProvider).classes['HomePage']!;
    ctrl.select(home.root!.descendants.firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart('$cls(variant: AvisoVariant.perigo)');
    expect(errors(), isFalse);
    String homeSrc() => c.read(editorProvider).buffers[home.file]!;
    expect(homeSrc(), contains('variant: AvisoVariant.perigo'));

    // Renamed: the switch and the use follow.
    expect(
      ctrl.setVariants(cls, const [(from: 'padrao', to: 'padrao'), (from: 'perigo', to: 'erro')]),
      isTrue,
    );
    expect(src(), contains('AvisoVariant.erro => Colors.red'));
    expect(homeSrc(), contains('variant: AvisoVariant.erro'));
    expect(errors(), isFalse);

    // Saved and analyzed with variants in use.
    await tester.runAsync(() async {
      expect(await ctrl.save(), isTrue);
      final r = await Process.run(
        'flutter',
        ['analyze', '--no-pub', 'lib'],
        workingDirectory: project.path,
        runInShell: true,
      );
      expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}\n${r.stderr}');
    });

    // All removed: no enum, no parameter, no switch, no use.
    expect(ctrl.setVariants(cls, const []), isTrue);
    expect(errors(), isFalse);
    expect(src(), isNot(contains('AvisoVariant')));
    expect(src(), isNot(matches(RegExp(r'switch \((widget\.)?variant\)'))));
    expect(homeSrc(), isNot(contains('variant:')));
    await tester.runAsync(() async {
      expect(await ctrl.save(), isTrue);
      final r = await Process.run(
        'flutter',
        ['analyze', '--no-pub', 'lib'],
        workingDirectory: project.path,
        runInShell: true,
      );
      expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}\n${r.stderr}');
      await ctrl.closeProject();
    });
    c.dispose();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
