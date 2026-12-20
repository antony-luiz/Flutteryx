import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/project/settings.dart';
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

/// A copy of nav_app named [name] in [root], with the platform folders given.
String _project(Directory root, String name, List<String> platforms) {
  final dir = Directory(p.join(root.path, name));
  copyFixture('nav_app').renameSync(dir.path);
  final pubspec = File(p.join(dir.path, 'pubspec.yaml'));
  pubspec.writeAsStringSync(
    pubspec.readAsStringSync().replaceFirst(RegExp(r'^name: \w+', multiLine: true), 'name: $name'),
  );
  for (final pl in platforms) {
    Directory(p.join(dir.path, pl)).createSync();
  }
  return p.normalize(dir.path);
}

/// Start screen › Projetos: the grid and list of the design system, the
/// platform filter, pinned projects, remembered view and order, and
/// projects opened from outside the folder.
void main() {
  test('the start screen choices are saved with the settings', () {
    const s = Settings();
    expect(s.homeView, 'grid');
    expect(s.homeSort, 'recent');
    final changed = s
        .copyWith(homeView: 'list', homeSort: 'name')
        .withPinned(r'C:\p\a', true)
        .withPinned(r'C:\p\b', true)
        .withPinned(r'C:\p\a', false);
    final back = Settings.fromJson(changed.toJson());
    expect(back.homeView, 'list');
    expect(back.homeSort, 'name');
    expect(back.pinnedProjects, [r'C:\p\b']);
    expect(back.isPinned(r'C:\p\b'), isTrue);
    expect(back.isPinned(r'C:\p\a'), isFalse);
    // Unknown values fall back to the defaults.
    final odd = Settings.fromJson({'homeView': 'x', 'homeSort': 'size'});
    expect((odd.homeView, odd.homeSort), ('grid', 'recent'));
  });

  testWidgets('filter, pin, list view and a project from outside the folder', (tester) async {
    final restore = _ignoreOverflow();
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final root = Directory.systemTemp.createTempSync('loom_home_');
    final phone = _project(root, 'app_loja', ['android', 'ios']);
    final site = _project(root, 'site_vendas', ['web']);
    // Opened with "Abrir pasta…" from somewhere else.
    final away = _project(Directory.systemTemp.createTempSync('loom_away_'), 'app_fora', ['web']);

    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('hp').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    c
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(projectsRoot: root.path).withRecent(away, 'app_fora'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(), home: const HomePage()),
      ),
    );
    Finder card(String path) => find.byKey(ValueKey('project-card-$path'));
    for (var i = 0; i < 40 && card(away).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    // The folder's projects and the one from outside, together.
    expect(card(phone), findsOneWidget);
    expect(card(site), findsOneWidget);
    expect(card(away), findsOneWidget);
    // The header counts them, beside the folder.
    expect(find.textContaining(trf('{0} projetos', [3])), findsOneWidget);
    // The miniature follows the platforms: phone for Android/iOS, computer for Web.
    expect(find.descendant(of: card(phone), matching: find.text('390 × 844')), findsOneWidget);
    expect(find.descendant(of: card(site), matching: find.text('1280 × 800')), findsOneWidget);

    // Platform filter.
    await tester.tap(find.text('Android'));
    await tester.pumpAndSettle();
    expect(card(phone), findsOneWidget);
    expect(card(site), findsNothing);
    expect(card(away), findsNothing);
    await tester.tap(find.text(tr('Todas')));
    await tester.pumpAndSettle();
    expect(card(site), findsOneWidget);

    // Search with nothing found: one button clears it.
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text(tr('Nenhum projeto encontrado')), findsOneWidget);
    await tester.tap(find.text(tr('Limpar filtros')));
    await tester.pumpAndSettle();
    expect(card(phone), findsOneWidget);

    // Pin: it goes first and stays pinned in the settings.
    c.read(settingsProvider.notifier).update((s) => s.copyWith(homeSort: 'name'));
    await tester.pumpAndSettle();
    double top(String path) => tester.getTopLeft(card(path)).dx;
    expect(top(phone), lessThan(top(site))); // app_loja < site_vendas by name
    await tester.tap(find.text('site_vendas').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pin-project')));
    await tester.pumpAndSettle();
    expect(c.read(settingsProvider).isPinned(site), isTrue);
    expect(top(site), lessThan(top(phone)));

    // The one from outside leaves the list (the folder's ones can't).
    await tester.tap(find.text('app_fora').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('remove-project')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && card(away).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(card(away), findsNothing);
    await tester.tap(find.text('app_loja').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('remove-project')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // List view, remembered in the settings.
    await tester.tap(find.text(tr('Lista')));
    await tester.pumpAndSettle();
    expect(c.read(settingsProvider).homeView, 'list');
    expect(find.byKey(ValueKey('project-row-$phone')), findsOneWidget);
    expect(card(phone), findsNothing);

    // Ctrl+K goes to the search.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).first).focusNode?.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox());
    restore();
  });
}
