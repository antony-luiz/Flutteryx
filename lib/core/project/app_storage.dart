// Sending files to Supabase Storage from an action: the helper the editor
// writes into the app as `lib/backend/app_storage.dart` when the "Enviar
// arquivo" block is used.

const appStorageFile = 'lib/backend/app_storage.dart';

const appStorageSource = r"""
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Files of the app in Supabase Storage (written by Flutteryx).
class AppStorage {
  /// Sends the file at [path] (a picture just picked, for example) to
  /// [bucket], inside [folder] when given. Returns its public address, or
  /// null when there was no file or the upload failed.
  static Future<String?> upload(String bucket, String? path, {String folder = ''}) async {
    if (path == null || path.isEmpty) return null;
    try {
      final file = File(path);
      final name = path.split(RegExp(r'[\\/]')).last;
      final target =
          '${folder.isEmpty ? '' : '$folder/'}${DateTime.now().millisecondsSinceEpoch}_$name';
      final storage = Supabase.instance.client.storage.from(bucket);
      await storage.upload(target, file);
      return storage.getPublicUrl(target);
    } catch (e) {
      debugPrint('AppStorage.upload: $e');
      return null;
    }
  }

  /// Removes the file of a public address returned by [upload].
  static Future<bool> remove(String bucket, String url) async {
    try {
      final marker = '/$bucket/';
      final at = url.indexOf(marker);
      if (at < 0) return false;
      final target = Uri.decodeFull(url.substring(at + marker.length).split('?').first);
      await Supabase.instance.client.storage.from(bucket).remove([target]);
      return true;
    } catch (e) {
      debugPrint('AppStorage.remove: $e');
      return false;
    }
  }
}
""";
