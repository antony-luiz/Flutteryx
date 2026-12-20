@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n_en.dart';
import 'package:flutterloom/core/codec/expr_eval.dart' show PreviewTranslations;
import 'package:flutterloom/core/edits/form_codec.dart';
import 'package:flutterloom/core/edits/text_field_init.dart';
import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/schema/enum_labels.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/tree/tree_panel.dart' show nodeHint;
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// "Campo de texto" (TextFormField) as complete as FlutterFlow's: initial
/// text, borders, styles; enum names in Portuguese.
void main() {
  test('enum options read in Portuguese (and have English)', () {
    expect(enumValuePt('TextInputType', 'emailAddress'), 'E-mail');
    expect(enumValuePt('TextCapitalization', 'words'), 'Início de cada palavra');
    expect(enumValuePt('MainAxisAlignment', 'spaceBetween'), 'Espaço entre');
    expect(enumValuePt('CrossAxisAlignment', 'stretch'), 'Esticar');
    expect(enumValuePt('Unknown', 'abc'), isNull);
    expect(enumValueLabel('Unknown', 'abc'), 'abc');
    for (final spec in widgetSpecs) {
      for (final ps in spec.props) {
        for (final v in ps.enumValues) {
          final label = enumValuePt(ps.enumType, v);
          if (label != null) expect(enStrings.containsKey(label), isTrue, reason: label);
        }
      }
    }
  });

  test('every widget name of Adicionar has an English translation', () {
    for (final spec in widgetSpecs) {
      if (spec.label != null) expect(enStrings.containsKey(spec.label), isTrue, reason: spec.label);
    }
  });

  test('Adicionar: "Campo de texto" is the TextFormField; no TextField nor Form', () {
    final names = paletteSpecs.map((s) => s.name).toList();
    expect(names, contains('TextFormField'));
    expect(names, isNot(contains('TextField')));
    expect(names, isNot(contains('Form')));
    expect(specFor('TextFormField')!.displayName, 'Campo de texto');
    expect(wrapperSlots, contains('Form'));
  });

  test('initial text: FlutterFlow initState and a plain State field', () {
    const ff = '''
class _S {
  void initState() {
    _model.clienteTextController ??=
        TextEditingController(text: widget!.cliente);
    _model.atendenteTextController ??= TextEditingController();
  }
}
''';
    expect(initialTextOf(ff, 'clienteTextController'), 'widget!.cliente');
    expect(initialTextOf(ff, 'atendenteTextController'), isNull);
    final set = setInitialText(ff, 'atendenteTextController', 'widget!.nome');
    expect(
      set,
      contains('_model.atendenteTextController ??= TextEditingController(text: widget!.nome);'),
    );
    expect(
      initialTextOf(setInitialText(set, 'atendenteTextController', ''), 'atendenteTextController'),
      isNull,
    );

    const plain = 'class _S { final textController = TextEditingController(); }';
    final out = setInitialText(plain, 'textController', 'widget.nome');
    expect(
      out,
      'class _S { late final textController = TextEditingController(text: widget.nome); }',
    );
  });

  test("borders: FlutterFlow's four OutlineInputBorders read and written", () {
    const deco = '''InputDecoration(
      alignLabelWithHint: false,
      hintStyle: TextStyle(color: Color(0xFF9BA1A6)),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: Color(0xFF2C2C2C), width: 1.0),
        borderRadius: BorderRadius.circular(12.0),
      ),
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: Color(0xFFC8D7E4), width: 1.0),
        borderRadius: BorderRadius.circular(12.0),
      ),
      errorBorder: OutlineInputBorder(
        borderSide: BorderSide(color: FlutterFlowTheme.of(context).error, width: 1.0),
        borderRadius: BorderRadius.circular(12.0),
      ),
      filled: true,
    )''';
    final b = fieldBorderOf(deco)!;
    expect(
      (b.kind, b.radius, b.width, b.color, b.focused, b.error),
      (
        'outline',
        12.0,
        1.0,
        'Color(0xFF2C2C2C)',
        'Color(0xFFC8D7E4)',
        'FlutterFlowTheme.of(context).error',
      ),
    );
    final out = setFieldBorder(deco, b.copyWith(kind: 'underline', radius: 4, width: 2));
    expect(out, contains('hintStyle: TextStyle(color: Color(0xFF9BA1A6))'));
    expect(out, contains('filled: true'));
    expect('UnderlineInputBorder('.allMatches(out).length, 4);
    final back = fieldBorderOf(out)!;
    expect(
      (back.kind, back.radius, back.width, back.focused),
      ('underline', 4.0, 2.0, 'Color(0xFFC8D7E4)'),
    );
    expect(fieldBorderOf(setFieldBorder(deco, const FieldBorder(kind: 'none')))!.kind, 'none');
    expect(fieldBorderOf(setFieldBorder(deco, null)), isNull);
    expect(
      fieldBorderOf(setFieldBorder(null, const FieldBorder(color: 'Colors.red')))!.color,
      'Colors.red',
    );
  });

  test("tree: a translated text shows its text, not FFLocalizations' code", () {
    const src = '''
class A extends StatelessWidget {
  Widget build(BuildContext context) => Text(
        FFLocalizations.of(context).getText(
          'abc123',
        ),
      );
}
''';
    PreviewTranslations.texts = const {
      'abc123': {'pt': 'Nome da atendente', 'en': 'Attendant'},
    };
    PreviewTranslations.languages = const ['pt', 'en'];
    PreviewTranslations.language = 'pt';
    final root = parseDartFile('a.dart', src).classes.first.root!;
    expect(nodeHint(root), '"Nome da atendente"');
    PreviewTranslations.texts = const {};
  });

  test('tree: a translated text with its /* comment */ shows the text', () {
    const src = '''
class A extends StatelessWidget {
  Widget build(BuildContext context) => Text(
        FFLocalizations.of(context).getText(
            'b6lzhg6y' /* Historico de acessos */),
      );
}
''';
    PreviewTranslations.texts = const {
      'b6lzhg6y': {'pt': 'Histórico', 'en': 'History'},
    };
    PreviewTranslations.languages = const ['pt', 'en'];
    PreviewTranslations.language = 'pt';
    final root = parseDartFile('a.dart', src).classes.first.root!;
    expect(nodeHint(root), '"Histórico"');
    // Translations not loaded: the comment still gives the text.
    PreviewTranslations.texts = const {};
    expect(nodeHint(root), '"Historico de acessos"');
  });

  test('a text field added to a Row is Expanded', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    LoomNode find(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);
    ctrl.select(find('Column').id);
    ctrl.insertSmart(specFor('Row')!.template);
    ctrl.select(find('Row').id);
    ctrl.insertSmart(specFor('TextFormField')!.template);
    final field = find('TextFormField');
    expect(field.parent?.type, 'Expanded');
    expect(c.read(editorProvider).selectedId, field.id);
    await ctrl.closeProject();
    c.dispose();
  });

  test('a field style two levels down (decoration.hintStyle.color)', () {
    const src = '''
class A extends StatelessWidget {
  Widget build(BuildContext context) => TextFormField(decoration: InputDecoration(labelText: 'a'));
}
''';
    String setIn(String s, String key, String value) {
      final f = parseDartFile('a.dart', s);
      final id = f.classes.first.root!.id;
      return WidgetOps.setProp(EditContext(source: s, file: f), id, key, value).source;
    }

    final one = setIn(src, 'decoration.hintStyle.color', 'Colors.red');
    expect(one, contains('hintStyle: const TextStyle(color: Colors.red)'));
    final two = setIn(one, 'decoration.hintStyle.fontSize', '12');
    expect(two, contains('TextStyle(color: Colors.red, fontSize: 12)'));
    expect(parseDartFile('a.dart', two).hasErrors, isFalse);
  });

  test('editor: field added, initial text, put in a form, deleted clean (analyze)', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    final path = p.normalize(p.join(project.path, 'lib/pages/home_page.dart'));
    String home() => c.read(editorProvider).buffers[path]!;
    LoomNode find(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);

    ctrl.select(find('Column').id);
    ctrl.insertSmart(specFor('TextFormField')!.template);
    final field = find('TextFormField');
    expect(field.props['controller']?.source, 'textController');
    ctrl.setTextFieldInitial(field.id, "'Olá'");
    expect(home(), contains("TextEditingController(text: 'Olá')"));
    expect(ctrl.textFieldInitial(find('TextFormField').id), "'Olá'");
    ctrl.setTextFieldBorder(
      find('TextFormField').id,
      const FieldBorder(radius: 12, color: 'Color(0xFF2C2C2C)', error: 'Colors.red'),
    );
    expect(ctrl.textFieldBorder(find('TextFormField').id)!.radius, 12);
    // "Dentro de um formulário" on: its own Form (hidden in the tree) and key.
    ctrl.setFieldInForm(find('TextFormField').id, true);
    expect(home(), contains('final formKey = GlobalKey<FormState>();'));
    expect(find('Form').props['key']?.source, 'formKey');
    expect(hiddenWrapperKind(find('Form')), WrapperKind.fieldForm);
    expect(ctrl.fieldInForm(find('TextFormField').id), isTrue);
    expect(ctrl.pageForms.single.$2, 'formKey');
    // Off: the Form and its key go; the field stays.
    ctrl.setFieldInForm(find('TextFormField').id, false);
    expect(home(), isNot(contains('Form(')));
    expect(home(), isNot(contains('formKey')));
    expect(home(), contains('TextFormField('));
    // "Obrigatório" on: the rule and its own form come together; off: both go.
    ctrl.setFieldValidation(find('TextFormField').id, const FieldValidation(required: true));
    expect(validationOf(find('TextFormField').props['validator']?.source).required, isTrue);
    expect(ctrl.fieldInForm(find('TextFormField').id), isTrue);
    expect(home(), contains('final formKey = GlobalKey<FormState>();'));
    ctrl.setFieldValidation(find('TextFormField').id, const FieldValidation());
    expect(find('TextFormField').props['validator'], isNull);
    expect(home(), isNot(contains('formKey')));
    // On again, then deleting the field takes the form and its state along.
    ctrl.setFieldValidation(find('TextFormField').id, const FieldValidation(required: true));
    ctrl.select(find('TextFormField').id);
    ctrl.removeSelected();
    expect(home(), isNot(contains('formKey')));
    expect(home(), isNot(contains('textController')));
    expect(await ctrl.save(), isTrue);
    await ctrl.closeProject();
    c.dispose();
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-pub', 'lib/pages/home_page.dart'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}\n${r.stderr}');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
