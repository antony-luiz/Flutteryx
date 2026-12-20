import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/tree/tree_panel.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

void main() {
  testWidgets('double click on a component in the tree opens it', (tester) async {
    tester.view.physicalSize = const Size(600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'lib', 'components', 'cartao.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
import 'package:flutter/material.dart';

class Cartao extends StatelessWidget {
  const Cartao({super.key});
  @override
  Widget build(BuildContext context) => Container();
}
''');
    final container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_tr_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);
    final ctrl = container.read(editorProvider.notifier);
    expect(await tester.runAsync(() => ctrl.openProject(project.path)), isTrue);
    ctrl.openClass('HomePage');
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(ctrl.instanceSource('Cartao'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: const Scaffold(body: TreePanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.text('Cartao').first;
    // One click only selects.
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 600));
    expect(container.read(editorProvider).currentClass, 'HomePage');
    // Two quick clicks open the component.
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).currentClass, 'Cartao');
    await tester.runAsync(() => ctrl.closeProject());
  });
}
