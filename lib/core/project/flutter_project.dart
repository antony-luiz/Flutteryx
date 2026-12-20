import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

import '../edits/code_formatter.dart';
import '../model/loom_expr.dart';
import '../model/loom_node.dart';
import '../parser/dart_parser.dart';

/// Static facts about a project read from `pubspec.yaml`.
class PubspecInfo {
  const PubspecInfo({
    required this.name,
    this.sdkConstraint,
    this.dependencies = const {},
    this.assets = const [],
  });

  final String name;
  final String? sdkConstraint;
  final Set<String> dependencies;
  final List<String> assets;

  Version? get languageVersion => CodeFormatter.languageVersionFromConstraint(sdkConstraint);

  static PubspecInfo read(String root) {
    final f = File(p.join(root, 'pubspec.yaml'));
    final yaml = loadYaml(f.readAsStringSync());
    if (yaml is! YamlMap) return PubspecInfo(name: p.basename(root));
    final env = yaml['environment'];
    final deps = yaml['dependencies'];
    final flutter = yaml['flutter'];
    final assets = flutter is YamlMap ? flutter['assets'] : null;
    return PubspecInfo(
      name: (yaml['name'] as String?) ?? p.basename(root),
      sdkConstraint: env is YamlMap ? env['sdk']?.toString() : null,
      dependencies: deps is YamlMap ? {...deps.keys.cast<String>()} : {},
      assets: assets is YamlList ? [...assets.map((e) => e.toString())] : [],
    );
  }
}

/// Result of loading all Dart files of a project (built in an isolate).
class ProjectSnapshot {
  ProjectSnapshot({
    required this.root,
    required this.pubspec,
    required this.files,
    required this.formatted,
    required this.widgetNames,
  });

  final String root;
  final PubspecInfo pubspec;

  /// Parsed files by absolute path.
  final Map<String, ParsedFile> files;

  /// Whether each file was already dart-formatted when loaded.
  final Map<String, bool> formatted;

  /// Widget classes declared in the project.
  final Set<String> widgetNames;
}

/// All `.dart` files under `lib/`.
List<String> listDartFiles(String root) {
  final lib = Directory(p.join(root, 'lib'));
  if (!lib.existsSync()) return const [];
  return [
    for (final f in lib.listSync(recursive: true))
      if (f is File && f.path.endsWith('.dart') && !f.path.endsWith('.g.dart')) p.normalize(f.path),
  ]..sort();
}

/// Step of [loadProject], for the loading screen.
enum LoadStage { reading, parsing }

/// Progress of [loadProject]: [done] of [total] files in [stage].
class LoadProgress {
  const LoadProgress(this.stage, this.done, this.total);
  final LoadStage stage;
  final int done;
  final int total;
}

/// Loads and parses the whole project in an isolate. [onProgress] is
/// called (on this isolate) as files are read and parsed.
Future<ProjectSnapshot> loadProject(
  String root, {
  void Function(LoadProgress p)? onProgress,
}) async {
  if (onProgress == null) return Isolate.run(() => loadProjectSync(root));
  final port = ReceivePort();
  final sub = port.listen((m) {
    if (m is List && m.length == 3) {
      onProgress(LoadProgress(LoadStage.values[m[0] as int], m[1] as int, m[2] as int));
    }
  });
  try {
    return await Isolate.run(_loader(root, port.sendPort));
  } finally {
    await sub.cancel();
    port.close();
  }
}

/// Built outside [loadProject] so the closure sent to the isolate only
/// captures sendable values (not the ReceivePort).
ProjectSnapshot Function() _loader(String root, SendPort send) =>
    () => loadProjectSync(root, progress: (s, d, t) => send.send([s.index, d, t]));

ProjectSnapshot loadProjectSync(
  String root, {
  void Function(LoadStage stage, int done, int total)? progress,
}) {
  final pubspec = PubspecInfo.read(root);
  final paths = listDartFiles(root);
  final sources = <String, String>{};
  for (final f in paths) {
    sources[f] = File(f).readAsStringSync();
    progress?.call(LoadStage.reading, sources.length, paths.length);
  }
  final names = <String>{};
  for (final s in sources.values) {
    names.addAll(collectWidgetClassNames(s));
  }
  final formatter = CodeFormatter(pubspec.languageVersion);
  final files = <String, ParsedFile>{};
  final formatted = <String, bool>{};
  sources.forEach((path, src) {
    files[path] = parseDartFile(path, src, projectWidgets: names);
    formatted[path] = formatter.isFormatted(src);
    progress?.call(LoadStage.parsing, files.length, sources.length);
  });
  return ProjectSnapshot(
    root: p.normalize(root),
    pubspec: pubspec,
    files: files,
    formatted: formatted,
    widgetNames: names,
  );
}

/// The app's `MaterialApp` (theme and home), if simple to find.
class AppEntryInfo {
  const AppEntryInfo({
    this.themeSource,
    this.homeClass,
    this.file,
    this.nodeId,
    this.darkThemeSource,
  });
  final String? themeSource;

  /// `darkTheme:` of the MaterialApp (dark mode).
  final String? darkThemeSource;
  final String? homeClass;
  final String? file;

  /// Id of the MaterialApp node (to edit `home:`).
  final String? nodeId;
}

AppEntryInfo findAppEntry(Iterable<ParsedFile> files) {
  for (final f in files) {
    for (final c in f.classes) {
      final r = c.root;
      if (r == null) continue;
      for (final n in r.descendants) {
        if (n.type == 'MaterialApp' || n.type == 'MaterialApp.router') {
          var home = n.props['home']?.value;
          // Auth: AuthGate(loggedIn: …, loggedOut: Entry()) opens on the entry page.
          if (home is ExprCall && home.type == 'AuthGate') home = home.named['loggedOut'];
          return AppEntryInfo(
            themeSource: n.props['theme']?.source,
            darkThemeSource: n.props['darkTheme']?.source,
            homeClass: home is ExprCall ? home.type : null,
            file: f.path,
            nodeId: n.id,
          );
        }
      }
    }
  }
  return const AppEntryInfo();
}
