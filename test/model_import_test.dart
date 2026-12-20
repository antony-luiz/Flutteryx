@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/model_import.dart';
import 'package:flutterloom/core/project/page_models.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Page and component models created straight from their code (no AI):
/// the App State they read, their sample data and components come along;
/// navigation to pages the project lacks is taken out. Every model in one
/// project: flutter analyze clean. LOOM_FF_PROJECT (a copy of a FlutterFlow
/// project) checks the FlutterFlow side too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(rootBundle.clear);

  test('the plan: renamed, theme of FlutterFlow, missing page left out', () {
    const tpl = {
      'pages/login_page.dart':
          "import 'package:flutter/material.dart';\n"
          "import '../app_state.dart';\n"
          "import 'home_page.dart';\n"
          "import '../theme/app_theme.dart';\n"
          'class LoginPage extends StatefulWidget {\n'
          '  const LoginPage({super.key});\n'
          '  @override\n'
          '  State<LoginPage> createState() => _LoginPageState();\n'
          '}\n'
          'class _LoginPageState extends State<LoginPage> {\n'
          '  @override\n'
          '  Widget build(BuildContext context) => TextButton(\n'
          '    style: TextButton.styleFrom(foregroundColor: AppTheme.of(context).star),\n'
          '    onPressed: () {\n'
          '      AppState().userName = AppState().userEmail;\n'
          '      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomePage()));\n'
          '    },\n'
          '    child: Text(AppTheme.of(context).primary.toString()),\n'
          '  );\n'
          '}\n',
      'pages/home_page.dart': 'class HomePage extends StatelessWidget {}\n',
      'theme/app_theme.dart': 'class LightModeTheme extends AppTheme {\n  late Color star = const Color(0xFFFFB300);\n}\n',
      'app_state.dart': '',
    };
    final r = planModelImport(
      tpl: tpl,
      file: 'pages/login_page.dart',
      newClass: 'EntrarPage',
      target: 'pages/entrar_page.dart',
      template: 'dashboard',
      ff: true,
      classFiles: const {},
      exists: (_) => false,
      appStateClass: 'FFAppState',
      appStateFile: 'app_state.dart',
    );
    final src = r.files['pages/entrar_page.dart']!;
    expect(src, contains('class EntrarPage extends StatefulWidget'));
    expect(src, contains('_EntrarPageState'));
    expect(src, contains('FlutterFlowTheme.of(context).primary'));
    expect(src, contains('const Color(0xFFFFB300)'));
    expect(src, contains('FFAppState().userName'));
    expect(src, contains("import '/flutter_flow/flutter_flow_theme.dart';"));
    expect(src, contains("import '../app_state.dart';"));
    expect(src, isNot(contains('const HomePage()')));
    expect(src, isNot(contains('Navigator.pushReplacement')));
    expect(r.appStateFields, {'userName', 'userEmail'});
  });

  Future<void> everyModel(String path) async {
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('mi').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(path), isTrue);
    for (final m in [...pageModels, ...componentModels]) {
      // Each one with a name of its own (the same model twice is fine).
      final made = await ctrl.createFromModel(m, 'Modelo ${m.template} ${m.cls}');
      expect(made, isNotNull, reason: '${m.template}/${m.file}: ${ctrl.lastMessage}');
      expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    }
    expect(await ctrl.save(), isTrue);
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-pub', 'lib'],
      workingDirectory: path,
      runInShell: true,
    );
    final errors = '${r.stdout}'
        .split('\n')
        // Errors anywhere; warnings in what the models wrote (a FlutterFlow
        // project has warnings of its own).
        .where(
          (l) =>
              l.trimLeft().startsWith('error') ||
              l.trimLeft().startsWith('warning') && l.contains('modelo_'),
        )
        .toList();
    expect(errors, isEmpty, reason: errors.join('\n'));
    await ctrl.closeProject();
    c.dispose();
  }

  test('every model in a plain project: analyze clean', () async {
    await everyModel(copyFixture('nav_app').path);
  }, timeout: const Timeout(Duration(minutes: 6)));

  final ff = Platform.environment['LOOM_FF_PROJECT'];
  test(
    'every model in a FlutterFlow project: analyze clean',
    () async {
      await everyModel(ff!);
    },
    skip: ff == null,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
