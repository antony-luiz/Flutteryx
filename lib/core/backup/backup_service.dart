import 'dart:io';

import 'package:path/path.dart' as p;

import '../project/settings.dart';

/// Copies original files before their first write in a session to
/// `%APPDATA%\Flutteryx\backups\<project>-<hash>\<timestamp>\<relative>`.
/// Nothing is ever written inside the user's project.
class BackupService {
  BackupService({
    required this.projectRoot,
    required this.projectName,
    String? baseDir,
    this.keep = 20,
    DateTime? sessionStart,
  }) : baseDir = baseDir ?? p.join(appDataDir(), 'backups'),
       _session = _stamp(sessionStart ?? DateTime.now());

  final String projectRoot;
  final String projectName;
  final String baseDir;
  final int keep;
  final String _session;
  final _backedUp = <String>{};

  String get projectDir =>
      p.join(baseDir, '$projectName-${_hash(p.normalize(projectRoot).toLowerCase())}');

  String get sessionDir => p.join(projectDir, _session);

  /// Backs up [file] once per session (no-op afterwards). Returns the backup
  /// path when a copy was made.
  Future<String?> backupBeforeWrite(String file) async {
    final key = p.normalize(file).toLowerCase();
    if (_backedUp.contains(key)) return null;
    _backedUp.add(key);
    final f = File(file);
    if (!await f.exists()) return null;
    final rel = p.relative(file, from: projectRoot);
    final target = File(p.join(sessionDir, rel));
    await target.parent.create(recursive: true);
    await f.copy(target.path);
    await _prune();
    return target.path;
  }

  Future<void> _prune() async {
    final dir = Directory(projectDir);
    if (!await dir.exists()) return;
    final sessions = [
      await for (final e in dir.list())
        if (e is Directory) e,
    ]..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    while (sessions.length > keep) {
      final old = sessions.removeAt(0);
      try {
        await old.delete(recursive: true);
      } catch (_) {}
    }
  }

  static String _stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}-'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  /// Small stable FNV-1a hash (hex) of [s].
  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }
}
