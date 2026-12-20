import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/features/assets/assets_page.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// The test font draws every letter as a wide square: rows sized for Segoe UI
/// overflow. Only those layout warnings are ignored here.
void Function() _ignoreOverflow() {
  final original = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.exceptionAsString().contains('overflowed')) return;
    original?.call(d);
  };
  return () => FlutterError.onError = original;
}

/// The Assets page on a temp copy of a fixture.
void main() {
  testWidgets('a card menu opens the file in the Code tab', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final restore = _ignoreOverflow();
    final project = copyFixture('nav_app');
    final appData = Directory(manualSaveAppData('loom_assets_'));
    final sound = File(p.join(project.path, 'assets', 'sounds', 'tap.wav'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);

    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: AssetsPage()),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('tap.wav'), findsOneWidget);

    await tester.tap(find.byIcon(TablerIcons.dots_vertical));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir na aba Código'));
    await tester.pumpAndSettle();

    final state = c.read(editorProvider);
    expect(state.view, EditorView.code);
    expect(p.equals(state.codeFile!, sound.path), isTrue);
    restore();
  });
}
