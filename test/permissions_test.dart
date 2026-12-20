import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n_en.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/project/permissions.dart';
import 'package:flutterloom/features/app_settings/permissions_page.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

const _manifest = '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET"/>

    <application android:label="app">
    </application>
</manifest>
''';

const _plist = '''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
\t<key>CFBundleName</key>
\t<string>app</string>
</dict>
</plist>
''';

/// Configurações do app › Permissões and the action "Pedir permissão".
void main() {
  test('permissions file, manifest and Info.plist', () {
    var util = setPermissionInUtil(ffPermissionsSource, AppPermission.camera, true);
    util = setPermissionInUtil(util, AppPermission.location, true);
    expect(util, contains('final cameraPermission = Permission.camera;'));
    expect(util, contains('final locationPermission = Permission.location;'));
    expect(parseDartFile('p.dart', util).hasErrors, isFalse);
    var manifest = setAndroidPermission(_manifest, AppPermission.camera, true);
    expect(manifest, contains('android.permission.CAMERA'));
    expect(enabledPermissions(util, manifest), {AppPermission.camera, AppPermission.location});
    final plist = setIosPermission(_plist, AppPermission.camera, 'Para ler o QR & códigos');
    expect(plist, contains('<key>NSCameraUsageDescription</key>'));
    expect(iosPermissionMessage(plist, AppPermission.camera), 'Para ler o QR & códigos');
    expect(plist.indexOf('NSCamera') < plist.lastIndexOf('</dict>'), isTrue);
    // Off again: everything goes.
    util = setPermissionInUtil(util, AppPermission.camera, false);
    manifest = setAndroidPermission(manifest, AppPermission.camera, false);
    expect(util, isNot(contains('cameraPermission')));
    expect(manifest, isNot(contains('CAMERA')));
    expect(setIosPermission(plist, AppPermission.camera, null), _plist);
  });

  test('request permission action, both ways', () {
    const step = ActionStep(StepKind.permission, field: 'cameraPermission');
    expect(step.toDart(), 'await requestPermission(cameraPermission);');
    final fn =
        parseExpression('() async { await requestPermission(cameraPermission); }')! as ExprFunction;
    final back = (parseFlow(fn).nodes.single as FlowAction).step;
    expect((back.kind, back.field), (StepKind.permission, 'cameraPermission'));
  });

  test('editor: turned on writes the three places; off takes them away', () async {
    final project = copyFixture('nav_app');
    final manifest =
        File(p.join(project.path, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'))
          ..createSync(recursive: true)
          ..writeAsStringSync(_manifest);
    final plist = File(p.join(project.path, 'ios', 'Runner', 'Info.plist'))
      ..createSync(recursive: true)
      ..writeAsStringSync(_plist);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    await ctrl.setPermission(AppPermission.camera, true);
    await ctrl.setPermissionMessage(AppPermission.camera, 'Para tirar fotos');
    final util = c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, appPermissionsFile))]!;
    expect(util, contains('final cameraPermission = Permission.camera;'));
    expect(manifest.readAsStringSync(), contains('android.permission.CAMERA'));
    expect(ctrl.permissionMessage(AppPermission.camera), 'Para tirar fotos');
    expect(ctrl.permissions, {AppPermission.camera});
    await ctrl.setPermission(AppPermission.camera, false);
    expect(ctrl.permissions, isEmpty);
    expect(manifest.readAsStringSync(), isNot(contains('CAMERA')));
    expect(plist.readAsStringSync(), isNot(contains('NSCamera')));
    await ctrl.closeProject();
  });

  test('custom: what is in the files, named and grouped', () {
    final manifest = _manifest.replaceFirst('\n\n', '''

    <uses-permission android:name="android.permission.VIBRATE"/>
    <uses-permission android:name="com.android.vending.BILLING" />
    <uses-permission android:name="android.permission.BODY_SENSORS"/>
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="com.x.AD_ID" tools:node="remove"/>
    <!-- <uses-permission android:name="android.permission.NFC"/> -->

