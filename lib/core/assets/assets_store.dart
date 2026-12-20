import 'dart:io';

import 'package:path/path.dart' as p;

enum AssetKind { image, font, animation, audio, other }

/// A file under the project's `assets/` folder.
class AssetItem {
  const AssetItem({required this.path, required this.rel, required this.kind, required this.size});

  /// Absolute path.
  final String path;

  /// Path used in code (`assets/images/logo.png`, forward slashes).
  final String rel;
  final AssetKind kind;
  final int size;

  String get name => p.basename(path);
}

AssetKind kindOf(String file) {
  final e = p.extension(file).toLowerCase();
  if (const {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp', '.svg', '.ico'}.contains(e)) {
    return AssetKind.image;
  }
  if (const {'.ttf', '.otf'}.contains(e)) return AssetKind.font;
  if (const {'.json', '.riv', '.lottie'}.contains(e)) return AssetKind.animation;
  if (const {'.mp3', '.wav', '.ogg', '.m4a', '.aac'}.contains(e)) return AssetKind.audio;
  return AssetKind.other;
}

/// Folder new files of [kind] are copied to.
String folderFor(AssetKind kind) => switch (kind) {
  AssetKind.image => 'assets/images',
  AssetKind.font => 'assets/fonts',
  AssetKind.animation => 'assets/animations',
  AssetKind.audio => 'assets/sounds',
  AssetKind.other => 'assets/files',
};

/// Every file under `<root>/assets`, sorted by folder then name.
List<AssetItem> listAssets(String root) {
  final dir = Directory(p.join(root, 'assets'));
  if (!dir.existsSync()) return const [];
  final out = <AssetItem>[];
  for (final f in dir.listSync(recursive: true).whereType<File>()) {
    if (p.basename(f.path).startsWith('.')) continue;
    out.add(
      AssetItem(
        path: f.path,
        rel: p.relative(f.path, from: root).replaceAll(r'\', '/'),
        kind: kindOf(f.path),
        size: f.lengthSync(),
      ),
    );
  }
  out.sort((a, b) => a.rel.toLowerCase().compareTo(b.rel.toLowerCase()));
  return out;
}

/// Adds `- <dir>/` under `flutter: assets:` in pubspec.yaml text (creating
/// the `assets:` list when needed). Returns the text unchanged if the
/// folder (or a parent) is already declared.
String ensurePubspecAssetDir(String pubspec, String dir) {
  final folder = dir.endsWith('/') ? dir : '$dir/';
  final eol = pubspec.contains('\r\n') ? '\r\n' : '\n';
  final lines = pubspec.split(RegExp(r'\r?\n'));
  final flutterIdx = lines.indexWhere((l) => RegExp(r'^flutter:\s*(#.*)?$').hasMatch(l));
  if (flutterIdx < 0) {
    return '${pubspec.trimRight()}$eol${eol}flutter:$eol  assets:$eol    - $folder$eol';
  }
  // End of the `flutter:` block: next non-indented, non-empty line.
  var end = lines.length;
  for (var i = flutterIdx + 1; i < lines.length; i++) {
    final l = lines[i];
    if (l.trim().isEmpty || l.trimLeft().startsWith('#')) continue;
    if (!l.startsWith(' ') && !l.startsWith('\t')) {
      end = i;
      break;
    }
  }
  final assetsIdx = lines.indexWhere(
    (l) => RegExp(r'^\s+assets:\s*(#.*)?$').hasMatch(l),
    flutterIdx + 1,
  );
  if (assetsIdx >= 0 && assetsIdx < end) {
    final indent = '${lines[assetsIdx].substring(0, lines[assetsIdx].indexOf('assets:'))}  ';
    var last = assetsIdx;
    for (var i = assetsIdx + 1; i < end; i++) {
      final t = lines[i].trim();
      if (t.startsWith('- ')) {
        final declared = t.substring(2).trim().replaceAll('"', '').replaceAll("'", '');
        if (declared == folder || (declared.endsWith('/') && folder.startsWith(declared))) {
          return pubspec;
        }
        last = i;
      } else if (t.isNotEmpty && !t.startsWith('#')) {
        break;
      }
    }
    lines.insert(last + 1, '$indent- $folder');
  } else {
    lines.insert(flutterIdx + 1, '  assets:');
    lines.insert(flutterIdx + 2, '    - $folder');
  }
  return lines.join(eol);
}

/// A name not used yet in [dir] (`logo.png`, `logo_1.png`...).
String freeName(String dir, String fileName) {
  var candidate = fileName;
  final base = p.basenameWithoutExtension(fileName);
  final ext = p.extension(fileName);
  for (var i = 1; File(p.join(dir, candidate)).existsSync(); i++) {
    candidate = '${base}_$i$ext';
  }
  return candidate;
}
