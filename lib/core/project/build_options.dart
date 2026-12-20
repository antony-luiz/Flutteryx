import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'app_config.dart';

/// Options of the project's production builds (Configurações do app ›
/// Build), kept in `.flutteryx/build.json`.
class BuildOptions {
  const BuildOptions({this.obfuscate = false});

  static const file = '.flutteryx/build.json';

  /// `--obfuscate --split-debug-info=…` in `flutter build` (not on the web,
  /// which doesn't take it).
  final bool obfuscate;

  /// Where the symbols of an obfuscated build of [target] go (inside the
  /// project), to read the errors of the published app.
  static String debugInfoDir(String target) =>
      'build/debug-info/${platformOfBuild(target) ?? target}';

  /// Whether `flutter build [target]` can be obfuscated.
  static bool canObfuscate(String target) => target != 'web';

  /// Extra arguments of `flutter build [target]`.
  List<String> argsFor(String target) => obfuscate && canObfuscate(target)
      ? ['--obfuscate', '--split-debug-info=${debugInfoDir(target)}']
      : const [];

  /// Never fails: a missing or invalid file means the defaults.
  static BuildOptions read(String root) {
    try {
      final j = jsonDecode(File(p.join(root, file)).readAsStringSync());
      if (j is! Map) return const BuildOptions();
      return BuildOptions(obfuscate: j['obfuscate'] == true);
    } catch (_) {
      return const BuildOptions();
    }
  }

  void write(String root) {
    final f = File(p.join(root, file))..parent.createSync(recursive: true);
    f.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({'obfuscate': obfuscate})}\n',
    );
  }
}
