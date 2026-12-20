@Tags(['cli'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';
import 'package:flutterloom/core/project/app_biometrics.dart';
import 'package:flutterloom/core/project/app_location.dart';
import 'package:path/path.dart' as p;

/// The code of "Confirmar com biometria" and "Pegar a localização" (their
/// helpers, FlutterFlow's LatLng variant too, and the statements the blocks
/// write) compiles with the real local_auth and geolocator: `flutter
/// analyze` finds nothing.
void main() {
  test('biometrics and location compile with their packages', () async {
    final sdk = await locateFlutterSdk();
    expect(sdk, isNotNull);
    final flutter = p.join(sdk!.root, 'bin', 'flutter.bat');
    final root = p.join(Directory.systemTemp.createTempSync('loom_dev_').path, 'device_app');
    Future<ProcessResult> run(List<String> args) =>
        Process.run(flutter, args, workingDirectory: p.dirname(root), runInShell: true);
    var r = await run(['create', '--platforms=android,ios,web,windows', '-t', 'app', root]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    r = await Process.run(
      flutter,
      ['pub', 'add', 'local_auth', 'geolocator'],
      workingDirectory: root,
      runInShell: true,
    );
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');

    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write(appBiometricsFile, appBiometricsSource.trimLeft());
    write(appLocationFile, appLocationSource(flutterFlow: false).trimLeft());
    // FlutterFlow's variant, next to its LatLng.
    write('lib/flutter_flow/lat_lng.dart', '''
class LatLng {
  const LatLng(this.latitude, this.longitude);
  final double latitude;
  final double longitude;
}
''');
    write('lib/ff/app_location.dart', appLocationSource(flutterFlow: true).trimLeft());
    final bio = const ActionStep(
      StepKind.biometrics,
      code: "'Confirme para pagar'",
      value: 'confirmado',
    ).toDart();
    final loc = const ActionStep(StepKind.location, value: 'local').toDart();
    final latLng = const ActionStep(StepKind.location, title: 'latlng', value: 'ponto').toDart();
    write('lib/device_page.dart', '''
import 'package:flutter/material.dart';

import 'backend/app_biometrics.dart';
import 'backend/app_location.dart';
import 'ff/app_location.dart' as ff;

class DevicePage extends StatefulWidget {
  const DevicePage({super.key});

  @override
  State<DevicePage> createState() => _DevicePageState();
}

class _DevicePageState extends State<DevicePage> {
  bool? confirmado;
  Position? local;
  ff.LatLng? ponto;

  Future<void> _run() async {
    $bio
    $loc
    ${latLng.replaceFirst('AppLocation', 'ff.AppLocation')}
    if (confirmado == true && local != null && ponto != null) {
      debugPrint('\${local!.latitude} \${ponto!.longitude}');
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(onPressed: _run, child: const Text('ok'));
}
''');
    r = await Process.run(flutter, ['analyze', 'lib'], workingDirectory: root, runInShell: true);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
