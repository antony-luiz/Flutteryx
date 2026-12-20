import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/build_options.dart';

void main() {
  test('obfuscation: off by default, saved per project, not on the web', () {
    final dir = Directory.systemTemp.createTempSync('loom_build_');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(BuildOptions.read(dir.path).obfuscate, isFalse);
    expect(BuildOptions.read(dir.path).argsFor('apk'), isEmpty);
    const BuildOptions(obfuscate: true).write(dir.path);
    final o = BuildOptions.read(dir.path);
    expect(o.obfuscate, isTrue);
    expect(o.argsFor('apk'), ['--obfuscate', '--split-debug-info=build/debug-info/android']);
    expect(o.argsFor('appbundle'), ['--obfuscate', '--split-debug-info=build/debug-info/android']);
    expect(o.argsFor('windows'), ['--obfuscate', '--split-debug-info=build/debug-info/windows']);
    expect(o.argsFor('web'), isEmpty);
  });
}
