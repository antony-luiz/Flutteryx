import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/codec/expr_eval.dart';
import 'package:flutterloom/core/edits/typed_value.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/theme/theme_codec.dart' show themeColorLabel;
import 'package:flutterloom/features/actions/flow_editor.dart';
import 'package:flutterloom/features/canvas/canvas_view.dart' show canvasProvider;
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/properties/color_picker.dart' show ColorChip;
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Widget fields filled from a variable (App State…) or a conditional
/// value, and the canvas redrawn when the preview language changes.
void main() {
  test('conditional value read back', () {
    expect(conditionalValueOf("FFAppState().vip ? 'Ouro' : 'Prata'"), (
      condition: 'FFAppState().vip',
      then: "'Ouro'",
      otherwise: "'Prata'",
    ));
    expect(conditionalValueOf('a > 2 ? [1.0, 2.0] : const []')?.condition, 'a > 2');
    expect(conditionalValueOf('x ?? 3'), isNull);
    expect(conditionalValueOf('FFAppState().total'), isNull);
  });

  test('the value picker offers only variables that fit the field', () {
    // A chart's numbers: no texts, but number lists (and rows to read from).
    expect(varFitsType('List<String>', 'List<double>'), isFalse);
    expect(varFitsType('String', 'List<double>'), isFalse);
    expect(varFitsType('List<int>', 'List<double>'), isTrue);
    expect(varFitsType('List<ProdutosRow>', 'List<double>'), isTrue);
    expect(varFitsType('List<String>', 'List<String>'), isTrue);
    expect(varFitsType('List<double>', 'List<String>'), isFalse);
    expect(varFitsType('String', 'double'), isFalse);
    expect(varFitsType('int?', 'double'), isTrue);
    expect(varFitsType('List<String>', 'int'), isTrue); // its length
    expect(varFitsType('bool', 'bool'), isTrue);
    expect(varFitsType('String', 'bool'), isFalse);
    expect(varFitsType('Color', 'Color'), isTrue);
    expect(varFitsType('String', 'Color'), isFalse);
    expect(varFitsType('int', 'String'), isTrue); // shown as text
    expect(varFitsType('dynamic', 'Color'), isTrue);
  });

  late ProviderContainer c;
  late EditorController ctrl;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('vb')),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(), home: const EditorPage()),
      ),
    );
    await tester.runAsync(
      () => c.read(editorProvider.notifier).openProject(copyFixture('nav_app').path),
    );
    ctrl = c.read(editorProvider.notifier);
    ctrl.openClass('HomePage');
    await tester.pumpAndSettle();
  }

  Iterable<LoomNode> nodes() => c.read(editorProvider).current!.root!.descendants;

  testWidgets('a chart takes its values from a variable or a condition', (tester) async {
    await open(tester);
    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart("AppChart(values: const [3, 5, 2], labels: const ['a', 'b', 'c'])");
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Fixed values: the field has the button to use a variable instead.
    expect(
      find.byTooltip(tr('Usar variável ou valor condicional (estado do app, banco de dados…)')),
      findsWidgets,
    );

    final chart = nodes().firstWhere((n) => n.type == 'AppChart');
    ctrl.setProp(chart.id, 'values', 'true ? const [1.0, 4.0] : const [2.0]');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Shown by what it is, with the way back to a fixed value.
    expect(find.textContaining('Se true'), findsOneWidget);
    expect(find.byTooltip(tr('Usar um valor fixo')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });

  testWidgets('a text style with a theme color shows its fields, a text takes a condition', (
    tester,
  ) async {
    await open(tester);
    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart(
      "Text('Oi', style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 14))",
    );
    await tester.pumpAndSettle();
    final text = nodes().lastWhere((n) => n.type == 'Text');
    ctrl.select(text.id);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The style is edited field by field, not shown as code.
    expect(find.text('Usar valor fixo'), findsNothing);
    expect(find.text(tr('Tamanho')), findsWidgets);
    // The text's {} button also offers a conditional value.
    expect(
      find.byTooltip(
        tr('Usar variável ou valor condicional (estado do app, banco de dados, item da lista…)'),
      ),
      findsOneWidget,
    );
    // Fixed options (text alignment…) also take a variable or a condition.
    expect(
      find.byTooltip(tr('Usar variável ou valor condicional (estado do app, banco de dados…)')),
      findsWidgets,
    );
    ctrl.setProp(text.id, 'textAlign', 'true ? TextAlign.center : TextAlign.left');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Se true'), findsOneWidget);
    ctrl.setProp(text.id, 'textAlign', null);
    ctrl.setProp(text.id, '#0', "true ? 'Sim' : 'Não'");
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Se true'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a text takes an expression from its {} dialog; style fields take variables', (
    tester,
  ) async {
    await open(tester);
    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart("Text('Oi', style: TextStyle(fontSize: 14))");
    await tester.pumpAndSettle();
    final text = nodes().lastWhere((n) => n.type == 'Text');
    ctrl.select(text.id);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // No color of its own: the one it inherits from the theme, not "—".
    expect(find.text(tr('padrão do tema')), findsOneWidget);
    // Every style field (size, weight, color, italic, line height, spacing)
    // has the {} button, besides text alignment and the others.
    const pick = 'Usar variável ou valor condicional (estado do app, banco de dados…)';
    expect(find.byTooltip(tr(pick)).evaluate().length, greaterThanOrEqualTo(6));

    // The text's {} dialog writes an expression.
    await tester.tap(
      find.byTooltip(
        tr('Usar variável ou valor condicional (estado do app, banco de dados, item da lista…)'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('text-bind-expression')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('expression-field')), "'Oi'.toUpperCase()");
    await tester.tap(find.text(tr('OK')).last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final now = nodes().lastWhere((n) => n.type == 'Text');
    expect(now.props['#0']?.source, "'Oi'.toUpperCase()");
    // Shown like the other values, without the old "expression" badge and
    // "use a fixed value" button.
    expect(find.text('Usar valor fixo'), findsNothing);
    expect(find.text('expressão'), findsNothing);

    // A style field from a variable is shown by name.
    ctrl.setProp(now.id, 'style.fontSize', 'AppState().cartItems.length.toDouble()');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('cartItems'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a theme color in the panel is the one the canvas shows (light or dark)', (
    tester,
  ) async {
    await open(tester);
    await tester.runAsync(() async {
      ctrl.createAppTheme();
      ctrl.setDarkModeEnabled(true);
    });
    ctrl.openClass('HomePage');
    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    const code = 'AppTheme.of(context).primaryText';
    ctrl.insertSmart("Text('Oi', style: TextStyle(color: $code, fontSize: 14))");
    await tester.pumpAndSettle();
    ctrl.select(nodes().lastWhere((n) => n.type == 'Text').id);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final light = ctrl.projectColors[code]!;
    final dark = ctrl.projectDarkColors[code]!;
    expect(light, isNot(dark));
    Color? chip() => tester
        .widget<ColorChip>(
          find.byWidgetPredicate((w) => w is ColorChip && w.label == themeColorLabel(code)),
        )
        .color;
    expect(chip(), light);
    c.read(canvasProvider.notifier).setDark(true);
    await tester.pumpAndSettle();
    expect(chip(), dark);
    c.read(canvasProvider.notifier).setDark(false);
    await tester.pumpAndSettle();
    expect(chip(), light);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chips from a variable show example options and the variable by name', (
    tester,
  ) async {
    await open(tester);
    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart("AppChoiceChips(options: AppState().cartItems, multiSelect: false)");
    await tester.pumpAndSettle();
    final chips = nodes().lastWhere((n) => n.type == 'AppChoiceChips');
    ctrl.select(chips.id);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The canvas draws example chips, to see colors and sizes.
    expect(find.text(trf('Opção {0}', [1])), findsWidgets);
    // The panel names the variable instead of showing its code.
    expect(find.text('Usar valor fixo'), findsNothing);
    expect(find.byTooltip(tr('Usar um valor fixo')), findsOneWidget);
    // The same for the other widgets made of a list of options.
    for (final w in [
      'AppRadioGroup(options: AppState().cartItems)',
      'AppCheckboxGroup(options: AppState().cartItems)',
      'AppTabBar(tabs: AppState().cartItems, children: [])',
    ]) {
      final before = find.text(trf('Opção {0}', [2])).evaluate().length;
      ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
      ctrl.insertSmart(w);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: w);
      expect(find.text(trf('Opção {0}', [2])).evaluate().length, greaterThan(before), reason: w);
      ctrl.undo();
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the canvas shows the language picked at once', (tester) async {
    await open(tester);
    expect(ctrl.enableLanguages(['pt', 'en']), isNull);
    ctrl.makeTextsTranslatable('HomePage');
    final x = ctrl.translations!.groups.single.texts.first;
    ctrl.setTranslation(x.key, 'en', 'Hello there');
    await tester.pumpAndSettle();
    expect(find.text(x.values['pt']!), findsWidgets);
    expect(find.text('Hello there'), findsNothing);

    ctrl.setPreviewLanguage('en');
    await tester.pumpAndSettle();
    expect(PreviewTranslations.language, 'en');
    expect(find.text('Hello there'), findsWidgets);
    ctrl.setPreviewLanguage('pt');
    await tester.pumpAndSettle();
    expect(find.text('Hello there'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });
}
