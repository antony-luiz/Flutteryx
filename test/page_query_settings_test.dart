import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/app_loading_codec.dart';
import 'package:flutterloom/core/edits/page_query.dart';
import 'package:flutterloom/core/edits/supabase_actions.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/theme/material3.dart';
import 'package:flutterloom/core/theme/scrollbar_theme.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Page query on load, loading indicator, scrollbar and Material 3.
void main() {
  group('codecs', () {
    test('page query: code and back, plain and FlutterFlow', () {
      const q = PageQuery(
        table: 'planos',
        filters: [QueryFilter('ativo', FilterOp.eq, 'true')],
        order: 'nome',
        limit: 20,
        rowsVar: 'planosRows',
      );
      expect(
        q.future,
        "Supabase.instance.client.from('planos').select().eq('ativo', true)"
        ".order('nome', ascending: true).limit(20)",
      );
      final code = pageQueryCode(q, 'Scaffold()', loading: 'const AppLoadingIndicator()');
      expect(code, contains('final planosRows = snapshot.data!;'));
      expect(code, contains('const Center(child: AppLoadingIndicator())'));
      final back = pageQueryOf(q.future, code)!;
      expect(
        (back.table, back.order, back.limit, back.rowsVar),
        ('planos', 'nome', 20, 'planosRows'),
      );
      expect(back.filters.single.column, 'ativo');

      const ff = PageQuery(
        table: 'planos',
        ffClass: 'PlanosTable',
        limit: 5,
        rowsVar: 'planosRowList',
      );
      expect(ff.future, 'PlanosTable().queryRows(queryFn: (q) => q, limit: 5)');
      final ffCode = pageQueryCode(ff, 'Scaffold()', loading: 'SizedBox()');
      expect(ffCode, contains('List<PlanosRow> planosRowList = snapshot.data!;'));
      expect(pageQueryOf(ff.future, ffCode)!.ffClass, 'PlanosTable');
      expect(pageRowsName('ordens_de_servico', ff: true), 'ordensDeServicoRowList');
    });

    test('loading indicator settings in the helper and FlutterFlow spinners', () {
      final s = loadingSettingsOf(appLoadingSource);
      expect((s.type, s.size, s.color), ('circular', 50.0, null));
      final out = setLoadingSettings(
        appLoadingSource,
        const LoadingSettings(type: 'wave', size: 40, color: 0xFF112233),
      );
      final back = loadingSettingsOf(out);
      expect((back.type, back.size, back.color), ('wave', 40.0, 0xFF112233));
      const ff = '''
child: SizedBox(
  width: 50.0,
  height: 50.0,
  child: SpinKitFoldingCube(
    color: FlutterFlowTheme.of(context).alternate,
    size: 50.0,
  ),
),''';
      expect(ffLoadingOf(ff)!.type, 'foldingCube');
      final changed = ffApplyLoading(ff, 'threeBounce', 'Colors.red', 30);
      expect(changed, contains('SpinKitThreeBounce(color: Colors.red, size: 30.0)'));
      expect(changed, contains('width: 30.0, height: 30.0'));
    });

    test('scrollbar theme: written in every ThemeData, read back, removed', () {
      const main = '''
void main() => runApp(MaterialApp(
  theme: ThemeData(brightness: Brightness.light),
  darkTheme: ThemeData(brightness: Brightness.dark),
));
''';
      const s = ScrollbarSettings(thumbColor: 0xFF5AC8D7, hoverColor: 0xFFFFFFFF, thickness: 8);
      final out = setScrollbarTheme(main, s, ff: false);
      expect('scrollbarTheme:'.allMatches(out).length, 2);
      expect(parseDartFile('main.dart', out).hasErrors, isFalse);
      final back = scrollbarSettingsOf(out)!;
      expect((back.thumbColor, back.hoverColor, back.thickness), (0xFF5AC8D7, 0xFFFFFFFF, 8.0));
      final again = setScrollbarTheme(out, s.copyWith(radius: 4), ff: false);
      expect('scrollbarTheme:'.allMatches(again).length, 2);
      expect(scrollbarSettingsOf(again)!.radius, 4);
      final none = setScrollbarTheme(again, null, ff: false);
      expect(none, isNot(contains('scrollbarTheme')));
      expect(parseDartFile('main.dart', none).hasErrors, isFalse);
    });

    test('Material 3 on and off in every ThemeData', () {
      const main = 'final a = ThemeData(brightness: Brightness.light); final b = ThemeData.dark();';
      expect(material3Of(main), isTrue);
      final off = setMaterial3In(main, false);
      expect('useMaterial3: false'.allMatches(off).length, 2);
      expect(material3Of(off), isFalse);
      expect(material3Of(setMaterial3In(off, true)), isTrue);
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

    test('page query: whole page under it, hidden in the tree, rows offered, removed', () {
      final rootType = c.read(editorProvider).current!.root!.type;
      ctrl.setPageQuery(
        const PageQuery(
          table: 'planos',
          filters: [QueryFilter('ativo', FilterOp.eq, 'true')],
          rowsVar: 'planosRows',
        ),
      );
      expect(file(), contains('FutureBuilder<List<Map<String, dynamic>>>('));
      expect(file(), contains('AppLoadingIndicator()'));
      expect(file(), contains('supabase_flutter.dart'));
      expect(parseDartFile('home_page.dart', file()).hasErrors, isFalse);
      expect(
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, appLoadingFile))],
        appLoadingSource,
      );
      final root = c.read(editorProvider).current!.root!;
      expect(isDataQuery(root), isTrue);
      expect(root.children.single.type, rootType);
      expect(ctrl.pageQuery!.filters.single.column, 'ativo');
      expect(ctrl.flowVariables().map((v) => v.code), contains('planosRows'));
      // Changing it never nests a second query.
      ctrl.setPageQuery(const PageQuery(table: 'planos', limit: 3, rowsVar: 'planosRows'));
      expect('FutureBuilder<'.allMatches(file()).length, 1);
      expect(ctrl.pageQuery!.limit, 3);
      ctrl.setPageQuery(null);
      expect(file(), isNot(contains('FutureBuilder')));
      expect(c.read(editorProvider).current!.root!.type, rootType);
      expect(parseDartFile('home_page.dart', file()).hasErrors, isFalse);
    });

    test('Flutteryx helpers are not listed as components', () {
      ctrl.loadingCodeFor(c.read(editorProvider).current!.file);
      final s = c.read(editorProvider);
      expect(s.buffers.keys.any((f) => f.endsWith('app_loading_indicator.dart')), isTrue);
      expect(s.components.map((x) => x.name), isNot(contains('AppLoadingIndicator')));
    });

    test('packages not downloaded are noticed', () {
      final root = c.read(editorProvider).root!;
      final config = File(p.join(root, '.dart_tool', 'package_config.json'));
      if (config.existsSync()) config.deleteSync();
      expect(ctrl.packagesStale, isTrue);
      config
        ..createSync(recursive: true)
        ..writeAsStringSync('{}');
      config.setLastModifiedSync(DateTime.now().add(const Duration(minutes: 1)));
      expect(ctrl.packagesStale, isFalse);
    });
  });
}
