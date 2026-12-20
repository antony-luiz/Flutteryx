import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/edits/local_state.dart';
import 'package:flutterloom/core/edits/text_field_format.dart';
import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Widget state of the text field and the calendar: created with the
/// widget, offered to actions, and deleted with it without breaking the page.
void main() {
  group('codecs', () {
    test('text field state in a FlutterFlow model, removed again', () {
      const model = '''
class HomeModel extends FlutterFlowModel<HomeWidget> {
  @override
  void initState(BuildContext context) {}

  @override
  void dispose() {}
}
''';
      final out = addTextFieldState(model, controller: 'textController', focusNode: 'f1');
      expect(out, contains('// State field(s) for TextField widget.'));
      expect(out, contains('TextEditingController? textController;'));
      expect(out, contains('f1?.dispose();'));
      var back = removeWidgetStateField(out, 'textController');
      back = removeWidgetStateField(back, 'f1');
      expect(back, isNot(contains('textController')));
      expect(back, isNot(contains('f1')));
      expect(back, isNot(contains('State field(s)')));
    });

    test('deleting a page of main.dart takes its State class too', () {
      const main = '''
import 'package:flutter/material.dart';

void main() => runApp(const MaterialApp(home: Other()));

class Other extends StatelessWidget {
  const Other({super.key});
  @override
  Widget build(BuildContext context) => const Placeholder();
}

/// The old home.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  Widget build(BuildContext context) => const Scaffold();
}
''';
      final out = removeWidgetClass(main, 'HomePage');
      expect(out, isNot(contains('HomePage')));
      expect(out, isNot(contains('The old home')));
      expect(out, contains('class Other'));
      expect(parseDartFile('main.dart', out).hasErrors, isFalse);
    });

    test('formats: keyboard, formatters and masks, read back', () {
      final phone = textFieldFormatProps(TextFieldFormat.phone);
      expect(phone['keyboardType'], 'TextInputType.phone');
      expect(phone['inputFormatters'], "[AppMaskFormatter('(##) #####-####')]");
      expect(
        textFieldFormatOf({
          for (final e in phone.entries)
            if (e.value != null) e.key: e.value!,
        }),
        TextFieldFormat.phone,
      );
      final pwd = textFieldFormatProps(TextFieldFormat.password);
      expect(
        textFieldFormatOf({
          for (final e in pwd.entries)
            if (e.value != null) e.key: e.value!,
        }),
        TextFieldFormat.password,
      );
      final custom = textFieldFormatProps(TextFieldFormat.mask, mask: 'AAA-####');
      final read = {
        for (final e in custom.entries)
          if (e.value != null) e.key: e.value!,
      };
      expect(textFieldFormatOf(read), TextFieldFormat.mask);
      expect(textFieldMaskOf(read), 'AAA-####');
      expect(textFieldFormatOf(const {}), TextFieldFormat.free);
    });
  });

  group('editor', () {
    late ProviderContainer c;
    late EditorController ctrl;
    late Directory project;

    setUp(() async {
      project = copyFixture('nav_app');
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(
            Directory.systemTemp.createTempSync('loom_db_').path,
          ),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      ctrl = c.read(editorProvider.notifier);
      expect(await ctrl.openProject(project.path), isTrue);
      ctrl.openClass('HomePage');
    });

    tearDown(() async {
      await ctrl.closeProject();
      c.dispose();
    });

    String file() => c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;
    LoomNode? find(String type) => c
        .read(editorProvider)
        .currentFile!
        .classNamed('HomePage')!
        .root!
        .descendants
        .where((n) => n.type == type)
        .firstOrNull;
    void noErrors() => expect(parseDartFile('home_page.dart', file()).hasErrors, isFalse);

    test('text field: controller and focus node in the page, offered, deleted with it', () {
      final before = file();
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor('TextField')!.template);
      expect(file(), contains('// State field(s) for TextField widget.'));
      expect(file(), contains('final textController = TextEditingController();'));
      expect(file(), contains('textController.dispose();'));
      expect(file(), contains('controller: textController'));
      noErrors();
      final tf = find('TextField')!;
      expect(ctrl.textFieldStateOf(tf.id), 'textController');
      ctrl.select(find('Text')?.id ?? tf.id);
      final v = ctrl.flowVariables().firstWhere((v) => v.code == 'textController.text');
      expect(v.group, VarGroup.widget);
      // A mask writes the helper and its import.
      ctrl.setTextFieldFormat(find('TextField')!.id, TextFieldFormat.phone);
      expect(file(), contains("AppMaskFormatter('(##) #####-####')"));
      expect(file(), contains('app_input_mask.dart'));
      noErrors();
      // Deleting it takes its state away and leaves no error.
      ctrl.select(find('TextField')!.id);
      ctrl.removeSelected();
      expect(find('TextField'), isNull);
      expect(file(), isNot(contains('textController')));
      expect(file(), isNot(contains('textFieldFocusNode')));
      expect(file(), isNot(contains('State field(s) for TextField')));
      noErrors();
      expect(before.contains('textController'), isFalse);
    });

    test('calendar: deleting it removes the picked-day field', () {
      ctrl.select('HomePage/body/child');
      ctrl.insertSmart(specFor('AppCalendar')!.template);
      expect(file(), contains('DateTime? calendarSelectedDay;'));
      ctrl.select(find('AppCalendar')!.id);
      ctrl.removeSelected();
      expect(find('AppCalendar'), isNull);
      expect(file(), isNot(contains('calendarSelectedDay')));
      noErrors();
    });

    test('widgets written without state (by hand or an AI) get it', () {
      ctrl.select('HomePage/body/child');
      // Written straight into the code, as an AI would (no wiring).
      final t = ctrl.smartTarget()!;
      ctrl.apply(
        'AI',
        (cx) => WidgetOps.insert(
          cx,
          t.parentId,
          t.slot,
          "TextField(decoration: InputDecoration(labelText: 'Nome'))",
          index: t.index,
        ),
      );
      expect(ctrl.textFieldStateOf(find('TextField')!.id), isNull);
      ctrl.ensureWidgetStates();
      expect(ctrl.textFieldStateOf(find('TextField')!.id), 'textController');
      expect(RegExp('final textController\\d* =').allMatches(file()).length, 1);
      // Running it again changes nothing.
      ctrl.ensureWidgetStates();
      expect(RegExp('final textController\\d* =').allMatches(file()).length, 1);
      noErrors();
    });
  });
}
