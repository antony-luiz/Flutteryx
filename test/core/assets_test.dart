import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/assets/assets_store.dart';
import 'package:path/path.dart' as p;

void main() {
  test('pubspec: adds the folder to an existing assets list', () {
    const src =
        'name: x\nflutter:\n  uses-material-design: true\n  assets:\n    - assets/branding/\n\ndev:\n  a: 1\n';
    final out = ensurePubspecAssetDir(src, 'assets/images');
    expect(out, contains('    - assets/branding/\n    - assets/images/\n'));
    expect(ensurePubspecAssetDir(out, 'assets/images'), out);
  });

  test('pubspec: creates the assets list / flutter section', () {
    const src = 'name: x\nflutter:\n  uses-material-design: true\n';
    final out = ensurePubspecAssetDir(src, 'assets/images/');
    expect(
      out,
      contains('flutter:\n  assets:\n    - assets/images/\n  uses-material-design: true'),
    );
    final out2 = ensurePubspecAssetDir('name: x\n', 'assets/fonts');
    expect(out2, endsWith('flutter:\n  assets:\n    - assets/fonts/\n'));
  });

  test('pubspec: a declared parent folder covers subfolders', () {
    const src = 'flutter:\n  assets:\n    - assets/\n';
    expect(ensurePubspecAssetDir(src, 'assets/images'), src);
  });

  test('list, kinds and free names', () {
    final dir = Directory.systemTemp.createTempSync('loom_assets_');
    File(p.join(dir.path, 'assets', 'images', 'logo.png')).createSync(recursive: true);
    File(p.join(dir.path, 'assets', 'fonts', 'a.ttf')).createSync(recursive: true);
    final list = listAssets(dir.path);
    expect(list.map((a) => a.rel), ['assets/fonts/a.ttf', 'assets/images/logo.png']);
    expect(list.map((a) => a.kind), [AssetKind.font, AssetKind.image]);
    expect(freeName(p.join(dir.path, 'assets', 'images'), 'logo.png'), 'logo_1.png');
    expect(kindOf('assets/sounds/acerto.MP3'), AssetKind.audio);
    expect(folderFor(AssetKind.audio), 'assets/sounds');
    dir.deleteSync(recursive: true);
  });
}
