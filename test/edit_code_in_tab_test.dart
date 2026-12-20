import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/code/code_tabs.dart';
import 'package:flutterloom/features/code/lsp_controller.dart' show codeRevealRequest;
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

void main() {
  testWidgets('"Editar código" opens the Código tab at the selected widget', (tester) async {
    final project = copyFixture('nav_app');
    final container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_ec_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);
    final ctrl = container.read(editorProvider.notifier);
    expect(await tester.runAsync(() => ctrl.openProject(project.path)), isTrue);
    ctrl.openClass('HomePage');
    ctrl.select('HomePage/body/child/children.2');
    final sel = container.read(editorProvider).selected!;

    late WidgetRef wref;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              wref = ref;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    openSelectionInCode(wref);

    final s = container.read(editorProvider);
    final file = p.normalize(p.join(project.path, 'lib', 'pages', 'home_page.dart'));
    expect(s.view, EditorView.code);
    expect(p.equals(s.codeFile!, file), isTrue);
    final r = codeRevealRequest.value!;
    final lines = s.buffers[s.codeFile]!.split('\n');
    // The cursor lands on the widget's first character.
    expect(lines[r.line - 1].substring(r.column - 1), startsWith(sel.type));
    codeRevealRequest.value = null;

    // Nothing selected: the page's file, from the top.
    ctrl.setView(EditorView.build);
    ctrl.select(null);
    openSelectionInCode(wref);
    expect(container.read(editorProvider).view, EditorView.code);
    expect(codeRevealRequest.value, isNull);
    await tester.runAsync(() => ctrl.closeProject());
  });
}
