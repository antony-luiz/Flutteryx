import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/app/ui_kit.dart';
import 'package:flutterloom/features/editor/dialogs.dart';

/// Text controllers made for a dialog are disposed once it closes (the app
/// stays open for hours), never while its closing animation still uses them.
void main() {
  testWidgets('DisposeWith disposes after the dialog is gone', (tester) async {
    final c = TextEditingController(text: 'a');
    var disposed = false;
    c.addListener(() {});
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLoomTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => DisposeWith(
                notifiers: [c],
                child: AlertDialog(content: TextField(controller: c)),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pump();
    // Still animating out: the controller is alive.
    expect(() => c.text = 'b', returnsNormally);
    await tester.pumpAndSettle();
    try {
      c.addListener(() {});
    } on FlutterError {
      disposed = true;
    }
    expect(disposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showTextInput returns the text and closes cleanly', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLoomTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTextInput(context, 'Nome', initial: 'x'),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Tela nova');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(result, 'Tela nova');
    expect(tester.takeException(), isNull);
  });
}
