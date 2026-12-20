import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/project/push_notifications.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Configurações do app › Notificações push: the helper file, its start in
/// main(), Android's permission and the "Notificação push" blocks.
void main() {
  const config = PushConfig(
    projectId: 'meu-app-1234',
    messagingSenderId: '123456789012',
    apiKey: 'AIzaExemplo',
    androidAppId: '1:123456789012:android:abc',
  );

  test('the file is valid Dart and reads back the same', () {
    final src = pushSource(config);
    expect(parseDartFile(pushFile, src).hasErrors, isFalse);
    final back = readPush(src)!;
    expect(back.projectId, config.projectId);
    expect(back.messagingSenderId, config.messagingSenderId);
    expect(back.apiKey, config.apiKey);
    expect(back.androidAppId, config.androidAppId);
    expect(back.iosAppId, '');
    expect(back.isComplete, isTrue);
    expect(const PushConfig(projectId: 'x').isComplete, isFalse);
    expect(readPush('class Outra {}'), isNull);
  });

  test('main(): every usual shape gets the start before runApp, once', () {
    const uri = 'notifications/push_notifications.dart';
    for (final main in [
      "import 'a.dart';\n\nvoid main() {\n  runApp(const App());\n}\n",
      "import 'a.dart';\n\nvoid main() => runApp(const App());\n",
      "import 'a.dart';\n\nFuture<void> main() async {\n  WidgetsFlutterBinding.ensureInitialized();\n  await x();\n  runApp(const App());\n}\n",
      "import 'a.dart';\n\nvoid main() async {\n  runApp(const App());\n}\n",
    ]) {
      final out = addPushInit(main, uri)!;
      expect(parseDartFile('lib/main.dart', out).hasErrors, isFalse, reason: out);
      expect(out, contains('Future<void> main() async {'));
      expect(out, contains("import '$uri';"));
      expect('WidgetsFlutterBinding.ensureInitialized();'.allMatches(out), hasLength(1));
      expect(
        out.indexOf('await PushNotifications.init();'),
        greaterThan(out.indexOf('ensureInitialized')),
      );
      expect(out.indexOf('await PushNotifications.init();'), lessThan(out.indexOf('runApp(')));
      // Already there: untouched.
      expect(addPushInit(out, uri), out);
    }
    expect(addPushInit('int x = 1;', uri), isNull);
  });

  test("Android's notification permission is added once", () {
    const manifest =
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <application android:label="x"/>\n</manifest>\n';
    final out = addPostNotifications(manifest);
    expect(out, contains('android.permission.POST_NOTIFICATIONS'));
    expect(out.indexOf('POST_NOTIFICATIONS'), lessThan(out.indexOf('<application')));
    expect(addPostNotifications(out), out);
  });

  test('turned on in a project and used by actions', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_pu_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    expect(ctrl.pushConfig, isNull);
    expect(ctrl.pushStartsInMain, isFalse);
    expect(await ctrl.savePush(config), isNull);
    expect(ctrl.pushConfig!.projectId, 'meu-app-1234');
    expect(ctrl.pushStartsInMain, isTrue);
    String src(String rel) =>
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, rel))]!;
    expect(src('lib/main.dart'), contains("import 'notifications/push_notifications.dart';"));
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    // Saving again changes the values, not main().
    expect(
      await ctrl.savePush(
        const PushConfig(projectId: 'outro', messagingSenderId: '1', apiKey: 'k', iosAppId: 'i'),
      ),
      isNull,
    );
    expect(ctrl.pushConfig!.projectId, 'outro');
    expect('PushNotifications.init()'.allMatches(src('lib/main.dart')), hasLength(1));

    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('AppButton')!.template);
    ctrl.setAction(c.read(editorProvider).selected!.id, ActionTrigger.tap, const [
      ActionStep(StepKind.push, title: 'permission', value: 'permitiu'),
      ActionStep(StepKind.push, title: 'token', value: 'tokenPush'),
      ActionStep(StepKind.push, title: 'subscribe', text: 'promocoes'),
    ]);
    final home = src('lib/pages/home_page.dart');
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    expect(home, contains("import '../notifications/push_notifications.dart';"));
    expect(home, contains('bool? permitiu;'));
    expect(home, contains('String? tokenPush;'));
    expect(home, contains("await PushNotifications.subscribe('promocoes');"));
    await ctrl.closeProject();
    c.dispose();
  });
}
