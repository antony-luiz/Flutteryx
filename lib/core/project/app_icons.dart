import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;

/// Generates launcher icons for every platform folder from one image,
/// like flutter_launcher_icons but offline (resized with the engine).
class IconGenerator {
  IconGenerator._(this._image);
  final ui.Image _image;

  static Future<IconGenerator> fromBytes(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return IconGenerator._(frame.image);
  }

  int get width => _image.width;
  int get height => _image.height;

  /// Square PNG of [size] px; the image is fitted (contain) and centered,
  /// over [background] when given (iOS icons can't be transparent).
  Future<Uint8List> png(int size, {ui.Color? background}) async {
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    final dst = ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
    if (background != null) canvas.drawRect(dst, ui.Paint()..color = background);
    final scale = size / (width > height ? width : height);
    final w = width * scale, h = height * scale;
    canvas.drawImageRect(
      _image,
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Rect.fromLTWH((size - w) / 2, (size - h) / 2, w, h),
      ui.Paint()
        ..filterQuality = ui.FilterQuality.high
        ..isAntiAlias = true,
    );
    final img = await rec.endRecording().toImage(size, size);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  }

  void dispose() => _image.dispose();

  /// App icon for Android, iOS, macOS and Windows folders that exist.
  /// Returns the relative paths written.
  Future<List<String>> writeAppIcons(String root) async {
    final out = <String>[];
    Future<void> write(String rel, Uint8List bytes) async {
      final f = File(p.join(root, rel));
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes);
      out.add(rel);
    }

