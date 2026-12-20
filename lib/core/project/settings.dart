import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// `%APPDATA%\Flutteryx` (falls back to the temp dir). Data from the
/// previous name (`%APPDATA%\FlutterLoom`) is moved over on first use.
String appDataDir() {
  final base =
      Platform.environment['APPDATA'] ?? Platform.environment['HOME'] ?? Directory.systemTemp.path;
  final dir = p.join(base, 'Flutteryx');
  final old = p.join(base, 'FlutterLoom');
  try {
    if (!Directory(dir).existsSync() && Directory(old).existsSync()) {
      Directory(old).renameSync(dir);
    }
  } catch (_) {}
  return dir;
}

/// Where projects go until the user picks another folder:
/// `%USERPROFILE%\FlutteryxProjects`, outside Documents because OneDrive often
/// syncs that folder and gets in the way of builds.
String? defaultProjectsRoot() {
  final home = Platform.environment['USERPROFILE'];
  return home == null || home.isEmpty ? null : p.join(home, 'FlutteryxProjects');
}

class RecentProject {
  const RecentProject(this.path, this.name, this.openedAt);
  final String path;
  final String name;
  final DateTime openedAt;

  Map<String, Object?> toJson() => {
    'path': path,
    'name': name,
    'openedAt': openedAt.toIso8601String(),
  };

