import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/features/actions/actions_panel.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

void main() {
  test('the block with a line of code is found', () {
    final flow = ActionFlow([
      FlowAction(const ActionStep(StepKind.print, text: 'a')),
      FlowCondition('FFAppState().x == 1', [
        FlowAction(const ActionStep(StepKind.snackbar, text: 'Oi')),
      ], []),
    ]);
    expect(flowNodeWithLine(flow.nodes, "  debugPrint('a');"), flow.nodes.first);
    expect(flowNodeWithLine(flow.nodes, '    if (FFAppState().x == 1) {'), flow.nodes[1]);
    expect(
      flowNodeWithLine(flow.nodes, "content: Text('Oi')"),
      (flow.nodes[1] as FlowCondition).then.single,
    );
    expect(flowNodeWithLine(flow.nodes, '  );'), isNull);
  });

  testWidgets('a problem inside a tap opens the flow editor on its block', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_rv_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);
    final ctrl = container.read(editorProvider.notifier);
    expect(await tester.runAsync(() => ctrl.openProject(project.path)), isTrue);
    ctrl.openClass('HomePage');
    ctrl.setActionFlow(
      'HomePage/body/child/children.0',
      ActionTrigger.tap,
      ActionFlow([
        FlowAction(const ActionStep(StepKind.print, text: 'primeiro')),
        FlowAction(const ActionStep(StepKind.snackbar, text: 'segundo')),
      ]),
    );
    final file = p.normalize(p.join(project.path, 'lib', 'pages', 'home_page.dart'));
    final src = container.read(editorProvider).buffers[file]!;
    final at = src.indexOf("SnackBar(content: Text('segundo'))");
    final lineStart = src.lastIndexOf('\n', at) + 1;
    final line = src.substring(lineStart, src.indexOf('\n', at));

    late BuildContext ctx;
    late WidgetRef wref;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildLoomTheme(),
          home: Consumer(
            builder: (context, ref, _) {
              ctx = context;
              wref = ref;
              return const Scaffold();
            },
          ),
        ),
      ),
    );
    expect(openFlowAt(ctx, wref, at, line), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Editor de fluxo de ações'), findsOneWidget);
    // The SnackBar block is the one selected (its fields are shown).
    expect(find.text('Definir ação'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'segundo'), findsOneWidget);
    expect(container.read(editorProvider).selectedId, 'HomePage/body/child/children.0/child');
    // Outside any action: nothing opens.
    expect(openFlowAt(ctx, wref, 0, 'import'), isFalse);
    await tester.runAsync(() => ctrl.closeProject());
  });
}
