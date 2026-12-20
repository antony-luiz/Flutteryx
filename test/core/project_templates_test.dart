import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/project_templates.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'fixture_utils.dart';

/// Template files read from the repository (the app reads the same files
/// from its bundled assets).
Map<String, String> templateFromDisk(String id) {
  final root = Directory(p.join('assets', 'templates', id));
  return {
    for (final f in root.listSync(recursive: true).whereType<File>())
      p.relative(f.path, from: root.path).replaceAll(r'\', '/'): f.readAsStringSync(),
  };
}

final ptTranslations = (jsonDecode(File('assets/templates/pt.json').readAsStringSync()) as Map)
    .cast<String, String>();

void main() {
  test('every template is listed in pubspec assets', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final t in projectTemplates) {
      final dirs = templateFromDisk(t.id).keys
          .map((k) => 'assets/templates/${t.id}/${p.posix.dirname(k)}/');
      for (final d in dirs.toSet()) {
        expect(pubspec, contains('- $d'), reason: d);
      }
    }
  });

  test('every template has its picture, bundled with the app', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/template_previews/'));
    for (final t in projectTemplates) {
      final f = File(templatePreviewAsset(t.id));
      expect(f.existsSync(), isTrue, reason: 'run: python tool/template_previews.py');
      // A real picture (two phones side by side), not an empty file.
      expect(f.lengthSync(), greaterThan(20000), reason: t.id);
      expect(f.readAsBytesSync().sublist(1, 4), 'PNG'.codeUnits);
    }
  });

  test('every template has a light and a dark theme', () {
    for (final t in projectTemplates) {
      final files = templateFromDisk(t.id);
      expect(files['lib/theme/app_theme.dart'], contains('class DarkModeTheme'), reason: t.id);
      expect(files['lib/theme/app_theme_mode.dart'], contains('class AppThemeMode'));
      expect(files['lib/main.dart'], contains('darkTheme:'));
      expect(files['lib/main.dart'], contains('themeMode: AppThemeMode.mode.value'));
      expect(files['lib/main.dart'], contains('listenable: AppThemeMode.mode'));
      // The person using the app can switch it (a page has the switch).
      expect(
        files.values.any((s) => s.contains('AppThemeMode.set(')),
        isTrue,
        reason: '${t.id}: no dark mode switch',
      );
    }
  });

  test('every Portuguese text is used by some template', () {
    final all = [for (final t in projectTemplates) ...templateFromDisk(t.id).values].join('\n');
    for (final k in ptTranslations.keys) {
      expect(all, contains(k), reason: k);
    }
  });

  for (final pt in [false, true]) {
    for (final t in projectTemplates) {
      test('template ${t.id} (${pt ? 'pt' : 'en'}) opens with its pages and components', () async {
        final project = copyFixture('counter_app');
        final appData = Directory.systemTemp.createTempSync('loom_tpl_');
        final container = ProviderContainer(
          overrides: [
            appDataDirProvider.overrideWithValue(appData.path),
            sdkProvider.overrideWith((ref) async => null),
          ],
        );
        addTearDown(() async {
          await container.read(editorProvider.notifier).closeProject();
          container.dispose();
          for (final d in [project, appData]) {
            try {
              d.deleteSync(recursive: true);
            } on FileSystemException {
              // Windows may still hold a handle; temp dirs are cleaned later.
            }
          }
        });
        final files = templateFromDisk(t.id);
        await writeTemplate(
          project.path,
          'counter_app',
          files,
          translations: pt ? ptTranslations : null,
        );
        final ctrl = container.read(editorProvider.notifier);
        expect(await ctrl.openProject(project.path), isTrue);
        final s = container.read(editorProvider);

        for (final f in s.parsed.values) {
          expect(f.syntaxErrors, isEmpty, reason: f.path);
        }
        final pageFiles = files.keys.where((k) => k.startsWith('lib/pages/')).length;
        final compFiles = files.keys.where((k) => k.startsWith('lib/components/')).length;
        expect(s.pages, hasLength(pageFiles));
        expect(s.components, hasLength(compFiles));
        expect(s.pages.map((c) => c.name), contains(ctrl.homeClass));
        // One color system: the theme colors (AppTheme), no AppColors.
        expect(ctrl.appColors, isNull);
        expect(ctrl.flutterFlowTheme!.modes['Tema claro']!.map((c) => c.name), contains('primary'));
        for (final f in s.buffers.values) {
          expect(f, isNot(contains('AppColors')));
        }
        expect(ctrl.appState!.vars.map((v) => v.name), contains('userName'));
        final test = File(p.join(project.path, 'test', 'widget_test.dart')).readAsStringSync();
        expect(test, contains("import 'package:counter_app/main.dart';"));
        if (pt) {
          final login = s.buffers[p.join(project.path, 'lib', 'pages', 'login_page.dart')]!;
          expect(login, contains("'Entrar'"));
          expect(login, isNot(contains("'Sign in'")));
        }
      });
    }
  }
}