    // Android: every mipmap density, for the launcher icon the manifest names.
    final res = Directory(p.join(root, 'android', 'app', 'src', 'main', 'res'));
    if (res.existsSync()) {
      final manifest = File(p.join(root, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'));
      final m = manifest.existsSync()
          ? RegExp(r'android:icon="@mipmap/(\w+)"').firstMatch(manifest.readAsStringSync())
          : null;
      final name = m?.group(1) ?? 'ic_launcher';
      const densities = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192};
      for (final e in densities.entries) {
        final bytes = await png(e.value);
        await write('android/app/src/main/res/mipmap-${e.key}/$name.png', bytes);
        final round = 'android/app/src/main/res/mipmap-${e.key}/${name}_round.png';
        if (File(p.join(root, round)).existsSync()) await write(round, bytes);
      }
    }
    // iOS / macOS: the sizes listed in AppIcon.appiconset/Contents.json.
    for (final (platform, opaque) in [('ios', true), ('macos', false)]) {
      final set = p.join(root, platform, 'Runner', 'Assets.xcassets', 'AppIcon.appiconset');
      final contents = File(p.join(set, 'Contents.json'));
      if (!contents.existsSync()) continue;
      final json = jsonDecode(contents.readAsStringSync());
      final images = json is Map ? json['images'] : null;
      if (images is! List) continue;
      final done = <String>{};
      for (final im in images.whereType<Map>()) {
        final file = im['filename'] as String?;
        if (file == null || !done.add(file)) continue;
        final size = double.tryParse((im['size'] as String? ?? '').split('x').first);
        final scale = int.tryParse((im['scale'] as String? ?? '1x').replaceAll('x', '')) ?? 1;
        if (size == null) continue;
        final px = (size * scale).round();
        final bytes = await png(px, background: opaque ? const ui.Color(0xFFFFFFFF) : null);
        await write(p.relative(p.join(set, file), from: root).replaceAll(r'\', '/'), bytes);
      }
    }
    // Windows: a multi-size .ico (PNG entries).
    if (Directory(p.join(root, 'windows', 'runner', 'resources')).existsSync()) {
      final sizes = [16, 24, 32, 48, 64, 128, 256];
      final pngs = [for (final s in sizes) await png(s)];
      await write('windows/runner/resources/app_icon.ico', buildIco(sizes, pngs));
    }
    return out;
  }

  /// Web favicon and PWA icons, keeping the size of each existing file.
  Future<List<String>> writeWebIcons(String root) async {
    final out = <String>[];
    final web = Directory(p.join(root, 'web'));
    if (!web.existsSync()) return out;
    final files = [
      File(p.join(web.path, 'favicon.png')),
      ...Directory(p.join(web.path, 'icons')).existsSync()
          ? Directory(p.join(web.path, 'icons'))
                .listSync()
                .whereType<File>()
                .where((f) => f.path.toLowerCase().endsWith('.png'))
          : const <File>[],
    ];
    for (final f in files) {
      final size = f.existsSync() ? pngWidth(f.readAsBytesSync()) : null;
      final px = size ?? (p.basename(f.path) == 'favicon.png' ? 32 : null);
      if (px == null) continue;
      await f.writeAsBytes(await png(px));
      out.add(p.relative(f.path, from: root).replaceAll(r'\', '/'));
    }
    return out;
  }
}

/// Width of a PNG from its IHDR header, or null.
int? pngWidth(Uint8List b) {
  if (b.length < 24 || b[0] != 0x89 || b[1] != 0x50) return null;
  return ByteData.sublistView(b, 16, 20).getUint32(0);
}

/// An .ico holding PNG images (Windows Vista+), [sizes] matching [pngs].
Uint8List buildIco(List<int> sizes, List<Uint8List> pngs) {
  final header = 6 + 16 * pngs.length;
  final total = header + pngs.fold<int>(0, (a, b) => a + b.length);
  final out = ByteData(total);
  out
    ..setUint16(0, 0, Endian.little)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, pngs.length, Endian.little);
  var offset = header;
  for (var i = 0; i < pngs.length; i++) {
    final e = 6 + 16 * i;
    final s = sizes[i] >= 256 ? 0 : sizes[i];
    out
      ..setUint8(e, s)
      ..setUint8(e + 1, s)
      ..setUint8(e + 2, 0)
      ..setUint8(e + 3, 0)
      ..setUint16(e + 4, 1, Endian.little)
      ..setUint16(e + 6, 32, Endian.little)
      ..setUint32(e + 8, pngs[i].length, Endian.little)
      ..setUint32(e + 12, offset, Endian.little);
    offset += pngs[i].length;
  }
  final bytes = out.buffer.asUint8List();
  offset = header;
  for (final png in pngs) {
    bytes.setRange(offset, offset + png.length, png);
    offset += png.length;
  }
  return bytes;
}

/// Where a project's app icon is, best first.
const projectIconCandidates = [
  'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
  'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
  'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png',
  'web/icons/Icon-512.png',
  'web/icons/Icon-192.png',
  'windows/runner/resources/app_icon.ico',
];

/// The project's app icon as displayable image bytes (PNG), or null.
Uint8List? projectIconBytes(String root) {
  for (final rel in projectIconCandidates) {
    final f = File(p.join(root, rel));
    if (!f.existsSync()) continue;
    try {
      final bytes = f.readAsBytesSync();
      final img = rel.endsWith('.ico') ? largestPngInIco(bytes) : bytes;
      if (img != null) return img;
    } catch (_) {}
  }
  return null;
}

/// The biggest PNG image stored in an .ico (Flutter can't decode .ico).
Uint8List? largestPngInIco(Uint8List ico) {
  if (ico.length < 6) return null;
  final b = ByteData.sublistView(ico);
  if (b.getUint16(0, Endian.little) != 0 || b.getUint16(2, Endian.little) != 1) return null;
  final count = b.getUint16(4, Endian.little);
  Uint8List? best;
  var bestSize = -1;
  for (var i = 0; i < count; i++) {
    final e = 6 + 16 * i;
    if (e + 16 > ico.length) break;
    final w = ico[e] == 0 ? 256 : ico[e];
    final size = b.getUint32(e + 8, Endian.little);
    final offset = b.getUint32(e + 12, Endian.little);
    if (offset + size > ico.length || size < 8) continue;
    final data = Uint8List.sublistView(ico, offset, offset + size);
    final isPng = data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47;
    if (isPng && w > bestSize) {
      best = data;
      bestSize = w;
    }
  }
  return best;
}
