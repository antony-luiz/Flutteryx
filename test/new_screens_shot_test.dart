@Tags(['screenshot'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/api/api_codec.dart';
import 'package:flutterloom/core/edits/api_query.dart';
import 'package:flutterloom/core/edits/responsive.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/edits/text_field_init.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/core/theme/scrollbar_theme.dart';
import 'package:flutterloom/features/ai/ai_account.dart';
import 'package:flutterloom/features/ai/ai_page.dart';
import 'package:flutterloom/features/app_settings/languages_page.dart';
import 'package:flutterloom/features/app_settings/loading_scrollbar_pages.dart';
import 'package:flutterloom/features/app_settings/permissions_page.dart';
import 'package:flutterloom/core/project/permissions.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Screens added with the error-folder fixes: loading indicator, scrollbar,
/// languages, the API key card and the text field panel.
Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      if (!File(f).existsSync()) continue;
      loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await loader.load();
  }

  final flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ??
      p.dirname(
        p.dirname(
          (await Process.run('where', [
            'flutter',
          ], runInShell: true)).stdout.toString().split('\n').first.trim(),
        ),
      );
  final mf = p.join(flutterRoot, 'bin', 'cache', 'artifacts', 'material_fonts');
  await load('Segoe UI', [
    r'C:\Windows\Fonts\segoeui.ttf',
    r'C:\Windows\Fonts\segoeuib.ttf',
    r'C:\Windows\Fonts\seguisb.ttf',
  ]);
  await load('Consolas', [r'C:\Windows\Fonts\consola.ttf']);
  await load('Cascadia Mono', [r'C:\Windows\Fonts\CascadiaMono.ttf']);
  await load('Roboto', [
    p.join(mf, 'roboto-regular.ttf'),
    p.join(mf, 'roboto-medium.ttf'),
    p.join(mf, 'roboto-bold.ttf'),
  ]);
  await load('MaterialIcons', [p.join(mf, 'materialicons-regular.otf')]);
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  final dir =
      Platform.environment['LOOM_SHOTS'] ?? p.join(Directory.current.path, 'build', 'screenshots');
  Directory(dir).createSync(recursive: true);
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(p.join(dir, '$name.png')).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  // LOOM_SHOT_LANG=en: every capture with the English interface.
  if (Platform.environment['LOOM_SHOT_LANG'] == 'en') appLanguage = AppLanguage.en;
  setUpAll(_loadFonts);

  late ProviderContainer c;
  late EditorController ctrl;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(
          Directory.systemTemp.createTempSync('loom_shot_').path,
        ),
        sdkProvider.overrideWith((ref) async => null),
        cliPathProvider.overrideWith((ref, engine) async => null),
      ],
    );
    addTearDown(c.dispose);
    ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    ctrl.openClass('HomePage');
  }

  Future<void> show(WidgetTester tester, Widget child, String name) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: Scaffold(body: child),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, key, name);
  }

  testWidgets('loading indicator and scrollbar pages', (tester) async {
    await open(tester);
    await show(tester, const LoadingIndicatorPage(), 'new_loading_indicator');
    ctrl.setScrollbar(
      const ScrollbarSettings(thumbColor: 0xFF5AC8D7, hoverColor: 0xFFFFFFFF, thickness: 6),
    );
    await show(tester, const ScrollbarSettingsPage(), 'new_scrollbar');
  });

  testWidgets('languages page', (tester) async {
    await open(tester);
    await show(tester, const LanguagesPage(), 'new_languages_off');
    ctrl.enableLanguages(['pt', 'en']);
    ctrl.makeTextsTranslatable('HomePage');
    await show(tester, const LanguagesPage(), 'new_languages');
    await tester.tap(find.text('HomePage').first);
    await tester.pump();
    final key = find.byType(RepaintBoundary).first.evaluate().first.widget.key! as GlobalKey;
    await _shot(tester, key, 'new_languages_open');
  });

  testWidgets('permissions page', (tester) async {
    await open(tester);
    final root = c.read(editorProvider).root!;
    File(p.join(root, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'))
      ..createSync(recursive: true)
      ..writeAsStringSync('<manifest>\n<application>\n</application>\n</manifest>\n');
    File(p.join(root, 'ios', 'Runner', 'Info.plist'))
      ..createSync(recursive: true)
      ..writeAsStringSync('<plist>\n<dict>\n</dict>\n</plist>\n');
    await tester.runAsync(() async {
      await ctrl.setPermission(AppPermission.camera, true);
      await ctrl.setPermissionMessage(AppPermission.camera, 'Para ler o QR code do aparelho');
    });
    await show(tester, const PermissionsPage(), 'new_permissions');
  });

  testWidgets('IA tab without any AI: API key first', (tester) async {
    await open(tester);
    await show(tester, const AiPage(), 'new_ai_api_key');
  });

  testWidgets('responsive visibility in the panel', (tester) async {
    await open(tester);
    final box = c
        .read(editorProvider)
        .currentFile!
        .classNamed('HomePage')!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'Container');
    ctrl.setResponsive(box.id, const Responsive(phone: false, tablet: false));
    final again = c
        .read(editorProvider)
        .currentFile!
        .classNamed('HomePage')!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'Container');
    ctrl.select(again.id);
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: const EditorPage(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final vis = find.text('Responsiva');
    if (vis.evaluate().isNotEmpty) {
      await tester.ensureVisible(vis.first);
      await tester.pump(const Duration(milliseconds: 300));
    }
    await _shot(tester, key, 'new_responsive');
  });

  testWidgets('API query in the panel and combine text', (tester) async {
    await open(tester);
    ctrl.saveApiCall(
      const ApiCallDef(
        name: 'osCliente',
        url: 'https://example.com/os?id=[id]',
        variables: [ApiVariable('id')],
        paths: [ApiJsonPath('modeloMarca', r'$[0].modelo_marca')],
      ),
    );
    LoomNode node(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);
    ctrl.setApiQuery(
      node('Container').id,
      const ApiQuery(call: 'OsClienteCall', args: "id: '2'", responseVar: ''),
    );
    ctrl.select(node('Container').id);
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: const EditorPage(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final f = find.byWidgetPredicate(
      (w) =>
          w is Text && (w.data ?? '').toLowerCase() == tr('Consulta (banco ou API)').toLowerCase(),
    );
    for (var i = 0; i < 20 && f.evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(1270, 700), const Offset(0, -250));
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (f.evaluate().isNotEmpty) await tester.ensureVisible(f.first);
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, key, 'new_api_query_panel');
  });

  testWidgets('text field panel and editor with languages', (tester) async {
    await open(tester);
    ctrl.enableLanguages(['pt', 'en']);
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('TextFormField')!.template);
    final field = c
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'TextFormField');
    ctrl.setTextFieldBorder(
      field.id,
      const FieldBorder(radius: 12, color: 'Color(0xFF2C2C2C)', focused: 'Color(0xFFC8D7E4)'),
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: const EditorPage(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await _shot(tester, key, 'new_text_field_panel');
    // Initial text, border and validation further down the panel.
    for (final (label, name) in [
      ('Estilo do texto', 'new_text_field_style'),
      ('Texto inicial', 'new_text_field_initial'),
      ('Borda do campo', 'new_text_field_border'),
    ]) {
      // Section headers are written in capitals.
      final f = find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').toLowerCase() == label.toLowerCase(),
      );
      // The panel builds lazily: drag it down until the section shows.
      for (var i = 0; i < 20 && f.evaluate().isEmpty; i++) {
        await tester.dragFrom(const Offset(1270, 700), const Offset(0, -250));
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (f.evaluate().isEmpty) continue;
      await tester.ensureVisible(f.first);
      await tester.pump(const Duration(milliseconds: 300));
      await _shot(tester, key, name);
    }
  });
}