''');
    final plist = setIosMessage(_plist, [
      'NSMotionUsageDescription',
      'NFCReaderUsageDescription',
    ], 'x');
    final util = setPermissionVariable(
      setPermissionInUtil(ffPermissionsSource, AppPermission.camera, true),
      'sensorsPermission',
      'Permission.sensors',
      true,
    );
    final found = customPermissions(util, manifest, plist, const [
      CustomPermission(name: 'Vibrar', android: ['VIBRATE']),
      CustomPermission(
        name: 'Alarme',
        type: 'scheduleExactAlarm',
        android: ['SCHEDULE_EXACT_ALARM'],
      ),
    ]);
    expect(
      [for (final x in found) (x.name, x.variable, x.android.join(), x.ios.join(), x.enabled)],
      [
        ('Vibrar', null, 'VIBRATE', '', true),
        ('Alarme', 'scheduleExactAlarmPermission', 'SCHEDULE_EXACT_ALARM', '', false),
        (
          'Sensores do corpo e movimento',
          'sensorsPermission',
          'BODY_SENSORS',
          'NSMotionUsageDescription',
          true,
        ),
        ('com.android.vending.BILLING', null, 'com.android.vending.BILLING', '', true),
        ('NFCReaderUsageDescription', null, '', 'NFCReaderUsageDescription', true),
      ],
    );
    expect(permissionLabel('sensorsPermission'), 'Sensores do corpo e movimento');
  });

  test('custom: what can not be saved', () {
    CustomPermission x({List<String> android = const [], List<String> ios = const []}) =>
        CustomPermission(name: 'x', android: android, ios: ios);
    expect(customPermissionError(x(), const []), isNotNull);
    expect(customPermissionError(x(android: ['VIBRATE']), const []), isNull);
    expect(customPermissionError(x(android: ['VIBRATE"/>']), const []), isNotNull);
    expect(customPermissionError(x(ios: ['NSMotion']), const []), isNotNull);
    expect(customPermissionError(x(android: ['INTERNET']), const []), isNotNull);
    expect(customPermissionError(x(android: ['CAMERA']), const []), contains('Câmera'));
    expect(
      customPermissionError(x(android: ['VIBRATE']), [
        x(android: ['VIBRATE']),
      ]),
      isNotNull,
    );
    expect(permissionNames('android.permission.VIBRATE, WAKE_LOCK VIBRATE'), [
      'VIBRATE',
      'WAKE_LOCK',
    ]);
    // Every type has a name in English and does not repeat the fixed list.
    for (final t in permissionTypes) {
      expect(enStrings, contains(t.label));
      expect(
        customPermissionError(
          CustomPermission(name: t.label, type: t.type, android: t.android, ios: t.ios),
          const [],
        ),
        isNull,
      );
    }
  });

  testWidgets('custom: added, changed, turned off and deleted on the page', (tester) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final manifest =
        File(p.join(project.path, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'))
          ..createSync(recursive: true)
          ..writeAsStringSync(_manifest);
    final plist = File(p.join(project.path, 'ios', 'Runner', 'Info.plist'))
      ..createSync(recursive: true)
      ..writeAsStringSync(_plist);
    final names = File(p.join(project.path, '.flutteryx', 'permissions.json'));
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('loom_perm_')),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: PermissionsPage()),
        ),
      ),
    );
    // Until the page is done writing (its progress bar goes away).
    Future<void> settle() async {
      for (
        var i = 0;
        i < 6 || (i < 300 && find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
        i++
      ) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    String util() =>
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, appPermissionsFile))] ?? '';

    // Picking the type fills the rest.
    await tester.tap(find.text('+ Adicionar permissão'));
    await settle();
    await tester.tap(find.byKey(const ValueKey('perm-type')));
    await settle();
    await tester.tap(find.text('Sensores do corpo e movimento').last);
    await settle();
    await tester.enterText(find.byKey(const ValueKey('perm-name')), 'Passos');
    await tester.enterText(find.byKey(const ValueKey('perm-message')), 'Para contar & somar');
    await tester.tap(find.widgetWithText(FilledButton, 'Adicionar'));
    await settle();
    expect(find.text('Passos'), findsOneWidget);
    expect(util(), contains('final sensorsPermission = Permission.sensors;'));
    expect(manifest.readAsStringSync(), contains('android.permission.BODY_SENSORS"'));
    expect(plist.readAsStringSync(), contains('Para contar &amp; somar'));
    expect(ctrl.requestablePermissions, [('sensorsPermission', 'Passos')]);

    // Changed: another Android name, the message stays.
    await tester.tap(find.byIcon(TablerIcons.pencil));
    await settle();
    await tester.enterText(find.byKey(const ValueKey('perm-android')), 'VIBRATE');
    await tester.tap(find.widgetWithText(FilledButton, 'Salvar'));
    await settle();
    expect(manifest.readAsStringSync(), contains('VIBRATE'));
    expect(manifest.readAsStringSync(), isNot(contains('BODY_SENSORS')));
    expect(plist.readAsStringSync(), contains('Para contar &amp; somar'));
    expect('sensorsPermission'.allMatches(util()), hasLength(1));

    // Used by a page: it can't go away.
    final home = c.read(editorProvider).pages.firstWhere((x) => x.name == 'HomePage').file;
    final source = c.read(editorProvider).buffers[home]!;
    ctrl.setFileText(
      home,
      '$source\nFuture<void> ask() => requestPermission(sensorsPermission);\n',
    );
    final x = ctrl.customPermissionList.single;
    expect(await tester.runAsync(() => ctrl.setCustomPermission(x, null)), contains('home_page'));
    expect(util(), contains('sensorsPermission'));
    ctrl.setFileText(home, source);

    // Off: out of the project, still in the list.
    await tester.runAsync(() => ctrl.setCustomPermission(x, x, on: false));
    await settle();
    expect(find.text('Passos'), findsOneWidget);
    expect(ctrl.requestablePermissions, isEmpty);
    expect(manifest.readAsStringSync(), _manifest);
    expect(plist.readAsStringSync(), _plist);
    expect(util(), isNot(contains('sensorsPermission')));
    await tester.runAsync(() => ctrl.setCustomPermission(ctrl.customPermissionList.single, x));
    await settle();

    // Deleted: nothing stays.
    await tester.tap(find.byIcon(TablerIcons.trash));
    await settle();
    await tester.tap(find.widgetWithText(FilledButton, 'OK'));
    await settle();
    expect(find.text('Passos'), findsNothing);
    expect(manifest.readAsStringSync(), _manifest);
    expect(plist.readAsStringSync(), _plist);
    expect(util(), isNot(contains('sensorsPermission')));
    expect(names.existsSync(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => ctrl.closeProject());
  });
}
