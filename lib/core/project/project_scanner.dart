import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// A Flutter project found on disk.
class ProjectInfo {
  const ProjectInfo({
    required this.name,
    required this.path,
    required this.lastModified,
    required this.platforms,
    this.description,
  });

  final String name;
  final String path;
  final DateTime lastModified;
  final List<String> platforms;
  final String? description;

  Map<String, Object?> toJson() => {
    'name': name,
    'path': path,
    'lastModified': lastModified.toIso8601String(),
    'platforms': platforms,
  };

  static ProjectInfo fromJson(Map<String, Object?> j) => ProjectInfo(
    name: j['name'] as String,
    path: j['path'] as String,
    lastModified:
        DateTime.tryParse(j['lastModified'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    platforms: [...(j['platforms'] as List? ?? const []).cast<String>()],
  );
}

const _ignoredDirs = {
  'build',
  '.dart_tool',
  'android',
  'ios',
  'windows',
  'linux',
  'macos',
  'web',
  'node_modules',
  '.git',
  '.idea',
  '.vscode',
  '.fvm',
};

const _platformDirs = ['android', 'ios', 'web', 'windows', 'macos', 'linux'];

/// Scans [root] (up to [maxDepth] levels) for Flutter projects, in an
/// isolate.
Future<List<ProjectInfo>> scanProjects(String root, {int maxDepth = 3}) =>
    Isolate.run(() => scanProjectsSync(root, maxDepth: maxDepth));

List<ProjectInfo> scanProjectsSync(String root, {int maxDepth = 3}) {
  final out = <ProjectInfo>[];
  void walk(Directory dir, int depth) {
    final info = readProjectInfo(dir.path);
    if (info != null) {
      out.add(info);
      return; // don't look for nested projects inside a project
    }
    if (depth >= maxDepth) return;
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final e in entries) {
      if (e is! Directory) continue;
      final name = p.basename(e.path);
      if (name.startsWith('.') || _ignoredDirs.contains(name)) continue;
      walk(e, depth + 1);
    }
  }

  final d = Directory(root);
  if (d.existsSync()) walk(d, 0);
  out.sort((a, b) => b.lastModified.compareTo(a.lastModified));
  return out;
}

/// Reads a project at [dir] if it holds a Flutter `pubspec.yaml`.
ProjectInfo? readProjectInfo(String dir) {
  final pubspec = File(p.join(dir, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return null;
  try {
    final yaml = loadYaml(pubspec.readAsStringSync());
    if (yaml is! YamlMap) return null;
    final deps = yaml['dependencies'];
    final flutter = deps is YamlMap ? deps['flutter'] : null;
    if (flutter is! YamlMap || flutter['sdk'] != 'flutter') return null;
    var modified = pubspec.lastModifiedSync();
    final lib = Directory(p.join(dir, 'lib'));
    if (lib.existsSync()) {
      final m = lib.statSync().modified;
      if (m.isAfter(modified)) modified = m;
      for (final f in lib.listSync(recursive: true)) {
        if (f is File && f.path.endsWith('.dart')) {
          final fm = f.statSync().modified;
          if (fm.isAfter(modified)) modified = fm;
        }
      }
    }
    return ProjectInfo(
      name: (yaml['name'] as String?) ?? p.basename(dir),
      path: p.normalize(dir),
      lastModified: modified,
      platforms: [
        for (final pl in _platformDirs)
          if (Directory(p.join(dir, pl)).existsSync()) pl,
      ],
      description: yaml['description'] as String?,
    );
  } catch (_) {
    return null;
  }
}
