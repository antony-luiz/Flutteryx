import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/code/code_editor.dart';
import 'package:flutterloom/features/code/lsp_controller.dart';
import 'package:flutterloom/features/console/console_panel.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/files/files_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Clicking a problem opens its file: in Código do projeto when the file is
/// listed there, otherwise selected in Arquivos (any file, Dart or not).
void main() {
  testWidgets('a problem opens Código or Arquivos with the file selected', (tester) async {
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'lib', 'utils.dart'))
        .writeAsStringSync('int dobro(int x) => x * 2;\n');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('loom_reveal_')),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    late WidgetRef wref;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: Consumer(
            builder: (context, ref, _) {
              wref = ref;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    String abs(String rel) => p.normalize(p.join(project.path, rel));

    // main.dart is listed in Código do projeto: there, at the line.
    revealLocation(wref, 'lib/main.dart', 3);
    expect(c.read(editorProvider).view, EditorView.code);
    expect(p.equals(c.read(editorProvider).codeFile!, abs('lib/main.dart')), isTrue);
    expect(codeRevealRequest.value?.line, 3);

    // A Dart file that is not listed (not a page, not custom code): Arquivos.
    codeRevealRequest.value = null;
    revealLocation(wref, 'lib/utils.dart', 1);
    expect(c.read(editorProvider).view, EditorView.files);
    expect(p.equals(filesRevealRequest.value!, abs('lib/utils.dart')), isTrue);
    expect(codeRevealRequest.value?.line, 1);

    // Not Dart at all (pubspec.yaml is listed in Código › Flutter).
    filesRevealRequest.value = null;
    revealLocation(wref, 'pubspec.yaml', 2);
    expect(c.read(editorProvider).view, EditorView.code);
    expect(p.equals(c.read(editorProvider).codeFile!, abs('pubspec.yaml')), isTrue);

    // A file in neither list: Arquivos.
    File(p.join(project.path, 'NOTAS.md')).writeAsStringSync('# x\n');
    revealLocation(wref, 'NOTAS.md', 1);
    expect(c.read(editorProvider).view, EditorView.files);
    expect(p.equals(filesRevealRequest.value!, abs('NOTAS.md')), isTrue);
    filesRevealRequest.value = null;
    codeRevealRequest.value = null;

    // Arquivos shows it selected, its folders open, the file in the editor.
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                wref = ref;
                return const FilesPage();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('utils.dart'), findsNothing);
    revealLocation(wref, 'lib/utils.dart', 1);
    await tester.pump();
    expect(find.text('utils.dart'), findsWidgets);
    expect(tester.state<LoomCodeEditorState>(find.byType(LoomCodeEditor)).text, contains('dobro'));
    // The line's highlight fades after a moment.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() => ctrl.closeProject());
  });
}
