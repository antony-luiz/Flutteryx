import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/extra_actions.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/project/app_biometrics.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// "Confirmar com biometria" (true / false) and "Pegar a localização":
/// the statements, their helpers, the result fields, reading them back, and
/// what the app needs (permissions, FragmentActivity on Android).
void main() {
  test('the blocks write their code and read back the same', () {
    for (final s in const [
      ActionStep(StepKind.biometrics, code: "'Confirme o pagamento'", value: 'ok'),
      ActionStep(StepKind.biometrics, code: defaultBiometricReason),
      ActionStep(StepKind.location, value: 'local'),
      ActionStep(StepKind.location, title: 'latlng', value: '_model.ponto'),
    ]) {
      final back = recogniseExtra(s.toDart())!;
      expect((back.kind, back.code, back.title, back.value), (s.kind, s.code, s.title, s.value));
    }
    expect(
      const ActionStep(StepKind.biometrics, value: 'ok').toDart(),
      "ok = await AppBiometrics.confirm('Confirme para continuar');",
    );
    expect(
      const ActionStep(StepKind.location, title: 'latlng').toDart(),
      'await AppLocation.currentLatLng();',
    );
  });

  test('FragmentActivity for local_auth, Kotlin and Java', () {
    const kt =
        'package com.example.app\n\n'
        'import io.flutter.embedding.android.FlutterActivity\n\n'
        'class MainActivity : FlutterActivity()\n';
    final out = withFragmentActivity(kt);
    expect(out, contains('import io.flutter.embedding.android.FlutterFragmentActivity'));
    expect(out, contains('class MainActivity : FlutterFragmentActivity()'));
    expect(withFragmentActivity(out), out);
    const java = 'public class MainActivity extends FlutterActivity {}';
    expect(
      withFragmentActivity(java),
      'public class MainActivity extends FlutterFragmentActivity {}',
    );
  });

  test('used on a page: helpers, results, permissions and MainActivity', () async {
    final project = copyFixture('nav_app');
    void write(String rel, String text) => File(p.join(project.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write(
      'android/app/src/main/AndroidManifest.xml',
      '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
          '    <application android:label="nav">\n    </application>\n</manifest>\n',
    );
    write(
      'android/app/src/main/kotlin/com/example/nav_app/MainActivity.kt',
      'package com.example.nav_app\n\nimport io.flutter.embedding.android.FlutterActivity\n\n'
          'class MainActivity : FlutterActivity()\n',
    );
    write(
      'ios/Runner/Info.plist',
      '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n'
          '\t<key>CFBundleName</key>\n\t<string>nav</string>\n</dict>\n</plist>\n',
    );
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('loom_dev_')),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    String home() => c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;
    LoomNode first(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);
    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('RefreshIndicator')!.template);
    ctrl.setAction(first('RefreshIndicator').id, ActionTrigger.tap, const [
      ActionStep(StepKind.biometrics, code: "'Confirme para ver'", value: 'confirmado'),
      ActionStep(StepKind.location, value: 'local'),
    ]);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    final flat = home().replaceAll(RegExp(r'\s+'), '');
    expect(flat, contains("confirmado=awaitAppBiometrics.confirm('Confirmeparaver');"));
    expect(flat, contains('local=awaitAppLocation.current();'));
    expect(home(), contains("import '../backend/app_biometrics.dart';"));
    expect(home(), contains("import '../backend/app_location.dart';"));
    expect(home(), contains('bool? confirmado;'));
    expect(home(), contains('Position? local;'));
    String? buffer(String rel) =>
        c.read(editorProvider).buffers[p.normalize(p.join(project.path, rel))];
    expect(buffer('lib/backend/app_biometrics.dart'), contains('class AppBiometrics'));
    expect(buffer('lib/backend/app_location.dart'), contains('Future<Position?> current()'));
    // Read back from the page, the blocks are the same.
    final flow = parseFlow(actionsOf(first('RefreshIndicator'))[ActionTrigger.tap]);
    expect(
      [for (final n in flow.nodes) (n as FlowAction).step.kind],
      [StepKind.biometrics, StepKind.location],
    );

    // What the app needs, written in the background.
    final manifest = File(p.join(project.path, 'android/app/src/main/AndroidManifest.xml'));
    final plist = File(p.join(project.path, 'ios/Runner/Info.plist'));
    final activity = File(
      p.join(project.path, 'android/app/src/main/kotlin/com/example/nav_app/MainActivity.kt'),
    );
    for (var i = 0; i < 300; i++) {
      final m = manifest.readAsStringSync();
      if (m.contains('USE_BIOMETRIC') &&
          m.contains('ACCESS_FINE_LOCATION') &&
          activity.readAsStringSync().contains('FlutterFragmentActivity')) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(manifest.readAsStringSync(), contains('android.permission.USE_BIOMETRIC'));
    expect(manifest.readAsStringSync(), contains('android.permission.ACCESS_FINE_LOCATION'));
    expect(plist.readAsStringSync(), contains('NSFaceIDUsageDescription'));
    expect(plist.readAsStringSync(), contains('NSLocationWhenInUseUsageDescription'));
    expect(activity.readAsStringSync(), contains('class MainActivity : FlutterFragmentActivity()'));
    // Location asks for its permission itself: no permission_handler file.
    expect(buffer('lib/widgets/app_permissions.dart'), isNull);
    await ctrl.closeProject();
    c.dispose();
  });
}
