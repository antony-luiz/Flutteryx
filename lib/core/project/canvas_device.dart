import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The screen size the canvas showed when the project was last open
/// (`.flutteryx/canvas.json`), so it opens on it again.
class CanvasDeviceFile {
  const CanvasDeviceFile({required this.device, this.width, this.height});

  /// `phone`, `tablet`, `desktop` or `custom`.
  final String device;

  /// The custom size.
  final double? width;
  final double? height;

  static const file = '.flutteryx/canvas.json';

  static CanvasDeviceFile? read(String root) {
    try {
      final f = File(p.join(root, file));
      if (!f.existsSync()) return null;
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final d = j['device'];
      if (d is! String) return null;
      return CanvasDeviceFile(
        device: d,
        width: (j['width'] as num?)?.toDouble(),
        height: (j['height'] as num?)?.toDouble(),
      );
    } catch (_) {
      return null;
    }
  }

  void write(String root) {
    try {
      final f = File(p.join(root, file));
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'device': device,
          if (width != null) 'width': width!.round(),
          if (height != null) 'height': height!.round(),
        }),
      );
    } catch (_) {}
  }
}
