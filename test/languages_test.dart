import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/codec/expr_eval.dart' show PreviewTranslations;
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/i18n/translations.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/project/pubspec_deps.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Languages of the app: FlutterFlow's internationalization.dart and the
/// Flutteryx file, texts made translatable, the preview and the action.
void main() {
  test('FlutterFlow translations: read, changed and written back', () {
    const ff = '''
class FFLocalizations {
  static List<String> languages() => ['pt', 'en'];

  String getVariableText({
    String? ptText = '',
    String? enText = '',
  }) =>
      [ptText, enText][languageIndex] ?? '';
}

final kTranslationsMap = <Map<String, Map<String, String>>>[
  // homePRIN
  {
    'uveoftk8': {
      'pt': 'Início',
      'en': 'Home',
    },
  },
  // aconta
  {
    'ikkuojyx': {
      'pt': 'E-mail',
      'en': '',
    },
  },
].reduce((a, b) => a..addAll(b));
''';
    final t = parseTranslations(ff)!;
    expect(t.languages, ['pt', 'en']);
    expect(t.groups.map((g) => g.name), ['homePRIN', 'aconta']);
    expect(t.text('ikkuojyx')!.values['pt'], 'E-mail');
    t.languages.add('es');
    t.text('ikkuojyx')!.values['es'] = "Correo 'x'";
    final out = writeTranslations(ff, t);
    expect(out, contains("languages() => ['pt', 'en', 'es']"));
    expect(out, contains("String? esText = ''"));
    expect(out, contains('.reduce((a, b) => a..addAll(b));'));
    expect(parseDartFile('i.dart', out).hasErrors, isFalse);
    final back = parseTranslations(out)!;
    expect(back.text('ikkuojyx')!.values['es'], "Correo 'x'");
    expect(
      translatedKeyOf("FFLocalizations.of(context).getText('ikkuojyx' /* Email */)"),
      'ikkuojyx',
    );
    expect(parseDartFile('a.dart', appTranslationsSource(['pt', 'en'])).hasErrors, isFalse);
  });

  test('language action: FlutterFlow and Flutteryx forms', () {
    expect(
      const ActionStep(StepKind.language, title: 'en', named: true).toDart(),
      "setAppLanguage(context, 'en');",
    );
    expect(const ActionStep(StepKind.language, title: 'es').toDart(), "AppLanguage.set('es');");
    final fn = parseExpression("() { AppLanguage.set('es'); }")! as ExprFunction;
    final step = parseSteps(fn).single;
    expect((step.kind, step.title), (StepKind.language, 'es'));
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

    String file(String rel) =>
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, rel))]!;

    test('languages on, texts translatable, edited, shown in the preview', () async {
      expect(ctrl.translations, isNull);
      expect(ctrl.enableLanguages(['pt', 'en']), isNull);
      expect(file('lib/main.dart'), contains('AppLanguage.locale'));
      expect(file('lib/main.dart'), contains('app_translations.dart'));
      // Calendar, pickers and "OK"/"Cancel" follow the app's language too.
      expect(file('lib/main.dart'), contains('GlobalMaterialLocalizations.delegate'));
      expect(file('lib/main.dart'), contains('flutter_localizations/flutter_localizations.dart'));
      expect(parseDartFile('main.dart', file('lib/main.dart')).hasErrors, isFalse);
      expect(ctrl.previewLocale, const Locale('pt'));
      expect(ctrl.translations!.languages, ['pt', 'en']);

      final before = ctrl.fixedTextsOf('HomePage');
      expect(before, greaterThan(0));
      expect(ctrl.makeTextsTranslatable('HomePage'), before);
      expect(ctrl.fixedTextsOf('HomePage'), 0);
      final page = file('lib/pages/home_page.dart');
      expect(page, contains('AppTranslations.of(context).getText('));
      expect(page, contains('app_translations.dart'));
      expect(parseDartFile('home_page.dart', page).hasErrors, isFalse);

      final t = ctrl.translations!;
      final x = t.groups.single.texts.first;
      expect(x.values['pt'], isNotEmpty);
      expect(PreviewTranslations.of(x.key), x.values['pt']);
      ctrl.setTranslation(x.key, 'en', 'Welcome');
      ctrl.setPreviewLanguage('en');
      expect(PreviewTranslations.of(x.key), 'Welcome');
      expect(ctrl.previewLocale, const Locale('en'));

      ctrl.addLanguage('es');
      expect(ctrl.translations!.languages, ['pt', 'en', 'es']);
      ctrl.setPrimaryLanguage('en');
      expect(ctrl.translations!.languages.first, 'en');
      ctrl.removeLanguage('es');
      expect(ctrl.translations!.languages, ['en', 'pt']);
      await ctrl.pubspecWrites;
      expect(parseDartFile('t.dart', file('lib/l10n/app_translations.dart')).hasErrors, isFalse);
    });

    test('the app gets flutter_localizations and builds clean (analyze)', () async {
      expect(ctrl.enableLanguages(['pt', 'en']), isNull);
      await ctrl.pubspecWrites;
      final pubspec = File(p.join(project.path, 'pubspec.yaml')).readAsStringSync();
      expect(pubspec, contains('flutter_localizations:'));
      expect(await ctrl.save(), isTrue);
      final get = await Process.run(
        'flutter',
        ['pub', 'get', '--offline'],
        workingDirectory: project.path,
        runInShell: true,
      );
      expect(get.exitCode, 0, reason: '${get.stdout}\n${get.stderr}');
      final r = await Process.run(
        'flutter',
        ['analyze', '--no-pub', 'lib/main.dart'],
        workingDirectory: project.path,
        runInShell: true,
      );
      expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}\n${r.stderr}');
    }, timeout: const Timeout(Duration(minutes: 4)));
  });

  test('an app wired before gets the widget texts in its language', () {
    const old =
        'localizationsDelegates: const [AppTranslationsDelegate(), '
        'FallbackMaterialLocalizationDelegate()]';
    expect(addGlobalDelegates(old), contains('AppTranslationsDelegate(), $globalDelegates'));
    expect(addGlobalDelegates(addGlobalDelegates(old)!), isNull);
    const pubspec = 'name: a\ndependencies:\n  flutter:\n    sdk: flutter\n';
    final out = setSdkDep(pubspec, 'flutter_localizations');
    expect(out, contains('flutter_localizations:\n    sdk: flutter'));
    expect(setSdkDep(out, 'flutter_localizations'), out);
  });

  test('check: languages without the widget texts is a warning', () {
    const old = '''
import 'package:flutter/material.dart';
void main() => runApp(const MaterialApp(localizationsDelegates: [AppTranslationsDelegate()]));
''';
    final issues = checkSources({'lib/main.dart': old}).issues;
    expect(issues.where((x) => x.message.contains('GlobalMaterialLocalizations')), hasLength(1));
    final fixed = addGlobalDelegates(old.replaceFirst('Delegate()]', 'Delegate(), ]'))!;
    expect(
      checkSources({'lib/main.dart': fixed}).issues
          .where((x) => x.message.contains('GlobalMaterialLocalizations')),
      isEmpty,
    );
  });
}
