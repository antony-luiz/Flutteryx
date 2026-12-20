// Downloading a file from an action: the helper the editor writes into the
// app as `lib/backend/app_download.dart` when the "Baixar arquivo" block is
// used. Plain `dart:io`, no package.

const appDownloadFile = 'lib/backend/app_download.dart';

const appDownloadSource = r"""
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Downloads of the app (written by Flutteryx).
class AppDownload {
  /// Saves the file at [url] on the device and returns where it was saved
  /// (the Downloads folder on a computer, the app's temporary folder on a
  /// phone), or null when it fails. [fileName]: the name to save it with
  /// (the last part of the address when empty).
  static Future<String?> download(String? url, {String fileName = ''}) async {
    if (url == null || url.isEmpty || kIsWeb) return null;
    try {
      final uri = Uri.parse(url);
      var name = fileName.isNotEmpty
          ? fileName
          : (uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? 'download');
      name = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
      final desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
      final dir = desktop && home != null
          ? Directory('$home${Platform.pathSeparator}Downloads')
          : Directory.systemTemp;
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final client = HttpClient();
      try {
        final response = await (await client.getUrl(uri)).close();
        if (response.statusCode >= 400) return null;
        final file = File('${dir.path}${Platform.pathSeparator}$name');
        await response.pipe(file.openWrite());
        return file.path;
      } finally {
        client.close();
      }
    } catch (e) {
      debugPrint('AppDownload.download: $e');
      return null;
    }
  }
}
""";
