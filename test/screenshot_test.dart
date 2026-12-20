@Tags(['screenshot'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kSecondaryButton, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/strings.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart' show StepKind;
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/core/edits/data_binding.dart';
import 'package:flutterloom/core/edits/date_format.dart';
import 'package:flutterloom/core/edits/size_value.dart';
import 'package:flutterloom/features/actions/date_format_dialog.dart';
import 'package:flutterloom/features/actions/flow_editor.dart';
import 'package:flutterloom/features/editor/widgets.dart' show FieldRow, InspectorTab;
import 'package:flutterloom/features/properties/properties_panel.dart' show inspectorTabProvider;
import 'package:flutterloom/features/properties/size_field.dart';
import 'package:flutterloom/features/properties/color_picker.dart' show pickColor;
import 'package:flutterloom/features/properties/icon_picker.dart' show pickIcon;
import 'package:flutterloom/features/canvas/canvas_view.dart';
import 'package:flutterloom/core/flutter_cli/flutter_updates.dart';
import 'package:flutterloom/core/flutter_cli/flutter_versions.dart';
import 'package:flutterloom/features/editor/command_palette.dart';
import 'package:flutterloom/features/flutter_sdk/flutter_page.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/editor/dialogs.dart' show createCustomWidget;
import 'package:flutterloom/features/editor/new_page_dialog.dart';
import 'package:flutterloom/features/editor/import_project_dialog.dart';
import 'package:flutterloom/core/project/project_import.dart' show ImportKind;
import 'package:flutterloom/core/project/settings.dart';
import 'package:flutterloom/core/project/app_config.dart' show AppConfigPlan;
import 'package:flutterloom/core/project/build_options.dart';
import 'package:flutterloom/core/project/android_signing.dart';
import 'package:flutterloom/core/versions/version_store.dart';
import 'package:flutterloom/features/versions/versions_page.dart' show versionsTab;
import 'package:flutterloom/core/project/web_app.dart';
import 'package:flutterloom/core/project/web_deploy.dart';
import 'package:flutterloom/features/home/home_page.dart';
import 'package:flutterloom/features/home/loading_view.dart';
import 'package:flutterloom/features/welcome/welcome_page.dart';
import 'package:flutterloom/core/toolchain/toolchain.dart';
import 'package:flutterloom/features/toolchain/toolchain_panel.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';
import 'package:flutterloom/features/storyboard/storyboard_page.dart';
import 'package:flutterloom/features/theme/icon_packs_panel.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/settings/settings_page.dart';
import 'package:flutterloom/features/ai/ai_account.dart';
import 'package:flutterloom/features/ai/ai_controller.dart';
import 'package:flutterloom/features/ai/ai_entries.dart';
import 'package:flutterloom/features/ai/ai_page.dart';
import 'package:flutterloom/features/app_settings/permissions_page.dart';
import 'package:flutterloom/features/app_settings/publish_page.dart';
import 'package:flutterloom/features/app_settings/publish_domain.dart';
import 'package:flutterloom/core/project/permissions.dart';
import 'package:flutterloom/features/ai/ai_settings.dart';
import 'package:flutterloom/core/ai/cli_agent.dart' show AiEngine;
import 'package:flutterloom/core/debug/vm_debugger.dart';
import 'package:flutterloom/core/flutter_cli/flutter_process.dart'
    show FlutterDevice, RunState, LogLine, LogLevel;
import 'package:flutterloom/features/console/terminal_balloon.dart' show TerminalBalloon;
import 'package:flutterloom/features/debug/debug_controller.dart';
import 'package:flutterloom/features/debug/action_breakpoints.dart' show BreakpointDot;
import 'package:flutterloom/features/debug/debug_views.dart' show BreakpointsView;
import 'package:flutterloom/features/actions/actions_panel.dart' show ActionsPanel;
import 'package:flutterloom/features/editor/run_controller.dart';
import 'package:flutterloom/features/preview/preview_page.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Renders real screens to PNG (with real fonts) for visual review:
/// `flutter test test/screenshot_test.dart --tags screenshot`.
/// Output dir: env LOOM_SHOTS or `build/screenshots`.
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
  final fa = p.join(
    Platform.environment['LOCALAPPDATA'] ?? '',
    'Pub',
    'Cache',
    'hosted',
    'pub.dev',
    'font_awesome_flutter-11.0.0',
    'lib',
    'fonts',
  );
  await load('packages/font_awesome_flutter/FontAwesomeBrands', [
    p.join(fa, 'Font-Awesome-7-Brands-Regular-400.otf'),
  ]);
  // The app's icon set (LoomIcons).
  await load('packages/flutter_tabler_icons/tabler-icons', [
    p.join(
      fa,
      '..',
      '..',
      '..',
      'flutter_tabler_icons-1.43.0',
      'assets',
      'fonts',
      'tabler-icons.ttf',
    ),
  ]);
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  final dir =
      Platform.environment['LOOM_SHOTS'] ?? p.join(Directory.current.path, 'build', 'screenshots');
  Directory(dir).createSync(recursive: true);
  // Let the editor's tab/state animations (LoomMotion) end, so the capture
  // shows where they land and not their first frame.
  await tester.pump(LoomMotion.tab);
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(p.join(dir, '$name.png')).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// LOOM_SHOT_SDK=1: screens as with a Flutter SDK installed (no "SDK não
/// encontrado" banner), e.g. for the website.
final FlutterSdk? _shotSdk = Platform.environment['LOOM_SHOT_SDK'] == null
    ? null
    : const FlutterSdk(r'C:\src\flutter', version: '3.47.1');

/// The site kit's Flutter: the recommended version, installed.
const _kitSdk = FlutterSdk(r'C:\src\flutter', version: recommendedFlutterVersion);

/// The IA tab with a task in progress (fixed state, no network).
class _ShotAi extends AiController {
  @override
  AiChatState build() {
    // The example conversation in the interface's language.
    final en = appLanguage == AppLanguage.en;
    final button = en ? 'Sign in' : 'Entrar';
    return AiChatState(
      status: AiStatus.waiting,
      statusText: tr('Esperando sua aprovação'),
      entries: [
        AiUserEntry(
          en
              ? 'Add a "Sign in" button below the password field'
              : 'Crie um botão "Entrar" abaixo do campo de senha',
        ),
        AiReplyEntry(
          en
              ? 'Should the button also stay disabled while the password is empty?'
              : 'Também deixe o botão desabilitado enquanto a senha estiver vazia?',
        ),
        AiUserEntry(en ? 'Yes' : 'Sim'),
        const AiStepEntry('search', 'TextField'),
        const AiStepEntry('read_file', 'lib/pages/login_page.dart'),
        AiReplyEntry(
          en
              ? "I'll add a `FilledButton` right below the field."
              : 'Vou adicionar um `FilledButton` logo abaixo do campo.',
        ),
        AiEditEntry(
          'e1',
          'lib/pages/login_page.dart',
          '          TextField(obscureText: true),\n        ],\n      ),',
          '          TextField(obscureText: true),\n          const SizedBox(height: 16),\n'
              "          FilledButton(onPressed: _enter, child: const Text('$button')),\n"
              '        ],\n      ),',
        ),
      ],
    );
  }
}

void main() {
  // LOOM_SHOT_LANG=en: every capture with the English interface.
  if (Platform.environment['LOOM_SHOT_LANG'] == 'en') appLanguage = AppLanguage.en;
  // Configurações do app › Permissões with custom ones, and the dialog.
  testWidgets('custom permissions', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '<manifest>\n    <uses-permission android:name="android.permission.VIBRATE"/>\n'
        '    <application/>\n</manifest>\n',
      );
    File(p.join(project.path, 'ios', 'Runner', 'Info.plist'))
      ..createSync(recursive: true)
      ..writeAsStringSync('<plist>\n<dict>\n</dict>\n</plist>\n');
    final appData = Directory.systemTemp.createTempSync('loom_perm_shot_');
    final key = GlobalKey();
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    await tester.runAsync(
      () => ctrl.setCustomPermission(
        null,
        const CustomPermission(
          name: 'Contador de passos',
          type: 'sensors',
          android: ['BODY_SENSORS'],
          ios: ['NSMotionUsageDescription'],
        ),
        message: 'Usamos o movimento para contar seus passos.',
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    for (final dark in [false, true]) {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildLoomTheme(dark: dark),
              home: const Scaffold(body: PermissionsPage()),
            ),
          ),
        ),
      );
      await settle();
      await _shot(tester, key, dark ? 'permissions_dark' : 'permissions_light');
    }
    await tester.tap(find.byIcon(TablerIcons.pencil).first);
    await settle();
    await _shot(tester, key, 'permissions_edit');
    await tester.enterText(find.byKey(const ValueKey('perm-android')), 'CAMERA');
    await tester.tap(find.text(tr('Salvar')));
    await settle();
    await _shot(tester, key, 'permissions_error');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => ctrl.closeProject());
  });

  // Configurações do app › Publicar › Domínio: before publishing, then with
  // a working domain and one waiting for the DNS.
  testWidgets('publish domain', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 1150);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    Directory(p.join(project.path, 'web')).createSync();
    final appData = Directory.systemTemp.createTempSync('loom_domain_shot_');
    final names = ['www.minhaloja.com.br'];
    Future<DeployResponse> send(String m, Uri u, Map<String, String> h, List<int>? b) async {
      if (m == 'POST' && u.path.endsWith('/domains')) {
        names.add('${(jsonDecode(utf8.decode(b!)) as Map)['name']}');
      }
      if (u.path.endsWith('/config')) {
        final waiting = !u.path.contains('www.');
        return DeployResponse(
          200,
          jsonEncode({
            'misconfigured': waiting,
            'recommendedIPv4': [
              {
                'rank': 1,
                'value': ['216.198.79.1'],
              },
            ],
          }),
        );
      }
      return DeployResponse(
        200,
        jsonEncode({
          'domains': [
            for (final n in names)
              {
                'name': n,
                'apexName': 'minhaloja.com.br',
                'verified': n.startsWith('www.'),
                'verification': [
                  {
                    'type': 'TXT',
                    'domain': '_vercel.minhaloja.com.br',
                    'value': 'vc-domain-verify=minhaloja.com.br,3f9a1c7e5b',
                    'reason': 'pending',
                  },
                ],
              },
          ],
        }),
      );
    }

    final key = GlobalKey();
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
        deploySendProvider.overrideWithValue(send),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    Future<void> show({required bool dark}) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildLoomTheme(dark: dark),
              home: const Scaffold(body: PublishPage()),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await show(dark: true);
    await _shot(tester, key, 'publish_domain_before');
    deployKeyStore(appData.path, DeployHost.vercel).write('token');
    DeployConfig(
      host: DeployHost.vercel,
      site: 'minha-loja',
      url: 'https://minha-loja.vercel.app',
      at: DateTime(2026, 12, 12),
    ).write(project.path);
    await show(dark: true);
    expect(find.text('www.minhaloja.com.br'), findsWidgets);
    // A wrong one is refused before asking the host.
    await tester.enterText(find.byKey(const ValueKey('domain-field')), 'minhaloja');
    await tester.tap(find.text(tr('Adicionar domínio')));
    await tester.pump();
    expect(names, hasLength(1));
    await _shot(tester, key, 'publish_domain_error');
    await tester.enterText(
      find.byKey(const ValueKey('domain-field')),
      'https://MinhaLoja.com.br/inicio',
    );
    await tester.tap(find.text(tr('Adicionar domínio')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(names.last, 'minhaloja.com.br');
    expect(find.text('216.198.79.1'), findsOneWidget);
    await _shot(tester, key, 'publish_domain_dark');
    await show(dark: false);
    await _shot(tester, key, 'publish_domain_light');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => ctrl.closeProject());
  });

  testWidgets('ai tab', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final appData = Directory.systemTemp.createTempSync('loom_ai_shot_');
    final key = GlobalKey();
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => _shotSdk),
        aiProvider.overrideWith(_ShotAi.new),
        // Claude Code installed but signed out; Codex and Gemini CLI missing.
        cliPathProvider.overrideWith(
          (ref, engine) async => engine == AiEngine.claudeCode ? r'C:\claude\claude.exe' : null,
        ),
        cliLoginProvider.overrideWith((ref, engine) async => false),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    c.read(editorProvider.notifier).setView(EditorView.ai);
    // OpenRouter picked by hand (the default would be the installed Claude Code).
    c.read(settingsProvider.notifier).update((s) => s.copyWith(aiEngine: 'openrouter'));
    for (final dark in [true, false]) {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildLoomTheme(dark: dark),
              home: const EditorPage(),
            ),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await _shot(tester, key, dark ? 'ai_tab_dark' : 'ai_tab_light');
    }
    c
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            aiEngine: 'claude',
            aiCliModels: {'claude': 'opus'},
            aiCliEfforts: {'claude': 'high'},
          ),
        );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await _shot(tester, key, 'ai_tab_claude_login');
    // `@`: the selected widget first; picked, it is in the text.
    final editor = c.read(editorProvider.notifier);
    editor.openClass('HomePage');
    editor.select('HomePage/body');
    editor.setView(EditorView.ai);
    await tester.pump(const Duration(milliseconds: 200));
    final input = tester.widget<TextField>(
      find.descendant(of: find.byType(AiPage), matching: find.byType(TextField)).last,
    );
    input.controller!.value = const TextEditingValue(
      text: '@',
      selection: TextSelection.collapsed(offset: 1),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await _shot(tester, key, 'ai_tab_mentions');
    await tester.tap(find.textContaining('widget selecionado · '));
    await tester.pump(const Duration(milliseconds: 200));
    await _shot(tester, key, 'ai_tab_widget_mention');
    c.read(settingsProvider.notifier).update((s) => s.copyWith(aiEngine: ''));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: const Scaffold(
              body: Center(child: SizedBox(width: 760, child: AiSettingsBody())),
            ),
          ),
        ),
      ),
    );
    // Let the theme animation (light → dark) finish.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await _shot(tester, key, 'ai_settings');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => c.read(editorProvider.notifier).closeProject());
  });

  testWidgets('welcome screens and Settings › About', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ProviderContainer make() {
      final appData = Directory.systemTemp.createTempSync('loom_welcome_');
      return ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(appData.path),
          sdkProvider.overrideWith(
            (ref) async => const FlutterSdk(r'C:\src\flutter', version: '3.47.0'),
          ),
        ],
      );
    }

    final key = GlobalKey();
    Widget app(ProviderContainer c, Widget home) => UncontrolledProviderScope(
      container: c,
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
          home: home,
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    final c = make();
    addTearDown(c.dispose);
    await tester.pumpWidget(app(c, const WelcomePage()));
    await settle();
    await _shot(tester, key, 'welcome_1');
    for (final (button, name) in const [
      ('Começar', 'welcome_2'),
      // The projects folder comes chosen, so there is no "Pular" here.
      ('Continuar', 'welcome_3'),
    ]) {
      await tester.tap(find.text(tr(button)));
      await settle();
      await _shot(tester, key, name);
    }

    // The last step finishes the welcome.
    expect(find.text(tr('Concluir')), findsOneWidget);

    settingsTabRequest.value = 'about';
    await tester.pumpWidget(app(c, const Scaffold(body: SettingsPage())));
    await settle();
    expect(find.text(trf('Criado por {0}', ['Antony Luiz'])), findsOneWidget);
    expect(find.text('antonyluiz.dev'), findsOneWidget);
    await _shot(tester, key, 'settings_about');
  });

  testWidgets('toolchain step', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    for (final (name, installed) in const [('toolchain_missing', false), ('toolchain_ok', true)]) {
      final appData = Directory.systemTemp.createTempSync('loom_tc_');
      final c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(appData.path),
          sdkProvider.overrideWith(
            (ref) async =>
                installed ? const FlutterSdk(r'C:\src\flutter', version: '3.47.1') : null,
          ),
          toolDetectorProvider.overrideWithValue(
            () => {
              ToolId.git: ToolStatus(
                ToolId.git,
                installed: installed,
                detail: r'C:\Program Files\Git\cmd\git.exe',
              ),
              ToolId.windows: ToolStatus(
                ToolId.windows,
                installed: installed,
                detail: 'Visual Studio Build Tools 2022',
              ),
              ToolId.web: const ToolStatus(ToolId.web, installed: true, detail: 'Microsoft Edge'),
              ToolId.android: ToolStatus(
                ToolId.android,
                installed: installed,
                detail: r'C:\Users\voce\AppData\Local\Android\Sdk',
              ),
            },
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildLoomTheme(dark: true),
              home: const WelcomePage(),
            ),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.tap(find.text(tr('Começar')));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await _shot(tester, key, name);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    }
  });

  testWidgets('screenshots', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final appData = Directory.systemTemp.createTempSync('loom_shot_');
    final fixtures = p.join(Directory.current.path, 'test', 'fixtures');
    final container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => _shotSdk),
        flutterUpdateProvider.overrideWith((ref) async => _shotFlutterUpdate),
        flutterStableReleasesProvider.overrideWith(
          (ref) async => const [
            FlutterReleaseInfo(version: '3.47.9', channel: 'stable'),
            FlutterReleaseInfo(version: '3.47.1', channel: 'stable'),
            FlutterReleaseInfo(version: '3.44.2', channel: 'stable'),
          ],
        ),
        toolDetectorProvider.overrideWithValue(
          () => {
            ToolId.git: const ToolStatus(
              ToolId.git,
              installed: true,
              detail: r'C:\Program Files\Git\cmd\git.exe',
            ),
            ToolId.windows: const ToolStatus(
              ToolId.windows,
              installed: true,
              detail: 'Visual Studio Build Tools 2022',
            ),
            ToolId.web: const ToolStatus(ToolId.web, installed: true, detail: 'Microsoft Edge'),
            ToolId.android: const ToolStatus(ToolId.android, installed: false),
          },
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(settingsProvider.notifier).update((s) => s.copyWith(projectsRoot: fixtures));
    final key = GlobalKey();

    Widget app(Widget home) => UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
          home: home,
        ),
      ),
    );

    // Home
    await tester.pumpWidget(app(const HomePage()));
    for (var i = 0; i < 20 && !container.read(projectsProvider).hasValue; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pump();
    await _shot(tester, key, 'home');
    // The mouse over a project card.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text(tr('nav_app')).first));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'home_hover');
    await mouse.moveTo(const Offset(5, 5));
    await mouse.removePointer();
    await tester.pumpAndSettle();
    // Right click on a project › Ocultar: it moves to "Pastas ocultas".
    await tester.tap(find.text(tr('nav_app')).first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'home_project_menu');
    await tester.tap(find.text(tr('Ocultar do Flutteryx')));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).hiddenProjects, hasLength(1));
    await tester.ensureVisible(find.text(tr('Mostrar')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'home_hidden');
    await tester.tap(find.text(tr('Mostrar')));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).hiddenProjects, isEmpty);
    // The projects as a list, then back to the grid.
    await tester.tap(find.text(tr('Lista')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'home_list');
    await tester.tap(find.text(tr('Grade')));
    await tester.pumpAndSettle();
    // Novo projeto, with its templates.
    await tester.tap(find.text(S.newProject).first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'home_new_project');
    await tester.tap(find.text(S.cancel));
    await tester.pumpAndSettle();
    // Flutter tab of the start screen.
    await tester.tap(find.byTooltip('Flutter').first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'home_flutter');
    await tester.tap(find.byIcon(TablerIcons.settings).first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'home_settings');
    await tester.tap(find.byTooltip(tr('Projetos')).first);
    await tester.pumpAndSettle();

    // Editor on each fixture
    for (final (app_, select) in [
      ('nav_app', 'HomePage/body/child/children.2'),
      ('messy_app', 'DashboardPage/body/child/children.0/helper'),
      ('counter_app', 'MyHomePage/body/child/children.1'),
    ]) {
      final dir = copyFixture(app_);
      await tester.pumpWidget(app(const EditorPage()));
      await tester.runAsync(() => container.read(editorProvider.notifier).openProject(dir.path));
      await tester.pump(const Duration(milliseconds: 300));
      container.read(editorProvider.notifier).select(select);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      await _shot(tester, key, 'editor_$app_');
      if (app_ == 'nav_app') {
        // The widget picker of the + (the notification badge is no longer offered).
        await tester.tap(find.byTooltip(tr('Adicionar')).first);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pump();
        await _shot(tester, key, 'editor_add');
      }
      await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
      await tester.pumpWidget(const SizedBox());
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('screenshot: project loading', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
          home: const ProjectLoadingView(
            root: r'C:\FF_Projetos\devicedoc',
            text: 'Analisando páginas e componentes (212 de 480)',
            fraction: 0.48,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/branding/flutteryx_icon_256.png'),
        key.currentContext!,
      ),
    );
    await tester.pump();
    await _shot(tester, key, 'project_loading');
  });

  testWidgets('screenshot: periodic flow', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final flow = parseFlow(
      parseExpression("""(_) async {
        _model.instantTimer = InstantTimer.periodic(
          duration: Duration(milliseconds: 3000),
          callback: (timer) async {
            if (FFAppState().statosCONEXAO == 3) {
              return;
            }
            _model.buscar = await actions.detectarModoDispositivo();
            FFAppState().conexao = 1;
            FFAppState().statosCONEXAO = 1;
            FFAppState().update(() {});
          },
          startImmediately: true,
        );
      }""")!
          as ExprFunction,
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showFlowEditor(
                      context,
                      subtitle: 'dispositivoTELA4',
                      entries: [
                        FlowEntry(label: 'Ao carregar o componente', flow: flow, onSave: (_) {}),
                      ],
                    ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(tr('abrir')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Ação periódica')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_periodic');
    await tester.tap(find.textContaining(tr('conexao = 1')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_appstate');
    await tester.tap(find.text(tr('detectarModoDispositivo')).first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_output');
  });

  testWidgets('screenshot: sound and motor vibration blocks', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final flow = parseFlow(
      parseExpression("""() async {
        AppSound.play('assets/sounds/acerto.mp3', volume: 0.5);
        AppVibration.heavy();
        AppSound.playLoop('assets/sounds/musica.mp3');
      }""")!
          as ExprFunction,
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showFlowEditor(
                      context,
                      subtitle: 'BotaoJogar',
                      entries: [FlowEntry(label: 'Ao tocar', flow: flow, onSave: (_) {})],
                    ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Tocar som')).first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_sound');
    await tester.tap(find.text(tr('Vibração')).first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_vibrate');
  });

  testWidgets('screenshot: parallel actions', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final flow = parseFlow(
      parseExpression("""() async {
        await Future.wait([
          Future(() async {
            if (_model.buscar == 1) {
              FFAppState().conexao = 1;
              return;
            } else {
              return;
            }
          }),
          Future(() async {
            _model.buscar = await actions.detectarModoDispositivo();
          }),
          Future(() async {
            Navigator.pop(context);
          }),
        ]);
        FFAppState().update(() {});
      }""")!
          as ExprFunction,
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showFlowEditor(
                      context,
                      subtitle: 'dispositivoTELA4',
                      entries: [
                        FlowEntry(label: 'Ao carregar o componente', flow: flow, onSave: (_) {}),
                      ],
                    ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(tr('abrir')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Ações em paralelo')).first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_parallel');
  });

  testWidgets('screenshot: list output item at index', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final flow = parseFlow(
      parseExpression('''() async {
        _model.usuarios = await UsuariosTable().queryRows(queryFn: (q) => q);
        FFAppState().USOcompleto = true;
      }''')!
          as ExprFunction,
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showFlowEditor(
                      context,
                      subtitle: 'HOMEV2',
                      entries: [FlowEntry(label: 'Ao carregar', flow: flow, onSave: (_) {})],
                    ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(tr('abrir')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(tr('USOcompleto')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('true')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('usuarios')).last);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_list_access');
    await tester.tap(find.text(tr('Cancelar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Inserir bloco')).last);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_add_menu');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<StepKind>));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_kind_menu');
  });

  testWidgets('screenshot: animation played by an action', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final pub = File(p.join(project.path, 'pubspec.yaml'));
    pub.writeAsStringSync(
      pub.readAsStringSync().replaceFirst(
        RegExp(r'dependencies:\r?\n'),
        'dependencies:\n  flutter_animate: ^4.5.2\n',
      ),
    );
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_aan_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    ctrl.openClass('HomePage');
    const box = 'HomePage/body/child/children.2'; // Container
    const anim = 'containerOnPageLoadAnimation';
    await tester.runAsync(() => ctrl.addAnimation(box, 'shake'));
    ctrl.setAnimationTrigger(box, anim, action: true);
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: const EditorPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ctrl.select(box);
    await tester.pumpAndSettle();
    final when = find.text(tr('Quando tocar'));
    await tester.ensureVisible(when);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'animation_on_action');

    // The "Animar widget" block lists the page's "Por ação" animations.
    final flow = parseFlow(
      parseExpression("""() async {
        await animationsMap['$anim']!.controller.forward(from: 0.0);
        animationsMap['$anim']!.controller.stop();
      }""")!
          as ExprFunction,
    );
    showFlowEditor(
      tester.element(find.byType(EditorPage)),
      subtitle: 'Botao',
      entries: [FlowEntry(label: 'Ao tocar', flow: flow, onSave: (_) {})],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Animar widget')).first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_animate');
    await tester.runAsync(() => ctrl.closeProject());
  });

  testWidgets('screenshot: color picker and dark theme', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_cpk_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    ctrl.setDarkModeEnabled(true);
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => pickColor(context, initial: const Color(0xFF2196F3)),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(tr('abrir')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'color_picker');
    await tester.runAsync(() => ctrl.closeProject());
  });

  testWidgets('screenshot: sizes in % and a date as text', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_pct_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    ctrl.openClass('HomePage');
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 300,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FieldRow(
                          label: 'Largura',
                          child: SizeField(
                            axis: 'width',
                            value: readSizeValue(
                              'MediaQuery.sizeOf(context).width * 0.7',
                              'width',
                            )!,
                            onSet: (_, {typing = false}) {},
                          ),
                        ),
                        FieldRow(
                          label: 'Altura',
                          child: SizeField(
                            axis: 'height',
                            value: readSizeValue('double.infinity', 'height')!,
                            onSet: (_, {typing = false}) {},
                          ),
                        ),
                        const SizedBox(height: 12),
                        ValuePickerField(
                          value: 'DateTime.now().add(const Duration(days: 7))',
                          type: 'DateTime?',
                          onChanged: (_) {},
                        ),
                        const SizedBox(height: 8),
                        ConditionBuilder(
                          identity: 1,
                          value: "'07' == DateFormat('dd').format(DateTime.now())",
                          onChanged: (_) {},
                        ),
                        TextButton(
                          onPressed: () => showDateFormatDialog(
                            context,
                            date: 'DateTime.now()',
                            dateLabel: 'Data e hora atual',
                            nullable: false,
                            ff: true,
                            initial: const DateFormatValue('DateTime.now()', 'dd', fallback: '-'),
                          ),
                          child: const Text('abrir'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, key, 'size_percent_condition_date');
    await tester.tap(find.textContaining(tr('Data e hora atual')).first);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'value_picker_dialog');
    await tester.tap(find.text(tr('Cancelar')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(appLanguage == AppLanguage.en ? '+ 7 day' : '+ 7 dia'));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'date_value_picker');
    await tester.tap(find.text(tr('Cancelar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('abrir')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'date_format_dialog');
    await tester.runAsync(() => ctrl.closeProject());
  });

  testWidgets('screenshot: FF style and color, table, calendar, page state', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'lib/flutter_flow/flutter_flow_theme.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
import 'package:flutter/material.dart';
abstract class FlutterFlowTheme {
  late Color primary;
  late Color primaryText;
}
class LightModeTheme extends FlutterFlowTheme {
  late Color primary = const Color(0xFFEE8B60);
  late Color primaryText = const Color(0xFFE0E3E7);
}
''');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_ffs_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    ctrl.openClass('HomePage');
    LoomNode find_(String type) => c
        .read(editorProvider)
        .currentFile!
        .classNamed('HomePage')!
        .root!
        .descendants
        .firstWhere((n) => n.type == type);
    ctrl.setProp(
      find_('Text').id,
      'style',
      'FlutterFlowTheme.of(context).headlineSmall.override(fontSize: 17.0, '
          'color: FlutterFlowTheme.of(context).primary, fontWeight: FontWeight.bold)',
    );
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('AppDataTable')!.template);
    ctrl.bindTable(find_('AppDataTable').id, const ListFromTable('clientes'));
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('AppCalendar')!.template);
    ctrl.addLocalStateVar('List<String>', 'diagnostico');
    ctrl.addLocalStateVar('String', 'filtro', initial: "'Todas'");
    // Room for the table and the calendar on the page.
    c.read(canvasProvider.notifier).setCustomSize(const Size(900, 1400));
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
    Future<void> settle() async {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }

    ctrl.select(find_('Text').id);
    await settle();
    await _shot(tester, key, 'ff_text_style');
    ctrl.select(find_('AppDataTable').id);
    await settle();
    await _shot(tester, key, 'app_data_table');
    ctrl.select(find_('AppCalendar').id);
    await settle();
    await _shot(tester, key, 'app_calendar');
    ctrl.select('HomePage');
    await settle();
    await _shot(tester, key, 'page_state');
    ctrl.select(find_('Column').id);
    await settle();
    await _shot(tester, key, 'column_scroll');
    // Tema, Assets and Dependências live inside Configurações do app.
    for (final v in [EditorView.theme, EditorView.dependencies, EditorView.supabase]) {
      ctrl.setView(v);
      await settle();
      expect(c.read(editorProvider).view, EditorView.appSettings);
      await _shot(tester, key, 'app_settings_${v.name}');
    }
    ctrl.setView(EditorView.settings);
    await settle();
    await _shot(tester, key, 'settings_tabs');
    ctrl.setView(EditorView.build);
    ctrl.select(find_('AppCalendar').id);
    await settle();
    await _shot(tester, key, 'calendar_state');
    await tester.runAsync(() => ctrl.closeProject());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('screenshot: Editar código opens the Código tab', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_cpp_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    ctrl.openClass('HomePage');
    ctrl.select('HomePage/body/child/children.2');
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
    Future<void> settle() async {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }

    await settle();
    await tester.tap(find.byTooltip(S.editCode));
    await settle();
    await settle();
    expect(c.read(editorProvider).view, EditorView.code);
    await _shot(tester, key, 'edit_code_tab');
    // The revealed line's highlight goes away after 1.2s.
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() => ctrl.closeProject());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('screenshot: navigate with page parameters', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('counter_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_nav_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    final flow = parseFlow(
      parseExpression(
            '() { Navigator.push(context, MaterialPageRoute(builder: (_) => const MyHomePage())); }',
          )!
          as ExprFunction,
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
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showFlowEditor(
                      context,
                      subtitle: 'Text',
                      entries: [FlowEntry(label: tr('Ao clicar'), flow: flow, onSave: (_) {})],
                    ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(tr('abrir')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Navegar para')).last);
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_navigate_params');
    await tester.runAsync(() => c.read(editorProvider.notifier).closeProject());
  });

  testWidgets('screenshot: import from another project', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('messy_app');
    final other = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_imp_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    c
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            recent: [
              RecentProject(other.path, 'nav_app', DateTime(2026)),
              RecentProject(project.path, 'messy_app', DateTime(2026)),
            ],
          ),
        );
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => showNewPageDialog(context, ref, page: true),
                        child: const Text('abrir'),
                      ),
                      TextButton(
                        onPressed: () => createCustomWidget(context, ref),
                        child: const Text('widget'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('widget'));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_0_custom_widget');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_0_new_page');
    // "Nova página" hands over to the import dialog.
    await tester.tap(find.text(S.importFromProject));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_1_projects');
    await tester.tap(find.text('nav_app'));
    // Reading the project runs in an isolate.
    for (var i = 0; i < 40 && find.text('HomePage').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_2_items');
    await tester.tap(find.text('HomePage'));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_3_confirm');
    await tester.tap(find.text('SettingsPage'));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_4_left_out');
    await tester.tap(find.text(tr('Criar e adicionar')));
    for (var i = 0; i < 40 && find.text(tr('Criar e adicionar')).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(c.read(editorProvider).classes.keys, containsAll(['HomePage', 'DetailsPage']));
    expect(c.read(editorProvider).classes.keys, isNot(contains('SettingsPage')));
    await tester.runAsync(() => ctrl.closeProject());
  });

  testWidgets('screenshot: link preview (Web) and obfuscation (Build)', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final root = copyFixture('nav_app').path;
    final web = Directory(p.join(root, 'web'))..createSync();
    File(p.join(web.path, 'index.html')).writeAsStringSync(
      '<html>\n<head>\n  <title>nav</title>\n'
      '  <link rel="manifest" href="manifest.json">\n</head>\n<body></body>\n</html>\n',
    );
    File(p.join(web.path, 'manifest.json')).writeAsStringSync(
      '{"name": "Nav App", "short_name": "nav", "start_url": ".", "display": "standalone",'
      ' "background_color": "#0175C2", "theme_color": "#0175C2", "description": "Agenda"}',
    );
    // A link preview already saved, and a publication on record.
    File(p.join('assets', 'branding', 'flutteryx_badge_128.png'))
        .copySync(p.join(web.path, 'og-image.png'));
    final cfg = WebAppConfig.read((rel) {
      final f = File(p.join(root, rel));
      return f.existsSync() ? f.readAsStringSync() : null;
    })!.copyWith(shareImage: 'og-image.png', siteUrl: 'https://nav-app.netlify.app');
    final plan = AppConfigPlan((rel) {
      final f = File(p.join(root, rel));
      return f.existsSync() ? f.readAsStringSync() : null;
    });
    cfg.write(plan);
    for (final e in plan.changes.entries) {
      File(p.join(root, e.key)).writeAsStringSync(e.value);
    }
    const DeployConfig(url: 'https://nav-app.netlify.app').write(root);
    const BuildOptions(obfuscate: true).write(root);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_web_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: const EditorPage(),
          ),
        ),
      ),
    );
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(root));
    ctrl.setView(EditorView.appSettings);
    appSettingsSectionRequest.value = 'web';
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('web-site-url')));
    await tester.pumpAndSettle();
    // The picture is read from disk outside the fake clock.
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump();
    }
    await _shot(tester, key, 'web_link_preview');
    appSettingsSectionRequest.value = 'build';
    await tester.pumpAndSettle();
    await _shot(tester, key, 'build_obfuscate');
    expect(find.text(tr('Ofuscar o código no build de produção')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });

  testWidgets('screenshot: Versões › Git e GitHub and Build › Assinatura Android', (tester) async {
    if (await tester.runAsync(() => runGit(['--version'])) == null) return;
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final root = copyFixture('nav_app').path;
    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write('android/app/build.gradle.kts', """
plugins {
    id("com.android.application")
}

android {
    namespace = "com.example.nav"
    defaultConfig {
        applicationId = "com.example.nav"
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}
""");
    final gh = GitHubSync(root);
    await tester.runAsync(() async {
      await gh.init();
      await gh.setIdentity('Ana', 'ana@exemplo.dev');
      await gh.commit('Primeira versão do app');
      await gh.createBranch('tela-de-perfil');
      write('lib/pages/settings_page.dart', '// perfil\n');
      await gh.commit('Tela de perfil');
      await gh.switchTo('main');
      write(
        'lib/pages/home_page.dart',
        File(p.join(root, 'lib/pages/home_page.dart'))
            .readAsStringSync()
            .replaceFirst('Home', 'Início'),
      );
      write('lib/pages/profile_page.dart', '// novo\n');
    });
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_git_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: const EditorPage(),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// Git runs real processes: pump until [f] shows up.
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await settle();
    }

    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(root));
    versionsTab.value = 1;
    ctrl.setView(EditorView.versions);
    await waitFor(find.textContaining('home_page.dart', findRichText: true));
    await tester.tap(find.textContaining('home_page.dart', findRichText: true));
    await waitFor(find.textContaining('Início'));
    expect(find.text(tr('Commit e enviar')), findsNothing); // no GitHub yet
    expect(find.textContaining('profile_page.dart', findRichText: true), findsOneWidget);
    await _shot(tester, key, 'versions_git_changes');

    // A merge with a conflict: the card to pick a side per file.
    await tester.runAsync(() async {
      write('lib/pages/settings_page.dart', '// no main\n');
      await gh.commit('Ajustes no main', paths: ['lib/pages/settings_page.dart']);
      try {
        await gh.mergeBranch('tela-de-perfil');
      } on GitConflictException {
        // expected
      }
    });
    versionsTab.value = 0;
    await tester.pump();
    versionsTab.value = 1;
    await waitFor(find.text(tr('Manter o meu')));
    await tester.tap(find.textContaining('settings_page.dart', findRichText: true).first);
    await waitFor(find.textContaining('<<<<<<<'));
    expect(find.text(tr('Manter o meu')), findsOneWidget);
    await _shot(tester, key, 'versions_git_conflict');
    await tester.runAsync(gh.abortMerge);

    // On GitHub with nothing to send: Enviar and Receber are off, GitHub is
    // checked on open and the right side shows the last commit.
    final remote = p.join(Directory.systemTemp.createTempSync('loom_remote_').path, 'r.git');
    await tester.runAsync(() async {
      await runGit(['init', '--bare', '-b', 'main', remote]);
      await gh.connect(remote);
      await gh.commitAndPush('Tela inicial em português');
    });
    versionsTab.value = 0;
    await tester.pump();
    versionsTab.value = 1;
    await waitFor(find.textContaining(tr('Igual ao GitHub')));
    expect(find.textContaining(tr('conferido às {0}').split(' {0}').first), findsOneWidget);
    // Nothing to send: no Enviar at all.
    expect(find.textContaining(tr('Enviar')), findsNothing);
    expect(find.textContaining(RegExp(tr('Último commit'), caseSensitive: false)), findsWidgets);
    await _shot(tester, key, 'versions_git_synced');

    // A change: one main action below ("Commit e enviar", "Só commit"),
    // and no Enviar on top while no commit waits.
    write('lib/pages/profile_page.dart', '// perfil\n');
    versionsTab.value = 0;
    await tester.pump();
    versionsTab.value = 1;
    await waitFor(find.text(tr('Commit e enviar')));
    expect(find.text(tr('Só commit')), findsOneWidget);
    expect(find.text(tr('Enviar')), findsNothing);
    await _shot(tester, key, 'versions_git_change');

    // "Só commit": the commit waits, and Enviar shows up on top with the count.
    await tester.tap(find.text(tr('Só commit')));
    await waitFor(find.text(trf('Enviar {0} commit(s)', [1])));
    expect(find.text(tr('Commit e enviar')), findsNothing);
    await _shot(tester, key, 'versions_git_to_push');

    // Build › Assinatura Android: first with the debug key, then signed.
    ctrl.setView(EditorView.appSettings);
    appSettingsSectionRequest.value = 'build';
    await settle();
    expect(find.text(tr('Criar minha chave')), findsOneWidget);
    await _shot(tester, key, 'build_signing_debug');
    await tester.tap(find.text(tr('Criar minha chave')));
    await settle();
    await _shot(tester, key, 'build_signing_create_dialog');
    await tester.tap(find.text(tr('Cancelar')).last);
    await settle();
    final tool = Keytool.find();
    if (tool != null) {
      final jks = p.join(Directory.systemTemp.createTempSync('loom_key_').path, 'nav-upload.jks');
      await tester.runAsync(
        () => tool.create(path: jks, alias: 'upload', password: 'segredo1', name: 'Ana'),
      );
      AndroidSigning(
        storeFile: jks,
        storePassword: 'segredo1',
        keyAlias: 'upload',
        keyPassword: 'segredo1',
      ).write(root);
      AndroidSigning.wireProject(root);
      appSettingsSectionRequest.value = 'details';
      await settle();
      appSettingsSectionRequest.value = 'build';
      await waitFor(find.textContaining(RegExp(r'^([0-9A-F]{2}:){19}')));
      expect(find.text(tr('O build de produção sai assinado com a sua chave.')), findsOneWidget);
      await _shot(tester, key, 'build_signing_ready');
    }
    versionsTab.value = 0;
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
    // The time limits of the git and keytool commands.
    await tester.pump(const Duration(minutes: 6));
  });

  testWidgets('screenshot: import with App State, package and image', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The other project: a page that reads the App State, uses intl, shows
    // an image and a component.
    final other = Directory.systemTemp.createTempSync('loom_imp_src_');
    void write(String rel, String text) => File(p.join(other.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write('pubspec.yaml', '''
name: source_app
environment:
  sdk: ^3.8.0
dependencies:
  flutter:
    sdk: flutter
  intl: ^0.19.0
''');
    write('lib/main.dart', "import 'package:flutter/material.dart';\nvoid main() {}\n");
    write('lib/app_state.dart', '''
import 'package:flutter/foundation.dart';

class AppState extends ChangeNotifier {
  static final AppState _i = AppState._();
  factory AppState() => _i;
  AppState._();

  int _counter = 3;
  int get counter => _counter;
  set counter(int v) => _counter = v;
}
''');
    write('lib/components/profile_card.dart', '''
import 'package:flutter/material.dart';

class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Card(child: Text(title));
}
''');
    write('lib/pages/home_page.dart', '''
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_state.dart';
import '../components/profile_card.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Image.asset('assets/images/logo.png'),
          ProfileCard(title: '\${AppState().counter}'),
          Text(DateFormat.y().format(DateTime.now())),
        ],
      ),
    );
  }
}
''');
    File(p.join('assets', 'branding', 'flutteryx_badge_128.png')).copySync(
      (File(
        p.join(other.path, 'assets', 'images', 'logo.png'),
      )..parent.createSync(recursive: true)).path,
    );
    // A project of the other kind: listed, not offered.
    final ffFolder = Directory.systemTemp.createTempSync('loom_imp_ff_');
    File(p.join(ffFolder.path, 'lib', 'flutter_flow', 'flutter_flow_theme.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
    // A hidden project (Ocultar on the home screen): not offered.
    final hidden = copyFixture('counter_app');
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_imp_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    c
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            recent: [
              RecentProject(other.path, 'source_app', DateTime(2026)),
              RecentProject(ffFolder.path, 'ff_app', DateTime(2026)),
              RecentProject(hidden.path, 'hidden_app', DateTime(2026)),
            ],
            hiddenProjects: [hidden.path],
          ),
        );
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showImportFromProjectDialog(context, kind: ImportKind.page),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_5_other_kind');
    expect(find.text('hidden_app'), findsNothing);
    await tester.tap(find.text('source_app'));
    for (var i = 0; i < 40 && find.text('HomePage').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_5a_pages');
    await tester.tap(find.textContaining(tr('Componentes')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_5b_components');
    await tester.tap(find.textContaining(tr('Páginas')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HomePage'));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_6_taken');
    await tester.enterText(find.byType(TextField).last, 'Inicio');
    await tester.pumpAndSettle();
    await _shot(tester, key, 'import_7_named');
    await tester.tap(find.text(tr('Criar e adicionar')));
    for (var i = 0; i < 40 && find.text(tr('Criar e adicionar')).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(c.read(editorProvider).classes.keys, containsAll(['InicioPage', 'ProfileCard']));
    expect(ctrl.appState?.byName('counter')?.defaultSource, '3');
    final pubspec = File(p.join(project.path, 'pubspec.yaml')).readAsStringSync();
    expect(pubspec, contains('intl: ^0.19.0'));
    expect(pubspec, contains('assets/images/'));
    expect(File(p.join(project.path, 'assets', 'images', 'logo.png')).existsSync(), isTrue);
    await tester.runAsync(() => ctrl.closeProject());
  });

  testWidgets('screenshot: action flow editor', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final flow = parseFlow(
      parseExpression('''() async {
        if (!functions.dataJaPassou(FFAppState().dataVALIDADE)) {
          if (FFAppState().carregamentoINICIAL) {
            if (FFAppState().statosCONEXAO == 3) {
              await showModalBottomSheet(
                isScrollControlled: true,
                backgroundColor: Color(0x83333333),
                enableDrag: false,
                context: context,
                builder: (context) {
                  return Padding(
                    padding: MediaQuery.viewInsetsOf(context),
                    child: ProcessoWidget(),
                  );
                },
              ).then((value) => safeSetState(() {}));
            } else {
              _model.tela = 4;
              safeSetState(() {});
            }
          }
        } else {
          context.goNamed(ExpirouWidget.routeName);
        }
      }''')!
          as ExprFunction,
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showFlowEditor(
                      context,
                      subtitle: 'Container',
                      entries: [FlowEntry(label: tr('Ao clicar'), flow: flow, onSave: (_) {})],
                    ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(tr('abrir')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_editor');
    await tester.tap(find.text(tr('statosCONEXAO == 3')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_editor_condition');
    await tester.tap(find.text(tr('tela = 4')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'flow_editor_action');
  });

  testWidgets('screenshot: Depurar with Onde, breakpoints and a paused app', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('counter_app');
    // The app runs on the web inside the editor.
    Directory(p.join(project.path, 'web')).createSync();
    File(p.join(project.path, 'web', 'index.html')).writeAsStringSync('<html></html>');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_dbg_').path),
        sdkProvider.overrideWith((ref) async => null),
        runProvider.overrideWith(_ShotRun.new),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    final main = p.join(project.path, 'lib', 'main.dart');
    final lines = File(main).readAsLinesSync();
    final counter = lines.indexWhere((l) => l.contains('_counter++')) + 1;
    final debug = c.read(debugProvider)
      ..toggleBreakpoint(main, counter)
      ..toggleBreakpoint(main, counter + 12);
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: const PreviewPage(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    // Saída with nothing yet: the empty text keeps away from the edges.
    await _shot(tester, key, 'debug_idle_output');
    await tester.tap(find.text(trf('Pontos ({0})', [2])));
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, key, 'debug_idle_points');
    await tester.tap(find.byKey(const ValueKey('debug-target')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _shot(tester, key, 'debug_target_menu');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));

    final run = c.read(runProvider.notifier) as _ShotRun;
    // Running inside the editor, in the computer's frame (no WebView2 in
    // tests: the page says so).
    final idle = c.read(runProvider);
    run.show(idle.copyWith(state: RunState.running, webUrl: 'http://127.0.0.1:63376'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(TablerIcons.device_desktop).first);
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, key, 'debug_desktop_frame');
    run.show(idle);

    // Running on Windows, stopped at the breakpoint.
    run.show(
      c
          .read(runProvider)
          .copyWith(
            state: RunState.running,
            embedded: false,
            runInside: false,
            device: const FlutterDevice('windows', 'Windows', 'windows'),
            appLog: [LogLine('flutter: contador 0', LogLevel.info, fromApp: true)],
          ),
    );
    debug.debugShowPause(
      DebugPause('PauseBreakpoint', [
        DebugFrame(
          name: '_MyHomePageState._incrementCounter',
          path: main,
          line: counter,
          column: 7,
          index: 0,
          vars: const [
            DebugVar('this', '_MyHomePageState', objectId: '1', expandable: true),
            DebugVar('_counter', '0', type: 'int'),
          ],
        ),
        DebugFrame(
          name: '_InkResponseState.handleTap',
          path: null,
          line: 0,
          column: 0,
          index: 1,
          vars: const [],
        ),
      ]),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, key, 'debug_paused');

    // The terminal balloon: Saída and Terminal, and a shortcut to Depurar.
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: const Scaffold(
              body: Center(child: SizedBox(width: 760, height: 440, child: TerminalBalloon())),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, key, 'debug_balloon');
    debug.debugShowPause(null);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => c.read(editorProvider.notifier).closeProject());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('screenshot: breakpoints on actions (dot, empty Pontos, list)', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(900, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_bps_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    c.read(editorProvider.notifier).openClass('HomePage');
    final button = c
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'ElevatedButton');
    final key = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: Scaffold(
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 300,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: ActionsPanel(node: button),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  const SizedBox(width: 360, child: BreakpointsView()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, key, 'breakpoints_empty');
    await tester.tap(find.text(tr('Adicionar ponto de parada')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'breakpoints_add');
    // The dialog's first dot (the panel's one is under the barrier).
    await tester.tap(find.byType(BreakpointDot).at(1));
    await tester.pump();
    await _shot(tester, key, 'breakpoints_add_marked');
    await tester.tap(find.text(tr('Pronto')));
    await tester.pumpAndSettle();
    await _shot(tester, key, 'breakpoints_on_action');
  });

  // Optional: a page of an external project (copied to a temp dir first).
  //   LOOM_SHOT_PROJECT=C:\proj LOOM_SHOT_CLASS=HomePageWidget [LOOM_SHOT_DEVICE=desktop]
  final extProject = Platform.environment['LOOM_SHOT_PROJECT'];
  final extClass = Platform.environment['LOOM_SHOT_CLASS'];
  if (extProject != null && extClass != null) {
    testWidgets('screenshot of $extClass', (tester) async {
      // LOOM_SHOT_LANG=en for the English interface.
      if (Platform.environment['LOOM_SHOT_LANG'] == 'en') appLanguage = AppLanguage.en;
      await tester.runAsync(_loadFonts);
      // LOOM_SHOT_SIZE=1366x720 to check smaller screens.
      final sz = (Platform.environment['LOOM_SHOT_SIZE'] ?? '1440x900').split('x');
      tester.view.physicalSize = Size(double.parse(sz[0]), double.parse(sz[1]));
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tmp = Directory.systemTemp.createTempSync('loom_ext_');
      for (final f in Directory(extProject).listSync(recursive: true).whereType<File>()) {
        final rel = p.relative(f.path, from: extProject);
        if (rel.startsWith('build') || rel.startsWith('.dart_tool') || rel.startsWith('.git')) {
          continue;
        }
        final top = p.split(rel).first;
        final platform =
            Platform.environment['LOOM_SHOT_VIEWS'] != null &&
            const ['android', 'ios', 'web', 'windows', 'macos', 'linux'].contains(top) &&
            !p.split(rel).contains('.gradle') &&
            !rel.contains('Pods');
        // `.flutteryx`: the project's Publicar and Links diretos settings;
        // `assets`: fonts and icon fonts the canvas draws with.
        if (!rel.startsWith('lib') &&
            !rel.startsWith('assets') &&
            rel != 'pubspec.yaml' &&
            !platform &&
            !rel.startsWith('.flutteryx')) {
          continue;
        }
        File(p.join(tmp.path, rel))
          ..createSync(recursive: true)
          ..writeAsBytesSync(f.readAsBytesSync());
      }
      final appData = Directory.systemTemp.createTempSync('loom_shot_');
      final container = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(appData.path),
          sdkProvider.overrideWith((ref) async => _shotSdk),
        ],
      );
      addTearDown(container.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildLoomTheme(dark: Platform.environment['LOOM_SHOT_LIGHT'] == null),
              home: const EditorPage(),
            ),
          ),
        ),
      );
      await tester.runAsync(() => container.read(editorProvider.notifier).openProject(tmp.path));
      await tester.pump(const Duration(milliseconds: 300));
      final device = Platform.environment['LOOM_SHOT_DEVICE'];
      if (device != null) {
        container.read(canvasProvider.notifier).setDevice(DeviceKind.values.byName(device));
      }
      // LOOM_SHOT_PREVIEW_DARK=1: the canvas drawn in the app's dark mode.
      if (Platform.environment['LOOM_SHOT_PREVIEW_DARK'] != null) {
        container.read(canvasProvider.notifier).setDark(true);
      }
      for (final cls in extClass.split(',')) {
        container.read(editorProvider.notifier).openClass(cls.trim());
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await _shot(tester, key, 'ext_${cls.trim()}');
        // LOOM_SHOT_PLAY=1: the same page in the canvas' "Testar" (▶).
        if (Platform.environment['LOOM_SHOT_PLAY'] != null) {
          container.read(canvasProvider.notifier).setPlay(true);
          await tester.pump(const Duration(milliseconds: 300));
          await _shot(tester, key, 'ext_${cls.trim()}_play');
          container.read(canvasProvider.notifier).setPlay(false);
          await tester.pump(const Duration(milliseconds: 100));
        }
        // LOOM_SHOT_SELECT_COND=1: with the first conditional widget selected.
        if (Platform.environment['LOOM_SHOT_SELECT_COND'] != null) {
          final root = container.read(editorProvider).current?.root;
          final cond = root?.descendants.where((n) => n.conditionSpan != null).firstOrNull;
          if (cond != null) {
            container.read(editorProvider.notifier).select(cond.id);
            await tester.pump(const Duration(milliseconds: 200));
            await _shot(tester, key, 'ext_${cls.trim()}_cond');
            // The settings that live in hidden wrappers (visibility…).
            final vis = find.text(tr('VISIBILIDADE'));
            if (vis.evaluate().isNotEmpty) {
              await tester.ensureVisible(vis.first);
              await tester.pump(const Duration(milliseconds: 200));
              await _shot(tester, key, 'ext_${cls.trim()}_cond_props');
            }
          }
        }
        // LOOM_SHOT_SELECT_TYPE=Text: the first widget of that type, scrolled
        // to its Padding section.
        final selType = Platform.environment['LOOM_SHOT_SELECT_TYPE'];
        // LOOM_SHOT_TAB=layout: the inspector category shown.
        final tab = Platform.environment['LOOM_SHOT_TAB'];
        if (tab != null) {
          container.read(inspectorTabProvider.notifier).set(InspectorTab.values.byName(tab));
        }
        if (selType != null) {
          final root = container.read(editorProvider).current?.root;
          final n = root?.descendants.where((n) => n.type == selType).firstOrNull;
          if (n != null) {
            container.read(editorProvider.notifier).select(n.id);
            await tester.pump(const Duration(milliseconds: 200));
            final pad = find.text(tr('PADDING'));
            // LOOM_SHOT_TOP=1 keeps the panel at its top.
            if (pad.evaluate().isNotEmpty && Platform.environment['LOOM_SHOT_TOP'] == null) {
              await tester.ensureVisible(pad.first);
              await tester.pump(const Duration(milliseconds: 200));
            }
            await _shot(tester, key, 'ext_${cls.trim()}_sel_$selType');
            // LOOM_SHOT_HOVER=text: also with the mouse over that text.
            final hover = Platform.environment['LOOM_SHOT_HOVER'];
            final target = hover == null ? null : find.textContaining(hover);
            if (target != null && target.evaluate().isNotEmpty) {
              final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
              await mouse.addPointer(location: Offset.zero);
              addTearDown(mouse.removePointer);
              await mouse.moveTo(tester.getCenter(target.first));
              await tester.pump(const Duration(milliseconds: 300));
              await _shot(tester, key, 'ext_${cls.trim()}_hover');
            }
          }
        }
        // LOOM_SHOT_SELECT_ANIM=1: also shoot with the first animated widget selected.
        if (Platform.environment['LOOM_SHOT_SELECT_ANIM'] != null) {
          final root = container.read(editorProvider).current?.root;
          final animated = root?.descendants
              .where((n) => n.animations.isNotEmpty)
              .skip(1)
              .firstOrNull;
          if (animated != null) {
            container.read(editorProvider.notifier).select(animated.id);
            await tester.pump(const Duration(milliseconds: 200));
            await _shot(tester, key, 'ext_${cls.trim()}_anim');
          }
        }
      }
      if (Platform.environment['LOOM_SHOT_VIEWS'] != null) {
        final ctrl = container.read(editorProvider.notifier);
        Future<void> settle() async {
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
            await tester.pump(const Duration(milliseconds: 100));
          }
        }

        ctrl.setView(EditorView.storyboard);
        await settle();
        await _shot(tester, key, 'ext_view_storyboard');
        // A component beside a page: the arrows that go through it.
        final hint = tr('Clique para ver para onde ele leva · duplo clique abre no Construir');
        final chip = find.byWidgetPredicate(
          (w) => w is Tooltip && (w.message?.endsWith(hint) ?? false),
        );
        if (chip.evaluate().isNotEmpty) {
          await tester.tap(chip.first);
          await settle();
          await _shot(tester, key, 'ext_view_storyboard_component');
        }
        // Search: the page found comes to the middle, close enough to read.
        final search = find.descendant(
          of: find.byType(StoryboardPage),
          matching: find.byType(TextField),
        );
        if (search.evaluate().isNotEmpty) {
          await tester.enterText(search.first, extClass.replaceFirst(RegExp(r'Widget$'), ''));
          await settle();
          await _shot(tester, key, 'ext_view_storyboard_search');
        }
        ctrl.setView(EditorView.dataTypes);
        await settle();
        await _shot(tester, key, 'ext_view_datatypes');
        ctrl.setView(EditorView.appState);
        await settle();
        await _shot(tester, key, 'ext_view_appstate');
        final list = find.textContaining(appLanguage == AppLanguage.en ? ' items' : ' itens');
        if (list.evaluate().isNotEmpty) {
          await tester.tap(list.first);
          await settle();
          await _shot(tester, key, 'ext_view_appstate_list');
        }
        final files = container.read(editorProvider).codeFiles;
        final action = files['Custom actions']?.firstOrNull ?? files.values.first.first;
        ctrl.openCodeFile(action);
        await settle();
        await _shot(tester, key, 'ext_view_code');
        ctrl.setView(EditorView.theme);
        await settle();
        await _shot(tester, key, 'ext_view_theme');
        // Icon packs (Tema › Ícones): the picker's tab for the first one.
        if (ctrl.iconPacks.isNotEmpty) {
          unawaited(
            pickIcon(
              tester.element(find.text(tr('Ícones')).first),
              fontAwesome: ctrl.hasFontAwesome,
              packs: ctrl.iconPacks,
              startOnClass: ctrl.iconPacks.first.classes.first.name,
            ),
          );
          await settle();
          await _shot(tester, key, 'ext_icon_picker_pack');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await settle();
        }
        ctrl.setView(EditorView.assets);
        await settle();
        await _shot(tester, key, 'ext_view_assets');
        ctrl.setView(EditorView.supabase);
        await settle();
        await _shot(tester, key, 'ext_view_supabase');
        await tester.tap(find.text(tr('Firebase')).first);
        await settle();
        await _shot(tester, key, 'ext_view_firebase');
        await tester.tap(find.text(tr('Local (offline)')).first);
        await settle();
        await _shot(tester, key, 'ext_view_localdb');
        ctrl.setView(EditorView.api);
        await settle();
        final firstApi = ctrl.apiCalls.firstOrNull;
        if (firstApi != null) {
          await tester.tap(find.text(firstApi.name).first);
          await settle();
        }
        await _shot(tester, key, 'ext_view_api');
        ctrl.setView(EditorView.build);
        await settle();
        await tester.tap(find.byType(PaletteSearchBar));
        await settle();
        await _shot(tester, key, 'ext_palette');
        await tester.enterText(find.byType(TextField).last, 'adicionar');
        await settle();
        await _shot(tester, key, 'ext_palette_add');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        ctrl.setView(EditorView.files);
        await settle();
        await tester.tap(find.text(tr('main.dart')).first);
        await settle();
        await _shot(tester, key, 'ext_view_files');
        await tester.tap(find.byTooltip(tr('Adicionar')).last);
        await settle();
        await _shot(tester, key, 'ext_view_files_add');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        await tester.tap(find.text(tr('lib')).first, buttons: kSecondaryButton);
        await settle();
        await _shot(tester, key, 'ext_view_files_menu');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        // Atalhos closed, the Android folder open (its own icons).
        await tester.tap(find.byTooltip(tr('Recolher tudo')));
        await tester.tap(find.text(tr('Atalhos').toUpperCase()).first);
        await settle();
        for (final f in ['android', 'app', 'src', 'main', 'AndroidManifest.xml']) {
          await tester.tap(find.text(f).last);
          await settle();
        }
        await _shot(tester, key, 'ext_view_files_android');
        // Right click › Adicionar aos atalhos: android pinned under ATALHOS.
        await tester.tap(find.text('android').first, buttons: kSecondaryButton);
        await settle();
        await _shot(tester, key, 'ext_view_files_pin_menu');
        await tester.tap(find.text(tr('Adicionar aos atalhos')));
        await settle();
        await _shot(tester, key, 'ext_view_files_pinned');
        ctrl.setView(EditorView.build);
        await settle();
        await tester.tap(find.byTooltip(tr('Páginas')).first);
        await settle();
        await _shot(tester, key, 'ext_view_pages');
        ctrl.setView(EditorView.versions);
        await settle();
        await _shot(tester, key, 'ext_view_versions');
        ctrl.setView(EditorView.appSettings);
        await settle();
        await _shot(tester, key, 'ext_view_appsettings');
        for (final (label, name) in const [
          ('Plataformas', 'platforms'),
          ('Publicar', 'publish'),
          ('Web e links diretos', 'web'),
          ('Links diretos', 'deeplinks'),
          ('Ícone e abertura', 'icons'),
          ('Tela de carregamento', 'splash'),
          ('Animações e efeitos', 'animations'),
          ('Barra de rolagem', 'scrollbar'),
          ('Flutter e pacotes', 'flutter'),
          ('Assistentes de IA', 'ai'),
        ]) {
          await tester.tap(find.text(tr(label)).first);
          await settle();
          await _shot(tester, key, 'ext_view_appsettings_$name');
        }
        ctrl.setView(EditorView.settings);
        await settle();
        await _shot(tester, key, 'ext_view_settings');
        ctrl.setView(EditorView.preview);
        await settle();
        await _shot(tester, key, 'ext_view_debug');
        ctrl.setView(EditorView.ai);
        await settle();
        await _shot(tester, key, 'ext_view_ai');
        ctrl.setView(EditorView.build);
        await settle();
        await tester.tap(find.byTooltip(tr('Problemas')));
        await settle();
        await _shot(tester, key, 'ext_view_issues');
      }
      await tester.runAsync(() => container.read(editorProvider.notifier).closeProject());
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  // The site kit: the main screens of Flutteryx on a demo project, in the
  // interface language of LOOM_SHOT_LANG. LOOM_KIT is the folder with the
  // demo projects (build/site_demo/<lang>), LOOM_KIT_PROJECT the one opened.
  final kitDir = Platform.environment['LOOM_KIT'];
  final kitProject = Platform.environment['LOOM_KIT_PROJECT'];
  if (kitDir != null && kitProject != null) {
    testWidgets('site kit screens', (tester) async {
      final en = Platform.environment['LOOM_SHOT_LANG'] == 'en';
      if (en) appLanguage = AppLanguage.en;
      await tester.runAsync(_loadFonts);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final appData = Directory.systemTemp.createTempSync('loom_kit_');
      final container = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(appData.path),
          // The recommended Flutter installed: no "not tested" notes.
          sdkProvider.overrideWith((ref) async => _kitSdk),
          aiProvider.overrideWith(_ShotAi.new),
          // Claude Code installed and signed in.
          cliPathProvider.overrideWith(
            (ref, engine) async => engine == AiEngine.claudeCode ? r'C:\claude\claude.exe' : null,
          ),
          cliLoginProvider.overrideWith((ref, engine) async => true),
          flutterUpdateProvider.overrideWith(
            (ref) async => FlutterUpdateStatus(
              sdk: _kitSdk,
              installed: const FlutterVersionInfo(
                version: recommendedFlutterVersion,
                channel: 'stable',
                dartVersion: '3.13.9',
                devToolsVersion: '2.60.2',
                date: '2026-10-29',
              ),
              latest: FlutterReleaseInfo(
                version: recommendedFlutterVersion,
                channel: 'stable',
                date: DateTime.utc(2026, 10, 29),
              ),
            ),
          ),
          runProvider.overrideWith(_ShotRun.new),
          flutterStableReleasesProvider.overrideWith(
            (ref) async => const [
              FlutterReleaseInfo(version: '3.47.9', channel: 'stable'),
              FlutterReleaseInfo(version: '3.47.1', channel: 'stable'),
            ],
          ),
          toolDetectorProvider.overrideWithValue(
            () => {
              ToolId.git: const ToolStatus(ToolId.git, installed: true, detail: 'Git 2.47'),
              ToolId.windows: const ToolStatus(
                ToolId.windows,
                installed: true,
                detail: 'Visual Studio Build Tools 2022',
              ),
              ToolId.web: const ToolStatus(ToolId.web, installed: true, detail: 'Microsoft Edge'),
              ToolId.android: const ToolStatus(
                ToolId.android,
                installed: true,
                detail: 'Android SDK 35',
              ),
            },
          ),
        ],
      );
      addTearDown(container.dispose);
      // The start screen lists `Projetos` (paths shown relative to it).
      final cwd = Directory.current;
      final projectPath = p.absolute(kitProject);
      Directory.current = kitDir;
      addTearDown(() => Directory.current = cwd);
      container
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(projectsRoot: en ? 'Projects' : 'Projetos'));
      final key = GlobalKey();
      Widget app(Widget home) => UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildLoomTheme(dark: true),
            home: home,
          ),
        ),
      );
      Future<void> settle([int rounds = 4]) async {
        for (var i = 0; i < rounds; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // Start screen, new project with its templates, the Flutter tab.
      await tester.pumpWidget(app(const HomePage()));
      for (var i = 0; i < 20 && !container.read(projectsProvider).hasValue; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      await settle();
      await _shot(tester, key, 'kit_home');
      Directory.current = cwd;
      await tester.tap(find.text(S.newProject).first);
      await tester.pump();
      // The template pictures are decoded outside the fake clock.
      for (final img in find.byType(Image).evaluate()) {
        final w = img.widget as Image;
        await tester.runAsync(() => precacheImage(w.image, img));
      }
      await settle(6);
      await _shot(tester, key, 'kit_new_project');
      await tester.tap(find.text(S.cancel));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Flutter').first);
      await tester.pumpAndSettle();
      await _shot(tester, key, 'kit_flutter');

      // The editor on a copy of the demo shop. LOOM_KIT_WORK (e.g. C:\dev, a
      // folder that must not exist yet) keeps the user's folder out of the
      // paths the screens show; it is deleted at the end.
      final work = Platform.environment['LOOM_KIT_WORK'];
      if (work != null && Directory(work).existsSync()) fail('$work already exists');
      final tmp = work == null
          ? Directory.systemTemp.createTempSync('loom_kit_project_')
          : Directory(p.join(work, p.basename(projectPath)));
      if (work != null) addTearDown(() => Directory(work).deleteSync(recursive: true));
      for (final f in Directory(projectPath).listSync(recursive: true).whereType<File>()) {
        final rel = p.relative(f.path, from: projectPath);
        final parts = p.split(rel);
        if (parts.first == 'build' ||
            parts.first == '.dart_tool' ||
            parts.contains('.gradle') ||
            parts.contains('Pods')) {
          continue;
        }
        File(p.join(tmp.path, rel))
          ..createSync(recursive: true)
          ..writeAsBytesSync(f.readAsBytesSync());
      }
      // flutter_animate already in the project: the animations screen adds
      // one without running `flutter pub add`.
      final pubspec = File(p.join(tmp.path, 'pubspec.yaml'));
      pubspec.writeAsStringSync(
        pubspec.readAsStringSync().replaceFirst(
          '  cupertino_icons:',
          '  flutter_animate: ^4.5.2\n  cupertino_icons:',
        ),
      );
      await tester.pumpWidget(app(const EditorPage()));
      final ctrl = container.read(editorProvider.notifier);
      await tester.runAsync(() => ctrl.openProject(tmp.path));
      ctrl.openClass('HomePage');
      await settle(6);
      LoomNode node(String type) => container
          .read(editorProvider)
          .current!
          .root!
          .descendants
          .firstWhere((n) => n.type == type);
      // The project opens on Páginas: show the widget tree.
      await tester.tap(find.byTooltip(S.tree).first);
      await settle();
      final banner = node('Container');
      ctrl.select(banner.id);
      await settle();
      await _shot(tester, key, 'kit_editor');
      final canvas = container.read(canvasProvider.notifier);
      canvas.setDevice(DeviceKind.desktop);
      await settle();
      await _shot(tester, key, 'kit_editor_desktop');
      canvas.setDevice(DeviceKind.phone);
      canvas.setDark(true);
      await settle();
      await _shot(tester, key, 'kit_editor_dark');
      canvas.setDark(false);
      await tester.tap(find.byTooltip(S.addWidget).first);
      await settle();
      await _shot(tester, key, 'kit_add');
      await tester.tap(find.byTooltip(tr('Fechar (Esc)')).first);
      await settle();
      canvas.setPlay(true);
      await settle();
      await _shot(tester, key, 'kit_play');
      canvas.setPlay(false);
      await settle();
      ctrl.select(banner.id);
      await settle();
      await tester.tap(find.byTooltip(S.editCode).first);
      await settle();
      await _shot(tester, key, 'kit_code');
      ctrl.setView(EditorView.build);
      await settle();
      // Páginas with folders: the sign-in pages and the purchase pages.
      for (final (folder, pages) in [
        (en ? 'account' : 'conta', ['LoginPage', 'SignupPage', 'ForgotPasswordPage']),
        (en ? 'shopping' : 'compras', ['CartPage', 'CheckoutPage', 'OrderSuccessPage']),
      ]) {
        expect(ctrl.createFolder('', folder, pages: true), isNull);
        for (final page in pages) {
          expect(ctrl.moveToFolder(page, folder), isNull);
        }
      }
      await settle(6);
      await tester.tap(find.byTooltip(S.pages).first);
      await settle();
      await _shot(tester, key, 'kit_pages');
      await tester.tap(find.byTooltip(tr('Nova página ou componente')));
      await settle();
      await tester.tap(find.text(S.newPage).last);
      await settle(6);
      await _shot(tester, key, 'kit_new_page');
      // Importar de outro projeto: the pages of another demo project.
      final otherName = en ? 'my_tasks' : 'minhas_tarefas';
      final other = p.absolute(p.join(kitDir, en ? 'Projects' : 'Projetos', otherName));
      container
          .read(settingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              recent: [
                RecentProject(other, otherName, DateTime(2026, 11, 30)),
                RecentProject(tmp.path, p.basename(tmp.path), DateTime(2026, 12)),
              ],
            ),
          );
      await tester.tap(find.text(S.importFromProject));
      await settle();
      await tester.tap(find.text(otherName).last);
      for (var i = 0; i < 40 && find.textContaining('lib/pages/').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump();
      }
      await settle(6);
      await _shot(tester, key, 'kit_import');
      await tester.tap(find.text(S.cancel).last);
      await settle();

      // An action flow of the shop's checkout button.
      final flow = parseFlow(
        parseExpression(
              en
                  ? '''() async {
          if (AppState().cartItems.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your cart is empty')));
          } else {
            orderId = await LocalDb.insert('orders', {'total': total, 'items': AppState().cartItems.length, 'sent': false});
            AppState().cartItems = [];
            AppState().update(() {});
            Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderSuccessPage()));
          }
        }'''
                  : '''() async {
          if (AppState().cartItems.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Seu carrinho está vazio')));
          } else {
            pedidoId = await LocalDb.insert('pedidos', {'total': total, 'itens': AppState().cartItems.length, 'enviado': false});
            AppState().cartItems = [];
            AppState().update(() {});
            Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderSuccessPage()));
          }
        }''',
            )!
            as ExprFunction,
      );
      final ctx = tester.element(find.byType(EditorPage));
      unawaited(
        showFlowEditor(
          ctx,
          subtitle: en ? 'Checkout button' : 'Botão Finalizar pedido',
          entries: [FlowEntry(label: tr('Ao clicar'), flow: flow, onSave: (_) {})],
        ),
      );
      await settle(6);
      await _shot(tester, key, 'kit_flow');
      await tester.tap(find.byTooltip(tr('Inserir bloco')).last);
      await settle();
      await _shot(tester, key, 'kit_flow_add');
      await tester.tapAt(const Offset(5, 5));
      await settle();
      await tester.tap(find.text(tr('Fechar')).first);
      await settle();

      // The other tabs.
      Future<void> view(EditorView v, String name, {int rounds = 4}) async {
        ctrl.setView(v);
        await settle(rounds);
        await _shot(tester, key, name);
      }

      container
          .read(settingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              aiEngine: 'claude',
              aiCliModels: {'claude': 'opus'},
              aiCliEfforts: {'claude': 'high'},
            ),
          );
      // Storyboard: every page with its navigations, then a component's arrows.
      await view(EditorView.storyboard, 'kit_storyboard', rounds: 12);
      final sbHint = tr('Clique para ver para onde ele leva · duplo clique abre no Construir');
      final sbChip = find.byWidgetPredicate(
        (w) => w is Tooltip && (w.message?.endsWith(sbHint) ?? false),
      );
      if (sbChip.evaluate().isNotEmpty) {
        await tester.tap(sbChip.first);
        await settle(6);
        await _shot(tester, key, 'kit_storyboard_component');
      }
      // Animations of the home banner: one pulse, and the menu of the others.
      ctrl.setView(EditorView.build);
      ctrl.openClass('HomePage');
      await settle();
      final animated = node('Container');
      await tester.runAsync(() => ctrl.addAnimation(animated.id, 'pulse'));
      await settle();
      ctrl.select(node('Container').id);
      container.read(inspectorTabProvider.notifier).set(InspectorTab.style);
      await settle();
      final addAnim = find.text(tr('+ Adicionar animação'));
      await tester.ensureVisible(addAnim.first);
      await settle();
      await _shot(tester, key, 'kit_animations');
      await tester.tap(addAnim.first);
      await settle();
      await _shot(tester, key, 'kit_animations_menu');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      container.read(inspectorTabProvider.notifier).set(InspectorTab.layout);
      await view(EditorView.ai, 'kit_ai');
      await view(EditorView.preview, 'kit_debug');
      // Depurar: running on Windows, stopped at a breakpoint of the search
      // field, then the list of actions to stop at.
      final homeFile = p.join(tmp.path, 'lib', 'pages', 'home_page.dart');
      final searchLine =
          File(homeFile).readAsLinesSync().indexWhere((l) => l.contains('value.toLowerCase()')) + 1;
      final debug = container.read(debugProvider)..toggleBreakpoint(homeFile, searchLine);
      final run = container.read(runProvider.notifier) as _ShotRun;
      final idle = container.read(runProvider);
      run.show(
        idle.copyWith(
          state: RunState.running,
          embedded: false,
          runInside: false,
          device: const FlutterDevice('windows', 'Windows', 'windows'),
          appLog: [
            LogLine('flutter: ${en ? 'shop ready' : 'loja pronta'}', LogLevel.info, fromApp: true),
          ],
        ),
      );
      debug.debugShowPause(
        DebugPause('PauseBreakpoint', [
          DebugFrame(
            name: '_HomePageState.build.<anonymous closure>',
            path: homeFile,
            line: searchLine,
            column: 15,
            index: 0,
            vars: [
              DebugVar('value', en ? "'sneakers'" : "'tênis'", type: 'String'),
              const DebugVar('this', '_HomePageState', objectId: '1', expandable: true),
            ],
          ),
          const DebugFrame(
            name: 'EditableTextState.updateEditingValue',
            path: null,
            line: 0,
            column: 0,
            index: 1,
            vars: [],
          ),
        ]),
      );
      await settle();
      await _shot(tester, key, 'kit_debug_paused');
      debug.debugShowPause(null);
      run.show(idle);
      await settle();
      await tester.tap(find.textContaining(trf('Pontos ({0})', [1]).split(' (').first).last);
      await settle();
      await tester.tap(find.textContaining(tr('Adicionar ponto de parada')).first);
      await settle(6);
      await _shot(tester, key, 'kit_breakpoints');
      await tester.tap(find.text(tr('Pronto')).last);
      await settle();
      await view(EditorView.supabase, 'kit_local_db');
      ctrl.setView(EditorView.api);
      await settle();
      await tester.tap(find.text(en ? 'getProducts' : 'buscarProdutos').first);
      await settle();
      await _shot(tester, key, 'kit_api');
      await view(EditorView.appState, 'kit_app_state');
      await view(EditorView.theme, 'kit_theme');
      // Tema › Ícones: icon packs.
      await tester.ensureVisible(find.byType(IconPacksPanel));
      await settle();
      await _shot(tester, key, 'kit_icons');
      ctrl.setView(EditorView.appSettings);
      await settle();
      await tester.tap(find.text(tr('Detalhes do app')).first);
      await settle();
      await _shot(tester, key, 'kit_settings');
      for (final (label, name) in const [
        ('Publicar', 'publish'),
        ('Web e links diretos', 'web_links'),
        ('Links diretos', 'deep_links'),
        ('Idiomas', 'languages'),
        ('Permissões', 'permissions'),
        ('Plataformas', 'platforms'),
      ]) {
        await tester.tap(find.text(tr(label)).first);
        await settle();
        await _shot(tester, key, 'kit_settings_$name');
      }
      await tester.runAsync(() => ctrl.saveVersion(en ? 'Checkout ready' : 'Carrinho pronto'));
      await tester.runAsync(() => ctrl.saveVersion(en ? 'Home with offers' : 'Início com ofertas'));
      await view(EditorView.versions, 'kit_versions', rounds: 12);
      ctrl.setView(EditorView.build);
      await settle();
      await tester.tap(find.byTooltip(tr('Problemas')));
      await settle(6);
      await tester.tap(find.text(tr('Acessibilidade')).first);
      await settle();
      await _shot(tester, key, 'kit_problems');
      await tester.tapAt(const Offset(700, 880));
      await settle();

      // Versões › Alterações: the project's own Git with a change.
      if (await tester.runAsync(() => runGit(['--version'])) != null) {
        final gh = GitHubSync(tmp.path);
        await tester.runAsync(() async {
          await gh.init();
          await gh.setIdentity('Ana', 'ana@example.dev');
          await gh.commit(en ? 'First version of the shop' : 'Primeira versão da loja');
          final profile = File(p.join(tmp.path, 'lib', 'pages', 'profile_page.dart'));
          profile.writeAsStringSync(
            profile.readAsStringSync().replaceFirst(
              'class ProfilePage',
              '// ${en ? 'Order history on the profile' : 'Histórico de pedidos no perfil'}\nclass ProfilePage',
            ),
          );
        });
        versionsTab.value = 1;
        ctrl.setView(EditorView.versions);
        for (
          var i = 0;
          i < 60 && find.textContaining('profile_page.dart', findRichText: true).evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.textContaining('profile_page.dart', findRichText: true).first);
        await settle(10);
        await _shot(tester, key, 'kit_git');
        versionsTab.value = 0;
      }

      // Build › Assinatura Android with the upload key created.
      final tool = Keytool.find();
      if (tool != null && work != null) {
        final jks = p.join(work, 'keys', 'upload-keystore.jks');
        Directory(p.dirname(jks)).createSync(recursive: true);
        await tester.runAsync(
          () => tool.create(path: jks, alias: 'upload', password: 'segredo1', name: 'Ana'),
        );
        AndroidSigning(
          storeFile: jks,
          storePassword: 'segredo1',
          keyAlias: 'upload',
          keyPassword: 'segredo1',
        ).write(tmp.path);
        AndroidSigning.wireProject(tmp.path);
        ctrl.setView(EditorView.appSettings);
        appSettingsSectionRequest.value = 'build';
        for (
          var i = 0;
          i < 60 && find.textContaining(RegExp(r'^([0-9A-F]{2}:){19}')).evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await settle();
        await _shot(tester, key, 'kit_signing');
      }
      await tester.runAsync(() => ctrl.closeProject());
      await tester.pumpWidget(const SizedBox());
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}

final _shotFlutterUpdate = FlutterUpdateStatus(
  sdk: const FlutterSdk(r'C:\src\flutter', version: '3.47.1'),
  installed: const FlutterVersionInfo(
    version: '3.47.1',
    channel: 'stable',
    dartVersion: '3.13.1',
    devToolsVersion: '2.60.0',
    date: '2026-08-19',
  ),
  latest: FlutterReleaseInfo(
    version: '3.47.9',
    channel: 'stable',
    date: DateTime.utc(2026, 10, 29),
  ),
  changes: parseFlutterChangelog('''
### [3.47.9](https://github.com/flutter/flutter/releases/tag/3.47.9)
- [flutter/194570](https://x) When a path exceeds `MAX_PATH` on Windows, `flutter_tools` crashed instead of exiting with an actionable error message.
- [flutter/192933](https://x) When running `flutter test` in pub workspaces, native assets compilation crashed with a `StateError`.
### [3.47.8](https://github.com/flutter/flutter/releases/tag/3.47.8)
#### Security advisory [GHSA-frr6-h895-5pxp](https://x):
- [dart/568000](https://x) Updates BoringSSL in the Dart runtime to block compromised intermediate CA certificates.
'''),
);

/// Depurar with a fixed run state (no flutter process).
class _ShotRun extends RunController {
  @override
  RunUiState build() => const RunUiState(
    devices: [
      FlutterDevice('windows', 'Windows', 'windows'),
      FlutterDevice('chrome', 'Chrome', 'web-javascript'),
      FlutterDevice('edge', 'Edge', 'web-javascript'),
    ],
    device: FlutterDevice('windows', 'Windows', 'windows'),
  );

  void show(RunUiState s) => state = s;

  @override
  Future<void> refreshDevices() async {}

  @override
  Future<void> refreshEmulators() async {}
}
