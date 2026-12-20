import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/responsive.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Visibility › Responsiva: the screen sizes a widget shows on, as
/// FlutterFlow's `responsiveVisibility(…)`, apart from its condition.
void main() {
  test('FlutterFlow responsive condition: read, written, mixed with a condition', () {
    const ff = 'responsiveVisibility(context: context, phone: false, tablet: false)';
    final a = splitResponsive(ff);
    expect((a.responsive.phone, a.responsive.tablet, a.responsive.desktop), (false, false, true));
    expect(a.rest, '');
    expect(a.responsive.code, ff);
    final b = splitResponsive('$ff && (FFAppState().x || y)');
    expect(b.rest, 'FFAppState().x || y');
    expect(joinResponsive(b.responsive, b.rest), '$ff && (FFAppState().x || y)');
    expect(joinResponsive(const Responsive(), ''), isNull);
    expect(joinResponsive(const Responsive(), 'x > 1'), 'x > 1');
    // FlutterFlow's breakpoints.
    const r = Responsive(phone: false, desktop: false);
    expect(
      [r.shownAt(390), r.shownAt(600), r.shownAt(820), r.shownAt(1440)],
      [false, true, true, false],
    );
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
    LoomNode container() => c
        .read(editorProvider)
        .currentFile!
        .classNamed('HomePage')!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'Container');

    test('hidden on phone, a condition added and removed, sizes back to all', () {
      ctrl.setResponsive(container().id, const Responsive(phone: false));
      expect(file(), contains('if (responsiveVisibility(context: context, phone: false))'));
      expect(file(), contains('app_responsive.dart'));
      expect(
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, appResponsiveFile))],
        appResponsiveSource,
      );
      expect(parseDartFile('home_page.dart', file()).hasErrors, isFalse);

      ctrl.setVisibleCondition(container().id, '1 > 0');
      expect(file(), contains('responsiveVisibility(context: context, phone: false) && 1 > 0'));
      expect(splitResponsive(ctrl.wrapperConditionOf(container().id)).rest, '1 > 0');

      ctrl.setVisibleCondition(container().id, null);
      expect(ctrl.wrapperConditionOf(container().id), contains('phone: false'));
      expect(file(), isNot(contains('1 > 0')));

      ctrl.setResponsive(container().id, const Responsive());
      expect(file(), isNot(contains('responsiveVisibility')));
      // Its import goes too (an unused import is an analyzer warning).
      expect(file(), isNot(contains('app_responsive.dart')));
      expect(parseDartFile('home_page.dart', file()).hasErrors, isFalse);

      // Deleting a widget hidden on some sizes takes the import with it.
      ctrl.setResponsive(container().id, const Responsive(tablet: false));
      expect(file(), contains('app_responsive.dart'));
      ctrl.select(container().id);
      ctrl.removeSelected();
      expect(file(), isNot(contains('responsiveVisibility')));
      expect(file(), isNot(contains('app_responsive.dart')));
      expect(parseDartFile('home_page.dart', file()).hasErrors, isFalse);
      // The helper isn't a component.
      expect(c.read(editorProvider).components.map((x) => x.name), isEmpty);
    });
  });
}
