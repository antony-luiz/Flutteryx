@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/edits/form_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// The Form of Adicionar, its fields' validation and "Validar formulário".
void main() {
  test('field validation: written and read back', () {
    for (final v in const [
      FieldValidation(required: true, message: 'Preencha o nome'),
      FieldValidation(required: true, message: "Diga o d'água", minLength: 3),
      FieldValidation(minLength: 8, message: 'Curta demais'),
    ]) {
      final back = validationOf(validatorCode(v));
      expect((back.required, back.message, back.minLength), (v.required, v.message, v.minLength));
    }
    expect(validatorCode(const FieldValidation()), isNull);
    // FlutterFlow keeps its rules in the model.
    final ff = validationOf('_model\n  .ordemTextControllerValidator\n  .asValidator(context)');
    expect((ff.required, ff.ff), (true, 'ordemTextControllerValidator'));
  });

  test('validate form action, both ways (FlutterFlow code over lines)', () {
    const step = ActionStep(StepKind.validateForm, field: '_model.formKey7');
    expect(
      step.toDart(),
      'if (_model.formKey7.currentState == null || !_model.formKey7.currentState!.validate()) {\n'
      'return;\n'
      '}',
    );
    final fn =
        parseExpression('''() async {
      if (_model.formKey1.currentState == null ||
          !_model.formKey1.currentState!.validate()) {
        return;
      }
      if (_model.formKey7.currentState == null || !_model.formKey7.currentState!.validate()) {
        return;
      }
      print('ok');
    }''')!
            as ExprFunction;
    final nodes = parseFlow(fn).nodes;
    final steps = [for (final n in nodes) (n as FlowAction).step];
    expect(steps.map((s) => (s.kind, s.field)).take(2), [
      (StepKind.validateForm, '_model.formKey1'),
      (StepKind.validateForm, '_model.formKey7'),
    ]);
    // A different condition stays a condition.
    final other = parseExpression('() { if (x == null) { return; } }')! as ExprFunction;
    expect(parseFlow(other).nodes.single, isA<FlowCondition>());
  });

  test('editor: form added with its key, validated, deleted clean (analyze)', () async {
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
    ctrl.insertSmart(specFor('Form')!.template);
    // The page became stateful and keeps the form key and the field's text.
    expect(home(), contains('// State field(s) for Form widget.'));
    expect(home(), contains('final formKey = GlobalKey<FormState>();'));
    expect(home(), contains('key: formKey'));
    expect(home(), contains('controller: textController'));
    expect(ctrl.pageForms, [('formKey', 'formKey')]);
    // The key isn't offered as a value.
    expect(ctrl.flowVariables().where((v) => v.group == VarGroup.widget).map((v) => v.code), [
      'textController.text',
    ]);
    // The field's validation is editable.
    final field = find('TextFormField');
    expect(validationOf(field.props['validator']?.source).required, isTrue);
    ctrl.setProp(
      field.id,
      'validator',
      validatorCode(const FieldValidation(required: true, message: 'Obrigatório', minLength: 2)),
    );
    expect(validationOf(find('TextFormField').props['validator']?.source).minLength, 2);
    // A tap validates it before going on.
    ctrl.setAction(find('Container').id, ActionTrigger.tap, [
      const ActionStep(StepKind.validateForm, field: 'formKey'),
      const ActionStep(StepKind.print, code: "debugPrint('ok');"),
    ]);
    expect(home(), contains('if (formKey.currentState == null'));
    final saved = parseFlow(actionsOf(gestureOwner(find('Container'))!)[ActionTrigger.tap]!)
        .nodes
        .first;
    expect((saved as FlowAction).step.kind, StepKind.validateForm);

    // Deleting the form takes its key and the field's state along, except
    // what an action still reads (the key the button validates).
    ctrl.removeAction(find('Container').id, ActionTrigger.tap);
    ctrl.select(find('Form').id);
    ctrl.removeSelected();
    expect(home(), isNot(contains('formKey')));
    expect(home(), isNot(contains('textController')));
    expect(home(), isNot(contains('State field(s)')));
    expect(parseDartFile('home_page.dart', home()).hasErrors, isFalse);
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