  static RecentProject? fromJson(Object? j) {
    if (j is! Map) return null;
    final path = j['path'];
    if (path is! String) return null;
    return RecentProject(
      path,
      (j['name'] as String?) ?? p.basename(path),
      DateTime.tryParse(j['openedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

/// User settings persisted as JSON.
class Settings {
  const Settings({
    this.flutterSdkPath,
    this.projectsRoot,
    this.autoSave = true,
    this.liveCheck = true,
    this.dailyVersion = true,
    this.formatOnSave = true,
    this.defaultDevice = 'phone',
    this.darkTheme = true,
    this.recent = const [],
    this.panelSizes = const {},
    this.welcomeDone = false,
    this.skippedVersion,
    this.dismissedFlutterBase,
    this.aiGuide = true,
    this.language = 'system',
    this.hiddenProjects = const [],
    this.aiEngine = '',
    this.aiAskBeforeEdit = true,
    this.aiNotify = true,
    this.aiCliModels = const {},
    this.aiCliEfforts = const {},
    this.pinnedProjects = const [],
    this.homeView = 'grid',
    this.homeSort = 'recent',
  });

  /// Projects pinned to the top of the start screen (right click › Fixar).
  final List<String> pinnedProjects;

  bool isPinned(String path) => pinnedProjects.any((x) => p.equals(x, path));

  /// Pins or unpins [path] on the start screen.
  Settings withPinned(String path, bool pinned) => copyWith(
    pinnedProjects: [...pinnedProjects.where((x) => !p.equals(x, path)), if (pinned) path],
  );

  /// Start screen: `grid` | `list`.
  final String homeView;

  /// Start screen order: `recent` | `name`.
  final String homeSort;

  /// Who answers in the IA tab: `openrouter` | `claude` | `codex` | `gemini`,
  /// or empty = automatic (an installed coding CLI, else OpenRouter).
  final String aiEngine;

  /// The AI asks before changing files (false = edits directly).
  final bool aiAskBeforeEdit;

  /// Notice when the AI finishes while another tab is open.
  final bool aiNotify;

  /// Model / effort chosen for each coding CLI (engine id → value; missing =
  /// the CLI's default). OpenRouter always chooses on its own.
  final Map<String, String> aiCliModels;
  final Map<String, String> aiCliEfforts;

  /// Project folders hidden from the start screen (right click › Ocultar).
  final List<String> hiddenProjects;

  bool isHidden(String path) => hiddenProjects.any((h) => p.equals(h, path));

  /// Hides or shows [path] on the start screen.
  Settings withHidden(String path, bool hidden) => copyWith(
    hiddenProjects: [...hiddenProjects.where((h) => !p.equals(h, path)), if (hidden) path],
  );

  final String? flutterSdkPath;
  final String? projectsRoot;
  final bool autoSave;

  /// Problems found while editing by the Dart analysis server (kept
  /// running); off: `dart analyze` after each save.
  final bool liveCheck;

  /// Saves a version of the open project once a day (Versões).
  final bool dailyVersion;
  final bool formatOnSave;

  /// `phone` | `tablet` | `desktop`.
  final String defaultDevice;
  final bool darkTheme;
  final List<RecentProject> recent;

  /// Remembered panel sizes (left, right, bottom).
  final Map<String, double> panelSizes;

  /// The first-launch welcome was completed.
  final bool welcomeDone;

  /// Update the user chose to skip (not offered again at startup).
  final String? skippedVersion;

  /// Recommended Flutter the user chose not to hear about again. A newer
  /// recommended version is offered all the same.
  final String? dismissedFlutterBase;

  /// Writes the AI assistant guide (CLAUDE.md / AGENTS.md) into opened projects.
  final bool aiGuide;

  /// Interface language: `system` (the computer's; English unless it is
  /// Portuguese), `en` or `pt`.
  final String language;

  Settings copyWith({
    String? flutterSdkPath,
    String? projectsRoot,
    bool? autoSave,
    bool? liveCheck,
    bool? dailyVersion,
    bool? formatOnSave,
    String? defaultDevice,
    bool? darkTheme,
    List<RecentProject>? recent,
    Map<String, double>? panelSizes,
    bool? welcomeDone,
    String? skippedVersion,
    String? dismissedFlutterBase,
    bool? aiGuide,
    String? language,
    List<String>? hiddenProjects,
    String? aiEngine,
    bool? aiAskBeforeEdit,
    bool? aiNotify,
    Map<String, String>? aiCliModels,
    Map<String, String>? aiCliEfforts,
    List<String>? pinnedProjects,
    String? homeView,
    String? homeSort,
    bool clearSdk = false,
  }) => Settings(
    pinnedProjects: pinnedProjects ?? this.pinnedProjects,
    homeView: homeView ?? this.homeView,
    homeSort: homeSort ?? this.homeSort,
    aiEngine: aiEngine ?? this.aiEngine,
    aiAskBeforeEdit: aiAskBeforeEdit ?? this.aiAskBeforeEdit,
    aiNotify: aiNotify ?? this.aiNotify,
    aiCliModels: aiCliModels ?? this.aiCliModels,
    aiCliEfforts: aiCliEfforts ?? this.aiCliEfforts,
    hiddenProjects: hiddenProjects ?? this.hiddenProjects,
    flutterSdkPath: clearSdk ? null : flutterSdkPath ?? this.flutterSdkPath,
    projectsRoot: projectsRoot ?? this.projectsRoot,
    autoSave: autoSave ?? this.autoSave,
    liveCheck: liveCheck ?? this.liveCheck,
    dailyVersion: dailyVersion ?? this.dailyVersion,
    formatOnSave: formatOnSave ?? this.formatOnSave,
    defaultDevice: defaultDevice ?? this.defaultDevice,
    darkTheme: darkTheme ?? this.darkTheme,
    recent: recent ?? this.recent,
    panelSizes: panelSizes ?? this.panelSizes,
    welcomeDone: welcomeDone ?? this.welcomeDone,
    skippedVersion: skippedVersion ?? this.skippedVersion,
    dismissedFlutterBase: dismissedFlutterBase ?? this.dismissedFlutterBase,
    aiGuide: aiGuide ?? this.aiGuide,
    language: language ?? this.language,
  );

  Settings withRecent(String path, String name) {
    final list = [
      RecentProject(path, name, DateTime.now()),
      ...recent.where((r) => p.equals(r.path, path) == false),
    ];
    return copyWith(recent: list.take(12).toList());
  }

  Map<String, Object?> toJson() => {
    'flutterSdkPath': flutterSdkPath,
    'projectsRoot': projectsRoot,
    'autoSave': autoSave,
    'liveCheck': liveCheck,
    'dailyVersion': dailyVersion,
    'formatOnSave': formatOnSave,
    'defaultDevice': defaultDevice,
    'darkTheme': darkTheme,
    'recent': [for (final r in recent) r.toJson()],
    'panelSizes': panelSizes,
    'welcomeDone': welcomeDone,
    'skippedVersion': skippedVersion,
    'dismissedFlutterBase': dismissedFlutterBase,
    'aiGuide': aiGuide,
    'language': language,
    'hiddenProjects': hiddenProjects,
    'aiEngineChoice': aiEngine,
    'aiAskBeforeEdit': aiAskBeforeEdit,
    'aiNotify': aiNotify,
    'aiCliModels': aiCliModels,
    'aiCliEfforts': aiCliEfforts,
    'pinnedProjects': pinnedProjects,
    'homeView': homeView,
    'homeSort': homeSort,
  };

  static Settings fromJson(Map<String, Object?> j) => Settings(
    flutterSdkPath: j['flutterSdkPath'] as String?,
    projectsRoot: j['projectsRoot'] as String?,
    autoSave: j['autoSave'] as bool? ?? true,
    liveCheck: j['liveCheck'] as bool? ?? true,
    dailyVersion: j['dailyVersion'] as bool? ?? true,
    formatOnSave: j['formatOnSave'] as bool? ?? true,
    defaultDevice: j['defaultDevice'] as String? ?? 'phone',
    darkTheme: j['darkTheme'] as bool? ?? true,
    recent: [for (final r in (j['recent'] as List? ?? const [])) ?RecentProject.fromJson(r)],
    panelSizes: {
      for (final e in ((j['panelSizes'] as Map?) ?? const {}).entries)
        if (e.value is num) e.key as String: (e.value as num).toDouble(),
    },
    welcomeDone: j['welcomeDone'] as bool? ?? false,
    skippedVersion: j['skippedVersion'] as String?,
    dismissedFlutterBase: j['dismissedFlutterBase'] as String?,
    aiGuide: j['aiGuide'] as bool? ?? true,
    language: j['language'] as String? ?? 'system',
    hiddenProjects: [for (final h in (j['hiddenProjects'] as List? ?? const [])) ?h as String?],
    // A new key: the first version always saved "openrouter" here.
    aiEngine: j['aiEngineChoice'] as String? ?? '',
    aiAskBeforeEdit: j['aiAskBeforeEdit'] as bool? ?? true,
    aiNotify: j['aiNotify'] as bool? ?? true,
    aiCliModels: _stringMap(j['aiCliModels']),
    aiCliEfforts: _stringMap(j['aiCliEfforts']),
    pinnedProjects: [for (final x in (j['pinnedProjects'] as List? ?? const [])) ?x as String?],
    homeView: j['homeView'] == 'list' ? 'list' : 'grid',
    homeSort: j['homeSort'] == 'name' ? 'name' : 'recent',
  );
}

Map<String, String> _stringMap(Object? m) => {
  for (final e in ((m as Map?) ?? const {}).entries)
    if (e.value is String) e.key as String: e.value as String,
};

/// Loads / saves [Settings] at `%APPDATA%\Flutteryx\settings.json`.
class SettingsStore {
  SettingsStore([String? dir]) : file = File(p.join(dir ?? appDataDir(), 'settings.json'));

  final File file;

  Settings load() {
    try {
      if (!file.existsSync()) return const Settings();
      final j = jsonDecode(file.readAsStringSync());
      if (j is Map<String, Object?>) return Settings.fromJson(j);
    } catch (_) {}
    return const Settings();
  }

  Future<void> save(Settings s) async {
    try {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(s.toJson()));
      await tmp.rename(file.path);
    } catch (_) {
      // Settings are best-effort; never crash the editor over them.
    }
  }
}
