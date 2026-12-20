import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/project/recycle_bin.dart';
import 'package:flutterloom/features/home/home_page.dart';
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

/// Start screen › right click on a project › Excluir projeto: the project's
/// name must be typed before its folder goes to the Recycle Bin.
void main() {
  testWidgets('a project is deleted only after its name is typed', (tester) async {
    final restore = _ignoreOverflow();
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Never the real Recycle Bin in tests.
    final binned = <String>[];
    final real = moveToRecycleBin;
    moveToRecycleBin = (path) async {
      binned.add(path);
      Directory(path).deleteSync(recursive: true);
      return true;
    };
    addTearDown(() => moveToRecycleBin = real);

    final root = Directory.systemTemp.createTempSync('loom_home_');
    final project = Directory(p.join(root.path, 'nav_app'));
    copyFixture('nav_app').renameSync(project.path);

    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('hd').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    c.read(settingsProvider.notifier).update((s) => s.copyWith(projectsRoot: root.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(), home: const HomePage()),
      ),
    );
    for (var i = 0; i < 30 && !c.read(projectsProvider).hasValue; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pump();

    await tester.tap(find.text('nav_app').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('delete-project')));
    await tester.pumpAndSettle();
    expect(find.text(trf('Excluir {0}?', ['nav_app'])), findsOneWidget);

    FilledButton button() =>
        tester.widget<FilledButton>(find.byKey(const ValueKey('delete-project-confirm')));
    expect(button().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('delete-project-name')), 'nav_ap');
    await tester.pump();
    expect(button().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('delete-project-name')), 'nav_app');
    await tester.pump();
    expect(button().onPressed, isNotNull);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('delete-project-confirm')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(binned, [project.path]);
    expect(project.existsSync(), isFalse);
    expect(find.text(trf('{0} foi para a Lixeira.', ['nav_app'])), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    restore();
  });

  testWidgets('cancelled, or the wrong name: the project stays', (tester) async {
    final restore = _ignoreOverflow();
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var called = false;
    final real = moveToRecycleBin;
    moveToRecycleBin = (path) async => called = true;
    addTearDown(() => moveToRecycleBin = real);

    final root = Directory.systemTemp.createTempSync('loom_home_');
    final project = Directory(p.join(root.path, 'nav_app'));
    copyFixture('nav_app').renameSync(project.path);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('hk').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    c.read(settingsProvider.notifier).update((s) => s.copyWith(projectsRoot: root.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(), home: const HomePage()),
      ),
    );
    for (var i = 0; i < 30 && !c.read(projectsProvider).hasValue; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pump();
    await tester.tap(find.text('nav_app').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('delete-project')));
    await tester.pumpAndSettle();
    // Enter with the wrong name does nothing; Cancel closes.
    await tester.enterText(find.byKey(const ValueKey('delete-project-name')), 'outro');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('delete-project-name')), findsOneWidget);
    await tester.tap(find.text(tr('Cancelar')));
    await tester.pumpAndSettle();
    expect(called, isFalse);
    expect(project.existsSync(), isTrue);
    await tester.pumpWidget(const SizedBox());
    restore();
  });
}
