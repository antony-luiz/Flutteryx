import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../toolchain/toolchain.dart';

/// A located Flutter SDK.
class FlutterSdk {
  const FlutterSdk(this.root, {this.version});

  final String root;

  /// Framework version (`3.47.1`), when known.
  final String? version;

  String get flutterExecutable =>
      p.join(root, 'bin', Platform.isWindows ? 'flutter.bat' : 'flutter');

  String get dartSdk => p.join(root, 'bin', 'cache', 'dart-sdk');

  bool get isValid => File(flutterExecutable).existsSync();

  /// Whether `Row`/`Column` support `spacing:` (Flutter 3.27+).
  bool get supportsFlexSpacing {
    final v = version;
    if (v == null) return true;
    final parts = v.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    if (parts.length < 2) return true;
    return parts[0] > 3 || (parts[0] == 3 && parts[1] >= 27);
  }

  FlutterSdk withVersion(String? v) => FlutterSdk(root, version: v);
}

/// Locates the SDK: user setting → `FLUTTER_ROOT` → `where flutter`.
Future<FlutterSdk?> locateFlutterSdk({String? configured}) async {
  final candidates = <String>[
    if (configured != null && configured.isNotEmpty) configured,
    ?Platform.environment['FLUTTER_ROOT'],
  ];
  for (final c in candidates) {
    final sdk = FlutterSdk(c);
    if (sdk.isValid) return sdk;
  }
  try {
    final r = await Process.run(Platform.isWindows ? 'where' : 'which', [
      'flutter',
    ], runInShell: true);
    if (r.exitCode == 0) {
      for (final line in LineSplitter.split(r.stdout as String)) {
        final exe = line.trim();
        if (exe.isEmpty) continue;
        // <root>\bin\flutter(.bat)
        final root = p.dirname(p.dirname(exe));
        final sdk = FlutterSdk(root);
        if (sdk.isValid) return sdk;
      }
    }
  } catch (_) {}
  return null;
}

/// Reads the framework version with `flutter --version --machine`.
Future<FlutterSdk> withVersion(FlutterSdk sdk) async {
  // Cheap path: the `version` file at the SDK root (absent on newer SDKs).
  final vf = File(p.join(sdk.root, 'version'));
  if (vf.existsSync()) {
    return sdk.withVersion(vf.readAsStringSync().trim());
  }
  final cached = File(p.join(sdk.root, 'bin', 'cache', 'flutter.version.json'));
  if (cached.existsSync()) {
    try {
      final j = jsonDecode(cached.readAsStringSync());
      if (j is Map && j['frameworkVersion'] is String) {
        return sdk.withVersion(j['frameworkVersion'] as String);
      }
    } catch (_) {}
  }
  try {
    final r = await Process.run(
      sdk.flutterExecutable,
      ['--version', '--machine'],
      runInShell: true,
      environment: toolEnvironment(),
      stdoutEncoding: utf8,
    );
    final out = r.stdout as String;
    final start = out.indexOf('{');
    if (start >= 0) {
      final j = jsonDecode(out.substring(start));
      if (j is Map && j['frameworkVersion'] is String) {
        return sdk.withVersion(j['frameworkVersion'] as String);
      }
    }
  } catch (_) {}
  return sdk;
}
