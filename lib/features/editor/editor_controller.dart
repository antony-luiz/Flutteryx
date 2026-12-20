import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'dart:ui' show Locale;

import 'package:flutter/painting.dart' show Alignment;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/strings.dart';
import '../../core/ai/key_store.dart';
import '../../core/api/api_codec.dart';
import '../../core/app_state/app_state_codec.dart';
import '../../core/assets/assets_store.dart';
import '../../core/backup/backup_service.dart';
import '../../core/codec/dart_writer.dart';
import '../../core/theme/font_codec.dart';
import '../../core/theme/icon_packs.dart';
import '../../core/theme/theme_codec.dart';
import '../../core/edits/form_codec.dart';
import '../../core/edits/action_outputs.dart';
import '../../core/edits/component_models.dart';
import '../../core/edits/app_button_codec.dart';
import '../../core/edits/app_widgets.dart';
import '../../core/edits/data_types.dart';
import '../../core/check/accessibility.dart';
import '../../core/project/stripe_payments.dart';
import '../../core/project/push_notifications.dart';
import '../../core/project/app_biometrics.dart';
import '../../core/project/app_download.dart';
import '../../core/edits/extra_actions.dart' show motorHaptic;
import '../../core/project/app_sound.dart';
import '../../core/project/app_vibration.dart';
import '../../core/project/app_location.dart';
import '../../core/project/android_internet.dart';
import '../../core/edits/component_variants.dart';
import '../../core/project/app_storage.dart';
import '../../core/edits/placement.dart';
import '../../core/edits/app_calendar_codec.dart';
import '../../core/edits/app_data_table_codec.dart';
import '../../core/edits/data_table_codec.dart';
import '../../core/edits/data_binding.dart';
import '../../core/edits/date_format.dart';
import '../../core/edits/local_state.dart';
import '../../core/edits/text_field_format.dart';
import '../../core/theme/material3.dart';
import '../../core/theme/scrollbar_theme.dart';
import '../../core/edits/app_loading_codec.dart';
import '../../core/edits/app_splash_codec.dart';
import '../../core/edits/page_query.dart';
import '../../core/edits/responsive.dart';
import '../../core/project/permissions.dart';
import '../../core/i18n/translations.dart';
import '../../core/codec/expr_eval.dart' show EvalEnv, PreviewTranslations, evalAs;
import '../../core/codec/material_names.dart' show colorSchemeRole;
import '../../core/preview/theme_reader.dart' show readProjectTheme;
import '../../core/project/auth_helper.dart';
import '../../core/theme/app_theme_migration.dart';
import '../../core/theme/dark_mode.dart';
import '../../core/edits/action_flow.dart';
import '../../core/edits/animation_codec.dart' as anim;
import '../../core/edits/animation_codec.dart' show AnimInfo, readAnimations;
import '../../core/edits/actions_codec.dart';
import '../../core/edits/api_query.dart';
import '../../core/edits/api_response.dart';
import '../../core/edits/text_field_init.dart';
import '../../core/edits/widget_names.dart';
import '../../core/edits/wrappers.dart';
import '../../core/edits/code_formatter.dart';
import '../../core/edits/flow_vars.dart';
import '../../core/edits/page_load_codec.dart';
import '../../core/edits/timer_fields.dart';
import '../../core/edits/rename.dart';
import '../../core/edits/source_edit.dart';
import '../../core/edits/params.dart';
import '../../core/edits/stateful.dart';
import '../../core/edits/widget_ops.dart';
import '../../core/flutter_cli/flutter_process.dart';
import '../../core/flutter_cli/flutter_sdk.dart';
import '../../core/flutter_cli/flutter_versions.dart';
import '../../core/history/undo_stack.dart';
import '../../core/model/loom_expr.dart';
import '../../core/model/loom_node.dart';
import '../../core/parser/dart_parser.dart';
import '../../core/project/ai_guide.dart';
import '../../core/project/app_animations.dart';
import '../../core/project/app_config.dart';
import '../../core/project/app_icons.dart';
import '../../core/database/local_db.dart';
import '../../core/project/deep_links.dart';
import '../../core/project/flutter_project.dart';
import '../../core/project/pubspec_deps.dart';
import '../../core/database/firebase_codec.dart';
import '../../core/database/supabase_gen.dart';
import '../../core/supabase/supabase_codec.dart';
import '../../core/versions/version_store.dart';
import '../../core/schema/widget_schema.dart';
import '../console/console_model.dart';
import '../flutter_sdk/project_sdk.dart';
import '../../core/project/recycle_bin.dart';
import '../settings/settings_controller.dart';

import '../../app/analyzer_pt.dart';
import '../../app/i18n.dart';
import '../../core/project/model_import.dart';
import '../../core/project/project_import.dart';
import '../../core/project/page_models.dart';
import '../../core/project/project_templates.dart'
    show loadTemplateFiles, loadTemplateTranslations, translateTemplate;

/// Marker for "file doesn't exist" in buffers / history snapshots.
const deletedFile = '\u0000<deleted>';

/// Where an inserted / moved widget goes.
class DropTarget {
  const DropTarget(this.parentId, this.slot, [this.index]);
  final String parentId;
  final String slot;
  final int? index;

  @override
  bool operator ==(Object other) =>
      other is DropTarget &&
      other.parentId == parentId &&
      other.slot == slot &&
      other.index == index;

  @override
  int get hashCode => Object.hash(parentId, slot, index);
}

/// A file whose disk content changed while it had unsaved edits.
class FileConflict {
  const FileConflict(this.file, this.diskText);
  final String file;
  final String diskText;
}

@immutable
class EditorState {
  const EditorState({
    this.root,
    this.pubspec,
    this.loading = false,
    this.loadError,
    this.buffers = const {},
    this.disk = const {},
    this.parsed = const {},
    this.formatted = const {},
    this.widgetNames = const {},
    this.currentClass,
    this.selectedId,
    this.revision = 0,
    this.canUndo = false,
    this.canRedo = false,
    this.conflicts = const [],
    this.lastEditMs,
    this.view = EditorView.build,
    this.codeFile,
    this.previewVisibility = const {},
  });

  final String? root;
  final PubspecInfo? pubspec;
  final bool loading;
  final String? loadError;

  /// Current text of every Dart file in lib/ ([deletedFile] = pending delete).
  final Map<String, String> buffers;

  /// Text on disk (missing key = not on disk yet).
  final Map<String, String> disk;
  final Map<String, ParsedFile> parsed;
  final Map<String, bool> formatted;
  final Set<String> widgetNames;

  /// Class being edited (page or component).
  final String? currentClass;
  final String? selectedId;
  final int revision;
  final bool canUndo;
  final bool canRedo;
  final List<FileConflict> conflicts;

  /// Duration of the last edit (op + reparse), for the perf readout.
  final double? lastEditMs;

  /// Which workspace the editor shows.
  final EditorView view;

  /// File open in the code workspace.
  final String? codeFile;

  /// "Show in canvas" overrides for conditional widgets (node id → shown).
  final Map<String, bool> previewVisibility;

  bool get isOpen => root != null;

  String get projectName => pubspec?.name ?? (root == null ? '' : p.basename(root!));

  bool get isDirty => dirtyFiles.isNotEmpty;

  Iterable<String> get dirtyFiles => {
    ...buffers.keys.where(
      (f) => buffers[f] != disk[f] && !(buffers[f] == deletedFile && !disk.containsKey(f)),
    ),
  };

  /// All widget classes by name.
  Map<String, WidgetClassInfo> get classes => {
    for (final f in parsed.values)
      for (final c in f.classes) c.name: c,
  };

  List<WidgetClassInfo> get pages =>
      classes.values.where((c) => c.isPage && (isDesignFile(c.file) || _isMain(c.file))).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  List<WidgetClassInfo> get components =>
      classes.values.where((c) => !c.isPage && isDesignFile(c.file)).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  /// Widgets written as code in lib/custom_code/widgets/ (Código do projeto).
  List<WidgetClassInfo> get customWidgets =>
      classes.values
          .where(
            (c) =>
                buffers[c.file] != deletedFile &&
                c.file.replaceAll('\\', '/').contains('/lib/custom_code/widgets/'),
          )
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  /// Pages written in main.dart (e.g. `flutter create`'s MyHomePage) are
  /// listed; the app class itself (MaterialApp) stays code-only.
  bool _isMain(String file) => file.replaceAll(r'\', '/').endsWith('/lib/main.dart');

  /// Code-only files (main.dart, app state, FlutterFlow library, custom
  /// code, backend) don't appear among pages/components; they are edited in
  /// the code workspace.
  bool isDesignFile(String file) {
    final f = file.replaceAll('\\', '/');
    const hidden = ['/lib/flutter_flow/', '/lib/custom_code/', '/lib/backend/', '/lib/auth/'];
    // Helper widgets written by Adicionar (AppRatingBar, AppTimer…): they are
    // edited in the panel of the page that uses them, not as components. (A
    // project's own widgets in lib/widgets stay listed.)
    if (appWidgets.any((w) => f.endsWith('/${w.file}'))) return false;
    if (hidden.any(f.contains)) return false;
    const files = [
      '/lib/main.dart',
      '/lib/app_state.dart',
      '/lib/index.dart',
      '/lib/app_constants.dart',
      // Generated by Configurações do app › Animações (LoomSheetIn…).
      '/lib/flutteryx_animations.dart',
      // The AppButton of Adicionar › Botão (edited in the panel).
      '/lib/widgets/app_button.dart',
      '/lib/widgets/app_data_table.dart',
      '/lib/widgets/app_calendar.dart',
      // Loading indicator, input mask and translations written by Flutteryx.
      '/lib/widgets/app_loading_indicator.dart',
      // Launch screen of Configurações do app › Tela de carregamento.
      '/lib/widgets/app_splash.dart',
      '/lib/widgets/app_input_mask.dart',
      '/lib/widgets/app_responsive.dart',
      '/lib/widgets/list_table_source.dart',
      '/lib/l10n/app_translations.dart',
      '/lib/theme/app_theme_mode.dart',
    ];
    return !files.any(f.endsWith);
  }

  /// Files listed in the code workspace, grouped by section.
  Map<String, List<String>> get codeFiles {
    final out = <String, List<String>>{};
    void add(String section, String f) => (out[section] ??= []).add(f);
    final files = buffers.keys.where((f) => buffers[f] != deletedFile).toList()..sort();
    for (final f in files) {
      final n = f.replaceAll('\\', '/');
      if (n.endsWith('/lib/main.dart')) {
        add('App', f);
      } else if (n.endsWith('/lib/app_state.dart') || n.endsWith('/lib/app_constants.dart')) {
        add('App', f);
      } else if (n.endsWith('/lib/flutter_flow/custom_functions.dart')) {
        add('Custom functions', f);
      } else if (n.contains('/lib/custom_code/actions/') && !n.endsWith('/index.dart')) {
        add('Custom actions', f);
      } else if (n.contains('/lib/custom_code/widgets/') && !n.endsWith('/index.dart')) {
        add('Custom widgets', f);
      }
    }
    // Configuration files of each platform, when the project has them
    // (FlutterFlow's "Configuration Files").
    final r = root;
    if (r != null) {
      for (final (section, f) in _platformFiles(r)) {
        add(section, f);
      }
    }
    return out;
  }

  static ({String root, DateTime at, List<(String, String)> files})? _platformCache;

  /// The platform files of [r] that exist (looked up again every few
  /// seconds, not on every rebuild).
  static List<(String, String)> _platformFiles(String r) {
    final c = _platformCache;
    if (c != null && c.root == r && DateTime.now().difference(c.at).inSeconds < 5) return c.files;
    final files = <(String, String)>[
      for (final (section, parts) in _configFiles)
        if (File(p.joinAll([r, ...parts])).existsSync()) (section, p.joinAll([r, ...parts])),
    ];
    final main = p.join(r, 'android', 'app', 'src', 'main');
    final activity =
        _findFile(Directory(p.join(main, 'kotlin')), 'MainActivity.kt') ??
        _findFile(Directory(p.join(main, 'java')), 'MainActivity.java');
    if (activity != null) files.add(('Android', activity));
    _platformCache = (root: r, at: DateTime.now(), files: files);
    return files;
  }

  static const _configFiles = [
    ('Flutter', ['pubspec.yaml']),
    ('Flutter', ['analysis_options.yaml']),
    ('Android', ['android', 'app', 'src', 'main', 'AndroidManifest.xml']),
    ('Android', ['android', 'app', 'proguard-rules.pro']),
    ('Android', ['android', 'app', 'build.gradle']),
    ('Android', ['android', 'app', 'build.gradle.kts']),
    ('Android', ['android', 'build.gradle']),
    ('Android', ['android', 'build.gradle.kts']),
    ('Android', ['android', 'settings.gradle']),
    ('Android', ['android', 'settings.gradle.kts']),
    ('Android', ['android', 'gradle.properties']),
    ('iOS', ['ios', 'Runner', 'Info.plist']),
    ('iOS', ['ios', 'Runner', 'Runner.entitlements']),
    ('iOS', ['ios', 'Runner', 'AppDelegate.swift']),
    ('iOS', ['ios', 'Podfile']),
    ('Web', ['web', 'index.html']),
    ('Web', ['web', 'manifest.json']),
    ('Windows', ['windows', 'runner', 'main.cpp']),
    ('Windows', ['windows', 'runner', 'Runner.rc']),
  ];

  /// The first [name] under [dir] (a few levels deep), or null.
  static String? _findFile(Directory dir, String name) {
    if (!dir.existsSync()) return null;
    try {
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is File && p.basename(e.path) == name) return e.path;
      }
    } catch (_) {}
    return null;
  }

  WidgetClassInfo? get current => currentClass == null ? null : classes[currentClass];

  ParsedFile? get currentFile {
    final c = current;
    return c == null ? null : parsed[c.file];
  }

  LoomNode? get selected {
    final id = selectedId;
    final f = currentFile;
    if (id == null || f == null) return null;
    return f.findNode(id);
  }

  EditorState copyWith({
    String? root,
    PubspecInfo? pubspec,
    bool? loading,
    String? loadError,
    Map<String, String>? buffers,
    Map<String, String>? disk,
    Map<String, ParsedFile>? parsed,
    Map<String, bool>? formatted,
    Set<String>? widgetNames,
    String? currentClass,
    String? selectedId,
    bool clearSelection = false,
    int? revision,
    bool? canUndo,
    bool? canRedo,
    List<FileConflict>? conflicts,
    double? lastEditMs,
    EditorView? view,
    String? codeFile,
    Map<String, bool>? previewVisibility,
  }) => EditorState(
    root: root ?? this.root,
    pubspec: pubspec ?? this.pubspec,
    loading: loading ?? this.loading,
    loadError: loadError,
    buffers: buffers ?? this.buffers,
    disk: disk ?? this.disk,
    parsed: parsed ?? this.parsed,
    formatted: formatted ?? this.formatted,
    widgetNames: widgetNames ?? this.widgetNames,
    currentClass: currentClass ?? this.currentClass,
    selectedId: clearSelection ? null : (selectedId ?? this.selectedId),
    revision: revision ?? this.revision,
    canUndo: canUndo ?? this.canUndo,
    canRedo: canRedo ?? this.canRedo,
    conflicts: conflicts ?? this.conflicts,
    lastEditMs: lastEditMs ?? this.lastEditMs,
    view: view ?? this.view,
    codeFile: codeFile ?? this.codeFile,
    previewVisibility: previewVisibility ?? this.previewVisibility,
  );
}

/// Section of Configurações do app to show (by name), set before opening it
/// (command palette, the views that moved into it).
final appSettingsSectionRequest = ValueNotifier<String?>(null);

/// The .dart files a change on disk touches. Tools (AIs included) often write
/// a temporary file and rename it: the new name is the move's destination. A
/// folder created or moved in brings the files inside it.
@visibleForTesting
List<String> watchedDartFiles(FileSystemEvent e) {
  final out = <String>[];
  void add(String? path) {
    if (path == null) return;
    if (path.endsWith('.dart')) {
      out.add(p.normalize(path));
    } else if ((e.isDirectory || e is FileSystemMoveEvent) && Directory(path).existsSync()) {
      try {
        for (final f in Directory(path).listSync(recursive: true)) {
          if (f is File && f.path.endsWith('.dart')) out.add(p.normalize(f.path));
        }
      } catch (_) {}
    }
  }

  add(e.path);
  if (e is FileSystemMoveEvent) add(e.destination);
  return out;
}

enum EditorView {
  build,

  /// Every page in miniature with the navigations between them.
  storyboard,

  /// The app running in debug inside the editor ("Depurar").
  preview,
  appState,
  dataTypes,
  theme,
  assets,
  dependencies,
  supabase,
  api,
  files,
  versions,
  appSettings,
  code,
  ai,
  settings,
}

class EditorController extends Notifier<EditorState> {
  final _undo = UndoStack();
  BackupService? _backup;

  /// Version history of the open project (Versões).
  VersionStore? versions;
  Timer? _dailyTimer;
  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _watchDebounce;
  final _pendingWatch = <String>{};
  Timer? _autoSave;
  CodeFormatter _formatter = CodeFormatter();
  String? _clipboard;

  /// Hovered node id, kept outside [state] so hover doesn't rebuild panels.
  final hovered = ValueNotifier<String?>(null);

  /// Callback (set by the run controller) to hot reload after saving.
  Future<void> Function()? onSaved;

  /// Messages for the UI (snackbars).
  final messages = StreamController<String>.broadcast();

  ConsoleModel get _console => ref.read(consoleProvider);

  @override
  EditorState build() {
    ref.onDispose(() {
      _watch?.cancel();
      _autoSave?.cancel();
      _dailyTimer?.cancel();
      _watchDebounce?.cancel();
      for (final t in _formatTimers.values) {
        t.cancel();
      }
      messages.close();
      hovered.dispose();
    });
    return const EditorState();
  }

  // ------------------------------------------------------------- project

  /// What the loading screen shows while a project opens (null = idle).
  final loadStatus = ValueNotifier<({String text, double? fraction})?>(null);

  Future<bool> openProject(String root) async {
    await closeProject();
    loadStatus.value = (text: tr('Lendo o projeto…'), fraction: null);
    state = EditorState(root: p.normalize(root), loading: true);
    final sw = Stopwatch()..start();
    try {
      final snap = await loadProject(
        root,
        onProgress: (pr) => loadStatus.value = (
          text: switch (pr.stage) {
            LoadStage.reading => trf('Lendo arquivos ({0} de {1})', [pr.done, pr.total]),
            LoadStage.parsing => trf('Analisando páginas e componentes ({0} de {1})', [
              pr.done,
              pr.total,
            ]),
          },
          // Reading is quick; parsing is most of the time.
          fraction: pr.total == 0
              ? null
              : pr.stage == LoadStage.reading
              ? 0.1 * pr.done / pr.total
              : 0.1 + 0.85 * pr.done / pr.total,
        ),
      );
      loadStatus.value = (text: tr('Preparando o editor…'), fraction: 0.97);
      _formatter = CodeFormatter(snap.pubspec.languageVersion);
      final buffers = {for (final f in snap.files.values) f.path: f.source};
      _backup = BackupService(
        projectRoot: snap.root,
        projectName: snap.pubspec.name,
        baseDir: p.join(ref.read(appDataDirProvider), 'backups'),
      );
      _undo.clear();
      final entry = findAppEntry(snap.files.values);
      final pages =
          snap.files.values
              .expand((f) => f.classes)
              .where((c) => c.isPage)
              .map((c) => c.name)
              .toList()
            ..sort();
      final initial = entry.homeClass != null && pages.contains(entry.homeClass)
          ? entry.homeClass
          : (pages.isEmpty ? null : pages.first);
      state = EditorState(
        root: snap.root,
        pubspec: snap.pubspec,
        buffers: buffers,
        disk: {...buffers},
        parsed: snap.files,
        formatted: snap.formatted,
        widgetNames: snap.widgetNames,
        currentClass: initial,
        selectedId: initial,
      );
      _fixSelection();
      _console.info(
        trf('Projeto aberto: {0} ({1} arquivos .dart em {2} ms)', [
          snap.pubspec.name,
          snap.files.length,
          sw.elapsedMilliseconds,
        ]),
      );
      versions = VersionStore(
        projectRoot: snap.root,
        projectName: snap.pubspec.name,
        baseDir: p.join(ref.read(appDataDirProvider), 'history'),
      );
      unawaited(_dailyVersion());
      _dailyTimer = Timer.periodic(const Duration(hours: 1), (_) => _dailyVersion());
      platforms.value = AppConfig.platformsOf(root);
      _startWatcher(snap.root);
      _console.setAnalyzerProblems(const []);
      unawaited(analyzeProject());
      loadSupabaseSchema();
      unawaited(_loadPreviewFonts());
      unawaited(refreshIconPacks());
      if (ref.read(settingsProvider).aiGuide) unawaited(writeAiGuide());
      ref.read(settingsProvider.notifier).update((s) => s.withRecent(snap.root, snap.pubspec.name));
      // Keep the loading screen until the editor (canvas included) has drawn.
      loadStatus.value = (text: tr('Desenhando a página…'), fraction: 1);
      _hideLoadingAfterFrames();
      return true;
    } catch (e) {
      loadStatus.value = null;
      state = EditorState(loadError: '$e');
      _console.error(trf('Falha ao abrir projeto: {0}', [e]));
      return false;
    }
  }

  /// Clears [loadStatus] once the editor has drawn two frames (the first
  /// lays out the panels, the second the canvas preview).
  void _hideLoadingAfterFrames() {
    try {
      final b = SchedulerBinding.instance;
      b.addPostFrameCallback((_) {
        b.addPostFrameCallback((_) => loadStatus.value = null);
        b.scheduleFrame();
      });
      b.scheduleFrame();
    } catch (_) {
      loadStatus.value = null; // no binding (pure Dart tests)
    }
  }

  Future<void> closeProject() async {
    await _watch?.cancel();
    _watch = null;
    _analyzeTimer?.cancel();
    _analyzeAgain = false;
    _autoSave?.cancel();
    _dailyTimer?.cancel();
    versions = null;
    _undo.clear();
    hovered.value = null;
    _analysisRun++;
    analyzing.value = false;
    _console.setAnalyzerProblems(const []);
    supabaseTables.value = const [];
    supabaseSchemaSource.value = '';
    state = const EditorState();
  }

  void _startWatcher(String root) {
    final lib = Directory(p.join(root, 'lib'));
    if (!lib.existsSync()) return;
    try {
      _watch = lib.watch(recursive: true).listen((e) {
        final paths = watchedDartFiles(e);
        if (paths.isEmpty) return;
        _pendingWatch.addAll(paths);
        _watchDebounce?.cancel();
        _watchDebounce = Timer(const Duration(milliseconds: 250), _flushWatch);
      });
    } catch (_) {}
  }

  void _flushWatch() {
    final files = {..._pendingWatch};
    _pendingWatch.clear();
    var s = state;
    final buffers = {...s.buffers};
    final disk = {...s.disk};
    final parsed = {...s.parsed};
    final conflicts = [...s.conflicts];
    var changed = false;
    for (final f in files) {
      final file = File(f);
      final exists = file.existsSync();
      final text = exists ? _readSafe(file) : null;
      if (exists && text == null) continue;
      final onDisk = text ?? deletedFile;
      if (s.disk[f] == text || (!exists && !s.disk.containsKey(f))) continue; // our own write
      final dirty = s.buffers[f] != s.disk[f];
      if (dirty) {
        conflicts.removeWhere((c) => c.file == f);
        conflicts.add(FileConflict(f, onDisk));
      } else {
        if (text == null) {
          buffers.remove(f);
          disk.remove(f);
          parsed.remove(f);
        } else {
          buffers[f] = text;
          disk[f] = text;
          parsed[f] = parseDartFile(f, text, projectWidgets: s.widgetNames);
        }
        _console.info(trf('Recarregado do disco: {0}', [p.relative(f, from: s.root)]));
      }
      changed = true;
    }
    if (!changed) return;
    state = s.copyWith(
      buffers: buffers,
      disk: disk,
      parsed: parsed,
      conflicts: conflicts,
      revision: s.revision + 1,
    );
    _fixSelection();
    // Code changed outside (an AI, another editor): check it again.
    scheduleAnalyze();
  }

  String? _readSafe(File f) {
    try {
      return f.readAsStringSync();
    } catch (_) {
      return null;
    }
  }

  void resolveConflict(FileConflict c, {required bool reload}) {
    final s = state;
    final conflicts = [...s.conflicts]..remove(c);
    if (!reload) {
      // Keep edits; disk text becomes the new baseline so saving overwrites.
      state = s.copyWith(conflicts: conflicts, disk: {...s.disk, c.file: c.diskText});
      return;
    }
    final buffers = {...s.buffers};
    final parsed = {...s.parsed};
    final disk = {...s.disk};
    if (c.diskText == deletedFile) {
      buffers.remove(c.file);
      parsed.remove(c.file);
      disk.remove(c.file);
    } else {
      buffers[c.file] = c.diskText;
      disk[c.file] = c.diskText;
      parsed[c.file] = parseDartFile(c.file, c.diskText, projectWidgets: s.widgetNames);
    }
    state = s.copyWith(
      conflicts: conflicts,
      buffers: buffers,
      parsed: parsed,
      disk: disk,
      revision: s.revision + 1,
    );
    _fixSelection();
  }

  // ------------------------------------------------------------ selection

  void openClass(String name) {
    final s = state;
    if (!s.classes.containsKey(name)) return;
    state = s.copyWith(currentClass: name, selectedId: name);
    // The class root may be a hidden wrapper (Shortcuts…): select the page.
    _fixSelection();
  }

  void select(String? id) {
    if (id == state.selectedId) return;
    state = id == null ? state.copyWith(clearSelection: true) : state.copyWith(selectedId: id);
    // Click wrappers are hidden: their child stands for them.
    final n = state.selected;
    if (n != null && isHiddenWrapper(n)) state = state.copyWith(selectedId: visibleNode(n).id);
    // A button's icon is edited in the button (it is not in the tree).
    final btn = n == null ? null : appButtonOfIcon(n);
    if (btn != null) state = state.copyWith(selectedId: btn.id);
  }

  /// The Icon/FaIcon shown by an AppButton (inside its `icon:`, maybe in a
  /// Padding).
  LoomNode? appButtonIcon(String id) {
    final icon = _node(id)?.slot('icon')?.children.firstOrNull;
    if (icon == null) return null;
    for (final x in [icon, ...icon.descendants]) {
      if (x.baseType == 'Icon' || x.baseType == 'FaIcon') return x;
    }
    return null;
  }

  /// Icon size of an AppButton: its `iconSize`, else the size written on the
  /// Icon itself.
  num? appButtonIconSize(String id) {
    final v = _node(id)?.props['iconSize']?.value;
    if (v is ExprLiteral && v.value is num) return v.value as num;
    final icon = appButtonIcon(id);
    final s = icon?.props['size']?.value;
    return s is ExprLiteral && s.value is num ? s.value as num : null;
  }

  /// Sets the button's `iconSize` and drops a `size:` on the Icon, which
  /// would win over it.
  void setAppButtonIconSize(String id, num? size) {
    _upgradeAppButton();
    final icon = appButtonIcon(id);
    if (icon != null && icon.props.containsKey('size')) setProp(icon.id, 'size', null);
    setProp(id, 'iconSize', size == null ? null : DartWriter.number(size.toDouble()));
  }

  /// Shows (with [code], `Icons.check` by default) or removes the button's icon.
  void setAppButtonIconShown(String id, bool shown) {
    _upgradeAppButton();
    if (!shown) {
      setProp(id, 'icon', null);
    } else if (_node(id)?.slot('icon') == null) {
      setProp(id, 'icon', 'Icon(Icons.check)');
    }
  }

  /// Whether an AppButton shows a text (`text: ''` = only the icon).
  bool appButtonHasText(String id) {
    final v = _node(id)?.props['text']?.value;
    return !(v is ExprLiteral && v.value == '');
  }

  /// Turns the button's text off (`text: ''`, only the icon) or back on.
  void setAppButtonTextShown(String id, bool shown) {
    _upgradeAppButton();
    if (shown == appButtonHasText(id)) return;
    setProp(id, 'text', shown ? "'${tr('Botão')}'" : "''");
  }

  /// An app_button.dart from an older Flutteryx learns the icon-only button
  /// (no gap after the icon without text).
  void _upgradeAppButton() =>
      _upgradeHelper(appButtonFile, appButtonSource, 'widget.text.isNotEmpty');

  /// Picks the button's icon (keeps a Padding around it, if any).
  void setAppButtonIcon(String id, String code) {
    _upgradeAppButton();
    final icon = appButtonIcon(id);
    if (icon != null) {
      setIcon(icon.id, code);
    } else {
      setProp(id, 'icon', 'Icon(Icons.check)');
      final added = appButtonIcon(id);
      if (added != null) setIcon(added.id, code);
    }
    if (state.selectedId != id) select(id);
  }

  /// Esc: parent, then clear.
  void selectParent() {
    final n = state.selected;
    if (n == null) return;
    // Past the hidden wrappers (padding, condition…) to the visible parent.
    final parent = outerNode(n).parent;
    if (parent == null) {
      select(null);
    } else {
      select(parent.id);
    }
  }

  /// Bumped to bring the "Árvore" tab to the front with the selection in
  /// view (clicking a problem, double clicking a page in Páginas).
  final revealInTree = ValueNotifier<int>(0);

  /// Bumped when a widget is picked on the canvas: the Construir panel shows
  /// the "Árvore" (unless the widget picker is open, which stays).
  final canvasPicked = ValueNotifier<int>(0);

  /// Bumped to open the widget picker of the Construir panel (its `+`).
  final openWidgetPicker = ValueNotifier<int>(0);

  /// A short message at the bottom of the editor.
  void notify(String m) => _message(m);

  void setView(EditorView v) {
    // Tema, Assets, Dependências, Banco de dados and API live inside
    // Configurações do app.
    if (const {
      EditorView.theme,
      EditorView.assets,
      EditorView.dependencies,
      EditorView.supabase,
      EditorView.api,
    }.contains(v)) {
      appSettingsSectionRequest.value = v.name;
      v = EditorView.appSettings;
    }
    state = state.copyWith(view: v);
  }

  void openCodeFile(String path) => state = state.copyWith(view: EditorView.code, codeFile: path);

  /// Eye toggle: show/hide a conditional widget in the canvas only.
  void setPreviewVisibility(String id, bool shown) =>
      state = state.copyWith(previewVisibility: {...state.previewVisibility, id: shown});

  /// Replaces a whole file's text (code workspace); consecutive typing in
  /// the same file is one undo step.
  void setFileText(String path, String text) {
    if (state.buffers[path] == text) return;
    _commit(trf('Editar {0}', [p.basename(path)]), {path: text}, coalesceKey: 'file:$path');
  }

  // App State ---------------------------------------------------------------

  /// `lib/app_state.dart` when it declares FFAppState (FlutterFlow) or
  /// AppState (created by Flutteryx).
  String? get appStatePath {
    for (final e in state.buffers.entries) {
      final n = e.key.replaceAll('\\', '/');
      if (n.endsWith('/lib/app_state.dart') &&
          (e.value.contains('class FFAppState') || e.value.contains('class AppState '))) {
        return e.key;
      }
    }
    return null;
  }

  /// `FFAppState` or `AppState`; null when the project has none.
  String? get appStateClass => appState?.className;

  String? get _mainPath {
    final root = state.root;
    if (root == null) return null;
    final f = p.join(root, 'lib', 'main.dart');
    return state.buffers.keys.where((k) => p.equals(k, f)).firstOrNull;
  }

  /// Creates `lib/app_state.dart` (Flutteryx `AppState`) and wraps the app
  /// in `AppStateScope` in main.dart. False when not possible.
  bool enableAppState() {
    final root = state.root;
    if (root == null || appStatePath != null) return false;
    final file = p.join(root, 'lib', 'app_state.dart');
    final main = _mainPath;
    final changes = <String, String>{file: appStateTemplate};
    if (main != null) {
      final wired = wireAppStateInMain(state.buffers[main]!);
      if (wired != null) changes[main] = wired;
    }
    _commit(tr('Ativar estado do app'), changes);
    _console.success(tr('Estado do app ativado: lib/app_state.dart criado.'));
    return true;
  }

  AppStateFile? get appState {
    final path = appStatePath;
    if (path == null) return null;
    // Parsed again only when its text changes (the panels ask often).
    final src = state.buffers[path]!;
    if (!identical(src, _appStateSrc)) {
      _appStateSrc = src;
      _appStateParsed = AppStateFile.parse(src);
    }
    return _appStateParsed;
  }

  String? _appStateSrc;
  AppStateFile? _appStateParsed;

  void _appStateEdit(String label, String Function(AppStateFile f) op) {
    final path = appStatePath;
    final f = appState;
    if (path == null || f == null) return;
    try {
      final out = op(f);
      if (out != f.source) _commit(label, {path: out});
    } on ArgumentError catch (e) {
      _message('${e.message}');
    }
  }

  void appStateSetDefault(String name, String valueSource) =>
      _appStateEdit(trf('Valor padrão de {0}', [name]), (f) => f.setDefault(name, valueSource));

  void appStateAdd(String name, String type, String defaultSource, {bool persisted = false}) {
    // Flutteryx AppState without storage: add it (shared_preferences) first.
    if (persisted && appStateClass == 'AppState' && appState?.storageName == null) {
      _enableAppStatePersistence();
    }
    _appStateEdit(
      trf('Nova variável {0}', [name]),
      (f) => f.add(name, type, defaultSource, persisted: persisted),
    );
    // A data type of the project: its import in the app state file.
    final path = appStatePath;
    if (path != null) importDataTypesInto(path);
  }

  /// Whether a variable of [type] can be persisted in this project.
  bool appStateCanPersist(String type) =>
      AppStateFile.canPersist(type) &&
      (appState?.storageName != null || appStateClass == 'AppState');

  void _enableAppStatePersistence() {
    final path = appStatePath;
    if (path == null) return;
    final changes = {path: enableAppStatePersistence(state.buffers[path]!)};
    final main = _mainPath;
    final wired = main == null ? null : wirePersistenceInMain(state.buffers[main]!);
    if (main != null && wired != null) changes[main] = wired;
    _commit(tr('Persistência do estado do app'), changes);
    if (!(state.pubspec?.dependencies.contains('shared_preferences') ?? false)) {
      _addPackage('shared_preferences');
    }
  }

  void appStateRemove(String name) =>
      _appStateEdit(trf('Remover {0}', [name]), (f) => f.remove(name));

  /// Where `FFAppState().name` is used (relative path → count).
  Map<String, int> appStateUsagesOf(String name) {
    final root = state.root ?? '';
    return {
      for (final e in appStateUsages(
        {
          for (final b in state.buffers.entries)
            if (b.value != deletedFile) b.key: b.value,
        },
        name,
        className: appStateClass ?? 'FFAppState',
      ).entries)
        p.relative(e.key, from: root): e.value,
    };
  }

  // Icons -------------------------------------------------------------------

  bool get hasFontAwesome => state.pubspec?.dependencies.contains('font_awesome_flutter') ?? false;

  /// Sets the icon of an `Icon` / `FaIcon` node. Switching library also
  /// switches the widget (`Icon` ↔ `FaIcon`), keeping the other arguments.
  void setIcon(String id, String code) {
    final s = state;
    final n = s.currentFile?.findNode(id);
    if (n == null) return;
    final isFa = code.startsWith('FontAwesomeIcons.');
    final want = isFa ? 'FaIcon' : 'Icon';
    if (n.baseType == want) {
      setProp(id, '#0', code);
    } else {
      final src = s.buffers[n.file]!;
      var text = n.span.of(src);
      final arg = n.props['#0'];
      if (arg != null) {
        final a = arg.valueSpan.offset - n.span.offset;
        text = text.replaceRange(a, a + arg.valueSpan.length, code);
      }
      text = text.replaceFirst(RegExp(r'^(const\s+)?(Icon|FaIcon)\b'), want);
      replaceSource(id, text);
    }
    ensureIconImport(code);
  }

  /// Imports the library of an icon picked for the current file: Font
  /// Awesome or a project icon pack (`TablerIcons.home`).
  void ensureIconImport(String code) {
    final cls = code.split('.').first;
    final uri = cls == 'FontAwesomeIcons'
        ? 'package:font_awesome_flutter/font_awesome_flutter.dart'
        : iconPacks
              .where((x) => x.classes.any((c) => c.name == cls))
              .map((x) => x.import)
              .firstOrNull;
    final file = state.current?.file;
    final cur = file == null ? null : state.buffers[file];
    if (file != null && cur != null) {
      // Picking an icon also clears imports of packs the file doesn't use.
      final clean = dropUnusedIconImports(cur, _iconPacks);
      final out = uri == null ? clean : ensureImport(clean, uri);
      if (out != cur) {
        _commit('Import', {file: out}, selectId: state.selectedId, coalesceKey: 'import');
      }
    }
  }

  // Theme -------------------------------------------------------------------

  /// `lib/flutter_flow/flutter_flow_theme.dart` (FlutterFlow projects).
  String? get flutterFlowThemePath {
    for (final f in state.buffers.keys) {
      if (f.replaceAll(r'\', '/').endsWith('/lib/flutter_flow/flutter_flow_theme.dart')) return f;
    }
    return null;
  }

  /// The light/dark theme colors file: FlutterFlow's `flutter_flow_theme.dart`
  /// or the Flutteryx `lib/theme/app_theme.dart`.
  String? get modeThemePath =>
      isFlutterFlowProject ? flutterFlowThemePath : _projectFile(appThemeFile);

  /// How pages read a theme color: `FlutterFlowTheme` or `AppTheme`.
  String get themeClass => isFlutterFlowProject ? 'FlutterFlowTheme' : 'AppTheme';

  /// Colors of [modeThemePath] by mode (Tema claro / Tema escuro).
  FlutterFlowThemeFile? get flutterFlowTheme {
    final f = modeThemePath;
    final src = f == null ? null : state.buffers[f];
    return src == null || src == deletedFile ? null : FlutterFlowThemeFile.parse(src);
  }

  /// `lib/theme/app_colors.dart` (plain Flutter projects).
  String? get appColorsPath =>
      state.root == null ? null : p.join(state.root!, 'lib', 'theme', 'app_colors.dart');

  AppColorsFile? get appColors {
    final f = appColorsPath;
    final src = f == null ? null : state.buffers[f];
    return src == null || src == deletedFile ? null : AppColorsFile.parse(src);
  }

  /// Seed color of `MaterialApp(theme: ...)`: (file, span of the color expr).
  ({String file, SourceSpan span, String source})? get seedColor {
    final entry = findAppEntry(state.parsed.values);
    if (entry.file == null || entry.nodeId == null) return null;
    final node = state.parsed[entry.file!]?.findNode(entry.nodeId!);
    final theme = node?.props['theme'];
    if (theme == null) return null;
    final src = state.buffers[entry.file!]!;
    final span = seedColorSpan(theme.valueSpan.of(src), theme.valueSpan.offset);
    if (span == null) return null;
    return (file: entry.file!, span: span, source: span.of(src));
  }

  void setSeedColor(int argb) {
    final seed = seedColor;
    if (seed == null) return;
    final src = state.buffers[seed.file]!;
    final out = src.replaceRange(seed.span.offset, seed.span.end, DartWriter.color(Color(argb)));
    _commit(tr('Cor-semente do tema'), {seed.file: out}, coalesceKey: 'seed');
  }

  // Fonts ------------------------------------------------------------------

  /// Bumped when fonts are added, removed or loaded for the preview.
  final fontsRevision = ValueNotifier<int>(0);

  /// Families declared in pubspec.yaml (`flutter: fonts:`).
  List<ProjectFont> get projectFonts {
    final f = _pubspecPath;
    if (f == null || !File(f).existsSync()) return const [];
    return readPubspecFonts(File(f).readAsStringSync());
  }

  /// The app's font: `ThemeData(fontFamily:)`, or FlutterFlow's font for
  /// titles ([titles]) or texts. Null = Flutter's default (Roboto).
  String? projectFont({bool titles = false}) {
    final ffPath = flutterFlowThemePath;
    if (ffPath != null) return flutterFlowFont(state.buffers[ffPath] ?? '', titles: titles);
    final t = _themeProp;
    return t == null ? null : themeFontFamily(t.source);
  }

  /// MaterialApp's `theme:` argument (Flutteryx projects).
  ({String file, SourceSpan span, String source})? get _themeProp => _appProp('theme');

  /// MaterialApp's `[name]:` argument (Flutteryx projects).
  ({String file, SourceSpan span, String source})? _appProp(String name) {
    final entry = findAppEntry(state.parsed.values);
    if (entry.file == null || entry.nodeId == null) return null;
    final node = state.parsed[entry.file!]?.findNode(entry.nodeId!);
    final theme = node?.props[name];
    if (theme == null) return null;
    final src = state.buffers[entry.file!]!;
    return (file: entry.file!, span: theme.valueSpan, source: theme.valueSpan.of(src));
  }

  /// Uses [family] (null = Flutter's default) as the app font. In
  /// FlutterFlow projects [titles] picks the group (titles or texts).
  /// Returns an error message or null.
  String? setProjectFont(String? family, {bool titles = false}) {
    final ffPath = flutterFlowThemePath;
    if (ffPath != null) {
      if (family == null) return tr('Escolha uma fonte.');
      final custom = projectFonts.any((f) => f.family == family);
      final out = setFlutterFlowFont(
        state.buffers[ffPath]!,
        titles: titles,
        family: family,
        custom: custom,
      );
      _commit(trf('Fonte {0}', [family]), {ffPath: out});
      _loadPreviewFonts();
      return null;
    }
    final t = _themeProp;
    if (t == null) {
      final entry = findAppEntry(state.parsed.values);
      if (entry.file == null || entry.nodeId == null || family == null) {
        return tr('Não achei o MaterialApp em lib/main.dart.');
      }
      apply(
        trf('Fonte {0}', [family]),
        (c) => WidgetOps.setProp(c, entry.nodeId!, 'theme', "ThemeData(fontFamily: '$family')"),
        file: entry.file,
      );
      _loadPreviewFonts();
      return null;
    }
    final out = setThemeFontFamily(t.source, family);
    if (out == null) {
      return tr('O tema não é um ThemeData(...); edite a fonte pela aba Código.');
    }
    // The dark theme (dark mode on) gets the same font.
    final d = _appProp('darkTheme');
    final darkOut = d == null || d.file != t.file ? null : setDarkThemeFontFamily(d.source, family);
    final edits = [(t.span, out), if (darkOut != null) (d!.span, darkOut)]
      ..sort((a, b) => b.$1.offset.compareTo(a.$1.offset));
    var src = state.buffers[t.file]!;
    for (final (span, text) in edits) {
      src = src.replaceRange(span.offset, span.end, text);
    }
    _commit(trf('Fonte {0}', [family ?? 'Roboto']), {t.file: src});
    _loadPreviewFonts();
    return null;
  }

  /// Downloads a Google Fonts family into `assets/fonts/<name>/` and
  /// declares it in pubspec.yaml. Returns an error message or null.
  Future<String?> addGoogleFont(String family) async {
    final root = state.root;
    if (root == null) return null;
    final name = family.trim();
    try {
      final files = await downloadGoogleFont(name);
      final dir = Directory(p.join(root, 'assets', 'fonts', fontSlug(name)));
      await dir.create(recursive: true);
      final declared = <FontFile>[];
      final base = name.replaceAll(' ', '');
      for (final (w, bytes) in files) {
        final file = '$base-$w.ttf';
        await File(p.join(dir.path, file)).writeAsBytes(bytes);
        declared.add(FontFile('assets/fonts/${fontSlug(name)}/$file', weight: w));
      }
      await _rewritePubspec((t) => setPubspecFont(t, name, declared), trf('fonte {0}', [name]));
      _console.success(trf('Fonte {0} adicionada ({1} pesos).', [name, files.length]));
      await _loadPreviewFonts();
      return null;
    } on FontDownloadException catch (e) {
      return e.message;
    }
  }

  /// Copies font files (.ttf/.otf) into `assets/fonts/<family>/` and
  /// declares them; weights come from the file names (Bold → 700).
  Future<String?> addFontFiles(String family, List<String> files) async {
    final root = state.root;
    final name = family.trim();
    if (root == null || files.isEmpty) return null;
    if (name.isEmpty) return tr('Dê um nome para a fonte.');
    final dir = Directory(p.join(root, 'assets', 'fonts', fontSlug(name)));
    await dir.create(recursive: true);
    final declared = <FontFile>[];
    for (final f in files) {
      final file = p.basename(f);
      await File(f).copy(p.join(dir.path, file));
      declared.add(
        FontFile(
          'assets/fonts/${fontSlug(name)}/$file',
          weight: weightFromFileName(file),
          italic: italicFromFileName(file),
        ),
      );
    }
    await _rewritePubspec((t) => setPubspecFont(t, name, declared), trf('fonte {0}', [name]));
    _console.success(trf('Fonte {0} adicionada ({1} arquivos).', [name, files.length]));
    await _loadPreviewFonts();
    return null;
  }

  /// Removes [family] from pubspec.yaml; its files go to the backup folder.
  Future<void> removeFont(String family) async {
    final root = state.root;
    if (root == null) return;
    await _rewritePubspec((t) => removePubspecFont(t, family), trf('fonte {0} removida', [family]));
    final dir = Directory(p.join(root, 'assets', 'fonts', fontSlug(family)));
    if (await dir.exists()) {
      final target = p.join(
        ref.read(appDataDirProvider),
        'backups',
        '${state.projectName}-removidos',
        'fonts',
        '${fontSlug(family)}-${DateTime.now().millisecondsSinceEpoch}',
      );
      await Directory(p.dirname(target)).create(recursive: true);
      await dir.rename(target).catchError((_) => dir);
      _console.info(trf('Fonte removida (cópia em {0}).', [target]));
    }
    fontsRevision.value++;
  }

  final _loadedFonts = <String>{};

  /// Loads the project's fonts into the engine so the canvas shows them:
  /// files declared in pubspec.yaml, and FlutterFlow's Google Fonts
  /// (downloaded once to the app's cache).
  Future<void> _loadPreviewFonts() async {
    final root = state.root;
    if (root == null) return;
    var loaded = false;
    for (final f in projectFonts) {
      if (_loadedFonts.contains(f.family)) continue;
      final loader = FontLoader(f.family);
      var any = false;
      for (final file in f.files) {
        final path = p.join(root, file.asset.replaceAll('/', p.separator));
        if (!File(path).existsSync()) continue;
        loader.addFont(File(path).readAsBytes().then(ByteData.sublistView));
        any = true;
      }
      if (!any) continue;
      try {
        await loader.load();
        _loadedFonts.add(f.family);
        loaded = true;
      } catch (e) {
        _console.warn(trf('Não deu para carregar a fonte {0} na prévia: {1}', [f.family, e]));
      }
    }
    final ffPath = flutterFlowThemePath;
    // Tests never download fonts.
    if (ffPath != null && !Platform.environment.containsKey('FLUTTER_TEST')) {
      final families = flutterFlowFontsByStyle(state.buffers[ffPath] ?? '').values.toSet();
      for (final family in families) {
        if (_loadedFonts.contains(family)) continue;
        final cache = Directory(p.join(ref.read(appDataDirProvider), 'fonts', fontSlug(family)));
        try {
          if (!cache.existsSync() || cache.listSync().isEmpty) {
            final files = await downloadGoogleFont(family);
            await cache.create(recursive: true);
            for (final (w, bytes) in files) {
              await File(p.join(cache.path, '$w.ttf')).writeAsBytes(bytes);
            }
          }
          final loader = FontLoader(family);
          for (final f in cache.listSync().whereType<File>()) {
            loader.addFont(f.readAsBytes().then(ByteData.sublistView));
          }
          await loader.load();
          _loadedFonts.add(family);
          loaded = true;
        } catch (_) {
          // Offline or a bad file: the preview keeps the default font.
        }
      }
    }
    if (loaded) fontsRevision.value++;
  }

  // Icon packs ----------------------------------------------------------------

  List<IconPack> _iconPacks = const [];
  final _packageIconPacks = <String, IconPack?>{};

  /// Icon packs of the project besides Material and Font Awesome: pub.dev
  /// packages with an icon font, and icon fonts with a generated class.
  List<IconPack> get iconPacks => _iconPacks;

  /// Font families that hold icons (left out of Tema › Fonte).
  Set<String> get iconFontFamilies => {
    for (final x in _iconPacks)
      if (x.kind == IconPackKind.font) ...x.fontFamilies,
  };

  /// Bumped when [iconPacks] changes.
  final iconPacksRevision = ValueNotifier<int>(0);

  String get _iconFontsDir => iconFontsDir(flutterFlow: isFlutterFlowProject);

  /// Reads the project's icon packs, hands them to the canvas and loads
  /// their fonts.
  Future<void> refreshIconPacks() async {
    final root = state.root;
    final packs = <IconPack>[];
    if (root != null) {
      final roots = readPackageRoots(root);
      final deps = [
        for (final dep in state.pubspec?.dependencies ?? const <String>{})
          if (roots[dep] != null) (dep, roots[dep]!),
      ];
      // A package folder never changes (its version is in the name). New ones
      // are read in the background: big packs (lucide_icons_flutter has 15 MB
      // of code) would freeze the window for seconds.
      final todo = [
        for (final d in deps)
          if (!_packageIconPacks.containsKey(d.$2)) d,
      ];
      if (todo.isNotEmpty) {
        final read = await compute(_readIconPackages, todo);
        for (var i = 0; i < todo.length; i++) {
          _packageIconPacks[todo[i].$2] = read[i];
        }
        // The editor was closed, or another project was opened meanwhile.
        if (!ref.mounted || state.root != root) return;
      }
      for (final (_, dir) in deps) {
        final pack = _packageIconPacks[dir];
        if (pack != null) packs.add(pack);
      }
      final fonts = projectFonts;
      final name = state.pubspec?.name ?? p.basename(root);
      final dir = p.join(root, _iconFontsDir.replaceAll('/', p.separator));
      final ffIcons = p.join(root, flutterFlowCustomIconsFile.replaceAll('/', p.separator));
      final files = state.buffers.keys.toList()..sort();
      for (final f in files) {
        final text = state.buffers[f]!;
        if (text == deletedFile) continue;
        if (!p.isWithin(dir, f) && !(isFlutterFlowProject && p.equals(f, ffIcons))) continue;
        final pack = readIconFontPack(f, text, root: root, packageName: name, fonts: fonts);
        if (pack != null) packs.add(pack);
      }
    }
    _iconPacks = packs;
    registerIconPacks(packs);
    iconPacksRevision.value++;
    await _loadIconFonts();
  }

  /// Loads the icon packs' fonts into the engine so the canvas and the
  /// icon picker draw their glyphs.
  Future<void> _loadIconFonts() async {
    var loaded = false;
    for (final pack in _iconPacks) {
      for (final font in pack.fonts) {
        if (_loadedFonts.contains(font.family)) continue;
        final loader = FontLoader(font.family);
        var any = false;
        for (final path in font.files) {
          if (!File(path).existsSync()) continue;
          loader.addFont(File(path).readAsBytes().then(ByteData.sublistView));
          any = true;
        }
        if (!any) continue;
        try {
          await loader.load();
          _loadedFonts.add(font.family);
          loaded = true;
        } catch (e) {
          _console.warn(trf('Não deu para carregar os ícones {0} na prévia: {1}', [pack.id, e]));
        }
      }
    }
    if (loaded) fontsRevision.value++;
  }

  /// Adds a pub.dev icon package (`flutter pub add`). Returns an error
  /// message or null.
  Future<String?> addIconPackage(String package) async {
    final name = package.trim();
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name)) {
      return tr('Nome de pacote inválido (ex.: phosphor_flutter).');
    }
    final had = hasPackage(name);
    if (!had && !await _addPackage(name)) {
      return trf('Não deu para adicionar {0}. Veja a aba Saída.', [name]);
    }
    if (had && packagesStale) await pubGet();
    await refreshIconPacks();
    final pack = _iconPacks.where((x) => x.id == name).firstOrNull;
    if (pack != null) {
      _console.success(trf('Ícones {0} adicionados ({1} ícones).', [name, pack.count]));
      return null;
    }
    // Not an icon package: leave the pubspec as it was.
    if (!had) await removeDependency(DepSection.dependencies, name);
    return trf('O pacote {0} não tem ícones para usar em Icon(...).', [name]);
  }

  /// Adds an icon font: copies [fontPath] (.ttf/.otf) to assets/fonts,
  /// declares it and generates a class with its glyphs, read from [mapPath]
  /// (FlutterIcon/Fontello config.json, IcoMoon selection.json or the .dart
  /// FlutterIcon generates). Returns an error message or null.
  Future<String?> addIconFont(String fontPath, String mapPath, String rawName) async {
    final root = state.root;
    if (root == null) return null;
    if (rawName.trim().isEmpty) return tr('Dê um nome para os ícones.');
    final cls = iconClassName(rawName);
    final String text;
    try {
      text = await File(mapPath).readAsString();
    } on FileSystemException catch (e) {
      return trf('Não deu para ler {0}: {1}', [
        p.basename(mapPath),
        e.osError?.message ?? e.message,
      ]);
    }
    final Map<String, int> glyphs;
    if (mapPath.toLowerCase().endsWith('.dart')) {
      glyphs = {
        for (final c in parseIconClasses({mapPath: text}, defaultFamily: cls))
          for (final e in c.icons.entries) e.key: e.value.codePoint,
      };
    } else {
      final config = parseIconFontConfig(text);
      if (config == null) {
        return tr(
          'O arquivo não é um config.json (FlutterIcon, Fontello) nem um selection.json (IcoMoon).',
        );
      }
      glyphs = config.glyphs;
    }
    if (glyphs.isEmpty) return tr('Nenhum ícone encontrado no arquivo de configuração.');
    final file = p.join(
      root,
      _iconFontsDir.replaceAll('/', p.separator),
      '${iconFontFileName(cls)}.dart',
    );
    final taken =
        projectFonts.any((f) => f.family == cls) ||
        _iconPacks.any((x) => x.classes.any((c) => c.name == cls)) ||
        (state.buffers.containsKey(file) && state.buffers[file] != deletedFile);
    if (taken) return trf('Já existe {0} no projeto. Escolha outro nome.', [cls]);
    final slug = fontSlug(cls);
    final dir = Directory(p.join(root, 'assets', 'fonts', slug));
    await dir.create(recursive: true);
    final asset = p.basename(fontPath);
    await File(fontPath).copy(p.join(dir.path, asset));
    await _rewritePubspec(
      (t) => setPubspecFont(t, cls, [FontFile('assets/fonts/$slug/$asset')]),
      trf('ícones {0}', [cls]),
    );
    final source = iconFontClassSource(cls, cls, glyphs);
    _commit(trf('Ícones {0}', [cls]), {file: _formatter.tryFormat(source) ?? source});
    await refreshIconPacks();
    _console.success(trf('Ícones {0} adicionados ({1} ícones).', [cls, glyphs.length]));
    return null;
  }

  /// Files that still use [pack]'s classes (relative to the project).
  List<String> iconPackUsers(IconPack pack) {
    final root = state.root ?? '';
    final uses = RegExp('\\b(${pack.classes.map((c) => RegExp.escape(c.name)).join('|')})\\.');
    return [
      for (final e in state.buffers.entries)
        if (e.value != deletedFile &&
            e.key != pack.file &&
            uses.hasMatch(e.value.replaceAll(RegExp('^import .*\$', multiLine: true), '')))
          p.relative(e.key, from: root).replaceAll(r'\', '/'),
    ]..sort();
  }

  /// Removes [pack]: its imports, the generated class and font (fonts) or
  /// the dependency (packages). Refused while code still uses its icons.
  Future<String?> removeIconPack(IconPack pack) async {
    final users = iconPackUsers(pack);
    if (users.isNotEmpty) {
      return trf('Os ícones ainda são usados em {0}. Troque esses ícones antes de remover.', [
        users.take(3).join(', '),
      ]);
    }
    final import = RegExp(
      '^import\\s+[\'"]${RegExp.escape(pack.import)}[\'"]\\s*;[ \\t]*\\r?\\n?',
      multiLine: true,
    );
    final changes = <String, String>{
      for (final e in state.buffers.entries)
        if (e.value != deletedFile && e.key != pack.file && import.hasMatch(e.value))
          e.key: e.value.replaceAll(import, ''),
      if (pack.file != null) pack.file!: deletedFile,
    };
    if (changes.isNotEmpty) _commit(trf('Ícones {0} removidos', [pack.id]), changes);
    if (pack.kind == IconPackKind.package) {
      await removeDependency(DepSection.dependencies, pack.id);
    } else {
      for (final f in pack.fonts) {
        await removeFont(f.family);
      }
    }
    await refreshIconPacks();
    _console.info(trf('Ícones {0} removidos.', [pack.id]));
    return null;
  }

  void themeSetColor(String? mode, String name, int argb) {
    final ff = flutterFlowTheme;
    if (ff != null && mode != null) {
      _commit(trf('Cor {0}', [name]), {
        modeThemePath!: ff.setColor(mode, name, argb),
      }, coalesceKey: 'theme:$mode:$name');
      return;
    }
    final ac = appColors;
    if (ac != null) {
      _commit(trf('Cor {0}', [name]), {
        appColorsPath!: ac.setColor(name, argb),
      }, coalesceKey: 'theme:$name');
    }
  }

  /// Adds a theme color; returns the Dart code that uses it (null on error).
  String? themeAddColor(String rawName, int argb) {
    final name = _camel(rawName);
    if (name.isEmpty) return null;
    // Never write a theme file that no longer parses.
    bool commit(String path, String out) {
      if (parseDartFile(path, out).hasErrors) {
        _message(S.editRefused);
        return false;
      }
      _commit(trf('Nova cor {0}', [name]), {path: out});
      return true;
    }

    try {
      // A Flutteryx app keeps every color in its theme (created if missing).
      if (!isFlutterFlowProject) createAppTheme();
      final ff = flutterFlowTheme;
      if (ff != null) {
        final ok = commit(modeThemePath!, ff.addColor(name, argb));
        return ok ? '$themeClass.of(context).$name' : null;
      }
      final path = appColorsPath;
      if (path == null) return null;
      final ac = appColors ?? AppColorsFile.parse(AppColorsFile.template)!;
      return commit(path, ac.addColor(name, argb)) ? 'AppColors.$name' : null;
    } on ArgumentError catch (e) {
      _message('${e.message}');
      return null;
    }
  }

  void themeRemoveColor(String name) {
    final ff = flutterFlowTheme;
    if (ff != null) {
      _commit(trf('Remover cor {0}', [name]), {modeThemePath!: ff.removeColor(name)});
      return;
    }
    final ac = appColors;
    if (ac != null) _commit(trf('Remover cor {0}', [name]), {appColorsPath!: ac.removeColor(name)});
  }

  /// Usages of a project color in code.
  int colorUsages(String name) {
    final re = RegExp(
      '(FlutterFlowTheme\\.of\\(context\\)|AppTheme\\.of\\(context\\)|AppColors)\\s*\\.\\s*$name\\b',
    );
    return state.buffers.values.fold(0, (a, t) => a + re.allMatches(t).length);
  }

  /// Dark-mode values of the theme colors, keyed like [projectColors].
  Map<String, Color> get projectDarkColors {
    final dark = flutterFlowTheme?.modes[tr('Tema escuro')];
    return {
      for (final c in dark ?? const <ThemeColorEntry>[])
        '$themeClass.of(context).${c.name}': Color(c.value),
    };
  }

  /// Colors offered by the color picker: Dart code → color.
  Map<String, Color> get projectColors {
    final ff = flutterFlowTheme;
    if (ff != null) {
      return {
        for (final c in ff.modes.values.first) '$themeClass.of(context).${c.name}': Color(c.value),
        // A Flutteryx app may also have older AppColors.
        if (!isFlutterFlowProject)
          for (final c in appColors?.colors ?? const <ThemeColorEntry>[])
            'AppColors.${c.name}': Color(c.value),
      };
    }
    return {
      for (final c in appColors?.colors ?? const <ThemeColorEntry>[])
        'AppColors.${c.name}': Color(c.value),
    };
  }

  // Assets ------------------------------------------------------------------

  /// Bumped when files under assets/ change (the assets page re-lists).
  final assetsRevision = ValueNotifier<int>(0);

  List<AssetItem> listProjectAssets() => state.root == null ? const [] : listAssets(state.root!);

  // Action editor values ----------------------------------------------------

  /// FlutterFlow project (GoRouter routes, FFAppState, `_model`).
  bool get isFlutterFlowProject {
    // Asked by every row of Páginas: worked out once per version of the files.
    final b = state.buffers;
    if (!identical(b, _ffOf)) {
      _ffOf = b;
      _ff = appStateClass == 'FFAppState' || flutterFlowThemePath != null;
    }
    return _ff;
  }

  Map<String, String>? _ffOf;
  bool _ff = false;

  /// Values offered by the action editor's pickers for the current page.
  List<FlowVar> flowVariables() {
    // The same answer while nothing it reads changed (the panels ask often).
    final key = (
      state.buffers,
      state.currentClass,
      state.selectedId,
      supabaseTables.value,
      appLanguage,
    );
    final cached = _flowVarsCache;
    if (cached != null &&
        identical(cached.$1.$1, key.$1) &&
        cached.$1.$2 == key.$2 &&
        cached.$1.$3 == key.$3 &&
        identical(cached.$1.$4, key.$4) &&
        cached.$1.$5 == key.$5) {
      return [...cached.$2];
    }
    final out = _flowVariables();
    _flowVarsCache = (key, out);
    return [...out];
  }

  ((Map<String, String>, String?, String?, List<SupaTable>, AppLanguage), List<FlowVar>)?
  _flowVarsCache;

  /// Widget state values read as the widget they come from and the name the
  /// user gave it: `Contador (− / +) · quantidade` instead of the bare field
  /// (`countControllerValue`), which stays when the widget has no name.
  List<FlowVar> _namedWidgetVars(List<FlowVar> vars) {
    final root = state.current?.root;
    if (root == null) return vars;
    final owners = <String, LoomNode>{};
    for (final n in [root, ...root.descendants]) {
      if (widgetValueOf(n.type) == null) continue;
      final field = valueFieldIn(n.props['onChanged']?.value.source);
      if (field != null) owners[field.replaceFirst('_model.', '')] = n;
    }
    if (owners.isEmpty) return vars;
    return [
      for (final v in vars)
        if (v.group == VarGroup.widget && owners[v.code.replaceFirst('_model.', '')] != null)
          () {
            final n = owners[v.code.replaceFirst('_model.', '')]!;
            final widget = specFor(n.type)?.displayName ?? n.type;
            final given = widgetName(n.id);
            return FlowVar(
              v.group,
              '$widget · ${given ?? v.name}',
              v.type,
              v.code,
              note: v.note,
              sub: v.sub,
            );
          }()
        else
          v,
    ];
  }

  List<FlowVar> _flowVariables() {
    final s = state;
    final out = <FlowVar>[
      for (final v in appState?.vars ?? const <AppStateVar>[])
        FlowVar(VarGroup.appState, v.name, v.type, '$appStateClass().${v.name}'),
    ];
    if (authEnabled) {
      for (final (n, t) in authUserValues) {
        out.add(FlowVar(VarGroup.auth, n, t, n));
      }
    }
    final cur = s.current;
    if (cur != null) {
      final dir = p.dirname(cur.file);
      final base = p.basename(cur.file).replaceFirst(RegExp(r'_widget\.dart$'), '');
      final model = p.join(dir, '${base}_model.dart');
      final src =
          s.buffers[model] ?? (File(model).existsSync() ? File(model).readAsStringSync() : null);
      if (src != null) {
        out.addAll(_namedWidgetVars(pageStateVars(src)));
      } else if (s.buffers[cur.file] case final page?) {
        // Plain Flutter page: its State fields.
        out.addAll(_namedWidgetVars(stateFieldVars(page, cur.name)));
      }
      final self = isFlutterFlowProject ? 'widget!' : 'widget';
      for (final prm in cur.params) {
        if (prm.name == 'key') continue;
        // Typed, so passing it to another page's parameter reads right.
        // The page's parameters, or the component's (named as such).
        final group = cur.isPage ? VarGroup.param : VarGroup.componentParam;
        out.add(FlowVar(group, prm.name, prm.type ?? '', '$self.${prm.name}'));
      }
    }
    out.add(
      FlowVar(
        VarGroup.global,
        tr('Data e hora atual'),
        'DateTime',
        currentTimeCode(ff: isFlutterFlowProject),
      ),
    );
    // The rows of the page's query, readable anywhere on the page.
    // The queries of the selected widget and the widgets around it (the
    // innermost first); the same table twice says which rows it is.
    final queries = [
      for (LoomNode? n = s.selected; n != null; n = n.parent)
        if (widgetQueryWrapper(n) != null) ?widgetQuery(n.id),
      ?pageQuery,
    ];
    // API backend queries around it (FlutterFlow): the response's fields.
    for (LoomNode? n = s.selected; n != null; n = n.parent) {
      if (apiResponseOf(n) case final r?) out.addAll(apiResponseVars(r.call, r.response));
    }
    final tables = <String>{};
    for (final q in queries) {
      final label = queryTableLabel(q);
      out.addAll(queryVars(q, sub: tables.add(label) ? label : '$label (${q.rowsVar})'));
    }
    // Which theme the app shows now, for conditions (only with dark mode).
    if (darkModeEnabled) {
      final chosen = isFlutterFlowProject
          ? 'FlutterFlowTheme.themeMode'
          : 'AppThemeMode.mode.value';
      out.addAll([
        FlowVar(
          VarGroup.global,
          tr('Tema escuro ativo'),
          'bool',
          'Theme.of(context).brightness == Brightness.dark',
        ),
        FlowVar(
          VarGroup.global,
          tr('Tema claro ativo'),
          'bool',
          'Theme.of(context).brightness == Brightness.light',
        ),
        FlowVar(VarGroup.global, tr('Tema segue o sistema'), 'bool', '$chosen == ThemeMode.system'),
      ]);
    }
    final fn = s.codeFiles['Custom functions']?.firstOrNull;
    final fnSrc = fn == null ? null : s.buffers[fn];
    if (fnSrc != null) out.addAll(customFunctionVars(fnSrc));
    if (s.selectedId case final id?) {
      out.insertAll(0, [...eventParamVars(id), ...listItemVars(id, base: out)]);
    }
    return out;
  }

  /// Values of query [q]: its rows, and with a single row that row and each
  /// of its fields (`ordensRow?.cliente`).
  List<FlowVar> queryVars(PageQuery q, {String? sub}) {
    final ff = q.ffClass != null;
    final t = supabaseTables.value
        .where(
          (t) =>
              ff ? (t.className ?? flutterFlowTableClass(t.name)) == q.ffClass : t.name == q.table,
        )
        .firstOrNull;
    // The table once (as a sub-heading), its values below.
    final table = sub ?? queryTableLabel(q);
    final out = [
      FlowVar(
        VarGroup.query,
        trf('Todas as linhas ({0})', [q.rowsVar]),
        'List<${q.rowType}>',
        q.rowsVar,
        sub: table,
      ),
    ];
    final row = q.rowVar;
    if (row == null) return out;
    out.add(
      FlowVar(
        VarGroup.query,
        trf('Linha inteira ({0})', [row]),
        ff ? '${q.rowType}?' : 'Map<String, dynamic>?',
        row,
        sub: table,
      ),
    );
    for (final col in t?.columns ?? const <SupaColumn>[]) {
      out.add(
        FlowVar(
          VarGroup.query,
          col.name,
          ff ? '${col.dartType}?' : 'dynamic',
          ff ? '$row?.${col.dartName ?? col.name}' : "$row?['${col.name}']",
          sub: table,
        ),
      );
    }
    // Columns the page already reads (also without the database connected).
    final src = state.buffers[state.current?.file] ?? '';
    final used = RegExp(
      '\\b${RegExp.escape(row)}\\s*\\?\\s*(?:\\.\\s*(\\w+)|\\[\\s*[\'"](\\w+)[\'"]\\s*\\])',
    );
    final known = {for (final v in out) v.code};
    for (final m in used.allMatches(src)) {
      final field = m[1] ?? m[2]!;
      if (field == 'toString') continue;
      final code = m[1] != null ? '$row?.$field' : "$row?['$field']";
      if (!known.add(code)) continue;
      out.add(FlowVar(VarGroup.query, field, '', code, sub: table));
    }
    return out;
  }

  /// Values of an API response [response] of [call] (`OsClienteCall`): the
  /// JSON body, whether it succeeded and each field the call declares.
  List<FlowVar> apiResponseVars(String call, String response) {
    final def = apiCalls.where((c) => c.className == call).firstOrNull;
    final sub = def?.name ?? apiCallLabel(call);
    return [
      FlowVar(
        VarGroup.api,
        tr('Resposta inteira (JSON)'),
        'dynamic',
        '$response.jsonBody',
        sub: sub,
      ),
      FlowVar(VarGroup.api, tr('Deu certo'), 'bool', '$response.succeeded', sub: sub),
      for (final f in def?.paths ?? const <ApiJsonPath>[])
        FlowVar(
          VarGroup.api,
          f.name,
          '${f.type}?',
          '$call.${f.name}($response.jsonBody)',
          sub: sub,
        ),
    ];
  }

  /// The rows variables of every query of the open page (page and widget
  /// queries) → the table each reads.
  Map<String, String> get queryRowVars {
    final root = state.current?.root;
    if (root == null) return const {};
    final out = <String, String>{};
    void add(PageQuery q) {
      final t = queryTableLabel(q);
      out[q.rowsVar] = t;
      if (q.rowVar != null) out[q.rowVar!] = t;
    }

    if (pageQuery case final q?) add(q);
    for (final n in root.descendants) {
      if (widgetQueryWrapper(n) == null) continue;
      if (widgetQuery(n.id) case final q?) add(q);
    }
    return out;
  }

  /// The table a query reads, as the pickers show it (`ordens_de_servico`).
  String queryTableLabel(PageQuery q) {
    if (q.ffClass == null) return q.table;
    final t = supabaseTables.value
        .where((t) => (t.className ?? flutterFlowTableClass(t.name)) == q.ffClass)
        .firstOrNull;
    return t?.name ?? q.ffClass!.replaceFirst(RegExp(r'Table$'), '');
  }

  /// The current item of the dynamic list [id] sits in, and its fields when
  /// it is a database row or a data class (FlutterFlow's "list item").
  /// [base] are the page's other values, used to find the list's type.
  List<FlowVar> listItemVars(String id, {List<FlowVar>? base}) {
    for (LoomNode? n = _node(id); n != null; n = n.parent) {
      final slot = n.parent?.slot('itemBuilder');
      if (slot == null || n.parentSlot != 'itemBuilder' || slot.valueSpan == null) continue;
      final src = state.buffers[n.file];
      if (src == null) return const [];
      final li = listItemOf(slot.valueSpan!.of(src));
      if (li == null) continue;
      final table = boundListSource(n.parent!.id);
      final item = li.item;
      final out = [FlowVar(VarGroup.item, item, '', item)];
      // A JSON item (an API list): the fields the page already reads with
      // FlutterFlow's `getJsonField(item, r'''$.nome''')`.
      final json = RegExp(
        'getJsonField\\(\\s*${RegExp.escape(item)}\\s*,\\s*r?(\'\'\'|\'|")\\\$\\.([^\'"]+)\\1\\s*,?\\s*\\)',
      );
      final seen = <String>{};
      for (final m in json.allMatches(src)) {
        final f = m[2]!;
        if (!seen.add(f)) continue;
        out.add(
          FlowVar(VarGroup.item, f, 'dynamic', "getJsonField($item, r'''\$.$f''')", sub: item),
        );
      }
      final element = table is ListFromValue
          ? _listElementType(n.parent!, li.list, src, base ?? flowVariables())
          : null;
      final fields = element == null ? null : _classSource(element);
      for (final (name, type)
          in fields == null ? const <(String, String)>[] : structFields(fields)) {
        out.add(FlowVar(VarGroup.item, name, type, '$item.$name'));
      }
      if (table is ListFromTable) {
        final t = supabaseTables.value
            .where(
              (t) => table.ffClass != null
                  ? (t.className ?? flutterFlowTableClass(t.name)) == table.ffClass
                  : t.name == table.table,
            )
            .firstOrNull;
        for (final col in t?.columns ?? const <SupaColumn>[]) {
          final dart = table.ffClass == null ? null : (col.dartName ?? col.name);
          out.add(
            FlowVar(
              VarGroup.item,
              col.name,
              table.ffClass == null ? 'dynamic' : '${col.dartType}?',
              itemFieldCode(col.name, dartName: dart, item: item),
            ),
          );
        }
      }
      return out;
    }
    return const [];
  }

  /// Element type of [list] read by [listView]: the type of a value in
  /// [vars], or of the value a local list is built from (FlutterFlow's
  /// `final contas = FFAppState().clientes.where(…).toList();`).
  String? _listElementType(LoomNode listView, String list, String src, List<FlowVar> vars) {
    String? of(String code) =>
        vars.where((v) => v.code == code).map((v) => listElementType(v.type)).nonNulls.firstOrNull;
    final direct = of(list);
    if (direct != null || !RegExp(r'^\w+$').hasMatch(list)) return direct;
    final before = src.substring(0, listView.span.offset);
    final decl = RegExp('(?:final|var|List<\\w+>)\\s+$list\\s*=').allMatches(before).lastOrNull;
    if (decl == null) return null;
    final init = before.substring(decl.end);
    for (final v in vars) {
      final t = listElementType(v.type);
      if (t != null && init.contains(v.code)) return t;
    }
    return null;
  }

  /// Source of the class [name]: an open file, or a FlutterFlow struct
  /// under lib/backend/schema/structs.
  String? _classSource(String name) {
    final decl = RegExp('class\\s+$name\\b');
    for (final b in state.buffers.values) {
      if (b != deletedFile && decl.hasMatch(b)) return b;
    }
    final root = state.root;
    if (root == null) return null;
    final dir = Directory(p.join(root, 'lib', 'backend', 'schema', 'structs'));
    if (!dir.existsSync()) return null;
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      if (decl.hasMatch(text)) return text;
    }
    return null;
  }

  /// Where the `ListView.builder` [id] takes its items from, or null when
  /// it has a fixed count.
  ListSource? boundListSource(String id) {
    final n = _node(id);
    final slot = n?.slot('itemBuilder');
    final src = n == null ? null : state.buffers[n.file];
    if (n == null || slot?.valueSpan == null || src == null) return null;
    final list = itemListOf(slot!.valueSpan!.of(src));
    if (list == null) return null;
    final t = list == 'rows' ? _tableAround(n) : null;
    if (t != null) return t;
    final m = RegExp(r'^\((.+) \?\? const \[\]\)$').firstMatch(list);
    return m != null ? ListFromValue(m[1]!, nullable: true) : ListFromValue(list);
  }

  /// The table read by the "Dados da lista/tabela" query right around [n].
  ListFromTable? _tableAround(LoomNode n) {
    final fb = n.parent;
    if (fb == null ||
        !(fb.type.startsWith('FutureBuilder') || fb.type.startsWith('StreamBuilder'))) {
      return null;
    }
    final future = (fb.props['future'] ?? fb.props['stream'])?.value.source;
    return future == null ? null : tableOfFuture(future);
  }

  /// [source] ready to write in [file]: a realtime table gets a State field
  /// for its stream, unique in the file (the one it had stays).
  ListSource? _withStreamField(ListSource? source, String file, LoomNode replaced) {
    if (source is! ListFromTable || !source.realtime || source.streamVar != null) return source;
    final src = state.buffers[file] ?? '';
    final outside = src.replaceRange(replaced.span.offset, replaced.span.end, '');
    final q = PageQuery(table: source.table, ffClass: source.ffClass, rowsVar: '');
    final (base, _) = queryVarNames('list', q);
    var name = '${base}Stream';
    for (var i = 2; RegExp('\\b$name\\b').hasMatch(outside); i++) {
      name = '$base${i}Stream';
    }
    return source.withRealtime(true, streamVar: name);
  }

  /// After binding a list or table: its stream field (realtime), the import
  /// it needs, and no field nothing reads any more.
  void _afterTableBind(String file, ListSource? source) {
    final owner = state.current?.name;
    final live = source is ListFromTable && source.realtime ? source : null;
    final q = live == null
        ? null
        : PageQuery(
            table: live.table,
            ffClass: live.ffClass,
            rowsVar: live.streamVar!.replaceFirst(RegExp(r'Stream$'), ''),
            realtime: true,
          );
    if (q != null) _ensureQueryImport(file, q);
    if (owner != null) _syncQueryFields(file, owner, q);
  }

  /// Makes the `ListView.builder` [id] build one item per element of
  /// [source] (null: back to a fixed count). Inside, `item` is the current
  /// element.
  void bindListView(String id, ListSource? source) {
    final n = _node(id);
    final src = n == null ? null : state.buffers[n.file];
    final child = n?.slot('itemBuilder')?.children.firstOrNull;
    if (n == null || src == null || child == null) return;
    source = _withStreamField(source, n.file, _dataQueryTop(n));
    final args = [
      for (final pr in n.props.values)
        if (pr.name != 'itemCount') pr.argSpan.of(src),
    ].join(', ');
    final childSrc = child.span.of(src);
    // Keep the names the items already use (FlutterFlow: `contasItem`).
    final builder = n.slot('itemBuilder')?.valueSpan?.of(src);
    final li = builder == null ? null : listItemOf(builder);
    if (source == null &&
        li != null &&
        RegExp('\\b(${li.item}|${li.index})\\b').hasMatch(childSrc)) {
      _message(
        trf('Os itens usam "{0}". Troque a origem por outra lista em vez de quantidade fixa.', [
          li.item,
        ]),
      );
      return;
    }
    // A list bound to a table is the child of its FutureBuilder.
    // A list bound to a table sits in its query FutureBuilder(s).
    final target = _dataQueryTop(n);
    // Method chains after the widget (`.animateOnPageLoad(…)`) stay.
    final chain = target.argListSpan == null
        ? ''
        : src.substring(target.argListSpan!.end, target.span.end);
    final code = source == null
        ? 'ListView.builder(${args.isEmpty ? '' : '$args, '}itemCount: 3, '
              'itemBuilder: (context, index) => $childSrc)'
        : boundListViewCode(
            source: source,
            args: args,
            child: childSrc,
            item: li?.item ?? listItemName,
            index: li?.index ?? 'index',
            loading: source is ListFromTable
                ? loadingCodeFor(state.current!.file)
                : 'const CircularProgressIndicator()',
          );
    final ok = apply(
      tr('Dados da lista'),
      (c) => WidgetOps.replaceSource(c, target.id, '$code$chain'),
    );
    if (ok && source is ListFromTable && source.ffClass == null) {
      final file = state.current?.file;
      final text = file == null ? null : state.buffers[file];
      if (file != null && text != null) {
        final out = ensureImport(text, 'package:supabase_flutter/supabase_flutter.dart');
        if (out != text) _commit('Import', {file: out}, coalesceKey: 'import');
      }
    }
    if (ok) _afterTableBind(n.file, source);
    _selectListView(target.id);
  }

  /// State variables of the open page or component (FlutterFlow "Page
  /// State" / "Component State").
  List<FlowVar> localStateVars() => flowVariables().where((v) => v.group == VarGroup.page).toList();

  /// Where they live: the page model (FlutterFlow) or the page file.
  ({String file, bool model})? get _localStateFile {
    final cur = state.current;
    if (cur == null) return null;
    final model = modelPathOf(cur.file);
    final m = state.buffers[model];
    if (m != null && m != deletedFile) return (file: model, model: true);
    return (file: cur.file, model: false);
  }

  /// Creates the state variable [name]. Null when done, else why not.
  String? addLocalStateVar(String type, String name, {String initial = ''}) {
    final cur = state.current;
    final target = _localStateFile;
    if (cur == null || target == null) return tr('Abra uma página ou componente.');
    if (!RegExp(r'^[a-zA-Z_]\w*$').hasMatch(name)) return tr('Nome inválido.');
    if (localStateVars().any((v) => v.code.split('.').last == name)) {
      return trf('Já existe uma variável "{0}".', [name]);
    }
    var src = state.buffers[target.file]!;
    if (!target.model && !RegExp('extends\\s+State<${cur.name}>').hasMatch(src)) {
      // A StatelessWidget becomes stateful to hold the field.
      final conv = convertToStateful(src, cur.name);
      if (conv == null) return tr('Não consegui transformar a página em StatefulWidget.');
      src = _formatter.tryFormat(conv) ?? conv;
    }
    final out = addLocalState(
      src,
      type: type,
      name: name,
      initial: initial,
      stateOf: target.model ? null : cur.name,
      ff: isFlutterFlowProject && target.model,
      component: !cur.isPage,
    );
    if (out == src) return tr('Não encontrei onde criar a variável.');
    _commit(trf('Criar variável {0}', [name]), {target.file: out});
    // A variable of one of the app's data types needs its import.
    importDataTypesInto(target.file);
    return null;
  }

  /// Times the state variable [name] is read or written in the open file.
  int localStateUsages(String name) {
    final cur = state.current;
    final src = cur == null ? null : state.buffers[cur.file];
    if (src == null) return 0;
    final model = _localStateFile?.model ?? false;
    final re = RegExp(model ? '_model\\.$name\\b' : '\\b$name\\b');
    // A plain State field also matches its own declaration.
    return re.allMatches(src).length - (model ? 0 : 1);
  }

  void removeLocalStateVar(String name) {
    final cur = state.current;
    final target = _localStateFile;
    if (cur == null || target == null) return;
    final src = state.buffers[target.file]!;
    final out = removeLocalState(src, name, stateOf: target.model ? null : cur.name);
    if (out != src) _commit(trf('Remover variável {0}', [name]), {target.file: out});
  }

  /// Plain projects format dates with package intl (`DateFormat`): its
  /// import in the current file and the dependency in pubspec.yaml.
  Future<void> ensureIntl() async {
    if (isFlutterFlowProject) return;
    final file = state.current?.file;
    final text = file == null ? null : state.buffers[file];
    if (file != null && text != null) {
      final out = ensureImport(text, 'package:intl/intl.dart');
      if (out != text) _commit('Import', {file: out}, coalesceKey: 'import');
    }
    final root = state.root;
    if (root == null) return;
    if (!(state.pubspec?.dependencies.contains('intl') ?? true)) {
      // `flutter pub add` picks a version that fits and downloads it.
      final code = await pubAdd('intl');
      if (code != 0) await setDependency(DepSection.dependencies, 'intl', 'any');
      return;
    }
    // In pubspec.yaml but never downloaded: the import would not resolve.
    final config = File(p.join(root, '.dart_tool', 'package_config.json'));
    final resolved = config.existsSync() && config.readAsStringSync().contains('"name": "intl"');
    if (!resolved) await pubGet();
  }

  /// Where the `AppDataTable` [id] takes its rows from: null when they are
  /// written in the code (a list literal).
  ListSource? boundTableSource(String id) {
    final n = _node(id);
    final src = n == null ? null : state.buffers[n.file];
    final rows = n?.props['rows'];
    if (n == null || src == null || rows == null) return null;
    final code = rows.valueSpan.of(src).trim();
    if (code.startsWith('[') || code.startsWith('const [') || code.startsWith('<')) return null;
    final t = code == 'rows' ? _tableAround(n) : null;
    if (t != null) return t;
    final m = RegExp(r'^(.+) \?\? const \[\]$').firstMatch(code);
    return m != null ? ListFromValue(m[1]!, nullable: true) : ListFromValue(code);
  }

  /// Makes the `AppDataTable` [id] show the rows of [source] (null: back to
  /// rows written in the code, one sample row per column).
  void bindTable(String id, ListSource? source) {
    final n = _node(id);
    final src = n == null ? null : state.buffers[n.file];
    final rows = n?.props['rows'];
    if (n == null || src == null || rows == null) return;
    final fields = [
      for (final f
          in (n.props['fields']?.value is ExprList)
              ? (n.props['fields']!.value as ExprList).elements
              : const <LoomExpr>[])
        if (f is ExprLiteral && f.value is String) f.value! as String,
    ];
    final rowsCode = switch (source) {
      null => stringMapListCode(fields),
      ListFromValue(:final code, :final nullable) => nullable ? '$code ?? const []' : code,
      ListFromTable() => 'rows',
    };
    // The table itself (with its `.animate…` chain) with the new rows.
    final start = n.span.offset;
    final table =
        src.substring(start, rows.valueSpan.offset) +
        rowsCode +
        src.substring(rows.valueSpan.end, n.argListSpan?.end ?? n.span.end);
    final chain = n.argListSpan == null ? '' : src.substring(n.argListSpan!.end, n.span.end);
    final target = _dataQueryTop(n);
    source = _withStreamField(source, n.file, target);
    final code = source is ListFromTable
        ? futureRowsCode(source, '$table$chain', loading: loadingCodeFor(state.current!.file))
        : '$table$chain';
    final ok = apply(tr('Dados da tabela'), (c) => WidgetOps.replaceSource(c, target.id, code));
    if (ok && source is ListFromTable && source.ffClass == null) {
      final file = state.current?.file;
      final text = file == null ? null : state.buffers[file];
      if (file != null && text != null) {
        final out = ensureImport(text, 'package:supabase_flutter/supabase_flutter.dart');
        if (out != text) _commit('Import', {file: out}, coalesceKey: 'import');
      }
    }
    if (ok) _afterTableBind(n.file, source);
    // Select the table again (it may sit under a new FutureBuilder).
    final t = _node(target.id);
    if (t != null) select(visibleNode(t).id);
  }

  /// [n] with the database query FutureBuilders around it (replaced
  /// together, so binding again never nests a second query).
  LoomNode _dataQueryTop(LoomNode n) {
    var t = n;
    while (t.parent != null && isDataQuery(t.parent!)) {
      t = t.parent!;
    }
    return t;
  }

  /// Titles and row fields of the `AppDataTable` [id].
  void setAppTableColumns(String id, List<String> titles, List<String> fields) {
    setProp(id, 'columns', stringListCode(titles));
    setProp(id, 'fields', stringListCode(fields));
  }

  /// The page field that keeps the value of the widget [id] (a rating, a
  /// picked option, a checkbox), written by its `onChanged`; null when none.
  String? valueStateOf(String id) => valueFieldIn(_node(id)?.props['onChanged']?.value.source);

  /// Keeps the value of the widget [id] in the page, as FlutterFlow does
  /// (`_model.ratingBarValue`, `_model.switchValue`…), so texts, conditions
  /// and actions can read it. Native widgets (Checkbox, Switch, Slider) also
  /// show that value; a timer gets its controller for the timer actions.
  void wireValueState(String id) {
    final cur = state.current;
    final target = _localStateFile;
    final first = _node(id);
    final spec = first == null ? null : widgetValueOf(first.type);
    if (cur == null || target == null || first == null || spec == null) return;
    if (valueStateOf(id) != null) return;
    final type = first.type;
    final text = '${state.buffers[cur.file] ?? ''}\n${state.buffers[target.file] ?? ''}';
    String free(String base) {
      var name = base;
      for (var i = 2; RegExp('\\b$name\\b').hasMatch(text); i++) {
        name = '$base$i';
      }
      return name;
    }

    final name = free(spec.field);
    // Timer, tabs and carousel are driven by actions through a controller.
    final controllerClass = widgetControllers[type];
    final timer = controllerClass != null && !first.props.containsKey('controller')
        ? free(controllerClass.$2)
        : null;
    var src = state.buffers[target.file]!;
    if (!target.model && !RegExp('extends\\s+State<${cur.name}>').hasMatch(src)) {
      final conv = convertToStateful(src, cur.name);
      if (conv == null) return _message(tr('Não consegui transformar a página em StatefulWidget.'));
      src = _formatter.tryFormat(conv) ?? conv;
    }
    final stateOf = target.model ? null : cur.name;
    var out = addWidgetStateField(
      src,
      type: spec.type,
      name: name,
      widget: spec.widget,
      stateOf: stateOf,
    );
    if (out == src) return;
    if (timer != null) {
      out = addWidgetStateField(
        out,
        type: controllerClass!.$1,
        name: timer,
        widget: spec.widget,
        stateOf: stateOf,
        initial: '${controllerClass.$1}()',
      );
      // The model file needs the helper's import for the controller type.
      final helper = appWidgetOf(type);
      if (target.model && helper != null && state.root != null) {
        out = ensureImport(
          out,
          relativeImport(from: target.file, to: p.join(state.root!, helper.file)),
        );
      }
    }
    _commit(tr('Estado do widget'), {target.file: out}, coalesceKey: 'widgetState');
    final ref = target.model ? '_model.$name' : name;
    final set = isFlutterFlowProject ? 'safeSetState' : 'setState';
    setProp(id, 'onChanged', '(value) => $set(() => $ref = value)');
    // Native widgets show the page value (the fallback is their start value).
    if (spec.prop != null) {
      final now = _node(id)?.props[spec.prop!]?.value.source.trim();
      final start = now != null && RegExp(r'^(true|false|-?\d+(\.\d+)?)$').hasMatch(now)
          ? now
          : spec.fallback!;
      setProp(id, spec.prop!, '$ref ?? $start');
    }
    if (timer != null) setProp(id, 'controller', target.model ? '_model.$timer' : timer);
  }

  /// The start value of a native value widget wired to the page
  /// (`value: switchValue ?? true` → `true`), or null when it isn't wired.
  String? valueStart(String id) {
    final n = _node(id);
    final prop = n == null ? null : nativeValueWidgets[n.type]?.prop;
    if (n == null || prop == null || valueStateOf(id) == null) return null;
    return RegExp(r'\?\?\s*(.+)$').firstMatch(n.props[prop]?.value.source.trim() ?? '')?[1];
  }

  /// Changes that start value, keeping the widget tied to its page value.
  void setValueStart(String id, String code) {
    final n = _node(id);
    final prop = n == null ? null : nativeValueWidgets[n.type]?.prop;
    final field = valueStateOf(id);
    if (n == null || prop == null || field == null) return;
    setProp(id, prop, '$field ?? $code');
  }

  /// The open page's Scaffold has a drawer or an end drawer.
  bool get pageHasDrawer {
    final root = state.current?.root;
    if (root == null) return false;
    return [root, ...root.descendants].any(
      (n) =>
          n.type == 'Scaffold' &&
          ((n.slot('drawer')?.children.isNotEmpty ?? false) ||
              (n.slot('endDrawer')?.children.isNotEmpty ?? false)),
    );
  }

  /// The drawer actions call `scaffoldKey.currentState!`: gives the page's
  /// Scaffold that key (as FlutterFlow pages have) when it is missing.
  void ensureScaffoldKey() {
    final cur = state.current;
    final root = cur?.root;
    if (cur == null || root == null) return;
    final scaffold = [root, ...root.descendants].where((n) => n.type == 'Scaffold').firstOrNull;
    if (scaffold == null) return;
    var src = state.buffers[cur.file]!;
    if (!RegExp(r'\bscaffoldKey\s*=').hasMatch(src)) {
      if (!RegExp('extends\\s+State<${cur.name}>').hasMatch(src)) {
        final conv = convertToStateful(src, cur.name);
        if (conv == null) return;
        src = _formatter.tryFormat(conv) ?? conv;
      }
      final out = addWidgetStateField(
        src,
        type: 'GlobalKey<ScaffoldState>',
        name: 'scaffoldKey',
        widget: 'Scaffold',
        stateOf: cur.name,
        initial: 'GlobalKey<ScaffoldState>()',
      );
      if (out == src) return;
      _commit(tr('Chave do Scaffold'), {cur.file: out}, coalesceKey: 'import');
    }
    final now = state.current?.root;
    final node = now == null
        ? null
        : [now, ...now.descendants].where((n) => n.type == 'Scaffold').firstOrNull;
    if (node != null && !node.props.containsKey('key')) {
      final selected = state.selectedId;
      setProp(node.id, 'key', 'scaffoldKey');
      if (selected != null) select(selected);
    }
  }

  // Stripe payments --------------------------------------------------------

  /// The products of Configurações do app › Pagamentos (null: not set up).
  StripeConfig? get stripeConfig {
    final f = _projectFile(stripeFile);
    return f == null ? null : readStripe(state.buffers[f]!);
  }

  /// Writes the Stripe products into the app. Null when done, else why not.
  String? saveStripe(StripeConfig config) {
    final path = _abs(stripeFile);
    if (path == null) return tr('Abra um projeto.');
    final ids = <String>{};
    for (final x in config.products) {
      if (x.id.isEmpty) return tr('Dê um nome a cada produto.');
      if (!ids.add(x.id)) return trf('Há dois produtos chamados "{0}".', [x.name]);
      final bad = stripeLinkProblem(x.link);
      if (bad != null) return '${x.name}: ${stripeLinkMessage(bad)}';
    }
    if (config.portalLink.trim().isNotEmpty) {
      final bad = stripeLinkProblem(config.portalLink);
      if (bad != null) return '${tr('Portal do cliente')}: ${stripeLinkMessage(bad)}';
    }
    _commit(tr('Pagamentos (Stripe)'), {path: stripeSource(config)}, selectId: state.selectedId);
    if (!(state.pubspec?.dependencies.contains('url_launcher') ?? false)) {
      _addPackage('url_launcher');
    }
    return null;
  }

  /// What is wrong with a Stripe link, in words.
  static String stripeLinkMessage(String problem) => switch (problem) {
    'vazio' => tr('cole o link de pagamento.'),
    'chave secreta' => tr(
      'isso é uma chave secreta do Stripe. Ela nunca pode ficar no app: cole o link de '
      'pagamento (https://buy.stripe.com/…).',
    ),
    'outro site' => tr('o link precisa ser do Stripe (https://buy.stripe.com/…).'),
    _ => tr('o link precisa começar com https://.'),
  };

  // Push notifications -----------------------------------------------------

  /// What Configurações do app › Notificações push wrote (null: off).
  PushConfig? get pushConfig {
    final f = _projectFile(pushFile);
    return f == null ? null : readPush(state.buffers[f]!);
  }

  /// `main.dart` already starts push before `runApp`.
  bool get pushStartsInMain =>
      (state.buffers[_abs('lib/main.dart')] ?? '').contains('PushNotifications.init()');

  /// Turns push on with [config]: the helper file, its start in `main()`,
  /// Android's notification permission and the Firebase packages. Null when
  /// done, else what still has to be done by hand.
  Future<String?> savePush(PushConfig config) async {
    final path = _abs(pushFile);
    final mainPath = _abs('lib/main.dart');
    if (path == null || mainPath == null) return tr('Abra um projeto.');
    final files = <String, String>{path: pushSource(config)};
    String? note;
    final main = state.buffers[mainPath];
    if (main != null && main != deletedFile) {
      final out = addPushInit(main, relativeImport(from: mainPath, to: path));
      if (out == null || parseDartFile(mainPath, out).hasErrors) {
        note = tr(
          'Não consegui editar o main.dart: chame "await PushNotifications.init();" antes do '
          'runApp.',
        );
      } else if (out != main) {
        files[mainPath] = out;
      }
    }
    _commit(tr('Notificações push'), files, selectId: state.selectedId);
    final manifest = _manifestPath;
    if (manifest != null) {
      final src = _readOr(manifest);
      final out = addPostNotifications(src);
      if (out != src) await writeProjectFile(manifest, out);
    }
    for (final pkg in pushPackages) {
      if (!(state.pubspec?.dependencies.contains(pkg) ?? false)) await _addPackage(pkg);
    }
    appConfigRevision.value++;
    return note;
  }

  // Data types (structs / enums) ------------------------------------------

  String? _abs(String rel) => state.root == null ? null : p.normalize(p.join(state.root!, rel));

  bool _inDir(String file, String relDir) {
    final dir = _abs(relDir);
    return dir != null && p.isWithin(dir, file);
  }

  /// The structs of the project (FlutterFlow's "Data Types"), by name.
  List<DataStruct> get dataStructs {
    final dir = isFlutterFlowProject ? ffStructsDir : plainModelsDir;
    final out = <DataStruct>[];
    for (final e in state.buffers.entries) {
      if (e.value == deletedFile || !_inDir(e.key, dir)) continue;
      final s = readStruct(e.value);
      if (s != null) out.add(s);
    }
    return out..sort((a, b) => a.name.compareTo(b.name));
  }

  /// The enums of the project.
  List<DataEnum> get dataEnums {
    final f = _projectFile(enumsFile(flutterFlow: isFlutterFlowProject));
    return f == null ? const [] : readEnums(state.buffers[f]!);
  }

  /// The data types (structs) as written in code (`ClienteStruct` in
  /// FlutterFlow, `Cliente` in plain projects).
  List<String> get dataStructClasses => [
    for (final s in dataStructs) structClass(s.name, flutterFlow: isFlutterFlowProject),
  ];

  /// Names a variable, a parameter or a field can have as type: the data
  /// types as they are written in code (`ClienteStruct` in FlutterFlow).
  List<String> get dataTypeNames => [
    for (final s in dataStructs) structClass(s.name, flutterFlow: isFlutterFlowProject),
    for (final e in dataEnums) e.name,
  ];

  String? _checkTypeName(String name, {String? oldName}) {
    if (!RegExp(r'^[A-Z][A-Za-z0-9]*$').hasMatch(name)) {
      return tr('O nome começa com letra maiúscula e só tem letras e números.');
    }
    if (name != oldName &&
        (dataStructs.any((s) => s.name == name) ||
            dataEnums.any((e) => e.name == name) ||
            state.classes.containsKey(name) ||
            scalarTypes.contains(name))) {
      return trf('Já existe "{0}" no projeto.', [name]);
    }
    return null;
  }

  /// Files of every struct of a plain project, written again so each one
  /// imports the types it uses.
  Map<String, String> _plainStructFiles(List<DataStruct> structs, List<DataEnum> enums) {
    final names = {for (final s in structs) s.name};
    final enumNames = {for (final e in enums) e.name};
    return {
      for (final s in structs)
        _abs(structFile(s.name, flutterFlow: false))!: plainStructSource(
          s,
          structs: names,
          enums: enumNames,
        ),
    };
  }

  /// Creates or changes a struct ([oldName] when it is renamed). Null when
  /// done, else why not.
  String? saveDataStruct(DataStruct s, {String? oldName}) {
    if (state.root == null) return tr('Abra um projeto.');
    final bad = _checkTypeName(s.name, oldName: oldName);
    if (bad != null) return bad;
    final seen = <String>{};
    for (final f in s.fields) {
      if (!RegExp(r'^[a-z_][A-Za-z0-9_]*$').hasMatch(f.name)) {
        return trf('Nome de campo inválido: "{0}".', [f.name]);
      }
      if (!seen.add(f.name)) return trf('O campo "{0}" está repetido.', [f.name]);
    }
    final ff = isFlutterFlowProject;
    if (ff && s.fields.any((f) => !scalarTypes.contains(f.type))) {
      return tr('Neste projeto os campos são texto, número, verdadeiro/falso ou data.');
    }
    final others = dataStructs.where((x) => x.name != (oldName ?? s.name)).toList();
    final all = [...others, s];
    final files = <String, String>{};
    if (oldName != null && oldName != s.name) {
      files[_abs(structFile(oldName, flutterFlow: ff))!] = deletedFile;
    }
    if (ff) {
      files[_abs(structFile(s.name, flutterFlow: true))!] = ffStructSource(s);
      files[_abs(ffStructsIndex)!] = ffIndexSource([for (final x in all) x.name]);
    } else {
      files.addAll(_plainStructFiles(all, dataEnums));
    }
    _commit(trf('Tipo de dados {0}', [s.name]), files, selectId: state.selectedId);
    return null;
  }

  void deleteDataStruct(String name) {
    if (state.root == null) return;
    final ff = isFlutterFlowProject;
    final rest = dataStructs.where((x) => x.name != name).toList();
    final files = <String, String>{_abs(structFile(name, flutterFlow: ff))!: deletedFile};
    if (ff) {
      files[_abs(ffStructsIndex)!] = ffIndexSource([for (final x in rest) x.name]);
    }
    _commit(trf('Apagar tipo {0}', [name]), files, selectId: state.selectedId);
  }

  /// Creates or changes an enum. Null when done, else why not.
  String? saveDataEnum(DataEnum e, {String? oldName}) {
    if (state.root == null) return tr('Abra um projeto.');
    final bad = _checkTypeName(e.name, oldName: oldName);
    if (bad != null) return bad;
    if (e.values.isEmpty) return tr('Um enum precisa de pelo menos um valor.');
    final seen = <String>{};
    for (final v in e.values) {
      if (!RegExp(r'^[a-z_][A-Za-z0-9_]*$').hasMatch(v)) {
        return trf('Valor inválido: "{0}" (comece com letra minúscula, sem espaços).', [v]);
      }
      if (!seen.add(v)) return trf('O valor "{0}" está repetido.', [v]);
    }
    final all = [...dataEnums.where((x) => x.name != (oldName ?? e.name)), e]
      ..sort((a, b) => a.name.compareTo(b.name));
    _writeEnums(all, trf('Enum {0}', [e.name]));
    return null;
  }

  void deleteDataEnum(String name) =>
      _writeEnums(dataEnums.where((x) => x.name != name).toList(), trf('Apagar enum {0}', [name]));

  void _writeEnums(List<DataEnum> all, String label) {
    final ff = isFlutterFlowProject;
    final path = _abs(enumsFile(flutterFlow: ff));
    if (path == null) return;
    final files = <String, String>{
      path: all.isEmpty && !ff ? deletedFile : (ff ? ffEnumsSource(all) : plainEnumsSource(all)),
      // Plain structs that use an enum import the enums file.
      if (!ff) ..._plainStructFiles(dataStructs, all),
    };
    _commit(label, files, selectId: state.selectedId);
  }

  /// Imports, in [file], the data types its code names (a state variable or
  /// a parameter of that type was just created).
  void importDataTypesInto(String file) {
    final src = state.buffers[file];
    if (src == null || src == deletedFile || state.root == null) return;
    final ff = isFlutterFlowProject;
    var out = src;
    for (final s in dataStructs) {
      final cls = structClass(s.name, flutterFlow: ff);
      if (!RegExp('\\b$cls\\b').hasMatch(src)) continue;
      final target = _abs(ff ? ffStructsIndex : structFile(s.name, flutterFlow: false))!;
      if (!p.equals(target, file)) out = ensureImport(out, relativeImport(from: file, to: target));
    }
    final enums = _abs(enumsFile(flutterFlow: ff))!;
    if (dataEnums.any((e) => RegExp('\\b${e.name}\\b').hasMatch(src)) && !p.equals(enums, file)) {
      out = ensureImport(out, relativeImport(from: file, to: enums));
    }
    if (out != src) {
      _commit('Import', {file: out}, selectId: state.selectedId, coalesceKey: 'import');
    }
  }

  /// Controller class and field name of the helper widgets actions drive.
  static const widgetControllers = {
    'AppTimer': ('AppTimerController', 'timerController'),
    'AppTabBar': ('AppTabBarController', 'tabBarController'),
    'AppCarousel': ('AppCarouselController', 'carouselController'),
    'AppSignature': ('AppSignatureController', 'signatureController'),
  };

  /// Tabs and carousels of the open page: (label, controller code) for the
  /// "ir para a aba / slide" actions.
  List<(String, String)> get pageIndexControllers {
    final root = state.current?.root;
    if (root == null) return const [];
    return [
      for (final n in [root, ...root.descendants])
        if (n.type == 'AppTabBar' || n.type == 'AppCarousel')
          if (n.props['controller']?.value.source.trim() case final c?)
            (
              '${specFor(n.type)?.displayName ?? n.type}'
                  '${widgetName(n.id) == null ? '' : ' · ${widgetName(n.id)}'}',
              c,
            ),
    ];
  }

  static const _scrollTypes = {
    'SingleChildScrollView',
    'ListView',
    'ListView.builder',
    'ListView.separated',
    'GridView.count',
    'GridView.builder',
  };

  /// Scrolling areas of the open page: (label, controller code, node id).
  /// One without a controller yet gets the name it will have when an action
  /// uses it (see [ensureScrollController]).
  List<({String label, String code, String id, bool wired})> get pageScrollViews {
    final cur = state.current;
    final root = cur?.root;
    if (cur == null || root == null) return const [];
    final src = state.buffers[cur.file] ?? '';
    final taken = <String>{};
    final out = <({String label, String code, String id, bool wired})>[];
    for (final n in [root, ...root.descendants]) {
      if (!_scrollTypes.contains(n.type)) continue;
      final label =
          '${specFor(n.type)?.displayName ?? n.type}'
          '${widgetName(n.id) == null ? '' : ' · ${widgetName(n.id)}'}';
      final has = n.props['controller']?.value.source.trim();
      if (has != null) {
        out.add((label: label, code: has, id: n.id, wired: true));
        continue;
      }
      final given = widgetName(n.id);
      final base =
          '${given ?? switch (n.type) {
                'SingleChildScrollView' => 'scrollView',
                'GridView.count' || 'GridView.builder' => 'gridView',
                _ => 'listView',
              }}ScrollController';
      var name = base;
      // Taken: declared in the page or already another widget's controller
      // (an action that only names it doesn't take it).
      bool used(String x) =>
          RegExp('(?:final|late|ScrollController\\??)\\s+$x\\b|controller:\\s*$x\\b').hasMatch(src);
      for (var i = 2; taken.contains(name) || used(name); i++) {
        name = '$base$i';
      }
      taken.add(name);
      out.add((label: label, code: name, id: n.id, wired: false));
    }
    return out;
  }

  /// Gives the scrolling area an action named ([code]) its controller: a
  /// field of the page's State and `controller:` on the widget.
  void ensureScrollController(String code) {
    final cur = state.current;
    if (cur == null) return;
    final view = pageScrollViews.where((v) => v.code == code && !v.wired).firstOrNull;
    if (view == null) return;
    var src = state.buffers[cur.file]!;
    if (!RegExp('extends\\s+State<${cur.name}>').hasMatch(src)) {
      final conv = convertToStateful(src, cur.name);
      if (conv == null) return;
      src = _formatter.tryFormat(conv) ?? conv;
    }
    final out = addWidgetStateField(
      src,
      type: 'ScrollController',
      name: code,
      widget: 'Scroll',
      stateOf: cur.name,
      initial: 'ScrollController()',
    );
    if (out == src && !RegExp('\\b$code\\b').hasMatch(src)) return;
    if (out != src) _commit(tr('Controle de rolagem'), {cur.file: out}, coalesceKey: 'import');
    final selected = state.selectedId;
    if (_node(view.id) != null) setProp(view.id, 'controller', code);
    if (selected != null) select(selected);
  }

  /// Signature areas of the open page: (label, controller code).
  List<(String, String)> get pageSignatures {
    final root = state.current?.root;
    if (root == null) return const [];
    return [
      for (final n in [root, ...root.descendants])
        if (n.type == 'AppSignature')
          if (n.props['controller']?.value.source.trim() case final c?)
            (widgetName(n.id) ?? c.replaceFirst('_model.', ''), c),
    ];
  }

  /// Accessibility and responsiveness hints for the open page or component.
  List<AccessibilityIssue> get accessibilityOfCurrent {
    final root = state.current?.root;
    return root == null ? const [] : accessibilityIssues(root);
  }

  /// Timer controllers of the open page: (label, code) for the timer actions.
  List<(String, String)> get pageTimers {
    final root = state.current?.root;
    if (root == null) return const [];
    return [
      for (final n in [root, ...root.descendants])
        if (n.type == 'AppTimer')
          if (n.props['controller']?.value.source.trim() case final c?)
            (widgetName(n.id) ?? c.replaceFirst('_model.', ''), c),
    ];
  }

  /// Text fields of the open page with their controller and focus node, for
  /// the "set text" / "focus" actions.
  List<({String label, String controller, String? focusNode})> get pageTextFields {
    final root = state.current?.root;
    if (root == null) return const [];
    return [
      for (final n in [root, ...root.descendants])
        if (n.type == 'TextField' || n.type == 'TextFormField')
          if (n.props['controller']?.value.source.trim() case final c?)
            (
              label: widgetName(n.id) ?? stateFieldName(c) ?? c,
              controller: c,
              focusNode: n.props['focusNode']?.value.source.trim(),
            ),
    ];
  }

  /// The field that keeps the day picked in the calendar [id] (its
  /// `onChanged: (date) => setState(() => x = date)`), or null.
  String? calendarStateOf(String id) {
    final n = _node(id);
    final src = n?.props['onChanged']?.value.source ?? '';
    return RegExp(r'=>\s*(\S+)\s*=\s*\w+\s*\)').firstMatch(src)?[1];
  }

  /// Keeps the day picked in the calendar [id] in the page (FlutterFlow's
  /// `_model.calendarSelectedDay`), so texts, conditions and actions
  /// anywhere on it can read the "data selecionada".
  void wireCalendarState(String id) {
    final cur = state.current;
    final target = _localStateFile;
    if (cur == null || target == null || calendarStateOf(id) != null) return;
    final taken = {for (final v in flowVariables()) v.code.split('.').last};
    var name = 'calendarSelectedDay';
    for (var i = 2; taken.contains(name); i++) {
      name = 'calendarSelectedDay$i';
    }
    var src = state.buffers[target.file]!;
    if (!target.model && !RegExp('extends\\s+State<${cur.name}>').hasMatch(src)) {
      final conv = convertToStateful(src, cur.name);
      if (conv == null) return _message(tr('Não consegui transformar a página em StatefulWidget.'));
      src = _formatter.tryFormat(conv) ?? conv;
    }
    final out = addWidgetStateField(
      src,
      type: 'DateTime?',
      name: name,
      widget: 'Calendar',
      stateOf: target.model ? null : cur.name,
    );
    if (out == src) return;
    _commit(tr('Data selecionada do calendário'), {target.file: out}, coalesceKey: 'calendar');
    final ref = target.model ? '_model.$name' : name;
    final set = isFlutterFlowProject ? 'safeSetState' : 'setState';
    final node = _node(id);
    if (node != null) setProp(node.id, 'onChanged', '(date) => $set(() => $ref = date)');
    _upgradeHelper(appCalendarFile, appCalendarSource, 'onChanged');
  }

  /// The initial text of the text field [id] (`widget!.cliente`), or null.
  String? textFieldInitial(String id) {
    final field = textFieldStateOf(id);
    final src = state.buffers[state.current?.file];
    return field == null || src == null ? null : initialTextOf(src, field);
  }

  /// Sets the text the field [id] starts with ([text] Dart; empty clears
  /// it): in the controller FlutterFlow creates in `initState`, or in the
  /// `State` field. The field gets its state first when it has none.
  void setTextFieldInitial(String id, String? text) {
    if (textFieldStateOf(id) == null) wireTextFieldState(id);
    final field = textFieldStateOf(id);
    final file = state.current?.file;
    final src = file == null ? null : state.buffers[file];
    if (field == null || file == null || src == null) return;
    if (!hasTextController(src, field)) {
      return _message(tr('Não achei onde o controller do campo é criado.'));
    }
    var out = setInitialText(src, field, text);
    if (out == src) return;
    out = _formatter.tryFormat(out) ?? out;
    _commit(tr('Texto inicial'), {file: out}, selectId: id);
  }

  /// The border of the text field [id] in its four states (null: none set).
  FieldBorder? textFieldBorder(String id) =>
      fieldBorderOf(_node(id)?.props['decoration']?.value.source);

  void setTextFieldBorder(String id, FieldBorder? b) {
    final n = _node(id);
    if (n == null) return;
    setProp(id, 'decoration', setFieldBorder(n.props['decoration']?.value.source, b));
  }

  /// The form key of the `Form` [id] (`_model.formKey`), or null.
  String? formKeyOf(String id) {
    final k = _node(id)?.props['key']?.value.source.trim();
    return k == null || !RegExp(r'^(?:_model\.)?\w+$').hasMatch(k) ? null : k;
  }

  /// Forms of the open page: (label, key code) for "Validar formulário".
  List<(String, String)> get pageForms {
    final root = state.current?.root;
    if (root == null) return const [];
    return [
      for (final n in [root, ...root.descendants])
        if (n.type == 'Form')
          if (formKeyOf(n.id) case final k?)
            (
              // A field's own form reads as the field (its name).
              widgetName(n.id) ??
                  (hiddenWrapperKind(n) == WrapperKind.fieldForm
                      ? widgetName(visibleNode(n).id)
                      : null) ??
                  k.replaceFirst('_model.', ''),
              k,
            ),
    ];
  }

  /// The text field [id] sits in its own form (validated by "Validar
  /// formulário").
  bool fieldInForm(String id) {
    final n = _node(id);
    return n != null && wrapperOf(n, WrapperKind.fieldForm) != null;
  }

  /// The text field [id] is in a form shared with other fields.
  bool fieldInSharedForm(String id) {
    final n = _node(id);
    if (n == null || fieldInForm(id)) return false;
    for (var p = n.parent; p != null; p = p.parent) {
      if (p.type == 'Form') return true;
    }
    return false;
  }

  /// Writes the rules of the text field [id]. A rule needs the field inside a
  /// form for "Validar formulário" to check it, so its own form (hidden in the
  /// tree) comes with the first rule and goes with the last; a form shared
  /// with other fields is left alone.
  void setFieldValidation(String id, FieldValidation v) {
    setProp(id, 'validator', validatorCode(v));
    if (fieldInSharedForm(id)) return;
    final needsForm = v.required || v.minLength != null;
    if (needsForm != fieldInForm(id)) setFieldInForm(id, needsForm);
  }

  /// Puts the text field [id] in a form of its own (with its key in the
  /// page) or takes it out (the key goes too, unless an action reads it).
  void setFieldInForm(String id, bool on) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.fieldForm);
    if (on && w == null) {
      select(id);
      wrapSelected('Form');
      select(id);
    } else if (!on && w != null) {
      final key = stateFieldName(formKeyOf(w.id));
      final ok = apply(tr('Tirar do formulário'), (c) => WidgetOps.unwrap(c, w.id));
      if (ok && key != null) _removeUnusedWidgetState([key]);
      select(id);
    }
  }

  /// Gives the `Form` [id] its key in the page, so actions can validate it
  /// (FlutterFlow writes `final formKey = GlobalKey<FormState>();` in the
  /// model).
  void wireFormState(String id) {
    final cur = state.current;
    final target = _localStateFile;
    if (cur == null || target == null || _node(id) == null || formKeyOf(id) != null) return;
    final text = '${state.buffers[cur.file] ?? ''}\n${state.buffers[target.file] ?? ''}';
    var name = 'formKey';
    for (var i = 2; RegExp('\\b$name\\b').hasMatch(text); i++) {
      name = 'formKey$i';
    }
    var src = state.buffers[target.file]!;
    if (!target.model && !RegExp('extends\\s+State<${cur.name}>').hasMatch(src)) {
      final conv = convertToStateful(src, cur.name);
      if (conv == null) return _message(tr('Não consegui transformar a página em StatefulWidget.'));
      src = _formatter.tryFormat(conv) ?? conv;
    }
    final out = addWidgetStateField(
      src,
      type: 'GlobalKey<FormState>',
      name: name,
      widget: 'Form',
      stateOf: target.model ? null : cur.name,
      initial: 'GlobalKey<FormState>()',
    );
    if (out == src) return;
    _commit(tr('Estado do formulário'), {target.file: out}, coalesceKey: 'form');
    final n = _node(id);
    if (n != null) setProp(n.id, 'key', target.model ? '_model.$name' : name);
  }

  /// The field holding the text typed in the text field [id] (its
  /// `controller:`), without `_model.` / `!`; null when it has none.
  String? textFieldStateOf(String id) {
    // FlutterFlow: `_model.xTextController ??= TextEditingController(…)`.
    return stateFieldName(_node(id)?.props['controller']?.value.source);
  }

  /// Gives the text field [id] FlutterFlow's widget state: a controller
  /// and a focus node in the page model (FlutterFlow) or in the page's
  /// `State`, so actions, conditions and texts can read what was typed.
  void wireTextFieldState(String id) {
    final cur = state.current;
    final target = _localStateFile;
    final node = _node(id);
    if (cur == null || target == null || node == null || textFieldStateOf(id) != null) return;
    final taken = {
      for (final v in flowVariables()) v.code.split('.').last.replaceAll('!', ''),
      ...RegExp(r'\b(textController\d*|textFieldFocusNode\d*)\b')
          .allMatches('${state.buffers[cur.file] ?? ''}\n${state.buffers[target.file] ?? ''}')
          .map((m) => m[1]!),
    };
    var i = 1;
    String ctl() => i == 1 ? 'textController' : 'textController$i';
    String focus() => i == 1 ? 'textFieldFocusNode' : 'textFieldFocusNode$i';
    while (taken.contains(ctl()) || taken.contains(focus())) {
      i++;
    }
    final controller = ctl(), focusNode = focus();
    var src = state.buffers[target.file]!;
    if (!target.model && !RegExp('extends\\s+State<${cur.name}>').hasMatch(src)) {
      final conv = convertToStateful(src, cur.name);
      if (conv == null) return _message(tr('Não consegui transformar a página em StatefulWidget.'));
      src = _formatter.tryFormat(conv) ?? conv;
    }
    final out = addTextFieldState(
      src,
      controller: controller,
      focusNode: focusNode,
      stateOf: target.model ? null : cur.name,
    );
    if (out == src) return;
    final changes = {target.file: out};
    if (target.model) {
      final page = state.buffers[cur.file]!;
      final withInit = addModelInitLines(page, cur.name, [
        '_model.$controller ??= TextEditingController();',
        '_model.$focusNode ??= FocusNode();',
      ]);
      if (withInit != page) changes[cur.file] = withInit;
    }
    _commit(tr('Estado do campo de texto'), changes, coalesceKey: 'textfield');
    final prefix = target.model ? '_model.' : '';
    final n = _node(id);
    if (n == null) return;
    setProp(n.id, 'controller', '$prefix$controller');
    final again = _node(id);
    if (again != null) setProp(again.id, 'focusNode', '$prefix$focusNode');
  }

  /// What the text field [id] accepts (numbers, phone, date, password…):
  /// keyboard and input formatters in plain Flutter, the mask through the
  /// app's `AppMaskFormatter` (written on first use).
  void setTextFieldFormat(String id, TextFieldFormat f, {String? mask}) {
    final props = textFieldFormatProps(f, mask: mask);
    for (final e in props.entries) {
      final n = _node(id);
      if (n == null) return;
      final has = n.props.containsKey(e.key);
      if (e.value == null && !has) continue;
      if (e.value != null && n.props[e.key]?.value.source == e.value) continue;
      apply(
        tr('Formato do campo'),
        (c) => WidgetOps.setProp(c, id, e.key, e.value),
        coalesceKey: '$id:format',
      );
    }
    final code = props['inputFormatters'] ?? '';
    if (code.contains('FilteringTextInputFormatter')) {
      _ensureImportUri('package:flutter/services.dart');
    }
    if (code.contains('AppMaskFormatter(') && state.root != null) {
      if (_projectFile(appInputMaskFile) == null) {
        _commit(tr('Formato do campo'), {
          p.normalize(p.join(state.root!, appInputMaskFile)): appInputMaskSource,
        }, coalesceKey: '$id:format');
      }
      _ensureImportOf(p.normalize(p.join(state.root!, appInputMaskFile)));
    }
  }

  void _ensureImportUri(String uri) {
    final file = state.current?.file;
    final src = file == null ? null : state.buffers[file];
    if (file == null || src == null) return;
    final out = ensureImport(src, uri);
    if (out != src) {
      _commit('Import', {file: out}, selectId: state.selectedId, coalesceKey: 'import');
    }
  }

  /// Widgets of the open page that produce a value but have no widget state
  /// yet (a calendar or text field written by hand or by an AI): wires them
  /// like the ones added from Adicionar.
  void ensureWidgetStates() {
    final root = state.current?.root;
    if (root == null) return;
    final ids = [
      for (final n in [root, ...root.descendants])
        if (n.type == 'AppCalendar' && calendarStateOf(n.id) == null)
          (n.id, wireCalendarState)
        else if ((n.type == 'TextField' || n.type == 'TextFormField') &&
            textFieldStateOf(n.id) == null &&
            !n.props.containsKey('controller'))
          (n.id, wireTextFieldState)
        else if (n.type == 'Form' && !n.props.containsKey('key'))
          (n.id, wireFormState)
        // Helper widgets (rating bar, chips…) written without their state.
        else if (appWidgetOf(n.type)?.value != null && !n.props.containsKey('onChanged'))
          (n.id, wireValueState),
    ];
    // Ids shift as code is added: wire from the last one up.
    for (final (id, wire) in ids.reversed) {
      wire(id);
    }
  }

  /// Widget state fields of [nodes] (a calendar's day, a text field's
  /// controller and focus node), to delete with them.
  List<String> _widgetStateFieldsOf(Iterable<LoomNode> nodes) {
    String? bare(String? src) =>
        RegExp(r'^(?:_model\.)?(\w+)!?$').firstMatch(src?.trim() ?? '')?[1];
    return [
      for (final n in nodes)
        if (n.type == 'AppCalendar')
          ?bare(calendarStateOf(n.id))
        else if (n.type == 'Form')
          ?bare(formKeyOf(n.id))
        else if (widgetValueOf(n.type) != null) ...[
          ?bare(valueStateOf(n.id)),
          // A timer's controller (start / stop / reset actions).
          if (widgetControllers.containsKey(n.type)) ?bare(n.props['controller']?.value.source),
        ] else if (n.type == 'TextField' || n.type == 'TextFormField') ...[
          ?bare(n.props['controller']?.value.source),
          ?bare(n.props['focusNode']?.value.source),
        ],
    ];
  }

  /// Deletes the widget state [fields] nothing on the page uses any more.
  void _removeUnusedWidgetState(List<String> fields) {
    final cur = state.current;
    final target = _localStateFile;
    if (cur == null || target == null || fields.isEmpty) return;
    final changes = <String, String>{};
    String read(String f) => changes[f] ?? state.buffers[f] ?? '';
    for (final f in fields) {
      final stateOf = target.model ? null : cur.name;
      final decl = removeWidgetStateField(read(target.file), f, stateOf: stateOf);
      final page = target.model ? stripWidgetStateLines(read(cur.file), f) : decl;
      // Still read somewhere (an action, a text): keep it.
      final rest = target.model ? '$page\n$decl' : decl;
      if (RegExp('\\b${RegExp.escape(f)}\\b').hasMatch(rest)) continue;
      changes[target.file] = decl;
      if (target.model) changes[cur.file] = page;
    }
    if (changes.isNotEmpty) {
      _commit(tr('Estado do widget'), changes, coalesceKey: 'import');
    }
  }

  /// Names that need `package:flutter/services.dart` (material.dart doesn't
  /// export them).
  static final _servicesNames = RegExp(
    r'\b(Clipboard|ClipboardData|HapticFeedback|SystemNavigator|SystemChrome|SystemSound|'
    r'SystemUiOverlayStyle|SystemUiMode|DeviceOrientation|LogicalKeyboardKey|'
    r'PhysicalKeyboardKey|HardwareKeyboard|KeyDownEvent|KeyUpEvent|KeyEvent|'
    r'\w*TextInputFormatter|TextEditingValue|rootBundle|MethodChannel|EventChannel|'
    r'PlatformException|MissingPluginException|Uint8List|ByteData)\b',
  );

  /// Imports of helper widgets (`lib/widgets/app_*.dart`) that [file] and its
  /// model no longer use go away with the last widget that needed them.
  void _dropUnusedHelperImports(String file) {
    final changes = <String, String>{};
    for (final f in {file, modelPathOf(file)}) {
      final src = state.buffers[f];
      if (src == null || src == deletedFile) continue;
      var out = src;
      // (file name, class it brings): the newer helpers and the older ones.
      final helpers = [
        for (final w in appWidgets) (w.fileName, w.name),
        ('app_button', 'AppButton'),
        ('app_calendar', 'AppCalendar'),
        ('app_data_table', 'AppDataTable'),
        ('list_table_source', 'ListTableSource'),
        ('app_responsive', 'responsiveVisibility'),
      ];
      for (final (fileName, cls) in helpers) {
        final line = RegExp(
          '^import\\s+[\'"][^\'"]*widgets/$fileName\\.dart[\'"];[ \\t]*\\r?\\n',
          multiLine: true,
        );
        final m = line.firstMatch(out);
        if (m == null) continue;
        final rest = out.replaceRange(m.start, m.end, '');
        if (!RegExp('\\b$cls(Controller)?\\b').hasMatch(rest)) out = rest;
      }
      // `services.dart` came with a clipboard / haptic / close-app action:
      // it goes when nothing of it is used any more.
      final services = RegExp(
        '^import\\s+[\'"]package:flutter/services\\.dart[\'"];[ \\t]*\\r?\\n',
        multiLine: true,
      ).firstMatch(out);
      if (services != null) {
        final rest = out.replaceRange(services.start, services.end, '');
        if (!_servicesNames.hasMatch(rest)) out = rest;
      }
      if (out != src) changes[f] = out;
    }
    if (changes.isNotEmpty) {
      _commit('Import', changes, selectId: state.selectedId, coalesceKey: 'import');
    }
  }

  /// Rewrites a helper written by an older Flutteryx (no [needs] in it yet)
  /// with its current [source]; helpers the user rewrote are left alone.
  void _upgradeHelper(String rel, String source, String needs) {
    final root = state.root;
    if (root == null) return;
    final file = p.normalize(p.join(root, rel));
    final cur =
        state.buffers[file] ?? (File(file).existsSync() ? File(file).readAsStringSync() : null);
    if (cur == null || cur.contains(needs) || !cur.contains('written by Flutteryx')) return;
    _commit(tr('Atualizar widget do Flutteryx'), {file: source}, coalesceKey: 'calendar');
  }

  /// Values a table row tap / calendar day tap brings into its actions: the
  /// clicked row (and its fields) or the picked date.
  List<FlowVar> eventParamVars(String id) {
    final n = _node(id);
    if (n == null) return const [];
    String param(String event, String fallback) {
      final v = n.props[event]?.value;
      return v is ExprFunction && v.params.isNotEmpty ? v.params.first : fallback;
    }

    if (n.type == 'AppCalendar') {
      return [
        FlowVar(VarGroup.item, tr('Data selecionada'), 'DateTime', param('onDateSelected', 'date')),
      ];
    }
    // The value a helper widget hands to its actions (rating, option…).
    if (appWidgetOf(n.type)?.event case final e? when e.param != null) {
      return [FlowVar(VarGroup.item, tr(e.label!), e.type!, param(e.name, e.param!))];
    }
    if (n.type != 'AppDataTable') return const [];
    final row = param('onRowTap', 'row');
    final fields = n.props['fields']?.value;
    return [
      FlowVar(VarGroup.item, tr('Linha clicada'), 'Object?', row),
      if (fields is ExprList)
        for (final f in fields.elements)
          if (f is ExprLiteral && f.value is String)
            FlowVar(
              VarGroup.item,
              f.value! as String,
              'dynamic',
              "AppDataTable.valueOf($row, '${f.value}')",
            ),
    ];
  }

  /// After [bindListView] the list may sit under a new FutureBuilder.
  void _selectListView(String id) {
    final n = _node(id);
    if (n != null) select(visibleNode(n).id);
  }

  /// Custom actions of the project (`actions.x(...)` in FlutterFlow).
  List<CustomActionInfo> customActions() => [
    for (final f in state.codeFiles['Custom actions'] ?? const <String>[])
      if (state.buffers[f] case final src?) ..._customActionsOf(f, src),
  ];

  /// [customActionsIn] of each file, read again only when its text changes.
  final _customActionsCache = <String, (String, List<CustomActionInfo>)>{};
  List<CustomActionInfo> _customActionsOf(String file, String src) {
    final c = _customActionsCache[file];
    if (c != null && identical(c.$1, src)) return c.$2;
    final out = customActionsIn(src);
    _customActionsCache[file] = (src, out);
    return out;
  }

  // Supabase ------------------------------------------------------------------

  SupabaseConfig? get supabaseConfig => findSupabaseConfig(_liveBuffers);

  Map<String, String> get _liveBuffers => {
    for (final e in state.buffers.entries)
      if (e.value != deletedFile) e.key: e.value,
  };

  /// Tables shown in the Supabase workspace and offered by the query action.
  final supabaseTables = ValueNotifier<List<SupaTable>>(const []);

  /// Where [supabaseTables] came from (shown to the user).
  final supabaseSchemaSource = ValueNotifier<String>('');

  String get _supabaseDir => p.join(ref.read(appDataDirProvider), 'supabase');

  /// Personal access tokens per project ref, kept only on this computer
  /// (never inside the project).
  Map<String, String> _readTokens() {
    final t = _readSecret('tokens');
    if (t == null) return {};
    try {
      return (jsonDecode(t) as Map).cast<String, String>();
    } catch (_) {
      return {};
    }
  }

  void _writeTokens(Map<String, String> tokens) => _writeSecret('tokens', jsonEncode(tokens));

  /// Supabase tokens (they control the user's whole account) are kept
  /// encrypted with DPAPI in `<name>.dat`; the plain `<name>.json` of older
  /// versions is moved in and deleted on first read.
  String? _readSecret(String name) {
    final store = AiKeyStore.at(p.join(_supabaseDir, '$name.dat'));
    final old = File(p.join(_supabaseDir, '$name.json'));
    if (old.existsSync()) {
      try {
        final text = old.readAsStringSync();
        if (text.trim().isNotEmpty) store.write(text);
        old.deleteSync();
      } catch (_) {}
    }
    return store.read();
  }

  void _writeSecret(String name, String? text) {
    final store = AiKeyStore.at(p.join(_supabaseDir, '$name.dat'));
    if (text == null) {
      store.delete();
    } else {
      store.write(text);
    }
  }

  bool get hasSupabaseToken {
    final ref = projectRef(supabaseConfig?.url ?? '');
    return ref != null && _readTokens().containsKey(ref);
  }

  /// The Management API token pasted earlier (saved on this computer).
  Future<String?> _managementToken() async => supabaseAccountToken;

  void forgetSupabaseToken() {
    final r = projectRef(supabaseConfig?.url ?? '');
    if (r == null) return;
    final tokens = _readTokens()..remove(r);
    _writeTokens(tokens);
  }

  /// Offline schema: FlutterFlow's generated tables, else the last schema
  /// downloaded for this Supabase project.
  void loadSupabaseSchema() {
    final cfg = supabaseConfig;
    final generated = tablesFromFlutterFlow(_liveBuffers);
    if (generated.isNotEmpty) {
      supabaseTables.value = generated;
      supabaseSchemaSource.value = tr('Tabelas geradas pelo FlutterFlow (lib/backend/supabase)');
      return;
    }
    final r = cfg == null ? null : projectRef(cfg.url);
    final cache = r == null ? null : File(p.join(_supabaseDir, 'schema_$r.json'));
    if (cache != null && cache.existsSync()) {
      supabaseTables.value = tablesFromSqlRows(cache.readAsStringSync());
      supabaseSchemaSource.value = trf('Último esquema baixado ({0})', [
        cache.lastModifiedSync().toLocal().toString().substring(0, 16),
      ]);
    } else {
      supabaseTables.value = const [];
      supabaseSchemaSource.value = '';
    }
  }

  /// Downloads the schema with a personal access token ([token] is saved
  /// for next time). Returns an error message, or null on success.
  Future<String?> refreshSupabaseSchema({String? token}) async {
    final cfg = supabaseConfig;
    final r = cfg == null ? null : projectRef(cfg.url);
    if (cfg == null || r == null) return tr('Projeto sem Supabase configurado.');
    final tokens = _readTokens();
    final t = (token ?? tokens[r] ?? await _managementToken())?.trim();
    if (t == null || t.isEmpty) return tr('Informe um token de acesso pessoal do Supabase.');
    try {
      final json = await fetchSchemaWithToken(r, t);
      final generated = {
        for (final x in tablesFromFlutterFlow(_liveBuffers))
          if (x.className != null) x.className!,
      };
      final tables = tablesFromSqlRows(json, generated: generated);
      Directory(_supabaseDir).createSync(recursive: true);
      File(p.join(_supabaseDir, 'schema_$r.json')).writeAsStringSync(json);
      if (token != null) {
        tokens[r] = t;
        _writeTokens(tokens);
      }
      supabaseTables.value = tables;
      supabaseSchemaSource.value = 'Esquema online (${tables.length} tabelas)';
      _console.success(trf('Supabase: {0} tabelas lidas de {1}.', [tables.length, cfg.host]));
      return null;
    } on SupabaseSchemaException catch (e) {
      return e.message;
    }
  }

  /// Sets up Supabase in a project that is not from FlutterFlow:
  /// lib/supabase_config.dart, `Supabase.initialize` in main.dart and the
  /// supabase_flutter package. Returns an error message or null.
  Future<String?> connectSupabase(String url, String anonKey) async {
    final root = state.root;
    if (root == null) return tr('Nenhum projeto aberto.');
    final u = url.trim(), k = anonKey.trim();
    if (!RegExp(r'^https://[\w-]+\.supabase\.co/?$').hasMatch(u)) {
      return tr('URL inválida (ex.: https://abcd.supabase.co).');
    }
    if (k.length < 20) return tr('Anon key inválida.');
    final cfg = supabaseConfig;
    if (cfg?.kind == SupabaseConfigKind.flutterFlow) {
      return tr('Este projeto é do FlutterFlow: a conexão é feita no FlutterFlow.');
    }
    final file = cfg?.kind == SupabaseConfigKind.flutteryx
        ? cfg!.file
        : p.join(root, 'lib', 'supabase_config.dart');
    final changes = <String, String>{file: supabaseConfigSource(u, k)};
    final main = _mainPath;
    if (main != null && cfg == null) {
      final wired = wireSupabaseInMain(state.buffers[main]!);
      if (wired != null) changes[main] = wired;
    }
    _commit(tr('Conectar Supabase'), changes);
    if (!(state.pubspec?.dependencies.contains('supabase_flutter') ?? false)) {
      final code = await pubAdd('supabase_flutter');
      if (code == null) {
        await setDependency(DepSection.dependencies, 'supabase_flutter', '^2.8.0');
      } else if (code != 0) {
        return tr(
          'Configuração gravada, mas "flutter pub add supabase_flutter" falhou (veja Saída).',
        );
      }
    }
    loadSupabaseSchema();
    return null;
  }

  /// Token used to list the user's Supabase projects (saved on this
  /// computer only, under the `_account` key).
  String? get supabaseAccountToken => _readTokens()['_account'];

  void _saveToken(String key, String token) {
    final tokens = _readTokens()..[key] = token;
    _writeTokens(tokens);
  }

  void forgetSupabaseAccount() {
    final tokens = _readTokens()..remove('_account');
    _writeTokens(tokens);
  }

  /// Projects of the Supabase account behind [token] (saved for next time).
  /// [token] empty: the token saved earlier.
  Future<(List<SupaProject>, String?)> supabaseProjects(String token) async {
    try {
      final oauth = token.trim().isEmpty;
      final t = oauth ? await _managementToken() : token.trim();
      if (t == null) return (const <SupaProject>[], tr('Conecte sua conta do Supabase.'));
      final list = await listSupabaseProjects(t);
      if (!oauth) _saveToken('_account', t);
      return (list, null);
    } on SupabaseSchemaException catch (e) {
      return (const <SupaProject>[], e.message);
    }
  }

  /// One-click connection: reads the project's public key with the account
  /// token, writes the configuration and downloads the tables.
  Future<String?> connectSupabaseProject(SupaProject project, String token) async {
    final String key;
    try {
      final t = token.trim().isEmpty ? await _managementToken() : token.trim();
      if (t == null) return tr('Conecte sua conta do Supabase.');
      key = await fetchSupabaseAnonKey(project.ref, t);
    } on SupabaseSchemaException catch (e) {
      return e.message;
    }
    final e = await connectSupabase(project.url, key);
    if (e != null) return e;
    if (token.trim().isNotEmpty) _saveToken(project.ref, token.trim());
    final schema = await refreshSupabaseSchema();
    _console.success(trf('Supabase conectado: {0}.', [project.name]));
    return schema;
  }

  /// Files with the code of each table (`lib/database/supabase/...`).
  bool hasSupabaseTableCode(SupaTable t) {
    final root = state.root;
    if (root == null) return false;
    final b = state.buffers[p.join(root, supabaseTableFile(t.name).replaceAll('/', p.separator))];
    return b != null && b != deletedFile;
  }

  /// Writes the Row/Table classes of [tables] (one undo step).
  void generateSupabaseCode(List<SupaTable> tables) {
    final root = state.root;
    if (root == null || tables.isEmpty) return;
    final changes = {
      for (final t in tables)
        p.join(root, supabaseTableFile(t.name).replaceAll('/', p.separator)):
            _formatter.tryFormat(supabaseTableSource(t)) ?? supabaseTableSource(t),
    };
    _commit(trf('Código de {0} tabela(s) do Supabase', [tables.length]), changes);
    _console.success(
      trf('Código gerado em {0}: {1}', [supabaseTablesDir, tables.map((t) => t.name).join(', ')]),
    );
  }

  // API calls -----------------------------------------------------------------

  /// FlutterFlow's api_calls.dart when the project has it, else Flutteryx's.
  String? get apiCallsPath {
    final root = state.root;
    if (root == null) return null;
    final ff = p.join(root, flutterFlowApiFile.replaceAll('/', p.separator));
    final b = state.buffers[ff];
    if (b != null && b != deletedFile) return ff;
    return p.join(root, flutteryxApiFile.replaceAll('/', p.separator));
  }

  bool get _ffApi => apiCallsPath?.replaceAll('\\', '/').endsWith(flutterFlowApiFile) ?? false;

  /// API calls declared in the project.
  List<ApiCallDef> get apiCalls {
    final f = apiCallsPath;
    final src = f == null ? null : state.buffers[f];
    if (src == null || src == deletedFile) return const [];
    return readApiCalls(src, file: f);
  }

  /// Writes [c] (new, or replacing the call it was read from). Returns an
  /// error message or null.
  String? saveApiCall(ApiCallDef c) {
    final f = apiCallsPath;
    final root = state.root;
    if (f == null || root == null) return tr('Nenhum projeto aberto.');
    if (c.name.isEmpty) return tr('Dê um nome para a chamada.');
    if (c.url.trim().isEmpty) return tr('Informe a URL da API.');
    final clash = apiCalls.where((x) => x.className == c.className && x.offset != c.offset);
    if (clash.isNotEmpty) return trf('Já existe uma chamada {0}.', [c.name]);
    final ff = _ffApi;
    final cur = state.buffers[f];
    final src = putApiCall(cur == deletedFile ? null : cur, c, flutterFlow: ff);
    final out = _formatter.tryFormat(src) ?? src;
    if (parseDartFile(f, out).hasErrors) return S.editRefused;
    final changes = <String, String>{f: out};
    if (!ff) {
      final mgr = p.join(root, flutteryxApiManagerFile.replaceAll('/', p.separator));
      final m = state.buffers[mgr];
      if (m == null || m == deletedFile) changes[mgr] = flutteryxApiManagerSource;
    }
    _commit(trf('API {0}', [c.name]), changes);
    if (!ff && !hasPackage('http')) unawaited(_addPackage('http'));
    return null;
  }

  void deleteApiCall(ApiCallDef c) {
    final f = c.file;
    final src = f == null ? null : state.buffers[f];
    if (src == null || src == deletedFile) return;
    _commit(trf('Remover API {0}', [c.name]), {f!: removeApiCall(src, c)});
  }

  /// Supabase REST call template (the anon key in `apikey`), as FlutterFlow
  /// projects talk to Supabase through API calls.
  ApiCallDef? supabaseApiTemplate(String table) {
    final cfg = supabaseConfig;
    if (cfg == null) return null;
    final base = cfg.url.endsWith('/') ? cfg.url.substring(0, cfg.url.length - 1) : cfg.url;
    return ApiCallDef(
      name: apiCallName('buscar $table'),
      url: '$base/rest/v1/$table?select=*',
      headers: [('apikey', cfg.anonKey), ('Authorization', 'Bearer [token]')],
      variables: [ApiVariable('token', defaultValue: "'${cfg.anonKey}'")],
    );
  }

  // Firebase ------------------------------------------------------------------

  String? get _firebaseOptionsPath =>
      state.root == null ? null : p.join(state.root!, 'lib', 'firebase_options.dart');

  /// Options per platform in lib/firebase_options.dart (empty when absent).
  Map<String, FirebaseAppOptions> get firebaseOptions {
    final f = _firebaseOptionsPath;
    final src = f == null ? null : state.buffers[f];
    return src == null || src == deletedFile ? const {} : readFirebaseOptions(src);
  }

  /// FlutterFlow keeps Firebase in lib/backend/firebase (managed there).
  bool get isFlutterFlowFirebase => _liveBuffers.keys.any(
    (f) => f.replaceAll('\\', '/').contains('/lib/backend/firebase/firebase_config.dart'),
  );

  /// Project id the app uses (null = Firebase not configured).
  String? get firebaseProjectId {
    for (final o in firebaseOptions.values) {
      if (o.projectId != null) return o.projectId;
    }
    if (isFlutterFlowFirebase) {
      for (final e in _liveBuffers.entries) {
        if (!e.key.replaceAll('\\', '/').endsWith('/lib/backend/firebase/firebase_config.dart')) {
          continue;
        }
        return RegExp(r'''projectId:\s*["']([^"']+)''').firstMatch(e.value)?.group(1) ?? '?';
      }
    }
    return null;
  }

  /// Firebase packages offered in the tab.
  static const firebasePackages = {
    'cloud_firestore': 'Firestore (banco de dados)',
    'firebase_auth': 'Authentication (login)',
    'firebase_storage': 'Storage (arquivos)',
  };

  bool hasPackage(String name) => state.pubspec?.dependencies.contains(name) ?? false;

  /// Sets up Firebase from configurations pasted from the console (web
  /// snippet, google-services.json, GoogleService-Info.plist): writes
  /// lib/firebase_options.dart, initializes Firebase in main.dart and adds
  /// the packages. Returns an error message or null.
  Future<String?> connectFirebase(List<String> configs, Set<String> packages) async {
    final root = state.root;
    if (root == null) return tr('Nenhum projeto aberto.');
    if (isFlutterFlowFirebase) {
      return tr('Este projeto é do FlutterFlow: o Firebase é configurado no FlutterFlow.');
    }
    final byPlatform = {...firebaseOptions};
    final package = AppConfig.read(root).packageId;
    for (final text in configs.where((t) => t.trim().isNotEmpty)) {
      final r = parseFirebaseConfig(text, androidPackage: package);
      if (r == null || !r.$2.isComplete) {
        return tr(
          'Não reconheci a configuração. Cole o firebaseConfig do app Web, o '
          'google-services.json ou o GoogleService-Info.plist.',
        );
      }
      byPlatform[r.$1] = r.$2;
    }
    if (byPlatform.isEmpty) return tr('Cole a configuração do Firebase.');
    final ids = byPlatform.values.map((o) => o.projectId).toSet();
    if (ids.length > 1) {
      return trf('As configurações são de projetos diferentes: {0}.', [ids.join(', ')]);
    }
    final changes = <String, String>{_firebaseOptionsPath!: firebaseOptionsSource(byPlatform)};
    final main = _mainPath;
    if (main != null) {
      final wired = wireFirebaseInMain(state.buffers[main]!);
      if (wired != null) changes[main] = wired;
    }
    _commit(tr('Conectar Firebase'), changes);
    for (final pkg in {'firebase_core', ...packages}) {
      if (hasPackage(pkg)) continue;
      final code = await pubAdd(pkg);
      if (code != null && code != 0) {
        return trf('Configuração gravada, mas "flutter pub add {0}" falhou (veja Saída).', [pkg]);
      }
    }
    _console.success(trf('Firebase conectado: {0}.', [ids.first]));
    return null;
  }

  /// Adds a Firebase package (Firestore, Auth, Storage…).
  Future<String?> addFirebasePackage(String pkg) async {
    final code = await pubAdd(pkg);
    if (code != null && code != 0) {
      return trf('"flutter pub add {0}" falhou (veja Saída).', [pkg]);
    }
    return null;
  }

  /// Firestore collections declared in lib/database/firestore.
  List<FirestoreCollection> get firestoreCollections => readFirestoreCollections(_liveBuffers);

  /// Writes (or rewrites) the file of a collection; [old] is replaced when
  /// renamed. Returns an error message or null.
  String? saveFirestoreCollection(FirestoreCollection c, {FirestoreCollection? old}) {
    final root = state.root;
    if (root == null) return tr('Nenhum projeto aberto.');
    if (c.name.trim().isEmpty) return tr('Dê um nome para a coleção.');
    final names = c.fields.map((f) => f.name).toList();
    if (names.toSet().length != names.length) return tr('Há campos com o mesmo nome.');
    final clash = firestoreCollections.where((x) => x.name == c.name && x.file != old?.file);
    if (clash.isNotEmpty) return trf('Já existe a coleção {0}.', [c.name]);
    final file = p.join(root, c.fileRel.replaceAll('/', p.separator));
    final src = firestoreCollectionSource(c);
    final changes = <String, String>{file: _formatter.tryFormat(src) ?? src};
    if (old?.file != null && !p.equals(old!.file!, file)) changes[old.file!] = deletedFile;
    _commit(trf('Coleção {0}', [c.name]), changes);
    if (!hasPackage('cloud_firestore')) unawaited(addFirebasePackage('cloud_firestore'));
    return null;
  }

  void deleteFirestoreCollection(FirestoreCollection c) {
    if (c.file == null) return;
    _commit(trf('Remover coleção {0}', [c.name]), {c.file!: deletedFile});
  }

  // Dependencies (pubspec.yaml) --------------------------------------------

  /// Bumped when pubspec.yaml is rewritten (the dependencies page re-reads).
  final depsRevision = ValueNotifier<int>(0);

  String? get _pubspecPath => state.root == null ? null : p.join(state.root!, 'pubspec.yaml');

  List<PubDep> readDependencies() {
    final f = _pubspecPath;
    if (f == null || !File(f).existsSync()) return const [];
    return readDeps(File(f).readAsStringSync());
  }

  Future<bool> _rewritePubspec(String Function(String text) change, String what) async {
    final f = _pubspecPath;
    if (f == null || !File(f).existsSync()) return false;
    final text = await File(f).readAsString();
    final String out;
    try {
      out = change(text);
    } catch (e) {
      _console.error('pubspec.yaml: $e');
      return false;
    }
    if (out == text) return false;
    await _backup?.backupBeforeWrite(f);
    await File(f).writeAsString(out);
    state = state.copyWith(pubspec: PubspecInfo.read(state.root!));
    depsRevision.value++;
    _console.info('pubspec.yaml: $what');
    return true;
  }

  Future<bool> setDependency(DepSection section, String name, String version) =>
      _rewritePubspec((t) => setDep(t, section, name, version), '$name: $version (${section.key})');

  Future<bool> removeDependency(DepSection section, String name) =>
      _rewritePubspec((t) => removeDep(t, section, name), '$name removido (${section.key})');

  /// The SDK of the open project: its pinned version, else the general one.
  /// Worked out here because [projectSdkProvider] depends on this controller.
  Future<FlutterSdk?> _projectSdk() async {
    final general = await ref.read(sdkProvider.future);
    if (!ref.mounted) return null;
    final root = state.root;
    if (root == null) return general;
    final pin = ProjectFlutter.read(root);
    return resolveProjectSdk(general, pin, base: ref.read(flutterVersionsDirProvider)).sdk;
  }

  /// `flutter pub add` (resolves the latest compatible version). Returns
  /// the exit code, or null without SDK.
  Future<int?> pubAdd(String name, {bool dev = false}) async {
    final sdk = await _projectSdk();
    final root = state.root;
    if (sdk == null || root == null) return null;
    final code = await FlutterCli(
      sdk,
      root,
    ).run(['pub', 'add', if (dev) '--dev', name], _console.add);
    state = state.copyWith(pubspec: PubspecInfo.read(root));
    depsRevision.value++;
    return code;
  }

  /// `flutter pub get`. Returns the exit code, or null without SDK.
  Future<int?> pubGet() async {
    final sdk = await _projectSdk();
    final root = state.root;
    if (sdk == null || root == null) return null;
    final code = await FlutterCli(sdk, root).run(['pub', 'get'], _console.add);
    if (code == 0) {
      _console.success(tr('flutter pub get concluído.'));
      state = state.copyWith(pubspec: PubspecInfo.read(root));
      depsRevision.value++;
      unawaited(refreshIconPacks());
    } else {
      _console.error(trf('flutter pub get falhou (código {0}). Veja a aba Saída.', [code]));
    }
    // The packages changed: what the analyzer said before is stale.
    if (!_inAutoPubGet) scheduleAnalyze(delay: Duration.zero);
    return code;
  }

  bool _inAutoPubGet = false;
  String? _autoPubGetFor;

  /// The project's packages aren't downloaded (no .dart_tool/package_config.json)
  /// or pubspec.yaml / pubspec.lock changed since the last `pub get`.
  bool get packagesStale {
    final root = state.root;
    if (root == null) return false;
    final config = File(p.join(root, '.dart_tool', 'package_config.json'));
    if (!config.existsSync()) return true;
    final got = config.lastModifiedSync();
    for (final name in ['pubspec.yaml', 'pubspec.lock']) {
      final f = File(p.join(root, name));
      if (f.existsSync() && f.lastModifiedSync().isAfter(got)) return true;
    }
    return false;
  }

  /// Runs `flutter pub get` by itself when the packages are missing or old
  /// (a project just exported from FlutterFlow, a pubspec edited by hand or
  /// by the AI), so the checker doesn't report errors that are only missing
  /// packages. At most once per pubspec state. Returns whether it ran.
  Future<bool> _ensurePackages({bool force = false}) async {
    final root = state.root;
    if (root == null || _inAutoPubGet) return false;
    if (!force && !packagesStale) return false;
    final pubspec = File(p.join(root, 'pubspec.yaml'));
    final stamp = '$root|${pubspec.existsSync() ? pubspec.lastModifiedSync() : ''}|$force';
    if (_autoPubGetFor == stamp) return false;
    _autoPubGetFor = stamp;
    _inAutoPubGet = true;
    try {
      _console.info(tr('Pacotes do projeto faltando ou desatualizados: rodando flutter pub get…'));
      return await pubGet() == 0;
    } finally {
      _inAutoPubGet = false;
    }
  }

  /// Analyzer codes that mean "a package isn't downloaded" rather than a
  /// mistake in the code.
  /// `pub get` once more for imports of packages not downloaded (the live
  /// check sees them too). True when it ran.
  Future<bool> fetchMissingPackages() => _ensurePackages(force: true);

  /// An error that only means a package is not downloaded.
  static bool isMissingPackage(Problem x) => _missingPackage(x);

  static bool _missingPackage(Problem x) =>
      x.severity == 'error' &&
      (x.code == 'uri_does_not_exist' && x.message.contains('package:') ||
          x.code == 'depend_on_referenced_packages');

  /// Copies [files] into `assets/<kind>/` and declares the folders in
  /// pubspec.yaml. Returns the new asset paths (`assets/images/x.png`).
  Future<List<String>> addAssets(List<String> files) async {
    final root = state.root;
    if (root == null || files.isEmpty) return const [];
    final added = <String>[];
    final folders = <String>{};
    for (final f in files) {
      final folder = folderFor(kindOf(f));
      final dir = Directory(p.join(root, folder));
      await dir.create(recursive: true);
      final name = freeName(dir.path, p.basename(f));
      await File(f).copy(p.join(dir.path, name));
      added.add('$folder/$name');
      folders.add(folder);
    }
    final pubspec = File(p.join(root, 'pubspec.yaml'));
    if (await pubspec.exists()) {
      final text = await pubspec.readAsString();
      var out = text;
      for (final folder in folders) {
        out = ensurePubspecAssetDir(out, folder);
      }
      if (out != text) {
        await _backup?.backupBeforeWrite(pubspec.path);
        await pubspec.writeAsString(out);
        state = state.copyWith(pubspec: PubspecInfo.read(root));
        _console.info(
          trf('pubspec.yaml: pastas de assets declaradas ({0}).', [folders.join(', ')]),
        );
      }
    }
    _console.success(trf('Assets adicionados: {0}', [added.join(', ')]));
    assetsRevision.value++;
    return added;
  }

  /// Moves an asset to the backup folder (recoverable) instead of deleting.
  Future<void> removeAsset(AssetItem a) async {
    final root = state.root;
    if (root == null) return;
    final target = p.join(
      ref.read(appDataDirProvider),
      'backups',
      '${state.projectName}-removidos',
      a.rel.replaceAll('/', p.separator),
    );
    await Directory(p.dirname(target)).create(recursive: true);
    final dest = p.join(p.dirname(target), freeName(p.dirname(target), p.basename(target)));
    await File(a.path).copy(dest);
    await File(a.path).delete();
    _console.info(trf('Asset removido (cópia em {0}).', [dest]));
    assetsRevision.value++;
  }

  /// Files that mention [rel] (`assets/images/x.png`).
  List<String> assetUsages(String rel) => [
    for (final e in state.buffers.entries)
      if (e.value.contains(rel)) p.relative(e.key, from: state.root ?? ''),
  ];

  /// Uses an image in the canvas: sets the selected Image.asset, else
  /// inserts a new one.
  void useImageAsset(String rel) {
    final n = state.selected;
    if (n != null && n.type == 'Image.asset') {
      setProp(n.id, '#0', DartWriter.string(rel));
    } else {
      insertSmart('Image.asset(${DartWriter.string(rel)})');
    }
    setView(EditorView.build);
  }

  // Custom code ---------------------------------------------------------------

  /// New FlutterFlow-style custom action file + export in actions/index.dart.
  String? createCustomAction(String rawName) {
    final root = state.root;
    if (root == null) return null;
    final name = _camel(rawName);
    if (name.isEmpty) return null;
    final dir = p.join(root, 'lib', 'custom_code', 'actions');
    final file = p.join(dir, '${snakeCase(name)}.dart');
    if (state.buffers.containsKey(file) && state.buffers[file] != deletedFile) {
      _message(trf('Já existe {0}.', [p.basename(file)]));
      return null;
    }
    final isFlutterFlow = state.buffers.keys.any(
      (f) => f.replaceAll('\\', '/').contains('/lib/flutter_flow/'),
    );
    final src = isFlutterFlow
        ? "// Automatic FlutterFlow imports\n"
              "import '/flutter_flow/flutter_flow_theme.dart';\n"
              "import '/flutter_flow/flutter_flow_util.dart';\n"
              "import 'index.dart'; // Imports other custom actions\n"
              "import 'package:flutter/material.dart';\n"
              "// Begin custom action code\n"
              "// DO NOT REMOVE OR MODIFY THE CODE ABOVE!\n"
              "\n"
              "Future $name() async {\n"
              "  // Add your function code here!\n"
              "}\n"
        : "Future<void> $name() async {\n  // TODO\n}\n";
    final texts = {file: src};
    final index = p.join(dir, 'index.dart');
    final idx = state.buffers[index];
    final export = "export '${snakeCase(name)}.dart' show $name;\n";
    if (idx != null && idx != deletedFile) {
      texts[index] = idx.endsWith('\n') ? '$idx$export' : '$idx\n$export';
    } else {
      texts[index] = export;
    }
    _commit(trf('Nova custom action {0}', [name]), texts);
    openCodeFile(file);
    return file;
  }

  /// New custom widget in lib/custom_code/widgets/ (+ export in its
  /// index.dart); it shows up in Adicionar › Custom widgets.
  String? createCustomWidget(String rawName) {
    final root = state.root;
    if (root == null) return null;
    final name = safeIdentifier(pascalCase(asciiFold(rawName)), type: true);
    if (name.isEmpty) return null;
    if (state.classes.containsKey(name) || specFor(name) != null) {
      _message(trf('Já existe um widget {0}.', [name]));
      return null;
    }
    final dir = p.join(root, 'lib', 'custom_code', 'widgets');
    final file = p.join(dir, '${snakeCase(name)}.dart');
    if (state.buffers.containsKey(file) && state.buffers[file] != deletedFile) {
      _message(trf('Já existe {0}.', [p.basename(file)]));
      return null;
    }
    final header = isFlutterFlowProject
        ? "// Automatic FlutterFlow imports\n"
              "import '/flutter_flow/flutter_flow_theme.dart';\n"
              "import '/flutter_flow/flutter_flow_util.dart';\n"
              "import 'index.dart'; // Imports other custom widgets\n"
              "import 'package:flutter/material.dart';\n"
              "// Begin custom widget code\n"
              "// DO NOT REMOVE OR MODIFY THE CODE ABOVE!\n"
        : "import 'package:flutter/material.dart';\n";
    final src =
        '$header\n'
        'class $name extends StatefulWidget {\n'
        '  const $name({super.key, this.width, this.height});\n'
        '\n'
        '  final double? width;\n'
        '  final double? height;\n'
        '\n'
        '  @override\n'
        '  State<$name> createState() => _${name}State();\n'
        '}\n'
        '\n'
        'class _${name}State extends State<$name> {\n'
        '  @override\n'
        '  Widget build(BuildContext context) {\n'
        '    return Container(width: widget.width, height: widget.height);\n'
        '  }\n'
        '}\n';
    final texts = {file: src};
    final index = p.join(dir, 'index.dart');
    final idx = state.buffers[index];
    final export = "export '${snakeCase(name)}.dart' show $name;\n";
    if (idx != null && idx != deletedFile) {
      texts[index] = idx.endsWith('\n') ? '$idx$export' : '$idx\n$export';
    } else {
      texts[index] = export;
    }
    _commit(trf('Novo custom widget {0}', [name]), texts);
    openCodeFile(file);
    return file;
  }

  /// Code that places [className] (a component or custom widget) in a page,
  /// with a value for each required parameter.
  String instanceSource(String className) {
    final cls = state.classes[className];
    if (cls == null) return '$className()';
    final args = <String>[];
    for (final prm in cls.params) {
      if (prm.name == 'key') continue;
      final custom = _isCustomWidgetFile(cls.file);
      final String? value = switch (prm.name) {
        'width' when custom => 'double.infinity',
        'height' when custom => '200.0',
        _ when prm.isRequired => _placeholderFor(prm.type),
        _ => null,
      };
      if (value == null) continue;
      args.add(prm.isNamed ? '${prm.name}: $value' : value);
    }
    final prefix = isFlutterFlowProject && _isCustomWidgetFile(cls.file) ? 'custom_widgets.' : '';
    return '$prefix$className(${args.join(', ')})';
  }

  static bool _isCustomWidgetFile(String f) =>
      f.replaceAll('\\', '/').contains('/lib/custom_code/widgets/');

  /// A value that compiles for a required parameter of type [type].
  static String _placeholderFor(String? type) {
    final t = (type ?? '').trim();
    if (t.endsWith('?') || t == 'dynamic' || t.isEmpty) return 'null';
    return switch (t) {
      'String' => "''",
      'int' || 'num' => '0',
      'double' => '0.0',
      'bool' => 'false',
      'Color' => 'Colors.transparent',
      'Widget' => 'const SizedBox()',
      'VoidCallback' => '() {}',
      _ when t.startsWith('List') => 'const []',
      _ when t.startsWith('Map') => 'const {}',
      _ when t.startsWith('Future') || t.contains('Function') => '() async {}',
      _ => 'null',
    };
  }

  /// The import a page needs to use the project widget [source] starts
  /// with (`MyCard(...)`, `custom_widgets.MyMap(...)`), or null.
  ({String uri, String? prefix})? _importForInstance(String file, String source) {
    final m = RegExp(r'^\s*(?:(\w+)\.)?([A-Z]\w*)\s*\(').firstMatch(source);
    final cls = m == null ? null : state.classes[m.group(2)!];
    if (cls == null || p.equals(cls.file, file)) return null;
    final prefix = m!.group(1);
    if (prefix != null) {
      if (prefix != 'custom_widgets') return null;
      return (uri: '/custom_code/widgets/index.dart', prefix: prefix);
    }
    return (uri: relativeImport(from: file, to: cls.file), prefix: null);
  }

  /// Appends a function to lib/flutter_flow/custom_functions.dart.
  String? createCustomFunction(String rawName) {
    final file = state.codeFiles['Custom functions']?.firstOrNull;
    if (file == null) {
      _message(tr('Este projeto não tem lib/flutter_flow/custom_functions.dart.'));
      return null;
    }
    final name = _camel(rawName);
    if (name.isEmpty) return null;
    final src = state.buffers[file]!;
    if (RegExp('\\b$name\\s*\\(').hasMatch(src)) {
      _message(trf('Já existe uma função {0}.', [name]));
      return null;
    }
    final out = '${src.trimRight()}\n\nString? $name(String? valor) {\n  return valor;\n}\n';
    _commit(trf('Nova custom function {0}', [name]), {file: out});
    openCodeFile(file);
    return file;
  }

  /// Project files where [pattern] still appears, leaving out [skip],
  /// imports, exports and comments.
  List<String> _usesOutside(RegExp pattern, Iterable<String> skip) => [
    for (final e in state.buffers.entries)
      if (e.value != deletedFile &&
          e.key.endsWith('.dart') &&
          !skip.any((f) => p.equals(f, e.key)) &&
          pattern.hasMatch(_codeOnly(e.value)))
        p.basename(e.key),
  ];

  static String _codeOnly(String text) => text
      .replaceAll(RegExp(r'''^(import|export)\s+['"][^\n]*''', multiLine: true), '')
      .replaceAll(RegExp(r'//[^\n]*'), '');

  /// Deletes a custom action or widget file with its `export`, unless
  /// [pattern] shows it is still used, so the project keeps compiling.
  bool _deleteCustomFile(String file, String label, RegExp? pattern) {
    final s = state;
    final dir = p.dirname(file);
    final index = p.join(dir, 'index.dart');
    final uses = pattern == null ? const <String>[] : _usesOutside(pattern, [file, index]);
    if (uses.isNotEmpty) {
      _message(
        trf('{0} ainda é usado em: {1}. Tire esses usos antes de excluir.', [
          label,
          uses.join(', '),
        ]),
      );
      return false;
    }
    final texts = <String, String>{file: deletedFile, ..._withoutImportsOf(file)};
    final idx = s.buffers[index];
    if (idx != null && idx != deletedFile) {
      final name = RegExp.escape(p.basename(file));
      final left = idx.replaceAll(
        RegExp('^export\\s+[\'"](?:[^\'"]*/)?$name[\'"][^\\n]*\\n?', multiLine: true),
        '',
      );
      final importPath = 'custom_code/${p.basename(dir)}/index.dart';
      final imported = s.buffers.entries.any(
        (e) => e.value != deletedFile && !p.equals(e.key, index) && e.value.contains(importPath),
      );
      texts[index] = left.trim().isEmpty && !imported ? deletedFile : left;
    }
    _commit(trf('Excluir {0}', [label]), texts);
    return true;
  }

  /// Deletes a custom action file; refused while one of its functions is
  /// called somewhere.
  bool deleteCustomAction(String file) {
    final src = state.buffers[file];
    if (src == null || src == deletedFile) return false;
    final names = [for (final a in customActionsIn(src)) RegExp.escape(a.name)];
    final pattern = names.isEmpty ? null : RegExp('\\b(?:${names.join('|')})\\s*\\(');
    return _deleteCustomFile(file, p.basenameWithoutExtension(file), pattern);
  }

  /// Deletes a custom widget file; refused while a page or component uses it.
  bool deleteCustomWidget(String file) {
    final src = state.buffers[file];
    if (src == null || src == deletedFile) return false;
    final names = [
      for (final c in state.parsed[file]?.classes ?? const <WidgetClassInfo>[])
        RegExp.escape(c.name),
    ];
    final pattern = names.isEmpty ? null : RegExp('\\b(?:${names.join('|')})\\b');
    return _deleteCustomFile(file, p.basenameWithoutExtension(file), pattern);
  }

  (String, List<String>)? _customFunctionsCache;

  /// The functions of custom_functions.dart, in file order.
  List<String> customFunctionNames() {
    final file = state.codeFiles['Custom functions']?.firstOrNull;
    final src = file == null ? null : state.buffers[file];
    if (src == null) return const [];
    final c = _customFunctionsCache;
    if (c != null && c.$1 == src) return c.$2;
    final names = [for (final v in customFunctionVars(src)) v.name];
    _customFunctionsCache = (src, names);
    return names;
  }

  /// Deletes one custom function; refused while something calls it.
  bool deleteCustomFunction(String name) {
    final file = state.codeFiles['Custom functions']?.firstOrNull;
    final src = file == null ? null : state.buffers[file];
    if (file == null || src == null) return false;
    final left = removeTopLevelFunction(src, name);
    if (left == null) return false;
    final call = RegExp('\\b${RegExp.escape(name)}\\s*\\(');
    final uses = [
      ..._usesOutside(call, [file]),
      if (call.hasMatch(_codeOnly(left))) p.basename(file),
    ];
    if (uses.isNotEmpty) {
      _message(
        trf('{0} ainda é usado em: {1}. Tire esses usos antes de excluir.', [
          name,
          uses.join(', '),
        ]),
      );
      return false;
    }
    _commit(trf('Excluir {0}', [name]), {file: left});
    return true;
  }

  static bool _isInside(String file, String path) => p.equals(file, path) || p.isWithin(path, file);

  /// Project files outside [path] that import it (or something inside it).
  List<String> importersOf(String path) {
    final s = state;
    final lib = _libDir;
    if (lib == null) return const [];
    final re = RegExp(r'''^(?:import|export)\s+['"]([^'"]+)['"]''', multiLine: true);
    return [
      for (final e in s.buffers.entries)
        if (e.value != deletedFile &&
            !_isInside(e.key, path) &&
            re.allMatches(e.value).any((m) {
              final r = resolveImport(
                m.group(1)!,
                filePath: e.key,
                packageName: s.projectName,
                libDir: lib,
              );
              return r != null && _isInside(r, path);
            }))
          p.basename(e.key),
    ];
  }

  /// Without this the project stops being a working Flutter project.
  bool isEssentialPath(String path) {
    final root = state.root;
    if (root == null) return false;
    return [
      p.join(root, 'pubspec.yaml'),
      p.join(root, 'lib', 'main.dart'),
    ].any((f) => _isInside(f, path));
  }

  /// Why [name] can't name a file or folder; null when it can.
  static String? _badName(String name) =>
      name.trim().isEmpty || RegExp(r'[<>:"/\\|?*]').hasMatch(name)
      ? tr('Nome inválido: não use < > : " / \\ | ? *')
      : null;

  /// Renames a file or folder of the project (Código › Arquivos, right click)
  /// and points the imports of the project's Dart files at the new name.
  /// Unsaved changes are kept. Null when it worked, else why not.
  String? renameProjectPath(String path, String newName) {
    final s = state;
    final root = s.root;
    final lib = _libDir;
    if (root == null || lib == null || !p.isWithin(root, path)) {
      return tr('Escolha uma pasta do projeto.');
    }
    final name = newName.trim();
    if (_badName(name) case final bad?) return bad;
    if (isEssentialPath(path) || p.equals(path, lib)) {
      return tr('O projeto precisa dele com este nome; não dá para renomear.');
    }
    final target = p.join(p.dirname(path), name);
    if (p.basename(path) == name) return null;
    // Only the case changes ("Main" → "main"): the same entry on Windows.
    final sameEntry = p.basename(path).toLowerCase() == name.toLowerCase();
    if (!sameEntry && FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      return tr('Já existe um arquivo ou pasta com esse nome.');
    }
    return _relocate({path: target}, failed: tr('Não foi possível renomear: pode estar em uso.'));
  }

  /// Moves the files or folders of [moves] (old path → new path) on disk at
  /// once and points the imports of the project's Dart files at the new
  /// places. Unsaved changes are kept; a new file not on disk yet only
  /// changes path. Null when it worked, else [failed].
  String? _relocate(Map<String, String> moves, {required String failed}) {
    final s = state;
    final lib = _libDir!;
    final done = <String, String>{};
    for (final e in moves.entries) {
      try {
        if (FileSystemEntity.isDirectorySync(e.key)) {
          Directory(p.dirname(e.value)).createSync(recursive: true);
          Directory(e.key).renameSync(e.value);
        } else if (File(e.key).existsSync()) {
          Directory(p.dirname(e.value)).createSync(recursive: true);
          File(e.key).renameSync(e.value);
        }
        done[e.key] = e.value;
      } catch (_) {
        // Put back what already moved, so nothing is half done.
        for (final d in done.entries.toList().reversed) {
          try {
            FileSystemEntity.isDirectorySync(d.value)
                ? Directory(d.value).renameSync(d.key)
                : File(d.value).renameSync(d.key);
          } catch (_) {}
        }
        return failed;
      }
    }
    String moved(String f) {
      for (final e in moves.entries) {
        if (_isInside(f, e.key)) return p.normalize(p.join(e.value, p.relative(f, from: e.key)));
      }
      return f;
    }

    bool isMoved(String f) => moves.keys.any((m) => _isInside(f, m));
    // Dart files the editor tracks keep being tracked only as .dart in lib/.
    bool tracked(String f) => !f.endsWith('.dart') || _isInside(f, lib);
    final buffers = <String, String>{};
    final disk = <String, String>{};
    final parsed = <String, ParsedFile>{};
    for (final e in s.buffers.entries) {
      final f = moved(e.key);
      if (e.key.endsWith('.dart') && !f.endsWith('.dart')) continue;
      String fix(String text) => text == deletedFile || !f.endsWith('.dart')
          ? text
          : retargetMovedImports(
              text,
              filePath: f,
              writtenAt: e.key,
              moved: (t) => isMoved(t) ? moved(t) : null,
              packageName: s.projectName,
              libDir: lib,
            );
      final text = fix(e.value);
      final onDisk = s.disk[e.key];
      final newDisk = onDisk == null ? null : fix(onDisk);
      // Imports that pointed at the old name are fixed on disk at once.
      if (newDisk != null && newDisk != onDisk && newDisk != deletedFile) {
        try {
          File(f).writeAsStringSync(newDisk);
        } catch (_) {}
      }
      buffers[f] = text;
      if (newDisk != null) disk[f] = newDisk;
      final old = s.parsed[e.key];
      if (old != null || f.endsWith('.dart')) {
        parsed[f] = f == e.key && text == e.value && old != null
            ? old
            : parseDartFile(f, text == deletedFile ? '' : text, projectWidgets: s.widgetNames);
      }
    }
    // A file renamed to .dart inside lib/ is now edited like the others.
    for (final target in moves.values) {
      if (File(target).existsSync() && target.endsWith('.dart') && !buffers.containsKey(target)) {
        final text = _readSafe(File(target));
        if (text != null && tracked(target)) {
          buffers[target] = disk[target] = text;
          parsed[target] = parseDartFile(target, text, projectWidgets: s.widgetNames);
        }
      }
    }
    state = s.copyWith(
      buffers: buffers,
      disk: disk,
      parsed: parsed,
      conflicts: [for (final c in s.conflicts) FileConflict(moved(c.file), c.diskText)],
      codeFile: s.codeFile == null ? null : moved(s.codeFile!),
      revision: s.revision + 1,
    );
    _undo.renamePaths(moved);
    _fixSelection();
    scheduleAnalyze();
    return null;
  }

  /// Creates an empty file or a folder at [path] (Código › Arquivos › +). A
  /// new Dart file is tracked like the others. Null when it worked, else why not.
  String? createProjectPath(String path, {required bool folder}) {
    final root = state.root;
    if (root == null || !_isInside(path, root)) return tr('Escolha uma pasta do projeto.');
    final name = p.basename(path);
    if (_badName(name) case final bad?) return bad;
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
      return tr('Já existe um arquivo ou pasta com esse nome.');
    }
    try {
      if (folder) {
        Directory(path).createSync(recursive: true);
      } else {
        File(path).createSync(recursive: true);
      }
    } catch (e) {
      return trf('Não foi possível criar: {0}', ['$e']);
    }
    if (!folder && path.endsWith('.dart') && _isInside(path, p.join(root, 'lib'))) {
      final s = state;
      state = s.copyWith(
        buffers: {...s.buffers, path: ''},
        disk: {...s.disk, path: ''},
        parsed: {
          ...s.parsed,
          path: parseDartFile(path, '', projectWidgets: s.widgetNames),
        },
        revision: s.revision + 1,
      );
    }
    return null;
  }

  /// Sends a file or folder of the project to the Recycle Bin and forgets the
  /// Dart files inside it. False when it could not be removed.
  Future<bool> deleteProjectPath(String path) async {
    if (!await moveToRecycleBin(path)) return false;
    final s = state;
    bool keep(String f) => !_isInside(f, path);
    state = s.copyWith(
      buffers: {
        for (final e in s.buffers.entries)
          if (keep(e.key)) e.key: e.value,
      },
      disk: {
        for (final e in s.disk.entries)
          if (keep(e.key)) e.key: e.value,
      },
      parsed: {
        for (final e in s.parsed.entries)
          if (keep(e.key)) e.key: e.value,
      },
      conflicts: [
        for (final c in s.conflicts)
          if (keep(c.file)) c,
      ],
      revision: s.revision + 1,
    );
    _fixSelection();
    scheduleAnalyze();
    return true;
  }

  static String _camel(String raw) {
    final pascal = pascalCase(asciiFold(raw));
    if (pascal.isEmpty) return '';
    return safeIdentifier(pascal[0].toLowerCase() + pascal.substring(1));
  }

  void _fixSelection() {
    // Texts of the translations file reach the preview.
    _refreshPreviewTranslations();
    final s = state;
    if (s.currentClass != null && !s.classes.containsKey(s.currentClass)) {
      final pages = s.pages;
      state = s.copyWith(
        currentClass: pages.isEmpty ? null : pages.first.name,
        selectedId: pages.isEmpty ? null : pages.first.name,
      );
      if (pages.isNotEmpty) _fixSelection();
      return;
    }
    final id = s.selectedId;
    final f = s.currentFile;
    if (id == null || f == null) return;
    final found = f.findNode(id);
    if (found != null) {
      // A hidden wrapper (padding, opacity…) is selected through its widget.
      if (isHiddenWrapper(found)) state = s.copyWith(selectedId: visibleNode(found).id);
      return;
    }
    var segs = id.split('/');
    while (segs.length > 1) {
      segs = segs.sublist(0, segs.length - 1);
      final cand = segs.join('/');
      if (f.findNode(cand) != null) {
        state = s.copyWith(selectedId: cand);
        return;
      }
    }
    state = s.copyWith(selectedId: s.currentClass);
    if (s.currentClass != null && f.findNode(s.currentClass!) != null) _fixSelection();
  }

  // ---------------------------------------------------------------- edits

  /// Runs [op] on the current class' file and records undo.
  bool apply(
    String label,
    EditResult Function(EditContext ctx) op, {
    String? coalesceKey,
    String? file,
  }) {
    final s = state;
    final path = file ?? s.current?.file;
    if (path == null) return false;
    final src = s.buffers[path];
    var parsed = s.parsed[path];
    if (src == null || parsed == null || src == deletedFile) return false;
    // Offsets must come from this exact text.
    if (parsed.source != src) parsed = parseDartFile(path, src, projectWidgets: s.widgetNames);
    if (parsed.hasErrors) {
      _message(S.fileHasErrors);
      return false;
    }
    final sw = Stopwatch()..start();
    try {
      final ctx = EditContext(
        source: src,
        file: parsed,
        formatter: _formatter,
        // Big files are formatted in the background so the canvas updates
        // right away (formatting 2000 lines takes ~200 ms).
        wasFormatted: (s.formatted[path] ?? false) && src.length < syncFormatLimit,
      );
      final r = op(ctx);
      if (r.source == src) {
        if (r.selectId != null) select(r.selectId);
        return true;
      }
      final out = _wireAppState(path, r.source);
      // Never write broken code: the edit is refused and the file stays as it was.
      final check = parseDartFile(path, out, projectWidgets: s.widgetNames);
      if (check.hasErrors) {
        final e = check.syntaxErrors.first;
        _console.error(
          '${S.editRefused}: $label — ${p.basename(path)}:${e.line}: ${trAnalyzer(e.message)}',
        );
        // Say what was refused and that nothing changed.
        _message(
          trf('Não é possível fazer "{0}" aqui: isso quebraria o código. Nada foi alterado.', [
            label,
          ]),
        );
        return false;
      }
      _parsedCache = check;
      _commit(label, {path: out}, selectId: r.selectId, coalesceKey: coalesceKey, sw: sw);
      if ((s.formatted[path] ?? false) && src.length >= syncFormatLimit) _formatLater(path);
      return true;
    } on EditException catch (e) {
      _message(e.message);
      return false;
    }
  }

  /// Replaces several files at once (pages, imports...).
  void _commit(
    String label,
    Map<String, String> newTexts, {
    String? selectId,
    String? coalesceKey,
    String? currentClass,
    Stopwatch? sw,
  }) {
    final s = state;
    // The last icon of a pack left the file: its import leaves with it.
    if (_iconPacks.isNotEmpty) {
      newTexts = {
        for (final e in newTexts.entries)
          e.key: e.value == deletedFile || !e.key.endsWith('.dart')
              ? e.value
              : dropUnusedIconImports(
                  e.value,
                  _iconPacks,
                  before: s.buffers[e.key] == deletedFile ? null : s.buffers[e.key] ?? '',
                ),
      };
    }
    final before = {for (final f in newTexts.keys) f: s.buffers[f] ?? deletedFile};
    _undo.push(
      HistoryEntry(
        label: label,
        before: before,
        after: newTexts,
        selectionBefore: s.selectedId,
        selectionAfter: selectId,
        coalesceKey: coalesceKey,
      ),
    );
    _setTexts(newTexts, selectId: selectId, currentClass: currentClass, sw: sw);
  }

  /// The parse [apply] already made to validate an edit, reused once.
  ParsedFile? _parsedCache;

  void _setTexts(
    Map<String, String> texts, {
    String? selectId,
    String? currentClass,
    Stopwatch? sw,
  }) {
    final s = state;
    final buffers = {...s.buffers};
    final parsed = {...s.parsed};
    final formatted = {...s.formatted};
    var names = s.widgetNames;
    var namesChanged = false;
    texts.forEach((f, t) {
      buffers[f] = t;
      if (t == deletedFile) {
        parsed.remove(f);
      } else {
        final newNames = collectWidgetClassNames(t);
        final oldNames = s.parsed[f]?.classes.map((c) => c.name).toSet() ?? <String>{};
        if (!setEquals(newNames, oldNames.intersection(newNames).union(newNames)) ||
            newNames.difference(names).isNotEmpty) {
          names = {...names, ...newNames};
          namesChanged = true;
        }
        final cached = _parsedCache;
        parsed[f] =
            cached != null &&
                cached.path == f &&
                cached.source == t &&
                identical(names, s.widgetNames)
            ? cached
            : parseDartFile(f, t, projectWidgets: names);
        formatted.putIfAbsent(f, () => true);
      }
    });
    _parsedCache = null;
    if (namesChanged) {
      for (final f in parsed.keys.toList()) {
        if (texts.containsKey(f)) continue;
        parsed[f] = parseDartFile(f, buffers[f]!, projectWidgets: names);
      }
    }
    state = s.copyWith(
      buffers: buffers,
      parsed: parsed,
      formatted: formatted,
      widgetNames: names,
      currentClass: currentClass,
      selectedId: selectId,
      revision: s.revision + 1,
      canUndo: _undo.canUndo,
      canRedo: _undo.canRedo,
      lastEditMs: sw == null ? null : sw.elapsedMicroseconds / 1000,
    );
    _fixSelection();
    _scheduleAutoSave();
  }

  /// Files larger than this (chars) are formatted asynchronously.
  static const syncFormatLimit = 16000;
  final _formatTimers = <String, Timer>{};

  void _formatLater(String path) {
    _formatTimers[path]?.cancel();
    _formatTimers[path] = Timer(const Duration(milliseconds: 400), () async {
      final text = state.buffers[path];
      if (text == null || text == deletedFile) return;
      final lang = state.pubspec?.languageVersion;
      final out = await Isolate.run(() => CodeFormatter(lang).tryFormat(text));
      // Apply only if nothing changed meanwhile.
      if (!ref.mounted || out == null || out == text || state.buffers[path] != text) return;
      _undo.replaceLastAfter(path, text, out);
      _setTexts({path: out}, selectId: state.selectedId);
    });
  }

  void undo() {
    final e = _undo.undo();
    if (e == null) return;
    _setTexts(e.before, selectId: e.selectionBefore);
  }

  void redo() {
    final e = _undo.redo();
    if (e == null) return;
    _setTexts(e.after, selectId: e.selectionAfter);
  }

  /// The last message shown (dialogs that call the controller read it).
  String? lastMessage;

  void _message(String m) {
    lastMessage = m;
    if (!messages.isClosed) messages.add(m);
  }

  // Property / structure helpers -----------------------------------------

  void setProp(String id, String key, String? value) {
    // A positional argument (`Icon(<icon>)`, `Text(<text>)`) is required:
    // removing it would leave code that doesn't compile.
    if (value == null && key.startsWith('#')) return;
    value = _variantValue(id, key, value);
    final ok = apply(
      'Propriedade $key',
      (c) => WidgetOps.setProp(c, id, key, value),
      coalesceKey: '$id:$key',
    );
    // Project colors from lib/theme/app_colors.dart need the import.
    if (ok && value != null && value.contains('AppColors.')) _ensureImportOf(appColorsPath);
    // A table helper from an older Flutteryx learns the row scroll.
    if (ok && value != null && (key == 'scrollRows' || key == 'rowsHeight')) {
      _upgradeHelper(appDataTableFile, appDataTableSource, 'scrollRows');
    }
    // Theme colors of a Flutteryx app (AppTheme.of(context).x).
    if (ok && value != null && value.contains('AppTheme.of(')) {
      _ensureImportOf(_projectFile(appThemeFile));
    }
  }

  // Variants of components ---------------------------------------------------

  /// Variants of component [cls] (empty when it has none).
  List<String> variantsOf(String cls) {
    final c = state.classes[cls];
    final src = c == null ? null : state.buffers[c.file];
    return src == null ? const [] : variantsIn(src, cls);
  }

  /// The variant the canvas shows (and the panel edits) for the current
  /// component; null: all.
  String? get editingVariant {
    final v = editingVariantName.value;
    final cls = state.currentClass;
    if (v == null || cls == null || !v.startsWith('${variantEnumOf(cls)}.')) return null;
    final name = v.split('.').last;
    return variantsOf(cls).contains(name) ? name : null;
  }

  void setEditingVariant(String? variant) {
    final cls = state.currentClass;
    editingVariantName.value = cls == null || variant == null
        ? null
        : '${variantEnumOf(cls)}.$variant';
    // The canvas and the panel show that variant's values.
    state = state.copyWith(revision: state.revision + 1);
  }

  /// A property set while one variant is being edited changes only it.
  String? _variantValue(String id, String key, String? value) {
    final cls = state.currentClass;
    final variant = editingVariant;
    final n = _node(id);
    if (cls == null || variant == null || n == null || key == 'variant') return value;
    final c = state.classes[cls];
    if (c == null || !p.equals(n.file, c.file)) return value;
    final src = state.buffers[c.file]!;
    String? old;
    final deco = n.props['decoration']?.value;
    if (n.baseType == 'Container' && (specFor(n.type)?.prop(key)?.decoration ?? false)) {
      // A Container's color, border… live in its BoxDecoration.
      old = deco is ExprCall
          ? deco.named[key]?.source
          : (key == 'color' ? n.props['color']?.value.source : null);
    } else if (key.contains('.')) {
      final outer = n.props[key.split('.').first]?.value;
      if (outer is ExprCall) old = outer.named[key.split('.').last]?.source;
    } else {
      old = n.props[key]?.value.source;
    }
    return setVariantValue(
      old: old,
      enumName: variantEnumOf(cls),
      subject: variantSubjectIn(src, cls),
      variants: variantsIn(src, cls),
      variant: variant,
      value: value,
    );
  }

  /// Sets the variants of component [cls]: [items] in order, each with the
  /// name it had (null for a new one). Properties keep their value per
  /// variant; a renamed variant keeps its values and its uses; a removed one
  /// goes from every switch and every use. No variant: the enum and the
  /// `variant` parameter go, each property keeps the first variant's value.
  bool setVariants(String cls, List<({String? from, String to})> items) {
    final c = state.classes[cls];
    if (c == null) return false;
    final names = [for (final i in items) fieldNameOf(i.to)];
    if (names.any((n) => n.isEmpty) || names.toSet().length != names.length) {
      _message(tr('Cada variante precisa de um nome diferente.'));
      return false;
    }
    var src = state.buffers[c.file]!;
    final old = variantsIn(src, cls);
    final enumName = variantEnumOf(cls);
    final subject = variantSubjectIn(src, cls);
    final renames = <String, String>{
      for (var i = 0; i < items.length; i++)
        if (items[i].from != null && old.contains(items[i].from)) items[i].from!: names[i],
    };
    src = rewriteVariantSwitches(src, enumName, subject, names, renames, keep: old.firstOrNull);
    src = writeVariantEnum(src, cls, names);
    if (old.isEmpty && names.isNotEmpty) {
      final out = addParam(
        src,
        cls,
        name: 'variant',
        type: enumName,
        defaultValue: '$enumName.${names.first}',
      );
      if (out == null) {
        _message(trf('{0} já tem um parâmetro "variant".', [cls]));
        return false;
      }
      src = out;
    } else if (old.isNotEmpty && names.isEmpty) {
      src = removeParam(src, cls, 'variant') ?? src;
    } else if (names.isNotEmpty) {
      src = src.replaceAll(
        RegExp('this\\.variant\\s*=\\s*$enumName\\.\\w+'),
        'this.variant = $enumName.${names.first}',
      );
    }
    final files = <String, String>{c.file: _formatter.tryFormat(src) ?? src};
    if (parseDartFile(c.file, files[c.file]!).hasErrors) {
      _message(tr('Não consegui aplicar as variantes.'));
      return false;
    }
    // Where the component is used: renamed variants follow, removed ones go.
    for (final e in state.buffers.entries) {
      if (e.value == deletedFile || p.equals(e.key, c.file) || !e.value.contains('$enumName.')) {
        continue;
      }
      final out = rewriteVariantArgs(e.value, enumName, names.isEmpty ? const {} : renames);
      if (out != e.value) files[e.key] = _formatter.tryFormat(out) ?? out;
    }
    _commit(trf('Variantes de {0}', [cls]), files);
    if (editingVariant == null) editingVariantName.value = null;
    return true;
  }

  void _ensureImportOf(String? target) {
    final file = state.current?.file;
    if (target == null || file == null || p.equals(file, target)) return;
    final src = state.buffers[file];
    if (src == null) return;
    final out = ensureImport(src, relativeImport(from: file, to: target));
    if (out != src) {
      _commit('Import', {file: out}, selectId: state.selectedId, coalesceKey: 'import');
    }
  }

  /// Inserts at an explicit target. A component or custom widget of another
  /// file brings its import along (same undo step).
  void insertAt(DropTarget target, String code) {
    var t = target;
    var source = code;
    final file = state.current?.file;
    final m = RegExp(r'^\s*(?:\w+\.)?([A-Z]\w*)\s*\(').firstMatch(source);
    if (m != null && m.group(1) == state.currentClass) {
      _message(tr('Um componente não pode ser colocado dentro dele mesmo.'));
      return;
    }
    // The widget came inside a SizedBox that gives it a height.
    var boxed = false;
    // App bar, bottom bar and drawer belong to the page's Scaffold: they go
    // to their own place there, wherever the selection is.
    final type = typeOfSource(source);
    final places = scaffoldSlots[type];
    if (places != null) {
      final root = state.current?.root;
      final scaffold = root == null
          ? null
          : [root, ...root.descendants].where((n) => n.type == 'Scaffold').firstOrNull;
      if (scaffold == null) {
        _message(
          trf('Não é possível adicionar {0} aqui: só uma página (com Scaffold) tem esse lugar.', [
            specFor(type!)?.displayName ?? type,
          ]),
        );
        return;
      }
      final free = places.where((s) => scaffold.slot(s)?.children.isEmpty ?? true).firstOrNull;
      if (free == null) {
        _message(
          trf('A página já tem {0}: selecione o que existe para editar ou apague-o antes.', [
            specFor(type!)?.displayName ?? type,
          ]),
        );
        return;
      }
      t = DropTarget(scaffold.id, free);
    }
    // Placements that compile but break the app when it runs are refused.
    final parent = _node(t.parentId);
    if (parent != null && type != null) {
      final why = placementError(parent, t.slot, type);
      if (why != null) {
        _message(why);
        return;
      }
      // A list or a field needs a size its new parent doesn't give: it
      // comes in a box (or takes the free width of a Row).
      final sized = sizedSource(parent, t.slot, type, source);
      if (sized != null) {
        boxed = true;
        source = sized;
        _message(
          trf(
            '{0} precisa de um tamanho definido aqui: foi colocado com um tamanho que você pode '
            'mudar no painel.',
            [specFor(type)?.displayName ?? type],
          ),
        );
      }
    }
    final imp = file == null ? null : _importForInstance(file, source);
    // FlutterFlow: a component on a page keeps its model in the page model
    // and is wrapped in wrapWithModel, as FlutterFlow generates it.
    final comp = m == null ? null : state.classes[m.group(1)!];
    final pageModel = file == null ? null : modelPathOf(file);
    final pm = pageModel == null ? null : state.buffers[pageModel];
    final cm = comp == null ? null : state.buffers[modelPathOf(comp.file)];
    String? modelOut;
    if (isFlutterFlowProject &&
        comp != null &&
        !comp.isPage &&
        pm != null &&
        pm != deletedFile &&
        cm != null &&
        cm.contains('class ${componentBase(comp.name)}Model ') &&
        _libDir != null) {
      final base = componentBase(comp.name);
      final field = nextComponentModelField(pm, base);
      source = wrapWithModelSource(field, source.trim());
      modelOut = addComponentModel(
        pm,
        field: field,
        modelClass: '${base}Model',
        importUri: '/${p.relative(comp.file, from: _libDir!).replaceAll('\\', '/')}',
      );
    }
    final ok = apply('Inserir widget', (c) {
      final r = WidgetOps.insert(c, t.parentId, t.slot, source, index: t.index);
      var out = r.source;
      if (imp != null) out = ensureImport(out, imp.uri, prefix: imp.prefix);
      // Blur's ImageFilter lives in dart:ui.
      if (source.contains('ImageFilter.')) out = ensureImport(out, 'dart:ui');
      // Helper widgets written into the app (table source, AppButton).
      for (final h in _helpersFor(source)) {
        if (file != null && state.root != null) {
          out = ensureImport(out, relativeImport(from: file, to: p.join(state.root!, h.file)));
        }
      }
      return out == r.source ? r : EditResult(out, selectId: r.selectId);
    });
    // The widget itself stays selected, not the box around it.
    if (ok && boxed) {
      var inner = state.selected;
      while (inner != null && inner.type != type && inner.children.isNotEmpty) {
        inner = inner.children.first;
      }
      if (inner != null) select(inner.id);
    }
    for (final h in _helpersFor(source)) {
      if (ok && state.root != null && _projectFile(h.file) == null) {
        _commit(tr('Inserir widget'), {
          p.normalize(p.join(state.root!, h.file)): h.source,
        }, coalesceKey: 'import');
      }
    }
    // Web view, video, scanner and map bring their package.
    if (ok) {
      for (final w in appWidgetsIn(source)) {
        for (final pkg in w.packages) {
          if (!(state.pubspec?.dependencies.contains(pkg) ?? false)) _addPackage(pkg);
        }
      }
    }
    if (ok && modelOut != null && modelOut != pm) {
      _commit(tr('Model do componente'), {pageModel!: modelOut}, coalesceKey: 'import');
    }
    // A new calendar keeps its picked day in the page, like FlutterFlow.
    final inserted = state.selected;
    if (ok && inserted != null && inserted.type == 'AppCalendar') wireCalendarState(inserted.id);
    if (ok && source.contains('scrollRows:')) {
      _upgradeHelper(appDataTableFile, appDataTableSource, 'scrollRows');
    }
    // A new text field keeps what is typed in the page (FlutterFlow's
    // widget state), for actions and conditions.
    // A form keeps its key there too (to validate it), and its fields.
    if (ok && inserted != null) {
      final ids = [
        for (final n in [inserted, ...inserted.descendants])
          if (n.type == 'TextField' || n.type == 'TextFormField')
            (n.id, wireTextFieldState)
          else if (n.type == 'Form')
            (n.id, wireFormState)
          else if (widgetValueOf(n.type) != null)
            (n.id, wireValueState),
      ];
      for (final (id, wire) in ids.reversed) {
        wire(id);
      }
      select(inserted.id);
      // A text field in a Row needs a width: Expanded, like FlutterFlow
      // (without it the app throws "InputDecorator… unbounded width").
      final field = _node(inserted.id);
      if (field != null &&
          (field.type == 'TextFormField' || field.type == 'TextField') &&
          outerNode(field).parent?.baseType == 'Row' &&
          wrapperOf(field, WrapperKind.flex) == null) {
        setWrapperFlex(field.id, 'Expanded');
        select(inserted.id);
      }
    }
  }

  void moveTo(String id, DropTarget t) {
    // Moving is refused where placing the widget new would be.
    final n = _node(id);
    final parent = _node(t.parentId);
    if (n != null && parent != null) {
      final why =
          placementError(parent, t.slot, outerNode(n).type) ??
          placementError(parent, t.slot, n.type);
      if (why != null) return _message(why);
      // A list or a field with no size of its own can't go where nothing
      // gives it one (the preview could stop responding).
      final outer = outerNode(n);
      // (Reordering in the same parent changes nothing about it.)
      if (outer.parent?.id != parent.id && sizedSource(parent, t.slot, outer.type, '') != null) {
        return _message(
          trf(
            'Não é possível mover {0} para cá sem um tamanho: envolva-o antes em uma Caixa de '
            'tamanho fixo (ou use Expandir), depois mova.',
            [specFor(outer.type)?.displayName ?? outer.type],
          ),
        );
      }
      // A box that sizes only one side, with a list inside, moved where the
      // other side has no limit (a height-only box into a Row).
      if (outer.parent?.id != parent.id) {
        final u = unboundedAfterMove(outer, parent, t.slot);
        if (u != null) return _message(unboundedMessage(u));
      }
    }
    apply(tr('Mover widget'), (c) => WidgetOps.move(c, id, t.parentId, t.slot, t.index));
  }

  /// Palette click: as child of the selection, or as sibling after it.
  void insertSmart(String source) {
    final t = smartTarget();
    if (t == null) {
      _message(tr('Selecione um widget que aceite filhos (ou uma lista).'));
      return;
    }
    insertAt(t, source);
  }

  DropTarget? smartTarget() {
    final s = state;
    LoomNode? n = s.selected ?? s.current?.root;
    if (n == null) return null;
    final inside = acceptsChild(n);
    if (inside != null) return inside;
    while (n != null) {
      final parent = n.parent;
      if (parent == null) return null;
      final slot = parent.slot(n.parentSlot!);
      if (slot != null && slot.multi && slot.listSpan != null && _editable(parent)) {
        return DropTarget(parent.id, slot.name, n.indexInParent + 1);
      }
      n = parent;
    }
    return null;
  }

  /// Where a child dropped "inside" [n] goes, or null if it can't take one.
  DropTarget? acceptsChild(LoomNode n, {int? index}) {
    if (!_editable(n)) return null;
    final spec = specFor(n.type);
    if (spec == null) {
      final ch = n.slot('children');
      if (ch != null && ch.listSpan != null) return DropTarget(n.id, 'children', index);
      return null;
    }
    for (final slotSpec in spec.slots) {
      if (slotSpec.builder) continue;
      final existing = n.slot(slotSpec.name);
      if (slotSpec.multi) {
        if (existing == null || existing.listSpan != null) {
          return DropTarget(n.id, slotSpec.name, index);
        }
      } else if (existing == null || existing.children.isEmpty) {
        // Only the primary slot is auto-filled (e.g. Scaffold.body).
        if (slotSpec == spec.slots.first) return DropTarget(n.id, slotSpec.name);
      }
    }
    return null;
  }

  bool _editable(LoomNode n) =>
      n.kind == LoomNodeKind.widget || n.kind == LoomNodeKind.customWidget;

  void removeSelected() {
    final sel = state.selected;
    if (sel == null) return;
    // Removing a widget removes its hidden wrappers (click, padding...) too,
    // and the box that only gave it a size.
    var n = outerNode(sel);
    final box = n.parent;
    if (box != null &&
        box.type == 'SizedBox' &&
        box.children.length == 1 &&
        box.props.keys.every((k) => k == 'width' || k == 'height') &&
        box.parent != null) {
      n = outerNode(box);
    }
    if (n.parent == null) {
      _message(tr('A raiz da página não pode ser removida.'));
      return;
    }
    // FlutterFlow: the component's model goes with it (wrapWithModel).
    final models = [
      for (final w in [n, ...n.descendants])
        if (hiddenWrapperKind(w) == WrapperKind.componentModel)
          ?outputFieldOf(w.props['model']?.source ?? ''),
    ];
    final file = state.current?.file;
    final widgetState = _widgetStateFieldsOf([n, ...n.descendants]);
    final hadQuery = [n, ...n.descendants].any(isDataQuery);
    final ok = apply(trf('Remover {0}', [n.type]), (c) => WidgetOps.remove(c, n.id));
    if (ok && hadQuery && file != null) {
      // Its realtime stream / growing limit fields go with it, then the
      // import nothing reads any more.
      final owner = state.current?.name;
      if (owner != null) _syncQueryFields(file, owner, null);
      _dropUnusedSupabaseImport(file);
    }
    // A calendar's day / a text field's controller goes with the widget.
    if (ok) _removeUnusedWidgetState(widgetState);
    // A timer controller that outlived its timer because an action still
    // used it goes when that action goes.
    if (ok) {
      final stateFile = state.buffers[_localStateFile?.file] ?? '';
      _removeUnusedWidgetState([
        for (final m in RegExp(
          r'final (\w+) = App(?:Timer|TabBar|Carousel|Signature)Controller\(\);',
        ).allMatches(stateFile))
          m[1]!,
      ]);
    }
    if (ok && file != null) _dropUnusedHelperImports(file);
    if (!ok || models.isEmpty || file == null) return;
    final model = modelPathOf(file);
    final src = state.buffers[model];
    final page = state.buffers[file] ?? '';
    if (src == null || src == deletedFile) return;
    var out = src;
    for (final f in models) {
      // Still used by another instance on the page: keep it.
      if (RegExp('_model\\.${RegExp.escape(f)}\\b').hasMatch(page)) continue;
      out = removeComponentModel(out, f);
    }
    if (out != src) _commit(tr('Model do componente'), {model: out}, coalesceKey: 'import');
  }

  void duplicateSelected() {
    final n = state.selected;
    if (n == null) return;
    apply(trf('Duplicar {0}', [n.type]), (c) => WidgetOps.duplicate(c, n.id));
  }

  void wrapSelected(String wrapper) {
    final n = state.selected;
    if (n == null) return;
    // A helper widget of Adicionar (AppPressable): its file and import too.
    final helper = appWidgetOf(wrapper);
    final ok = apply(trf('Envolver com {0}', [wrapper]), (c) {
      final r = WidgetOps.wrap(c, n.id, wrapper);
      if (helper == null || state.root == null) return r;
      final out = ensureImport(
        r.source,
        relativeImport(from: n.file, to: p.join(state.root!, helper.file)),
      );
      return out == r.source ? r : EditResult(out, selectId: r.selectId);
    });
    if (ok && helper != null && state.root != null && _projectFile(helper.file) == null) {
      _commit(trf('Envolver com {0}', [wrapper]), {
        p.normalize(p.join(state.root!, helper.file)): helper.source,
      }, coalesceKey: 'import');
    }
    // AppTilt brings its package (sensors_plus).
    for (final pkg in ok ? helper?.packages ?? const <String>[] : const <String>[]) {
      if (!(state.pubspec?.dependencies.contains(pkg) ?? false)) _addPackage(pkg);
    }
    // A form gets its key in the page (to validate it in an action).
    // (a field's own Form is hidden: the field stays selected)
    var w = state.selected;
    if (w != null && w.type != 'Form') w = wrapperOf(w, WrapperKind.fieldForm);
    if (ok && wrapper == 'Form' && w != null) wireFormState(w.id);
  }

  void unwrapSelected() {
    final n = state.selected;
    if (n == null) return;
    apply('Desembrulhar ${n.type}', (c) => WidgetOps.unwrap(c, n.id));
  }

  /// Ctrl+↑/↓.
  void moveSibling(int delta) {
    final n = state.selected;
    final parent = n?.parent;
    if (n == null || parent == null) return;
    final slot = parent.slot(n.parentSlot!);
    if (slot == null || !slot.multi) return;
    final i = n.indexInParent;
    final target = delta < 0 ? i - 1 : i + 2;
    if (target < 0 || target > slot.children.length) return;
    moveTo(n.id, DropTarget(parent.id, slot.name, target));
  }

  /// Switches the image [id] between a URL (`Image.network`) and a file of
  /// the app (`Image.asset`), keeping its size and fit. The address becomes
  /// [path] (the first asset of the project / a sample URL when null).
  void setImageSource(String id, {required bool asset, String? path}) {
    final n = _node(id);
    final src = n == null ? null : state.buffers[n.file];
    if (n == null || src == null || !n.type.startsWith('Image.')) return;
    final want = asset ? 'Image.asset' : 'Image.network';
    if (n.type == want) return;
    final target =
        path ??
        (asset
            ? (state.pubspec?.assets.where(_isImagePath).firstOrNull ?? 'assets/images/imagem.png')
            : 'https://picsum.photos/400/300');
    var text = n.span.of(src);
    final arg = n.props['#0'];
    if (arg != null) {
      final a = arg.valueSpan.offset - n.span.offset;
      text = text.replaceRange(a, a + arg.valueSpan.length, DartWriter.string(target));
    }
    text = text.replaceFirst(RegExp(r'^(const\s+)?Image\.(network|asset)\b'), want);
    final ok = apply(tr('Origem da imagem'), (c) => WidgetOps.replaceSource(c, id, text));
    if (ok) select(id);
  }

  static bool _isImagePath(String f) =>
      RegExp(r'\.(png|jpe?g|gif|webp|bmp|svg)$', caseSensitive: false).hasMatch(f);

  void replaceSource(String id, String code) =>
      apply(tr('Editar código'), (c) => WidgetOps.replaceSource(c, id, code));

  // Clipboard --------------------------------------------------------------

  void copySelected({bool cut = false}) {
    final s = state;
    final n = s.selected;
    final src = n == null ? null : s.buffers[n.file];
    if (n == null || src == null) return;
    _clipboard = n.span.of(src);
    Clipboard.setData(ClipboardData(text: _clipboard!));
    if (cut) removeSelected();
  }

  Future<void> paste() async {
    var text = _clipboard;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.trim().isNotEmpty) text = data.text;
    if (text == null) return;
    if (parseExpression(text) == null) {
      _message(tr('A área de transferência não contém um widget Dart válido.'));
      return;
    }
    insertSmart(text.trim());
  }

  // Actions -----------------------------------------------------------------

  bool isConstPage(String page) => true;

  void setAction(String id, ActionTrigger trigger, List<ActionStep> steps) {
    final ok = apply(
      trf('Ação {0}', [trigger.label]),
      (c) => ActionOps.setAction(c, id, trigger, steps, isConstPage: isConstPage),
    );
    if (ok) _afterSteps(steps);
  }

  void setActionFlow(String id, ActionTrigger trigger, ActionFlow flow) {
    final ok = apply(
      'Fluxo ${trigger.label}',
      (c) => ActionOps.setActionFlow(c, id, trigger, flow, isConstPage: isConstPage),
    );
    if (ok) _afterFlow(flow);
  }

  /// Rewrites the condition of a conditional widget (`if (...)` / `?:`).
  /// `required this.x` → `this.x` (nullable) or `this.x = <default>` in
  /// [className]'s constructor, so callers only pass it when they need to
  /// (like FlutterFlow's page and component parameters). False when the
  /// type has no simple default.
  bool makeParamOptional(String className, String param, {bool quiet = false}) {
    final cls = state.classes[className];
    final w = cls?.params.where((x) => x.name == param).firstOrNull;
    if (cls == null || w == null || !w.isRequired || !w.isNamed) return false;
    final def = placeholderFor(w.type);
    final nullable = w.type != null && (w.type!.endsWith('?') || w.type == 'dynamic');
    if (!nullable && (def.isEmpty || def == 'null')) {
      if (!quiet) {
        _message(
          trf('Não sei um valor padrão para {0}; edite o construtor de {1}.', [w.type, className]),
        );
      }
      return false;
    }
    final src = state.buffers[cls.file]!;
    final classSrc = cls.span.of(src);
    final out = makeOptional(classSrc, param, w.type, def);
    if (out == null) return false;
    _commit(trf('Parâmetro {0} opcional', [param]), {
      cls.file: src.replaceRange(cls.span.offset, cls.span.offset + classSrc.length, out),
    });
    return true;
  }

  /// Makes every required named parameter of [className] optional when it
  /// can (selecting it in a navigation/bottom sheet). The rest stay.
  void makeParamsOptional(String className) {
    final names = [
      for (final w in state.classes[className]?.params ?? const <WidgetParam>[])
        if (w.isRequired && w.isNamed) w.name,
    ];
    for (final n in names) {
      makeParamOptional(className, n, quiet: true);
    }
  }

  String? get _navKey {
    final root = state.root;
    if (root == null) return null;
    final k = p.normalize(p.join(root, ffNav));
    return state.buffers.containsKey(k) ? k : null;
  }

  /// Adds a parameter to [className] (page or component), optional unless
  /// [required]. FlutterFlow pages also get it in their nav.dart route.
  bool addClassParam(String className, String name, String type, {bool required = false}) {
    final cls = state.classes[className];
    if (cls == null) return false;
    if (!RegExp(r'^[a-z_][A-Za-z0-9_]*$').hasMatch(name)) {
      _message(tr('Nome inválido: use letras, números e _ (começando por minúscula).'));
      return false;
    }
    final src = state.buffers[cls.file]!;
    final out = addParam(src, className, name: name, type: type, required: required);
    if (out == null) {
      _message(
        trf('{0} já tem "{1}" ou o construtor não aceita parâmetros nomeados.', [className, name]),
      );
      return false;
    }
    final files = {cls.file: _withRowImport(cls.file, out, type)};
    final nav = _navKey;
    if (nav != null && isFlutterFlowProject) {
      final t = state.buffers[nav]!;
      final n = ffAddRouteParam(t, className, name, required ? type : nullableType(type));
      if (n != t) files[nav] = n;
    }
    _commit(trf('Parâmetro {0}', [name]), files);
    importDataTypesInto(cls.file);
    return true;
  }

  /// [src] of [file] importing the database row class [type] uses
  /// (`ClientesRow`, `List<ClientesRow>`).
  String _withRowImport(String file, String src, String type) {
    final cls = RegExp(r'\b(\w+Row)\b').firstMatch(type)?[1];
    final root = state.root;
    if (cls == null || root == null) return src;
    final ff = supabaseConfig;
    if (ff?.kind == SupabaseConfigKind.flutterFlow) {
      return p.equals(ff!.file, file)
          ? src
          : ensureImport(src, relativeImport(from: file, to: ff.file));
    }
    for (final t in supabaseTables.value) {
      if (t.className != cls) continue;
      final target = p.join(root, supabaseTableFile(t.name).replaceAll('/', p.separator));
      return ensureImport(src, relativeImport(from: file, to: target));
    }
    return src;
  }

  /// Removes parameter [name] from [className]; refused while the class
  /// still reads it (`widget.name`).
  bool removeClassParam(String className, String name) {
    final cls = state.classes[className];
    if (cls == null) return false;
    final src = state.buffers[cls.file]!;
    if (usesParam(src, name)) {
      _message(
        trf('"{0}" ainda é usado em {1} (widget.{2}). Remova os usos antes.', [
          name,
          className,
          name,
        ]),
      );
      return false;
    }
    final out = removeParam(src, className, name);
    if (out == null) return false;
    final files = {cls.file: out};
    final nav = _navKey;
    if (nav != null) {
      final t = state.buffers[nav]!;
      final n = ffRemoveRouteParam(t, className, name);
      if (n != t) files[nav] = n;
    }
    _commit(trf('Remover parâmetro {0}', [name]), files);
    return true;
  }

  /// Turns the current page/component into a StatefulWidget (needed for
  /// "Ao carregar").
  void convertCurrentToStateful() {
    final cls = state.current;
    if (cls == null) return;
    final src = state.buffers[cls.file];
    if (src == null) return;
    final out = convertToStateful(src, cls.name);
    if (out == null) {
      _message(trf('{0} já tem estado (StatefulWidget).', [cls.name]));
      return;
    }
    _commit(trf('Converter {0} em StatefulWidget', [cls.name]), {
      cls.file: _formatter.tryFormat(out) ?? out,
    }, selectId: cls.name);
  }

  // Hidden wrappers (edited on the widget, like FlutterFlow) ---------------

  LoomNode? _node(String id) => state.currentFile?.findNode(id);

  /// The outermost wrapper chain node that can be wrapped (an `if` list
  /// element can't: wrap the widget inside it).
  LoomNode _wrapTarget(LoomNode n) {
    var t = n;
    while (t.parent != null &&
        isHiddenWrapper(t.parent!) &&
        hiddenWrapperKind(t.parent!) != WrapperKind.condition) {
      t = t.parent!;
    }
    return t;
  }

  /// Width or height of [id] from the canvas resize handles; only widgets
  /// that have that property (Container, SizedBox, Image…).
  void setSize(String id, {double? width, double? height}) {
    final n = _node(id);
    if (n == null || (width == null && height == null)) return;
    final key = width != null ? 'width' : 'height';
    if (specFor(n.type)?.prop(key) == null) return;
    setProp(n.id, key, DartWriter.number((width ?? height)!.roundToDouble()));
  }

  /// Padding around [id] (`EdgeInsets…` source); null or zero removes it.
  void setWrapperPadding(String id, String? insets) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.padding);
    final none = insets == null || insets == 'EdgeInsets.zero';
    if (w != null) {
      none
          ? apply(tr('Remover padding'), (c) => WidgetOps.unwrap(c, w.id))
          : setProp(w.id, 'padding', insets);
    } else if (!none) {
      apply('Padding', (c) => WidgetOps.wrap(c, id, 'Padding', args: 'padding: $insets'));
    }
  }

  /// A hidden wrapper of one or a few arguments around [id] ([type] with
  /// [args]): created, changed, or removed when every value is empty.
  /// (Dica, Cursor, cantos arredondados da imagem, Proporção, posição na
  /// Pilha, encolher para caber.)
  void setWrapperArgs(String id, WrapperKind kind, String type, Map<String, String?> args) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, kind);
    final keep = {
      for (final e in args.entries)
        if (e.value != null && e.value!.trim().isNotEmpty) e.key: e.value!.trim(),
    };
    final always = kind == WrapperKind.textFit;
    if (w == null) {
      if (keep.isEmpty && !always) return;
      // In a Stack the position goes right around what the Stack holds.
      final target = kind == WrapperKind.positioned ? outerNode(n).id : id;
      apply(
        type,
        (c) => WidgetOps.wrap(
          c,
          target,
          type,
          args: keep.isEmpty ? null : keep.entries.map((e) => '${e.key}: ${e.value}').join(', '),
        ),
      );
      return;
    }
    if (keep.isEmpty && !always) {
      apply(trf('Remover {0}', [type]), (c) => WidgetOps.unwrap(c, w.id));
      return;
    }
    for (final e in args.entries) {
      final v = e.value?.trim();
      setProp(w.id, e.key, v == null || v.isEmpty ? null : v);
    }
  }

  /// Removes the hidden wrapper [kind] of [id] (an on/off option turned off).
  void removeWrapper(String id, WrapperKind kind) {
    final n = _node(id);
    final w = n == null ? null : wrapperOf(n, kind);
    if (w != null) apply(trf('Remover {0}', [w.type]), (c) => WidgetOps.unwrap(c, w.id));
  }

  /// Turns the widget [id] into its sibling kind [to] (Divider ↔
  /// VerticalDivider, a checkbox with or without its text…), keeping the
  /// arguments both take.
  void swapWidgetType(String id, String to) {
    final n = _node(id);
    final src = n == null ? null : state.buffers[n.file];
    final spec = specFor(to);
    if (n == null || src == null || spec == null || n.type == to) return;
    final known = {
      for (final pr in spec.props) pr.key,
      ...spec.events,
      for (final sl in spec.slots) sl.name,
      'key',
      'value',
      'onChanged',
      '#0',
    };
    // Same meaning under another name.
    const renamed = {'height': 'width', 'width': 'height', 'minHeight': 'strokeWidth'};
    final args = <String>[];
    final seen = <String>{};
    for (final MapEntry(key: key, value: pr) in n.props.entries) {
      var name = key.startsWith('#') ? '#0' : pr.name;
      if (!known.contains(name)) {
        final other = renamed[name];
        if (other == null || !known.contains(other)) continue;
        if (n.type.contains('Divider') && to.contains('Divider')) {
          name = other;
        } else {
          continue;
        }
      }
      seen.add(name);
      if (name == '#0') {
        args.insert(0, pr.valueSpan.of(src));
      } else {
        args.add('$name: ${pr.valueSpan.of(src)}');
      }
    }
    for (final sl in n.slots) {
      if (sl.valueSpan == null || !known.contains(sl.name)) continue;
      seen.add(sl.name);
      args.add('${sl.name}: ${sl.valueSpan!.of(src)}');
    }
    // What the new kind needs.
    if ((to == 'CheckboxListTile' || to == 'SwitchListTile') && !seen.contains('title')) {
      args.add("title: Text(${_q(tr('Opção'))})");
    }
    if (to == 'Transform.rotate' && !seen.contains('angle')) args.insert(0, 'angle: 0.3');
    if (to == 'Transform.scale' && !seen.contains('scale')) args.insert(0, 'scale: 1.2');
    final chain = n.argListSpan == null ? '' : src.substring(n.argListSpan!.end, n.span.end);
    final code = '$to(${args.join(', ')})$chain';
    final ok = apply(
      trf('Trocar para {0}', [spec.displayName]),
      (c) => WidgetOps.replaceSource(c, id, code),
    );
    if (ok) select(id);
  }

  /// The image [id] is drawn in a circle (a hidden `ClipOval`).
  bool imageIsCircle(String id) {
    final n = _node(id);
    return n != null && wrapperOf(n, WrapperKind.circle) != null;
  }

  /// Makes the image [id] round or square again. Round, it needs the same
  /// width and height (else an oval) and fills it (`BoxFit.cover`).
  void setImageCircle(String id, bool on) {
    final n = _node(id);
    if (n == null || !n.type.startsWith('Image.')) return;
    final w = wrapperOf(n, WrapperKind.circle);
    if (!on) {
      if (w != null) apply(tr('Imagem quadrada'), (c) => WidgetOps.unwrap(c, w.id));
      return;
    }
    if (w != null) return;
    double? num(String name) => double.tryParse(n.props[name]?.source ?? '');
    final side = DartWriter.number(num('width') ?? num('height') ?? 80);
    setProp(id, 'width', side);
    setProp(id, 'height', side);
    setProp(id, 'fit', 'BoxFit.cover');
    // Wrapped, [id] is the ClipOval: the image is its child.
    final ok = apply(tr('Imagem circular'), (c) => WidgetOps.wrap(c, id, 'ClipOval'));
    final clip = ok ? _node(id) : null;
    if (clip != null && clip.children.isNotEmpty) select(clip.children.single.id);
  }

  /// Opacity of [id]; 1 removes the Opacity wrapper.
  void setWrapperOpacity(String id, double opacity) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.opacity);
    final v = DartWriter.number(opacity.clamp(0, 1).toDouble());
    if (w != null) {
      opacity >= 1
          ? apply(tr('Remover opacidade'), (c) => WidgetOps.unwrap(c, w.id))
          : setProp(w.id, 'opacity', v);
    } else if (opacity < 1) {
      apply(tr('Opacidade'), (c) => WidgetOps.wrap(c, id, 'Opacity', args: 'opacity: $v'));
    }
  }

  /// Files a palette widget needs in the app (`AppButton(` → app_button.dart).
  static List<({String file, String source})> _helpersFor(String code) => [
    if (code.contains('ListTableSource('))
      (file: listTableSourceFile, source: listTableSourceSource),
    if (code.contains('AppButton(')) (file: appButtonFile, source: appButtonSource),
    if (code.contains('AppDataTable(')) (file: appDataTableFile, source: appDataTableSource),
    if (code.contains('AppCalendar(')) (file: appCalendarFile, source: appCalendarSource),
    for (final w in appWidgetsIn(code)) (file: w.file, source: w.source),
  ];

  /// Columns of a table ([id] is the PaginatedDataTable): titles and the
  /// row field each one shows.
  void setTableColumns(String id, List<TableColumn> cols) {
    setProp(id, 'columns', columnsCode(cols));
    setProp(id, 'source.fields', fieldsCode(cols));
  }

  /// Rounded corners of a Blur ([id] is the BackdropFilter): its hidden
  /// `ClipRRect`. Without one the blur covers the parent's whole area.
  void setBlurRadius(String id, double radius) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.blurClip);
    final v = 'BorderRadius.circular(${DartWriter.number(radius < 0 ? 0 : radius)})';
    if (w != null) {
      setProp(w.id, 'borderRadius', v);
    } else {
      apply(
        tr('Arredondamento'),
        (c) => WidgetOps.wrap(c, id, 'ClipRRect', args: 'borderRadius: $v'),
      );
    }
  }

  /// Where [id] sits in its parent's space (a hidden `Align`); null removes
  /// it. FlutterFlow projects get `AlignmentDirectional(x, y)` like there.
  void setWrapperAlign(String id, Alignment? alignment) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.align);
    String code(Alignment a) => isFlutterFlowProject
        ? 'AlignmentDirectional(${a.x.toStringAsFixed(1)}, ${a.y.toStringAsFixed(1)})'
        : DartWriter.alignment(a);
    if (w != null) {
      alignment == null
          ? apply(tr('Remover alinhamento'), (c) => WidgetOps.unwrap(c, w.id))
          : setProp(w.id, 'alignment', code(alignment));
    } else if (alignment != null) {
      apply(
        tr('Alinhamento'),
        (c) => WidgetOps.wrap(c, id, 'Align', args: 'alignment: ${code(alignment)}'),
      );
    }
  }

  /// Row/Column [id] scrolls (FlutterFlow's "Scrollable"): a hidden
  /// `SingleChildScrollView`, horizontal for a Row.
  void setWrapperScroll(String id, bool on) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.scroll);
    if (!on && w != null) {
      apply(tr('Remover rolagem'), (c) => WidgetOps.unwrap(c, w.id));
    } else if (on && w == null) {
      final args = n.baseType == 'Row' ? 'scrollDirection: Axis.horizontal' : null;
      apply(tr('Rolagem'), (c) => WidgetOps.wrap(c, id, 'SingleChildScrollView', args: args));
    }
  }

  /// Shadow of [id] as FlutterFlow's "Elevation": a transparent `Material`
  /// around it (rounded like the Container); 0 removes it.
  void setWrapperElevation(String id, double elevation) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.elevation);
    final v = DartWriter.number(elevation < 0 ? 0 : elevation);
    if (w != null) {
      elevation <= 0
          ? apply(tr('Remover elevação'), (c) => WidgetOps.unwrap(c, w.id))
          : setProp(w.id, 'elevation', v);
    } else if (elevation > 0) {
      final radius = RegExp(r'borderRadius:\s*BorderRadius\.circular\(([^()]+)\)')
          .firstMatch(n.props['decoration']?.source ?? '')?[1];
      final shape = radius == null
          ? ''
          : ', shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular($radius))';
      apply(
        tr('Elevação'),
        (c) => WidgetOps.wrap(
          c,
          id,
          'Material',
          args: 'color: Colors.transparent, elevation: $v$shape',
        ),
      );
    }
  }

  /// Expansion inside a Row/Column: `Expanded`, `Flexible` or null (none).
  void setWrapperFlex(String id, String? type, {int flex = 1}) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.flex);
    final args = flex == 1 ? null : 'flex: $flex';
    if (w != null) {
      if (type == null) {
        apply(tr('Remover expansão'), (c) => WidgetOps.unwrap(c, w.id));
      } else if (w.type != type) {
        // Expanded ↔ Flexible: same place, another wrapper.
        final keep = w.props['flex']?.source;
        apply(trf('Expansão {0}', [type]), (c) => WidgetOps.unwrap(c, w.id));
        apply(
          trf('Expansão {0}', [type]),
          (c) => WidgetOps.wrap(c, w.id, type, args: keep == null ? null : 'flex: $keep'),
          coalesceKey: 'flex:$id',
        );
      } else {
        setProp(w.id, 'flex', args == null ? null : '$flex');
      }
    } else if (type != null) {
      final t = _wrapTarget(n);
      // Expanding inside a Row/Column that scrolls with no size breaks the app.
      final flex = t.parent;
      if (flex != null) {
        final why = placementError(flex, t.parentSlot ?? '', type);
        if (why != null) return _message(why);
      }
      apply(trf('Expansão {0}', [type]), (c) => WidgetOps.wrap(c, t.id, type, args: args));
    }
  }

  /// The whole condition [id] shows under (`if (…)` / `Visibility`), '' when none.
  String wrapperConditionOf(String id) {
    final n = _node(id);
    final cond = n == null ? null : wrapperOf(n, WrapperKind.condition);
    if (cond == null) return '';
    return cond.type == 'Visibility' ? cond.props['visible']?.source ?? '' : cond.label ?? '';
  }

  /// FlutterFlow's "Visibility › Responsive": the screen sizes [id] shows on,
  /// kept next to its ordinary condition (`responsiveVisibility(…) && …`).
  void setResponsive(String id, Responsive r) {
    final cur = splitResponsive(wrapperConditionOf(id));
    final hadCondition = wrapperConditionOf(id).isNotEmpty;
    final next = joinResponsive(r, cur.rest);
    if (next == null && !hadCondition) return;
    setWrapperCondition(id, next);
    // Back to every size: the helper's import goes when nothing uses it.
    final file = state.current?.file;
    if (r.all && file != null) _dropUnusedHelperImports(file);
    if (r.all || isFlutterFlowProject || state.root == null) return;
    // Flutteryx apps: the same function, written into the app.
    final helper = p.normalize(p.join(state.root!, appResponsiveFile));
    if (_projectFile(appResponsiveFile) == null) {
      _commit(tr('Visibilidade responsiva'), {helper: appResponsiveSource}, coalesceKey: 'import');
    }
    _ensureImportOf(helper);
  }

  /// The ordinary condition of [id] (its responsive part kept).
  void setVisibleCondition(String id, String? condition) {
    final cur = splitResponsive(wrapperConditionOf(id));
    setWrapperCondition(id, joinResponsive(cur.responsive, condition ?? ''));
    final file = state.current?.file;
    if (file != null) _dropUnusedHelperImports(file);
  }

  /// Shows [id] only when [condition] is true: an `if` in lists,
  /// `Visibility` elsewhere. Null removes the condition.
  void setWrapperCondition(String id, String? condition) {
    final n = _node(id);
    if (n == null) return;
    final w = wrapperOf(n, WrapperKind.condition);
    final cond = condition?.trim();
    if (w != null) {
      if (cond == null) {
        if (w.type == 'Visibility') {
          apply(tr('Remover condição'), (c) => WidgetOps.unwrap(c, w.id));
        } else {
          final inner = w.children.single;
          apply(tr('Remover condição'), (c) {
            final text = c.layout.reindent(
              inner.span.of(c.source),
              c.layout.indentAt(inner.span.offset),
              c.layout.indentAt(w.span.offset),
            );
            return EditResult(
              c.finish([SourceEdit(w.span.offset, w.span.length, text)]),
              selectId: w.id,
            );
          });
        }
      } else if (w.type == 'Visibility') {
        setProp(w.id, 'visible', cond.isEmpty ? 'true' : cond);
      } else {
        setNodeCondition(w.id, cond);
      }
      return;
    }
    if (cond == null) return;
    final t = outerNode(n);
    final slot = t.parent?.slot(t.parentSlot ?? '');
    final c0 = cond.isEmpty ? 'true' : cond;
    if (slot != null && slot.multi && !t.isCollectionElement) {
      apply(tr('Condição'), (c) {
        final src = t.span.of(c.source);
        return EditResult(
          c.finish([SourceEdit(t.span.offset, t.span.length, 'if ($c0) $src')]),
          selectId: t.id,
        );
      });
    } else {
      apply(tr('Condição'), (c) => WidgetOps.wrap(c, t.id, 'Visibility', args: 'visible: $c0'));
    }
  }

  /// The page's Scaffold (the widget shown as the page in the tree).
  LoomNode? get _pageScaffold {
    final root = state.current?.root;
    if (root == null) return null;
    final v = visibleNode(root);
    return v.baseType == 'Scaffold' ? v : null;
  }

  /// The visible widget in the Scaffold's body.
  LoomNode? get _pageBody {
    final body = _pageScaffold?.slot('body')?.children.firstOrNull;
    return body == null ? null : visibleNode(body);
  }

  bool get pageSafeArea {
    final b = _pageBody;
    return b != null && wrapperOf(b, WrapperKind.safeArea) != null;
  }

  bool get pageHidesKeyboard {
    final s = _pageScaffold;
    return s != null && wrapperOf(s, WrapperKind.unfocus) != null;
  }

  /// SafeArea around the page body (FlutterFlow's "Safe Area").
  void setPageSafeArea(bool on) {
    final b = _pageBody;
    if (b == null) return;
    final w = wrapperOf(b, WrapperKind.safeArea);
    if (on && w == null) {
      final t = _wrapTarget(b);
      apply('Safe Area', (c) => WidgetOps.wrap(c, t.id, 'SafeArea', args: 'top: true'));
    } else if (!on && w != null) {
      apply(tr('Remover Safe Area'), (c) => WidgetOps.unwrap(c, w.id));
    }
  }

  /// Taps anywhere on the page close the keyboard (FlutterFlow's "Hide
  /// Keyboard on Tap"): a GestureDetector around the Scaffold.
  void setPageHidesKeyboard(bool on) {
    final s = _pageScaffold;
    if (s == null) return;
    final w = wrapperOf(s, WrapperKind.unfocus);
    if (on && w == null) {
      apply(
        tr('Esconder teclado ao tocar'),
        (c) => WidgetOps.wrap(
          c,
          s.id,
          'GestureDetector',
          args: 'onTap: () => FocusScope.of(context).unfocus()',
        ),
      );
    } else if (!on && w != null) {
      apply(tr('Não esconder teclado'), (c) => WidgetOps.unwrap(c, w.id));
    }
  }

  bool get pageBlocksBackButton {
    final s = _pageScaffold;
    return s != null && wrapperOf(s, WrapperKind.backButton) != null;
  }

  /// The Android back button does not leave the page (FlutterFlow's
  /// "Disable Android Back Button"): `PopScope(canPop: false)` around the
  /// Scaffold.
  void setPageBlocksBackButton(bool on) {
    final s = _pageScaffold;
    if (s == null) return;
    final w = wrapperOf(s, WrapperKind.backButton);
    if (on && w == null) {
      apply(
        tr('Bloquear botão voltar do Android'),
        (c) => WidgetOps.wrap(c, s.id, 'PopScope', args: 'canPop: false'),
      );
    } else if (!on && w != null) {
      apply(tr('Liberar botão voltar do Android'), (c) => WidgetOps.unwrap(c, w.id));
    }
  }

  bool get pageKeepsSizeWithKeyboard =>
      _pageScaffold?.props['resizeToAvoidBottomInset']?.source == 'false';

  /// The page keeps its size when the keyboard opens (FlutterFlow's "Disable
  /// Resize To Avoid Bottom Inset"): `resizeToAvoidBottomInset: false`.
  void setPageKeepsSizeWithKeyboard(bool on) {
    final s = _pageScaffold;
    if (s == null) return;
    setProp(s.id, 'resizeToAvoidBottomInset', on ? 'false' : null);
  }

  // Route -------------------------------------------------------------------

  WidgetClassInfo? get _currentPageInfo {
    final cls = state.currentClass;
    final info = cls == null ? null : state.classes[cls];
    return (state.current?.isPage ?? false) ? info : null;
  }

  /// The open page's route (`/produto`): FlutterFlow's `routePath`, or its
  /// path in Links diretos. Null when a component is open.
  String? get pageRoute {
    final page = _currentPageInfo;
    return page == null ? null : linkPathOf(page, deepLinkConfig);
  }

  /// The route can be changed: not the home page of a Flutteryx app (`/`),
  /// and a FlutterFlow page that declares its `routePath`.
  bool get pageRouteEditable {
    final page = _currentPageInfo;
    if (page == null) return false;
    if (isFlutterFlowProject) return ffRoutePath(page) != null;
    return page.name != homePageClass;
  }

  /// Sets the open page's route; returns why it can't, or null.
  Future<String?> setPageRoute(String text) async {
    final page = _currentPageInfo;
    if (page == null || !pageRouteEditable) return null;
    final path = cleanLinkPath(text);
    if (path == '/' || !RegExp(r'^[A-Za-z0-9_\-/]+$').hasMatch(path)) {
      return tr('Use letras, números, - e _ (ex.: /produto).');
    }
    final cfg = deepLinkConfig;
    for (final other in state.pages) {
      if (other.name != page.name && linkPathOf(other, cfg) == path) {
        return trf('A página {0} já usa essa rota.', [other.name]);
      }
    }
    if (path == linkPathOf(page, cfg)) return null;
    if (isFlutterFlowProject) {
      final src = state.buffers[page.file]!;
      final out = src.replaceFirstMapped(
        RegExp(r'''(static\s+(?:const\s+)?String\s+routePath\s*=\s*)(['"])[^'"]*\2'''),
        (m) => "${m[1]}'$path'",
      );
      if (out != src) _commit(tr('Rota da página'), {page.file: out});
      return null;
    }
    await applyDeepLinks(cfg.copyWith(paths: {...cfg.paths, page.name: path}));
    return null;
  }

  /// FlutterFlow's route of [cls] in nav.dart, up to its `builder:`.
  RegExpMatch? _ffRouteOf(String cls) {
    final nav = _navFile;
    if (nav == null) return null;
    return RegExp('FFRoute\\(\\s*name:\\s*${RegExp.escape(cls)}\\.routeName,([\\s\\S]*?)builder:')
        .firstMatch(state.buffers[nav]!);
  }

  /// The page can ask for login: the app has authentication, the page is
  /// not the entry (login) page, and, in FlutterFlow, it has its route in
  /// nav.dart.
  bool get canRequireLogin {
    final page = _currentPageInfo;
    if (page == null || !authEnabled || page.name == authPages.entry) return false;
    if (isFlutterFlowProject) return _ffRouteOf(page.name) != null;
    return _pageScaffold != null && page.name != homePageClass;
  }

  bool get pageRequiresLogin {
    final page = _currentPageInfo;
    if (page == null) return false;
    if (isFlutterFlowProject) {
      return _ffRouteOf(page.name)?[1]?.contains(RegExp(r'requireAuth:\s*true')) ?? false;
    }
    final s = _pageScaffold;
    return s != null && wrapperOf(s, WrapperKind.authRequired) != null;
  }

  /// Only a signed-in user opens the page: FlutterFlow's `requireAuth: true`
  /// in nav.dart, or `AuthRequired` around the Scaffold of a Flutteryx page.
  void setPageRequiresLogin(bool on) {
    final page = _currentPageInfo;
    if (page == null || on == pageRequiresLogin) return;
    final label = on ? tr('Exigir login') : tr('Não exigir login');
    if (isFlutterFlowProject) {
      final m = _ffRouteOf(page.name);
      final nav = _navFile;
      if (m == null || nav == null) return;
      final body = m[1]!;
      final String next;
      if (on) {
        final indent = body.substring(body.lastIndexOf('\n') + 1);
        next = '${body}requireAuth: true,\n$indent';
      } else {
        next = body.replaceFirst(RegExp(r'requireAuth:\s*true,\s*'), '');
      }
      final src = state.buffers[nav]!;
      final start = m.end - 'builder:'.length - body.length;
      _commit(label, {nav: src.replaceRange(start, start + body.length, next)});
      return;
    }
    final s = _pageScaffold;
    if (s == null) return;
    if (on) {
      if (authFile == null) return;
      _upgradeHelper(authHelperFile, supabaseAuthHelper, 'class AuthRequired');
      if (!apply(label, (c) => WidgetOps.wrap(c, s.id, 'AuthRequired'))) return;
      _ensureImportOf(authFile);
    } else {
      final w = wrapperOf(s, WrapperKind.authRequired);
      if (w != null) apply(label, (c) => WidgetOps.unwrap(c, w.id));
    }
  }

  /// Spacing of a Row/Column written FlutterFlow's way,
  /// `[...].divide(SizedBox(height: 24.0))`: the number, or null when there is
  /// no such divide (or it isn't a plain number).
  double? divideSpacing(String id) {
    final n = _node(id);
    final op = n == null ? null : _divideOp(n);
    if (op == null) return null;
    final axis = n!.type == 'Row' ? 'width' : 'height';
    final v = op.widget.props[axis]?.source;
    return v == null ? null : double.tryParse(v);
  }

  /// Uses FlutterFlow's `.divide(SizedBox(...))` for the spacing of [id]:
  /// when it already has one, or in a FlutterFlow project.
  bool usesDivideSpacing(String id) {
    final n = _node(id);
    if (n == null || (n.type != 'Row' && n.type != 'Column')) return false;
    if (n.props.containsKey('spacing')) return false;
    return _divideOp(n) != null || isFlutterFlowProject;
  }

  ListOp? _divideOp(LoomNode n) {
    if (n.type != 'Row' && n.type != 'Column') return null;
    final ops = n.slot('children')?.listOps ?? const <ListOp>[];
    final op = ops.where((o) => o.method == 'divide').firstOrNull;
    return op != null && op.widget.type == 'SizedBox' ? op : null;
  }

  /// Sets the `.divide(SizedBox(...))` spacing of [id]; null or 0 removes it.
  void setDivideSpacing(String id, num? value) {
    final file = state.currentFile;
    final n = _node(id);
    final slot = n?.slot('children');
    final list = slot?.listSpan;
    if (file == null || n == null || slot == null || list == null) return;
    final src = state.buffers[file.path]!;
    final axis = n.type == 'Row' ? 'width' : 'height';
    final op = _divideOp(n);
    final remove = value == null || value == 0;
    final sized = remove ? '' : 'SizedBox($axis: ${value.toDouble()})';
    String out;
    if (op != null) {
      final w = op.widget.span;
      final start = src.lastIndexOf('.divide(', w.offset);
      var end = w.end;
      while (end < src.length && (src[end] == ',' || src[end].trim().isEmpty)) {
        end++;
      }
      if (start < 0 || end >= src.length || src[end] != ')') return;
      out = remove
          ? src.replaceRange(start, end + 1, '')
          : src.replaceRange(w.offset, w.end, sized);
    } else {
      if (remove) return;
      out = src.replaceRange(list.end, list.end, '.divide($sized)');
    }
    if (out == src) return;
    _commit(
      tr('Espaçamento'),
      {file.path: _formatter.tryFormat(out) ?? out},
      selectId: id,
      coalesceKey: 'divide:$id',
    );
  }

  void setNodeCondition(String id, String condition) {
    final file = state.currentFile;
    final n = file?.findNode(id);
    final span = n?.conditionSpan;
    if (file == null || n == null || span == null) return;
    final src = state.buffers[file.path]!;
    final c = condition.trim().isEmpty ? 'true' : condition.trim();
    if (src.substring(span.offset, span.end) == c) return;
    final out = src.replaceRange(span.offset, span.end, c);
    _commit(tr('Condição'), {file.path: out}, selectId: id, coalesceKey: 'cond:$id');
  }

  /// FlutterFlow `animationsMap` of the current page/component.
  Map<String, AnimInfo> get currentAnimations {
    final file = state.current?.file;
    final src = file == null ? null : state.buffers[file];
    if (src == null) return const {};
    // Read once per version of the file (the panels ask on every click).
    if (!identical(src, _animationsOf)) {
      _animationsOf = src;
      _animations = readAnimations(src);
    }
    return _animations;
  }

  String? _animationsOf;
  Map<String, AnimInfo> _animations = const {};

  /// Changes one argument of an animation effect (`duration`, `delay`…).
  void setAnimationArg(String key, int effect, String arg, String value) {
    final file = state.current?.file;
    final src = file == null ? null : state.buffers[file];
    if (file == null || src == null) return;
    final out = anim.setAnimationArg(src, key, effect, arg, value);
    if (out != src) {
      _commit(
        trf('Animação {0}', [arg]),
        {file: out},
        selectId: state.selectedId,
        coalesceKey: 'anim:$key:$effect:$arg',
      );
    }
  }

  /// Turns repeating on or off for animation [key] (`loop` / `reverse`).
  void setAnimationRepeat(String key, {required bool loop, required bool reverse}) {
    final file = state.current?.file;
    final src = file == null ? null : state.buffers[file];
    if (file == null || src == null) return;
    final out = anim.setAnimationRepeat(src, key, loop: loop, reverse: reverse);
    if (out != src) {
      _commit(tr('Repetir animação'), {file: out}, selectId: state.selectedId, coalesceKey: null);
    }
  }

  /// lib/flutteryx_animations.dart for this project: with the widget
  /// animations when it uses flutter_animate (projects that come with their
  /// own animation classes keep them).
  String _animationsHelper(AppAnimations a) => a.helperSource(
    widgetAnimations:
        !isFlutterFlowProject && (state.pubspec?.dependencies.contains('flutter_animate') ?? false),
  );

  /// Adds an on-load animation ([kind]: fade, slide, scale) to widget [id]:
  /// an `animationsMap` entry in the page's State and
  /// `.animateOnPageLoad(...)` on the widget. Pages without state are
  /// converted to StatefulWidget first.
  Future<void> addAnimation(String id, String kind, {int delayMs = 0}) async {
    var cls = state.current;
    if (cls == null || _node(id) == null) return;
    // The package first, so the code never refers to a missing one.
    if (!isFlutterFlowProject &&
        !(state.pubspec?.dependencies.contains('flutter_animate') ?? false) &&
        !await _addPackage('flutter_animate')) {
      _message(tr('Não foi possível adicionar o pacote flutter_animate (veja Problemas › Saída).'));
      return;
    }
    cls = state.current;
    if (cls == null || _node(id) == null) return;
    if (!cls.isStateful) {
      convertCurrentToStateful();
      cls = state.current;
      if (cls == null || !cls.isStateful) return;
    }
    final stateClass = cls.stateClassName;
    final n = _node(id);
    if (stateClass == null || n == null) return;
    final src = state.buffers[cls.file]!;
    final key = anim.newAnimationKey(src, n.type);
    final ok = apply(tr('Animação'), (c) {
      final node = c.node(id);
      final edits = anim.addAnimationEdits(
        c.source,
        stateClass,
        node.span.end,
        key,
        anim.newEffectSource(kind, delayMs: delayMs),
        loop: anim.newAnimationRepeat(kind).$1,
        reverse: anim.newAnimationRepeat(kind).$2,
      );
      if (edits == null) throw EditException(tr('Página sem State'));
      return EditResult(c.finish(edits), selectId: id);
    });
    if (!ok) return;
    // Imports: the project's own animation classes, or Flutteryx's helper.
    final file = cls.file;
    var out = state.buffers[file]!;
    final files = <String, String>{};
    final ff = isFlutterFlowProject;
    if (ff) {
      out = ensureImport(out, '/flutter_flow/flutter_flow_animations.dart');
    } else {
      final helper = p.normalize(p.join(state.root!, animationsFile));
      // The helper gets the widget animations (flutter_animate is added below).
      final next = readAppAnimations().helperSource(widgetAnimations: true);
      if (state.buffers[helper] != next) files[helper] = next;
      out = ensureImport(out, relativeImport(from: file, to: helper));
    }
    out = ensureImport(out, 'package:flutter_animate/flutter_animate.dart');
    if (out != state.buffers[file] || files.isNotEmpty) {
      _commit('Import', {...files, file: out}, selectId: id, coalesceKey: null);
    }
  }

  /// The children of [id] that "Itens em sequência" animates: the widgets
  /// written one by one in its `children:` (not `for`/`if` elements).
  List<LoomNode> staggerChildren(String id) => [
    for (final c in _node(id)?.slot('children')?.children ?? const <LoomNode>[])
      if (c.kind == LoomNodeKind.widget || c.kind == LoomNodeKind.customWidget) c,
  ];

  /// "Itens em sequência": each child of the Row/Column/Wrap [id] surges from
  /// below a little after the one before (a staggered entrance).
  Future<void> addStaggeredAnimation(String id) async {
    final kids = [for (final c in staggerChildren(id)) c.id];
    for (var i = 0; i < kids.length; i++) {
      // (one that already has an animation keeps it, and its place in the order)
      if (_node(kids[i])?.animations.isNotEmpty ?? true) continue;
      await addAnimation(kids[i], 'fadeUp', delayMs: i * anim.staggerStepMs);
    }
    select(id);
  }

  /// Plays animation [key] of widget [id] when the page loads or, with
  /// [action], from the "Animar widget" action block (FlutterFlow's "On Action
  /// Trigger"). FlutterFlow pages also get the controllers it needs.
  void setAnimationTrigger(String id, String key, {required bool action}) {
    final cls = state.current;
    final node = _node(id);
    final src = cls == null ? null : state.buffers[cls.file];
    if (cls == null || node == null || src == null) return;
    var out = anim.setAnimationTrigger(src, node.span, key, action: action);
    final stateClass = cls.stateClassName;
    final ff = isFlutterFlowProject;
    if (action && ff && stateClass != null) {
      final setup = anim.ensureFlutterFlowActionAnimations(out, stateClass);
      if (setup != out) out = _formatter.tryFormat(setup) ?? setup;
    }
    final files = {if (out != src) cls.file: out};
    if (action && !ff) {
      // Projects made here: the helper learns `animateOnActionTrigger`.
      final helper = p.normalize(p.join(state.root!, animationsFile));
      final next = readAppAnimations().helperSource(widgetAnimations: true);
      if (state.buffers[helper] != null && state.buffers[helper] != next) files[helper] = next;
    }
    if (files.isNotEmpty) {
      _commit(tr('Quando tocar a animação'), files, selectId: id, coalesceKey: null);
    }
  }

  /// The animations of the current page played by an action ("Animar
  /// widget"): `animationsMap` key → the widget it animates.
  List<(String, LoomNode)> get actionAnimations => [
    for (final n in state.current?.root?.descendants ?? const <LoomNode>[])
      for (final a in n.animations)
        if (a.trigger == 'animateOnActionTrigger' && a.key != null) (a.key!, n),
  ];

  /// Removes animation [key] from widget [id] (and its `animationsMap` entry).
  void removeAnimation(String id, String key) {
    apply(tr('Remover animação'), (c) {
      final node = c.node(id);
      return EditResult(
        c.finish(anim.removeAnimationEdits(c.source, node.span, key)),
        selectId: id,
      );
    });
  }

  /// The page's query, when its whole build sits in one (the rows are read
  /// before the page shows, with the loading indicator meanwhile).
  PageQuery? get pageQuery {
    final root = state.current?.root;
    if (root == null || !isDataQuery(root)) return null;
    final future = (root.props['future'] ?? root.props['stream'])?.value.source;
    final src = state.buffers[state.current!.file];
    if (future == null || src == null) return null;
    // The builder is a slot (the page inside): read its code from the file.
    return pageQueryOf(future, root.span.of(src));
  }

  /// Sets, changes or ([q] null) removes the page's query.
  void setPageQuery(PageQuery? q) {
    final cls = state.current;
    final root = cls?.root;
    final file = cls?.file;
    if (cls == null || root == null || file == null) return;
    // Any query around the page (database or API) is replaced, not nested.
    final has = isDataQuery(root);
    final src = state.buffers[file]!;
    // The page itself: inside the query's builder (and its "load more"
    // listener), or the root.
    var page = has ? root.children.single : root;
    if (has && isLoadMore(page)) page = page.children.single;
    final pageCode = page.span.of(src);
    if (q == null) {
      if (!has) return;
      final ok = apply(
        tr('Remover consulta da página'),
        (c) => WidgetOps.replaceSource(c, root.id, pageCode),
      );
      if (ok) {
        _syncQueryFields(file, cls.name, null);
        _dropUnusedSupabaseImport(file);
      }
      return;
    }
    final ff = isFlutterFlowProject;
    final loading = loadingCodeFor(file);
    final code = pageQueryCode(
      q,
      pageCode,
      loading: loading,
      background: ff ? '$themeClass.of(context).primaryBackground' : null,
    );
    final ok = apply(
      tr('Consulta da página'),
      (c) => WidgetOps.replaceSource(c, _node(root.id)?.id ?? root.id, code),
    );
    if (!ok) return;
    _ensureQueryImport(file, q);
    _syncQueryFields(file, cls.name, q);
  }

  /// The page fields of query [q] (its realtime stream, its growing limit)
  /// in the State of [cls] — a StatelessWidget becomes stateful — and no
  /// field of a query that is gone.
  void _syncQueryFields(String file, String cls, PageQuery? q) {
    var src = state.buffers[file];
    if (src == null) return;
    final orig = src;
    final fields = q == null ? const <(String, String)>[] : queryFields(q);
    if (fields.isNotEmpty && !RegExp('extends\\s+State<$cls>').hasMatch(src)) {
      final conv = convertToStateful(src, cls);
      if (conv != null) src = _formatter.tryFormat(conv) ?? conv;
    }
    final head = RegExp('class\\s+\\w+\\s+extends\\s+State<$cls>\\s*\\{[ \\t]*\\r?\\n')
        .firstMatch(src);
    if (head != null) {
      final add = [
        for (final (name, decl) in fields)
          // Declared already (a type, the name, then `=` or `;`).
          if (!RegExp(
            '^[ \\t]*\\w[\\w<>?, ]*[ \\t]+$name[ \\t]*[=;]',
            multiLine: true,
          ).hasMatch(src))
            '  // ${name.endsWith('Stream') ? 'Realtime query' : 'Loads more rows'} of ${q!.ffClass ?? q.table}.\n  $decl\n',
      ].join();
      if (add.isNotEmpty) src = src.replaceRange(head.end, head.end, '$add\n');
    }
    src = dropUnusedQueryFields(src);
    if (src == orig) return;
    src = _formatter.tryFormat(src) ?? src;
    if (parseDartFile(file, src).hasErrors) return;
    _commit(tr('Campos da consulta'), {file: src}, coalesceKey: 'query-fields');
  }

  /// supabase_flutter (plain) / the FlutterFlow tables library in [file].
  void _ensureQueryImport(String file, PageQuery q) {
    final text = state.buffers[file]!;
    final sb = supabaseConfig;
    final out = q.ffClass != null && sb?.kind == SupabaseConfigKind.flutterFlow
        ? (p.equals(sb!.file, file)
              ? text
              : ensureImport(text, relativeImport(from: file, to: sb.file)))
        : ensureImport(text, 'package:supabase_flutter/supabase_flutter.dart');
    if (out != text) _commit('Import', {file: out}, coalesceKey: 'import');
  }

  /// The database query of widget [id] (FlutterFlow's widget "Backend
  /// Query"), or null.
  PageQuery? widgetQuery(String id) {
    final n = _node(id);
    final w = n == null ? null : widgetQueryWrapper(n);
    final future = w?.props['future']?.source ?? w?.props['stream']?.source;
    return future == null ? null : pageQueryOf(future, w!.source);
  }

  /// Sets, changes or ([q] null) removes the query of widget [id]: a
  /// `FutureBuilder` right around it, its rows named after the widget.
  void setWidgetQuery(String id, PageQuery? q) {
    final n = _node(id);
    final file = n?.file;
    final src = file == null ? null : state.buffers[file];
    if (n == null || file == null || src == null) return;
    final w = widgetQueryWrapper(n);
    final old = widgetQuery(id);
    var child = n.span.of(src);
    final name = widgetNameOf(n, src);
    if (q == null) {
      if (w == null) return;
      // The name lived in the rows' names: keep it in a comment.
      final args = n.argListSpan;
      if (name != null && args != null && writtenWidgetName(n, src) == null) {
        final at = args.offset - n.span.offset;
        child = child.replaceRange(at, at + 1, '(\n// name: $name\n');
      }
      final ok = apply(tr('Remover consulta'), (c) => WidgetOps.replaceSource(c, w.id, child));
      if (ok) {
        final owner = state.current?.name;
        if (owner != null) _syncQueryFields(file, owner, null);
        _dropUnusedSupabaseImport(file);
        _reselectVisible(w.id);
      }
      return;
    }
    // Rows named like FlutterFlow (`containerOrdensRowList`), unique.
    var (rows, row) = queryVarNames(name ?? defaultWidgetPrefix(n), q);
    if (old != null && old.ffClass == q.ffClass && old.table == q.table) {
      rows = old.rowsVar;
      row = old.rowVar ?? row;
    } else {
      final outside = w == null ? src : src.replaceRange(w.span.offset, w.span.end, '');
      var i = 1;
      final base = (rows, row);
      while (RegExp('\\b$rows\\b').hasMatch(outside)) {
        i++;
        rows = '${base.$1}$i';
        row = '${base.$2}$i';
      }
    }
    final code = widgetQueryCode(
      q.withNames(rows, q.single ? row : null),
      child,
      loading: loadingCodeFor(file),
    );
    final target = w ?? n;
    final ok = apply(
      tr('Consulta ao banco'),
      (c) => WidgetOps.replaceSource(c, target.id, code),
      file: file,
    );
    if (!ok) return;
    _ensureQueryImport(file, q);
    final owner = state.current?.name;
    if (owner != null) {
      _syncQueryFields(file, owner, q.withNames(rows, q.single ? row : null));
    }
    _reselectVisible(target.id);
  }

  /// The supabase_flutter import a query added, once nothing in [file]
  /// reads Supabase any more (an unused import is an analyzer warning).
  void _dropUnusedSupabaseImport(String file) {
    final text = state.buffers[file];
    if (text == null) return;
    var out = text;
    // Each import a query brings, with what in the file still needs it.
    const imports = {
      r'package:supabase_flutter/supabase_flutter\.dart':
          r'\b(Supabase|Postgrest\w*|Auth\w*|User|Session|Realtime\w*|FileOptions|'
          r'Bucket|CountOption|FetchOptions|OAuthProvider|SupabaseClient)\b',
      r'[\w./]*app_loading_indicator\.dart': r'\bAppLoadingIndicator\b',
      r'[\w./]*api_calls\.dart': r'\b(\w+Call|ApiCallResponse)\b',
    };
    for (final MapEntry(key: uri, value: uses) in imports.entries) {
      final imp = RegExp(
        '^import\\s+[\'"]$uri[\'"]\\s*;[ \\t]*\\r?\\n',
        multiLine: true,
      ).firstMatch(out);
      if (imp == null) continue;
      final rest = out.replaceRange(imp.start, imp.end, '');
      if (!RegExp(uses).hasMatch(rest)) out = rest;
    }
    if (out != text) _commit('Import', {file: out}, coalesceKey: 'import');
  }

  /// The API query of the page ([id] null) or of widget [id], or null.
  ApiQuery? apiQueryAt(String? id) {
    final w = _queryWrapperAt(id);
    return w == null ? null : apiQueryOf(w);
  }

  /// The query `FutureBuilder` of the page ([id] null) or of widget [id].
  LoomNode? _queryWrapperAt(String? id) {
    if (id == null) {
      final root = state.current?.root;
      return root != null && isDataQuery(root) ? root : null;
    }
    final n = _node(id);
    return n == null ? null : widgetQueryWrapper(n);
  }

  /// Sets, changes or ([q] null) removes the API query of the page ([id]
  /// null) or of widget [id]. Its response is named like FlutterFlow
  /// (`clienteOsClienteResponse`) when [q] has no name yet.
  void setApiQuery(String? id, ApiQuery? q) {
    final cls = state.current;
    final file = cls?.file;
    final src = file == null ? null : state.buffers[file];
    final root = cls?.root;
    if (cls == null || file == null || src == null || root == null) return;
    final w = _queryWrapperAt(id);
    // The page itself or the widget: inside the query, else the node.
    final inner = w != null ? w.children.single : (id == null ? root : _node(id));
    if (inner == null) return;
    final childSrc = inner.span.of(src);
    if (q == null) {
      if (w == null) return;
      final ok = apply(tr('Remover consulta'), (c) => WidgetOps.replaceSource(c, w.id, childSrc));
      if (ok) {
        _dropUnusedSupabaseImport(file);
        if (id != null) _reselectVisible(w.id);
      }
      return;
    }
    var name = q.responseVar;
    if (name.isEmpty) {
      final prefix = id == null
          ? _lowerFirst(cls.name.replaceFirst(RegExp(r'Widget$'), ''))
          : (widgetName(id) ?? defaultWidgetPrefix(inner));
      final base = apiResponseName(prefix, q.call);
      final outside = w == null ? src : src.replaceRange(w.span.offset, w.span.end, '');
      name = base;
      for (var i = 2; RegExp('\\b$name\\b').hasMatch(outside); i++) {
        name = '$base$i';
      }
    }
    final loading = loadingCodeFor(file);
    final whileLoading = id == null
        ? 'Scaffold(${isFlutterFlowProject ? 'backgroundColor: $themeClass.of(context).primaryBackground, ' : ''}'
              'body: ${centered(loading)})'
        : centered(loading);
    final code = apiQueryCode(q.copyWith(responseVar: name), childSrc, whileLoading: whileLoading);
    final target = w ?? inner;
    final ok = apply(
      tr('Chamada de API'),
      (c) => WidgetOps.replaceSource(c, target.id, code),
      file: file,
    );
    if (!ok) return;
    // The API calls file, unless the page already imports it.
    final api = apiCallsPath;
    final text = state.buffers[file]!;
    if (api != null && !text.contains('api_calls.dart') && !p.equals(api, file)) {
      final out = ensureImport(text, relativeImport(from: file, to: api));
      if (out != text) _commit('Import', {file: out}, coalesceKey: 'import');
    }
    if (id != null) _reselectVisible(target.id);
  }

  static String _lowerFirst(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

  void _reselectVisible(String id) {
    final t = _node(id);
    if (t != null) select(visibleNode(t).id);
  }

  /// The custom name of widget [id] (`colunaPrincipal`), or null.
  String? widgetName(String id) {
    final n = _node(id);
    final src = n == null ? null : state.buffers[n.file];
    return n == null || src == null ? null : widgetNameOf(n, src);
  }

  /// Names widget [id] (empty removes the name). A text field's state and
  /// a query's rows take the name too, as FlutterFlow writes them.
  void setWidgetName(String id, String name) {
    name = name.trim();
    final n = _node(id);
    final file = n?.file;
    final src = file == null ? null : state.buffers[file];
    if (n == null || file == null || src == null) return;
    if (name.isNotEmpty && !isWidgetName(name)) {
      _message(tr('Use só letras, números e _ no nome (sem espaços nem acentos).'));
      return;
    }
    if (name == (widgetName(id) ?? '')) return;
    final renames = <String, String>{};
    if (name.isNotEmpty) {
      final controller = stateFieldName(n.props['controller']?.source);
      if (n.type == 'TextField' || n.type == 'TextFormField') {
        renames.addAll(
          textFieldRenames(
            name,
            controller: controller,
            focusNode: stateFieldName(n.props['focusNode']?.source),
          ),
        );
      } else if (controller != null && controller.endsWith('ValueController')) {
        // A FlutterFlow dropdown: `categoriaValueController` + `categoriaValue`.
        final old = controller.substring(0, controller.length - 'Controller'.length);
        renames[controller] = '${name}ValueController';
        renames[old] = '${name}Value';
      }
      final q = widgetQuery(id);
      if (q != null) {
        final (rows, row) = queryVarNames(name, q);
        renames[q.rowsVar] = rows;
        if (q.rowVar != null) renames[q.rowVar!] = row;
      }
    }
    // A new name already used on the page would clash: keep the code names.
    renames.removeWhere((from, to) => from == to || RegExp('\\b$to\\b').hasMatch(src));
    final model = modelPathOf(file);
    final modelSrc = state.buffers[model];
    final ok = apply(tr('Nome do widget'), (c) {
      final node = c.node(id);
      return EditResult(
        c.finish([
          ...widgetNameEdits(node, c.source, name.isEmpty ? null : name),
          for (final e in renames.entries) ...identifierEdits(c.source, e.key, e.value),
        ]),
        selectId: id,
      );
    }, file: file);
    if (!ok || renames.isEmpty || modelSrc == null || modelSrc == deletedFile) return;
    var out = modelSrc;
    for (final e in renames.entries) {
      out = applyEdits(out, identifierEdits(out, e.key, e.value)).$1;
    }
    if (out != modelSrc) _commit(tr('Nome do widget'), {model: out}, coalesceKey: 'import');
  }

  /// "Ao carregar a página" of the current page (null without a page).
  PageLoad? get pageLoad {
    final cls = state.current;
    final src = cls == null ? null : state.buffers[cls.file];
    if (src == null) return null;
    // Parsed once per version of the file (the tree asks on every click).
    if (!identical(src, _pageLoadOf.$1) || _pageLoadOf.$2 != cls!.name) {
      _pageLoadOf = (src, cls!.name);
      _pageLoad = PageLoad.parse(src, cls.name);
    }
    return _pageLoad;
  }

  (String?, String) _pageLoadOf = (null, '');
  PageLoad? _pageLoad;

  void setPageLoadFlow(ActionFlow flow) {
    final cls = state.current;
    final pl = pageLoad;
    if (cls == null || pl == null || !pl.isStateful) return;
    final closure = buildFlowClosure(
      ActionFlow(flow.nodes, isAsync: true, params: const ['_']),
      isConstPage: isConstPage,
    );
    var out = pl.set(closure);
    out = _formatter.tryFormat(out) ?? out;
    _commit(tr('Ao carregar a página'), {cls.file: _wireAppState(cls.file, out)});
    _afterFlow(flow);
  }

  void removePageLoad() {
    final cls = state.current;
    final pl = pageLoad;
    if (cls == null || pl == null) return;
    final out = pl.remove();
    _commit(tr('Remover ação ao carregar'), {cls.file: _formatter.tryFormat(out) ?? out});
  }

  /// Flutteryx AppState: a file that reads `AppState()` watches it in build
  /// (redraws on update) and imports it.
  String _wireAppState(String path, String out) {
    // The theme mode read in a condition ("Tema segue o sistema").
    final modeFile = _projectFile(appThemeModeFile);
    if (modeFile != null && !p.equals(modeFile, path) && out.contains('AppThemeMode.')) {
      out = ensureImport(out, relativeImport(from: path, to: modeFile));
    }
    final asPath = appStateClass == 'AppState' ? appStatePath : null;
    if (asPath == null || p.equals(asPath, path) || !RegExp(r'\bAppState\(\)').hasMatch(out)) {
      return out;
    }
    return ensureImport(ensureAppStateWatch(out), relativeImport(from: path, to: asPath));
  }

  void setShortcutFlow(KeyCombo combo, ActionFlow flow) {
    final cls = state.current;
    if (cls == null) return;
    final ok = apply(
      'Atalho ${combo.label}',
      (c) => ShortcutOps.setShortcut(
        c,
        cls.name,
        combo,
        buildFlowClosure(flow, isConstPage: isConstPage),
      ),
    );
    if (ok) _afterFlow(flow);
  }

  void removeAction(String id, ActionTrigger trigger) =>
      apply(tr('Remover ação'), (c) => ActionOps.removeAction(c, id, trigger));

  void setShortcut(KeyCombo combo, List<ActionStep> steps) {
    final cls = state.current;
    if (cls == null) return;
    final ok = apply(
      'Atalho ${combo.label}',
      (c) => ShortcutOps.setShortcut(
        c,
        cls.name,
        combo,
        buildClosure(steps, isConstPage: isConstPage),
      ),
    );
    if (ok) _afterSteps(steps);
  }

  void removeShortcut(KeyCombo combo) {
    final cls = state.current;
    if (cls == null) return;
    apply(tr('Remover atalho'), (c) => ShortcutOps.removeShortcut(c, cls.name, combo));
  }

  /// Imports for navigated pages and url_launcher.
  /// After saving a flow: imports for its steps and, for periodic actions,
  /// the timer field FlutterFlow keeps in the page/component model.
  void _afterFlow(ActionFlow flow) {
    _afterSteps(flowSteps(flow.nodes));
    final timers = flowPeriodics(flow.nodes).toList();
    final cls = state.current;
    if (timers.isEmpty || cls == null) return;
    final changes = <String, String>{};
    final page = state.buffers[cls.file]!;
    if (timers.any((t) => !t.flutterFlow)) {
      changes[cls.file] = ensureImport(page, 'dart:async');
    }
    if (timers.any((t) => t.flutterFlow)) {
      changes[cls.file] = ensureImport(
        changes[cls.file] ?? page,
        '/flutter_flow/instant_timer.dart',
      );
      final base = p.basename(cls.file).replaceFirst(RegExp(r'_widget\.dart$'), '');
      final model = p.join(p.dirname(cls.file), '${base}_model.dart');
      var src = state.buffers[model];
      if (src != null) {
        for (final t in timers.where((t) => t.flutterFlow)) {
          final m = RegExp(r'^_model\.(\w+)$').firstMatch(t.target.trim());
          if (m != null) src = ensureTimerField(src!, m.group(1)!);
        }
        if (src != state.buffers[model]) changes[model] = src!;
      }
    }
    changes.removeWhere((k, v) => state.buffers[k] == v);
    if (changes.isNotEmpty) {
      _commit(tr('Ação periódica'), changes, selectId: state.selectedId, coalesceKey: 'import');
    }
  }

  /// `x_widget.dart` → `x_model.dart` next to it.
  String modelPathOf(String file) => p.join(
    p.dirname(file),
    '${p.basename(file).replaceFirst(RegExp(r'_widget\.dart$'), '')}_model.dart',
  );

  void _afterSteps(List<ActionStep> steps) {
    final s = state;
    final file = s.current?.file;
    if (file == null) return;
    var src = s.buffers[file]!;
    final orig = src;
    // Helper files an action needs in the app.
    final files0 = <String, String>{};
    for (final st in steps) {
      // The page navigated to / the component shown in a bottom sheet.
      if ((st.kind == StepKind.navigate || st.kind == StepKind.bottomSheet) && st.page != null) {
        final target = s.classes[st.page!];
        if (target != null && !p.equals(target.file, file)) {
          src = ensureImport(src, relativeImport(from: file, to: target.file));
        }
      }
      if (st.kind == StepKind.supabase) {
        // FlutterFlow tables come from lib/backend/supabase/supabase.dart;
        // plain calls need supabase_flutter.
        final ff = supabaseConfig;
        if (st.page != null && ff?.kind == SupabaseConfigKind.flutterFlow) {
          if (!p.equals(ff!.file, file)) {
            src = ensureImport(src, relativeImport(from: file, to: ff.file));
          }
        } else {
          src = ensureImport(src, 'package:supabase_flutter/supabase_flutter.dart');
        }
      }
      // requestPermission lives in the permissions file.
      final pf = _permissionsRel == null ? null : _projectFile(_permissionsRel!);
      if (st.kind == StepKind.permission && pf != null && !p.equals(pf, file)) {
        src = ensureImport(src, relativeImport(from: file, to: pf));
      }
      // AppStorage (uploads) is written the first time its block is used.
      if (st.kind == StepKind.uploadFile && state.root != null) {
        final storage = p.normalize(p.join(state.root!, appStorageFile));
        if (_projectFile(appStorageFile) == null) files0[storage] = appStorageSource.trimLeft();
        src = ensureImport(src, relativeImport(from: file, to: storage));
      }
      // LocalDb lives in lib/local_db/local_db.dart (Banco de dados › Local).
      final lf = _projectFile(localDbFile);
      if (st.kind == StepKind.localDb && lf != null && !p.equals(lf, file)) {
        src = ensureImport(src, relativeImport(from: file, to: lf));
      }
      // AppBiometrics / AppLocation are written the first time their block
      // is used.
      if (st.kind == StepKind.biometrics && state.root != null) {
        final helper = p.normalize(p.join(state.root!, appBiometricsFile));
        if (_projectFile(appBiometricsFile) == null) {
          files0[helper] = appBiometricsSource.trimLeft();
        }
        src = ensureImport(src, relativeImport(from: file, to: helper));
      }
      if (st.kind == StepKind.location && state.root != null) {
        final helper = p.normalize(p.join(state.root!, appLocationFile));
        if (_projectFile(appLocationFile) == null) {
          files0[helper] = appLocationSource(flutterFlow: isFlutterFlowProject).trimLeft();
        }
        src = ensureImport(src, relativeImport(from: file, to: helper));
      }
      // AppSound / AppVibration are written the first time their block is
      // used.
      for (final (kind, rel, source) in [
        (StepKind.sound, appSoundFile, appSoundSource),
        (StepKind.haptic, appVibrationFile, appVibrationSource),
      ]) {
        if (st.kind != kind || state.root == null) continue;
        if (kind == StepKind.haptic && st.extra != motorHaptic) continue;
        final helper = p.normalize(p.join(state.root!, rel));
        if (_projectFile(rel) == null) files0[helper] = source.trimLeft();
        src = ensureImport(src, relativeImport(from: file, to: helper));
      }
      // AppDownload is written the first time its block is used.
      if (st.kind == StepKind.downloadFile && state.root != null) {
        final helper = p.normalize(p.join(state.root!, appDownloadFile));
        if (_projectFile(appDownloadFile) == null) files0[helper] = appDownloadSource.trimLeft();
        src = ensureImport(src, relativeImport(from: file, to: helper));
      }
      // PushNotifications lives in lib/notifications/push_notifications.dart.
      final nf = _projectFile(pushFile);
      if (st.kind == StepKind.push && nf != null && !p.equals(nf, file)) {
        src = ensureImport(src, relativeImport(from: file, to: nf));
      }
      // StripePayments lives in lib/payments/stripe_payments.dart.
      final sf = _projectFile(stripeFile);
      if (st.kind == StepKind.stripe && sf != null && !p.equals(sf, file)) {
        src = ensureImport(src, relativeImport(from: file, to: sf));
      }
      // AppLanguage lives in lib/l10n/app_translations.dart.
      final tf = translationsPath;
      if (st.kind == StepKind.language && !isFlutterFlowProject && tf != null) {
        src = ensureImport(src, relativeImport(from: file, to: tf));
      }
      // `XCall.call(...)` lives in the project's API calls file.
      final api = apiCallsPath;
      if (st.kind == StepKind.apiCall && api != null && !p.equals(api, file)) {
        src = ensureImport(src, relativeImport(from: file, to: api));
      }
    }
    final files = <String, String>{...files0};
    // Action outputs become fields: of the model (`_model.name = await …`) in
    // FlutterFlow pages, of the page's State (`name = await …`) otherwise.
    final outputs = outputSteps(steps).toList();
    if (outputs.isNotEmpty) {
      final returns = {for (final a in customActions()) a.name: a.returnType};
      final model = modelPathOf(file);
      final hasModel = s.buffers[model] != null && s.buffers[model] != deletedFile;
      var m = hasModel ? s.buffers[model]! : '';
      for (final o in outputs) {
        final name = outputFieldOf(o.value)!;
        final type = outputType(o, actionReturns: returns);
        if (o.value.trim().startsWith('_model.')) {
          if (hasModel) m = ensureOutputField(m, name, type, outputSource(o));
        } else if (s.current != null) {
          // The field lives in the State: a StatelessWidget becomes stateful.
          final cls = s.current!.name;
          if (!RegExp('extends\\s+State<$cls>').hasMatch(src)) {
            final conv = convertToStateful(src, cls);
            if (conv != null) src = _formatter.tryFormat(conv) ?? conv;
          }
          src = ensureOutputField(src, name, type, outputSource(o), stateOf: cls);
        }
      }
      if (hasModel && m != s.buffers[model]) files[model] = m;
    }
    // An output renamed or turned off leaves its old field unused: it goes.
    {
      final model = modelPathOf(file);
      final m = files[model] ?? s.buffers[model];
      if (m != null && m != deletedFile) {
        final out = dropUnusedOutputFields(m, (n) => RegExp('\\b$n\\b').hasMatch(src));
        if (out != m) files[model] = out;
      }
      final cls = s.current?.name;
      if (cls != null) {
        src = dropUnusedOutputFields(
          src,
          (n) => RegExp('\\b$n\\b').allMatches(src).length > 1,
          stateOf: cls,
        );
      }
    }
    // AppThemeMode.set(...) of a Flutteryx app.
    final themeHelper = _projectFile(appThemeModeFile);
    if (themeHelper != null && src.contains('AppThemeMode.') && !p.equals(themeHelper, file)) {
      src = ensureImport(src, relativeImport(from: file, to: themeHelper));
    }
    // authManager / currentUserUid come from the auth file.
    final auth = authFile;
    if (auth != null && usesAuth(src) && !p.equals(auth, file)) {
      src = ensureImport(
        src,
        isFlutterFlowProject
            ? '/auth/supabase_auth/auth_util.dart'
            : relativeImport(from: file, to: auth),
      );
    }
    // `.firstOrNull`/`.elementAtOrNull(…)` of a list output live in dart:collection.
    if (!isFlutterFlowProject &&
        RegExp(r'\.(firstOrNull|lastOrNull|elementAtOrNull)\b').hasMatch(src) &&
        !src.contains('package:collection/') &&
        !src.contains('dart:collection')) {
      src = ensureImport(src, 'dart:collection');
    }
    // Bottom sheets with the app animation need lib/flutteryx_animations.dart.
    final animated = steps.any(
      (x) =>
          x.kind == StepKind.bottomSheet &&
          (x.options.isEmpty || x.options['sheetAnimationStyle'] == 'loomSheetAnimation'),
    );
    if (animated && s.root != null) {
      final helper = p.normalize(p.join(s.root!, animationsFile));
      if (!s.buffers.containsKey(helper) || s.buffers[helper] == deletedFile) {
        files[helper] = _animationsHelper(const AppAnimations());
      }
      src = ensureImport(src, relativeImport(from: file, to: helper));
    }
    if (src != orig || files.isNotEmpty) {
      _commit(
        'Import',
        {...files, file: src},
        selectId: s.selectedId,
        coalesceKey: files.isEmpty ? 'import' : null,
      );
    }
    if (steps.any((x) => x.kind == StepKind.drawer)) ensureScaffoldKey();
    for (final x in steps.where((x) => x.kind == StepKind.scroll && x.field.isNotEmpty)) {
      ensureScrollController(x.field);
    }
    if (steps.any((x) => x.kind == StepKind.pickImage) &&
        !(s.pubspec?.dependencies.contains('image_picker') ?? false)) {
      _addPackage('image_picker');
    }
    for (final (kind, pkg) in [(StepKind.sound, 'audioplayers'), (StepKind.haptic, 'vibration')]) {
      if (steps.any((x) => x.kind == kind && (kind != StepKind.haptic || x.extra == motorHaptic)) &&
          !(s.pubspec?.dependencies.contains(pkg) ?? false)) {
        _addPackage(pkg);
      }
    }
    if (steps.any((x) => x.kind == StepKind.share) &&
        !(s.pubspec?.dependencies.contains('share_plus') ?? false)) {
      _addPackage('share_plus');
    }
    // One after the other: both write the manifest and Info.plist.
    final bio = steps.any((x) => x.kind == StepKind.biometrics);
    final loc = steps.any((x) => x.kind == StepKind.location);
    if (bio || loc) {
      _deviceSetup = _deviceSetup
          .then((_) async {
            if (bio) await _enableBiometrics();
            if (loc) await _enableLocation();
          })
          .catchError((_) {});
    }
    if (steps.any((x) => x.kind == StepKind.openUrl || x.kind == StepKind.contact) &&
        !(s.pubspec?.dependencies.contains('url_launcher') ?? false)) {
      _addPackage('url_launcher');
    }
  }

  /// Device setups (packages, permissions) run in order.
  Future<void> _deviceSetup = Future.value();

  /// What "Confirmar com biometria" needs: local_auth, the Android
  /// permission and FragmentActivity, the iOS Face ID message.
  Future<void> _enableBiometrics() async {
    if (!(state.pubspec?.dependencies.contains('local_auth') ?? false)) {
      await _addPackage('local_auth');
    }
    await _turnOnPermission(
      AppPermission.biometrics,
      tr('Usamos o Face ID para confirmar que é você.'),
    );
    final root = state.root;
    final activity = root == null ? null : findMainActivity(root);
    if (root != null && activity != null) {
      final path = p.join(root, activity);
      final src = _readOr(path);
      final out = withFragmentActivity(src);
      if (out != src) {
        await writeProjectFile(path, out, quiet: true);
        _console.info(
          tr(
            'MainActivity agora estende FlutterFragmentActivity (a biometria pede isso no Android).',
          ),
        );
      }
    }
  }

  /// What "Pegar a localização" needs: geolocator, the Android permissions
  /// and the iOS message (geolocator asks for the permission itself).
  Future<void> _enableLocation() async {
    if (!(state.pubspec?.dependencies.contains('geolocator') ?? false)) {
      await _addPackage('geolocator');
    }
    await _turnOnPermission(
      AppPermission.location,
      tr('Usamos sua localização para mostrar o que está perto de você.'),
      inCode: false,
    );
  }

  /// [perm] on in the manifest and Info.plist, keeping a message the user
  /// already wrote ([message] only when there is none).
  Future<void> _turnOnPermission(AppPermission perm, String message, {bool inCode = true}) {
    final has = permissionMessage(perm).trim().isNotEmpty;
    return setPermission(perm, true, message: has ? null : message, inCode: inCode);
  }

  /// `flutter pub add [name]`; true when the package is in the project.
  Future<bool> _addPackage(String name) async {
    final sdk = await _projectSdk();
    final root = state.root;
    if (sdk == null || root == null) {
      _console.warn(trf('Adicione "{0}" ao pubspec.yaml (Flutter SDK não encontrado).', [name]));
      return false;
    }
    final code = await FlutterCli(sdk, root).run(['pub', 'add', name], _console.add);
    if (code != 0) return false;
    _console.success(trf('{0} adicionado ao pubspec.yaml (flutter pub add).', [name]));
    state = state.copyWith(pubspec: PubspecInfo.read(root));
    // Problems found before the package was there are stale now.
    unawaited(analyzeProject());
    return true;
  }

  // Languages ------------------------------------------------------------------

  /// The file with the app's languages and texts (FlutterFlow's
  /// internationalization.dart or Flutteryx's app_translations.dart).
  String? get translationsPath =>
      _projectFile(isFlutterFlowProject ? ffTranslationsFile : appTranslationsFile);

  Translations? get translations {
    final f = translationsPath;
    return f == null ? null : parseTranslations(state.buffers[f]!);
  }

  /// The language the canvas shows texts in ('' = the primary one).
  String previewLanguage = '';
  String? _translationsSeen;

  /// Feeds the preview the current texts (after any change to them).
  void _refreshPreviewTranslations() {
    final f = translationsPath;
    final src = f == null ? null : state.buffers[f];
    if (src == _translationsSeen) return;
    _translationsSeen = src;
    final t = src == null ? null : parseTranslations(src);
    PreviewTranslations.texts = t?.map ?? const {};
    PreviewTranslations.languages = t?.languages ?? const [];
    if (t == null || !t.languages.contains(previewLanguage)) previewLanguage = '';
    PreviewTranslations.language = previewLanguage;
  }

  /// The locale the canvas widgets use (calendar, date and time pickers,
  /// "OK"/"Cancelar"…): the language picked for the preview, else the app's
  /// primary one; null when the app has no languages (the editor's own then).
  Locale? get previewLocale {
    final code = previewLanguage.isNotEmpty
        ? previewLanguage
        : PreviewTranslations.languages.firstOrNull;
    if (code == null || code.isEmpty) return null;
    final parts = code.split(RegExp('[-_]'));
    return Locale(parts.first, parts.length > 1 ? parts[1] : null);
  }

  /// A Flutteryx app wired for languages before Flutter's own widget texts
  /// were: main.dart gets them, so its calendar follows the language too.
  Map<String, String> _globalDelegatesInMain() {
    final main = _mainPath;
    if (isFlutterFlowProject || main == null) return const {};
    final up = addGlobalDelegates(state.buffers[main]!);
    if (up == null) return const {};
    unawaited(_ensureFlutterLocalizations());
    final out = ensureImport(up, flutterLocalizationsImport);
    return {main: _formatter.tryFormat(out) ?? out};
  }

  /// `flutter_localizations` (part of the Flutter SDK) in pubspec.yaml.
  Future<void> _ensureFlutterLocalizations() => pubspecWrites = pubspecWrites.then(
    (_) =>
        _rewritePubspec((t) => setSdkDep(t, 'flutter_localizations'), 'flutter_localizations: sdk'),
  );

  /// pubspec.yaml changes still being written (tests wait on it).
  @visibleForTesting
  Future<void> pubspecWrites = Future.value();

  /// The editor's language button: the canvas shows texts in [language].
  void setPreviewLanguage(String language) {
    previewLanguage = language;
    PreviewTranslations.language = language;
    state = state.copyWith(revision: state.revision + 1);
  }

  void _writeTranslations(Translations t, String label, {Map<String, String> more = const {}}) {
    final f = translationsPath;
    if (f == null) return;
    final out = writeTranslations(state.buffers[f]!, t);
    _commit(label, {f: out, ..._globalDelegatesInMain(), ...more}, coalesceKey: 'translations');
    _refreshPreviewTranslations();
  }

  /// Flutteryx apps: turns languages on ([languages], the first primary):
  /// writes lib/l10n/app_translations.dart and wires main.dart.
  String? enableLanguages(List<String> languages) {
    final root = state.root;
    final main = _mainPath;
    if (root == null || main == null || isFlutterFlowProject) return tr('Projeto sem main.dart.');
    if (translationsPath != null) return null;
    final file = p.normalize(p.join(root, appTranslationsFile));
    final wired = wireLanguagesInMain(state.buffers[main]!);
    if (wired == null) return tr('Não encontrei o MaterialApp no main.dart.');
    final withImport = ensureImport(
      ensureImport(wired, flutterLocalizationsImport),
      relativeImport(from: main, to: file),
    );
    unawaited(_ensureFlutterLocalizations());
    _commit(tr('Ativar idiomas'), {
      file: appTranslationsSource(languages),
      main: _formatter.tryFormat(withImport) ?? withImport,
    });
    _refreshPreviewTranslations();
    return null;
  }

  void addLanguage(String code) {
    final t = translations;
    if (t == null || t.languages.contains(code)) return;
    t.languages.add(code);
    _writeTranslations(t, trf('Adicionar idioma {0}', [code]), more: _ffLocales(t.languages));
  }

  void removeLanguage(String code) {
    final t = translations;
    if (t == null || t.languages.length < 2 || !t.languages.remove(code)) return;
    for (final g in t.groups) {
      for (final x in g.texts) {
        x.values.remove(code);
      }
    }
    _writeTranslations(t, trf('Remover idioma {0}', [code]), more: _ffLocales(t.languages));
  }

  /// [code] becomes the first language (the app's default).
  void setPrimaryLanguage(String code) {
    final t = translations;
    if (t == null || !t.languages.remove(code)) return;
    t.languages.insert(0, code);
    _writeTranslations(t, tr('Idioma principal'), more: _ffLocales(t.languages));
  }

  /// FlutterFlow lists the languages in main.dart's supportedLocales too.
  Map<String, String> _ffLocales(List<String> languages) {
    final main = _mainPath;
    if (!isFlutterFlowProject || main == null) return const {};
    final src = state.buffers[main]!;
    final out = ffSetSupportedLocales(src, languages);
    return out == src ? const {} : {main: out};
  }

  void setTranslation(String key, String language, String text) {
    final t = translations;
    final x = t?.text(key);
    if (t == null || x == null || x.values[language] == text) return;
    x.values[language] = text;
    _writeTranslations(t, tr('Tradução'));
  }

  /// Fills texts of [language] ('' = every language) with [result]
  /// (key → text), e.g. from the AI.
  void applyTranslations(String language, Map<String, String> result) {
    final t = translations;
    if (t == null) return;
    for (final e in result.entries) {
      t.text(e.key)?.values[language] = e.value;
    }
    _writeTranslations(t, trf('Traduzir para {0}', [language]));
  }

  /// Turns the fixed texts (`Text('Olá')`) of [className] into translated
  /// ones (`getText('k1' /* Olá */)`), each one added in the primary
  /// language. Returns how many.
  int makeTextsTranslatable(String className) {
    final t = translations;
    final cls = state.classes[className];
    if (t == null || cls == null) return 0;
    final root = cls.root;
    if (root == null) return 0;
    final ff = isFlutterFlowProject;
    final taken = {...t.map.keys};
    final group = t.group(className);
    final edits = <SourceEdit>[];
    for (final n in [root, ...root.descendants]) {
      if (n.type != 'Text') continue;
      final prop = n.props['#0'];
      final v = prop?.value;
      if (prop == null || v is! ExprLiteral || v.value is! String) continue;
      final text = v.value as String;
      if (text.trim().isEmpty) continue;
      final key = newTextKey(taken);
      taken.add(key);
      group.texts.add(TranslatedText(key, {t.languages.first: text}));
      edits.add(
        SourceEdit(
          prop.valueSpan.offset,
          prop.valueSpan.length,
          translatedTextCode(key, text, ff: ff),
        ),
      );
    }
    if (edits.isEmpty) return 0;
    final f = translationsPath!;
    final ok = apply(
      tr('Tornar textos traduzíveis'),
      (c) => EditResult(c.finish(edits)),
      file: cls.file,
    );
    if (!ok) return 0;
    var page = state.buffers[cls.file]!;
    if (!ff) page = ensureImport(page, relativeImport(from: cls.file, to: f));
    _commit(tr('Tornar textos traduzíveis'), {
      f: writeTranslations(state.buffers[f]!, t),
      cls.file: page,
    }, coalesceKey: 'translations');
    _refreshPreviewTranslations();
    return edits.length;
  }

  /// The texts of [className] still written as fixed text.
  int fixedTextsOf(String className) {
    final root = state.classes[className]?.root;
    if (root == null) return 0;
    return [root, ...root.descendants].where((n) {
      final v = n.type == 'Text' ? n.props['#0']?.value : null;
      return v is ExprLiteral && v.value is String && (v.value as String).trim().isNotEmpty;
    }).length;
  }

  // Permissions ----------------------------------------------------------------

  String? get _permissionsRel => isFlutterFlowProject ? ffPermissionsFile : appPermissionsFile;

  String? get _manifestPath {
    final r = state.root;
    if (r == null) return null;
    final f = p.join(r, 'android', 'app', 'src', 'main', 'AndroidManifest.xml');
    return File(f).existsSync() ? f : null;
  }

  String? get _plistPath {
    final r = state.root;
    if (r == null) return null;
    final f = p.join(r, 'ios', 'Runner', 'Info.plist');
    return File(f).existsSync() ? f : null;
  }

  String _readOr(String? path) {
    if (path == null) return '';
    final b = state.buffers[path];
    if (b != null && b != deletedFile) return b;
    final f = File(path);
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  /// Configurações do app › Permissões: the ones turned on.
  Set<AppPermission> get permissions {
    final rel = _permissionsRel;
    final util = rel == null ? '' : _readOr(_projectFile(rel));
    return enabledPermissions(util, _readOr(_manifestPath));
  }

  /// The message iOS shows when asking for [perm].
  String permissionMessage(AppPermission perm) => iosPermissionMessage(_readOr(_plistPath), perm);

  /// Turns [perm] on or off: the variable in the permissions file (written
  /// on first use; a Flutteryx app gets the permission_handler package), the
  /// Android manifest and the iOS message.
  /// [inCode] false: only the manifest and Info.plist (a package that asks
  /// for the permission itself, as geolocator).
  Future<void> setPermission(
    AppPermission perm,
    bool on, {
    String? message,
    bool inCode = true,
  }) async {
    final root = state.root;
    final rel = _permissionsRel;
    if (root == null || rel == null) return;
    if (perm.variable != null && inCode) {
      final file = p.normalize(p.join(root, rel));
      final cur = _projectFile(rel) == null ? null : state.buffers[file];
      if (cur == null && !on) {
        // Nothing to remove from code.
      } else {
        final base = cur ?? (isFlutterFlowProject ? ffPermissionsSource : appPermissionsSource);
        final out = setPermissionInUtil(base, perm, on);
        if (out != cur) _commit(trf('Permissão {0}', [tr(perm.label)]), {file: out});
      }
      if (on && !(state.pubspec?.dependencies.contains('permission_handler') ?? true)) {
        await _addPackage('permission_handler');
      }
    }
    final manifest = _manifestPath;
    if (manifest != null) {
      final src = _readOr(manifest);
      final out = setAndroidPermission(src, perm, on);
      if (out != src) await writeProjectFile(manifest, out);
    }
    final plist = _plistPath;
    if (plist != null && perm.ios.isNotEmpty) {
      final src = _readOr(plist);
      final msg = on ? (message ?? (permissionMessage(perm).isEmpty ? '' : null)) : null;
      final out = on && msg == null ? src : setIosPermission(src, perm, msg);
      if (out != src) await writeProjectFile(plist, out);
    }
    appConfigRevision.value++;
  }

  /// The iOS message of [perm] (App Store requires one for each permission).
  Future<void> setPermissionMessage(AppPermission perm, String message) async {
    final plist = _plistPath;
    if (plist == null) return;
    final src = _readOr(plist);
    final out = setIosPermission(src, perm, message);
    if (out != src) await writeProjectFile(plist, out);
    appConfigRevision.value++;
  }

  File? get _customPermissionsFile {
    final r = state.root;
    return r == null ? null : File(p.join(r, '.flutteryx', 'permissions.json'));
  }

  List<CustomPermission> _savedCustomPermissions() {
    try {
      final list = jsonDecode(_customPermissionsFile!.readAsStringSync());
      return [if (list is List) ...list.map(CustomPermission.fromJson).nonNulls];
    } catch (_) {
      return [];
    }
  }

  /// Configurações do app › Permissões: the ones the user added or wrote by
  /// hand in the project.
  List<CustomPermission> get customPermissionList {
    final rel = _permissionsRel;
    return customPermissions(
      rel == null ? '' : _readOr(_projectFile(rel)),
      _readOr(_manifestPath),
      _readOr(_plistPath),
      _savedCustomPermissions(),
    );
  }

  /// The message iOS shows when asking for [x].
  String customPermissionMessage(CustomPermission x) => iosMessageOf(_readOr(_plistPath), x.ios);

  Future<void> setCustomPermissionMessage(CustomPermission x, String message) async {
    final plist = _plistPath;
    if (plist == null) return;
    final src = _readOr(plist);
    final out = setIosMessage(src, x.ios, message);
    if (out != src) await writeProjectFile(plist, out);
    appConfigRevision.value++;
  }

  /// What the action "Pedir permissão" can ask for: variable and name.
  List<(String, String)> get requestablePermissions => [
    for (final x in permissions)
      if (x.variable != null) (x.variable!, tr(x.label)),
    for (final x in customPermissionList)
      if (x.enabled && x.variable != null) (x.variable!, x.name),
  ];

  /// Why [old] can't become [next] (null: goes away): the app still asks for
  /// it somewhere, or [next] is not valid.
  String? customPermissionProblem(CustomPermission? old, CustomPermission? next) {
    if (next != null) {
      final others = customPermissionList.where((x) => old == null || !x.overlaps(old));
      final error = customPermissionError(next, others);
      if (error != null) return error;
    }
    final v = old?.variable;
    if (v == null || next?.type == old!.type) return null;
    final rel = _permissionsRel;
    final own = rel == null ? null : _projectFile(rel);
    final word = RegExp('\\b$v\\b');
    final used = [
      for (final e in state.buffers.entries)
        if (e.key != own && e.key.endsWith('.dart') && word.hasMatch(e.value)) p.basename(e.key),
    ];
    if (used.isEmpty) return null;
    return trf('"{0}" está em uso em {1}. Tire de lá a ação "Pedir permissão" primeiro.', [
      old.name,
      used.join(', '),
    ]);
  }

  /// Adds ([old] null), changes, turns off ([on] false: stays in the list) or
  /// deletes ([next] null) a custom permission: its variable, the Android
  /// manifest, Info.plist ([message]; null keeps the one there) and its name.
  /// Returns why it could not, or null.
  Future<String?> setCustomPermission(
    CustomPermission? old,
    CustomPermission? next, {
    bool on = true,
    String? message,
  }) async {
    final root = state.root;
    final rel = _permissionsRel;
    if (root == null || rel == null) return null;
    final problem = customPermissionProblem(old, on ? next : null);
    if (problem != null) return problem;
    final now = on ? next : null;
    final name = (next ?? old)?.name ?? '';

    // Changed in its place, new at the end.
    final saved = _savedCustomPermissions();
    final at = old == null ? -1 : saved.indexWhere((x) => x.overlaps(old));
    if (at >= 0) saved.removeAt(at);
    if (next != null) saved.insert(at >= 0 ? at : saved.length, next);
    final file = _customPermissionsFile!;
    if (saved.isNotEmpty) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert([for (final x in saved) x.toJson()]),
      );
    } else if (file.existsSync()) {
      file.deleteSync();
    }

    final utilFile = p.normalize(p.join(root, rel));
    final cur = _projectFile(rel) == null ? null : state.buffers[utilFile];
    var util = cur;
    if (util != null && old?.variable != null && old!.type != now?.type) {
      util = setPermissionVariable(util, old.variable!, '', false);
    }
    if (now?.type != null) {
      util ??= isFlutterFlowProject ? ffPermissionsSource : appPermissionsSource;
      // A variable written by hand keeps its name.
      final v = old != null && old.type == now!.type ? old.variable! : '${now!.type}Permission';
      util = setPermissionVariable(util, v, 'Permission.${now.type}', true);
    }
    if (util != null && util != cur) _commit(trf('Permissão {0}', [name]), {utilFile: util});
    if (now?.type != null &&
        !(state.pubspec?.dependencies.contains('permission_handler') ?? true)) {
      await _addPackage('permission_handler');
    }

    final manifest = _manifestPath;
    if (manifest != null) {
      final src = _readOr(manifest);
      final names = now?.android ?? const <String>[];
      final gone = [...?old?.android.where((a) => !names.contains(a))];
      final out = setAndroidPermissionNames(
        setAndroidPermissionNames(src, gone, false),
        names,
        true,
      );
      if (out != src) await writeProjectFile(manifest, out);
    }
    final plist = _plistPath;
    if (plist != null) {
      final src = _readOr(plist);
      final keys = now?.ios ?? const <String>[];
      final gone = [...?old?.ios.where((k) => !keys.contains(k))];
      final text = message ?? (old == null ? '' : iosMessageOf(src, old.ios));
      final out = setIosMessage(setIosMessage(src, gone, null), keys, text);
      if (out != src) await writeProjectFile(plist, out);
    }
    appConfigRevision.value++;
    return null;
  }

  // Local database ---------------------------------------------------------------

  /// Banco de dados › Local: the tables of `lib/local_db/local_db.dart`.
  LocalDbSchema? get localDbSchema {
    final f = _projectFile(localDbFile);
    return f == null ? null : LocalDbSchema.parse(state.buffers[f]!);
  }

  /// Writes the local database of [schema] (`lib/local_db/local_db.dart`),
  /// opens it in main() and adds its packages. False without a main().
  Future<bool> applyLocalDb(LocalDbSchema schema) async {
    final root = state.root;
    final main = _mainPath;
    if (root == null || main == null) return false;
    final desktop = hasPlatform('windows') || hasPlatform('linux');
    final s = schema.copyWith(desktop: schema.engine == LocalDbEngine.sqlite && desktop);
    final file = p.normalize(p.join(root, localDbFile));
    final src = localDbSource(s);
    final changes = <String, String>{file: _formatter.tryFormat(src) ?? src};
    final wired = wireLocalDbInMain(state.buffers[main]!);
    if (wired == null) return false;
    final withImport = ensureImport(wired, relativeImport(from: main, to: file));
    if (withImport != state.buffers[main]) {
      changes[main] = _formatter.tryFormat(withImport) ?? withImport;
    }
    _commit(tr('Banco local'), changes);
    await save();
    final deps = state.pubspec?.dependencies ?? const <String>{};
    for (final pkg in s.engine.packages(desktop: s.desktop)) {
      if (!deps.contains(pkg)) await _addPackage(pkg);
    }
    return true;
  }

  /// Removes the local database: its file and the call in main() (the
  /// packages stay in pubspec.yaml; the data stays in the devices).
  Future<void> removeLocalDb() async {
    final f = _projectFile(localDbFile);
    final main = _mainPath;
    if (f == null) return;
    final changes = <String, String>{f: deletedFile};
    if (main != null) {
      final rel = relativeImport(from: main, to: f);
      changes[main] = unwireLocalDbInMain(state.buffers[main]!)
          .replaceAll(RegExp("import '${RegExp.escape(rel)}';\\r?\\n"), '');
    }
    _commit(tr('Remover banco local'), changes);
    await save();
  }

  // Deep links ------------------------------------------------------------------

  DeepLinkConfig get deepLinkConfig =>
      state.root == null ? const DeepLinkConfig() : DeepLinkConfig.read(state.root!);

  /// The page in `home:` of the MaterialApp (opened by `/`).
  String? get homePageClass {
    final main = _mainPath;
    if (main == null) return null;
    return RegExp(r'home:\s*(?:const\s+)?(\w+)\s*\(').firstMatch(state.buffers[main]!)?[1];
  }

  /// FlutterFlow's path of a page (`static String routePath = '/produto';`).
  String? ffRoutePath(WidgetClassInfo page) {
    final src = state.buffers[page.file];
    if (src == null) return null;
    return RegExp(r'''static\s+(?:const\s+)?String\s+routePath\s*=\s*['"]([^'"]*)['"]''')
        .firstMatch(src)?[1];
  }

  /// The path of each page in links: FlutterFlow's own, the one chosen, or
  /// one made from the name; `/` for the home page.
  String linkPathOf(WidgetClassInfo page, DeepLinkConfig cfg) {
    if (isFlutterFlowProject) return ffRoutePath(page) ?? defaultLinkPath(page.name);
    if (page.name == homePageClass) return '/';
    return cfg.paths[page.name] ?? defaultLinkPath(page.name);
  }

  /// Writes the links: `lib/deep_links.dart` and main.dart (Flutteryx apps),
  /// the Android filters, the iOS scheme and associated domain, and the
  /// site's `.well-known` files. Returns how many files changed.
  Future<int> applyDeepLinks(DeepLinkConfig cfg) async {
    final root = state.root;
    if (root == null) return 0;
    var n = 0;
    Future<void> write(String rel, String? text) async {
      final f = p.normalize(p.join(root, rel));
      final file = File(f);
      final cur = file.existsSync() ? file.readAsStringSync() : null;
      if (text == null) {
        if (cur != null) {
          await _backup?.backupBeforeWrite(f);
          file.deleteSync();
          n++;
        }
        return;
      }
      if (cur == text) return;
      file.parent.createSync(recursive: true);
      await writeProjectFile(f, text);
      n++;
    }

    await write(DeepLinkConfig.file, cfg.toJson());
    final on = cfg.enabled;
    final scheme = on ? cfg.scheme : '';
    final domain = on ? cfg.domain : '';

    // Dart: the routes of a Flutteryx app (FlutterFlow's go_router has them).
    if (!isFlutterFlowProject) {
      final main = _mainPath;
      final linksPath = p.normalize(p.join(root, deepLinksFile));
      final changes = <String, String>{};
      if (on && main != null) {
        final home = homePageClass;
        final pages = [
          for (final c in state.pages)
            if (c.name != home && isLinkable(c))
              DeepLinkPage(
                c,
                relativeImport(from: linksPath, to: c.file),
                linkPathOf(c, cfg),
                constCtor: RegExp(
                  r'const\s+'
                  '${c.name}'
                  r'\s*\(',
                ).hasMatch(state.buffers[c.file] ?? ''),
              ),
        ];
        final src = deepLinksSource(pages);
        changes[linksPath] = _formatter.tryFormat(src) ?? src;
        final web = hasPlatform('web');
        final wired = wireDeepLinksInMain(state.buffers[main]!, pathUrls: web);
        if (wired != null && wired != state.buffers[main]) {
          changes[main] = _formatter.tryFormat(wired) ?? wired;
        }
        if (web && (changes[main] ?? '').contains('usePathUrlStrategy')) {
          await (pubspecWrites = pubspecWrites.then(
            (_) => _rewritePubspec(
              (t) => setSdkDep(t, 'flutter_web_plugins'),
              'flutter_web_plugins: sdk',
            ),
          ));
        }
      } else if (!on) {
        if (main != null && state.buffers[main]!.contains('deepLinkRoute')) {
          changes[main] = unwireDeepLinksInMain(state.buffers[main]!);
        }
        if (_projectFile(deepLinksFile) != null) changes[linksPath] = deletedFile;
      }
      if (changes.isNotEmpty) {
        _commit(tr('Links diretos'), changes);
        n += changes.length;
        await save();
      }
    }

    // Android.
    final manifest = _manifestPath;
    if (manifest != null) {
      final src = _readOr(manifest);
      final out = setAndroidDeepLinks(src, scheme: scheme, domain: domain);
      if (out != src) {
        await writeProjectFile(manifest, out);
        n++;
      }
    }
    // iOS: the scheme; the associated domain (universal links) with the team.
    final plist = _plistPath;
    if (plist != null) {
      final src = _readOr(plist);
      final out = setIosDeepLinks(src, scheme: scheme);
      if (out != src) {
        await writeProjectFile(plist, out);
        n++;
      }
      if (domain.isNotEmpty) {
        final ent = File(p.join(root, 'ios', 'Runner', 'Runner.entitlements'));
        await write(
          p.relative(ent.path, from: root),
          iosEntitlements(ent.existsSync() ? ent.readAsStringSync() : null, domain),
        );
        final pbx = File(p.join(root, 'ios', 'Runner.xcodeproj', 'project.pbxproj'));
        if (pbx.existsSync()) {
          await write(
            p.relative(pbx.path, from: root),
            pbxprojWithEntitlements(pbx.readAsStringSync()),
          );
        }
      }
    }
    // The site says which apps open its links (served by Publicar).
    if (hasPlatform('web')) {
      final pkg = readAppConfig()?.packageId;
      final sha = normalizeSha256(cfg.sha256);
      await write(
        'web/.well-known/assetlinks.json',
        domain.isNotEmpty && pkg != null && sha != null ? assetLinksJson(pkg, sha) : null,
      );
      final pbx = File(p.join(root, 'ios', 'Runner.xcodeproj', 'project.pbxproj'));
      final bundle = pbx.existsSync() ? iosBundleId(pbx.readAsStringSync()) : null;
      await write(
        'web/.well-known/apple-app-site-association',
        domain.isNotEmpty && cfg.teamId.trim().isNotEmpty && bundle != null
            ? appleAppSiteAssociation(cfg.teamId.trim(), bundle)
            : null,
      );
    }
    appConfigRevision.value++;
    return n;
  }

  // Loading indicator / scrollbar ---------------------------------------------

  /// Plain apps: the settings in lib/widgets/app_loading_indicator.dart
  /// (defaults when the app doesn't have it yet).
  LoadingSettings get loadingSettings {
    final f = _projectFile(appLoadingFile);
    return loadingSettingsOf(f == null ? appLoadingSource : state.buffers[f]!);
  }

  /// Flutteryx apps: the launch screen drawn by Flutter (also on Windows),
  /// or null while the app doesn't have one.
  AppSplashSettings? get appSplash {
    final f = _projectFile(appSplashFile);
    return f == null ? null : appSplashSettingsOf(state.buffers[f]!);
  }

  /// MaterialApp's current `builder:` code (null: none) and where it is.
  ({String? builder, AppEntryInfo entry})? _appBuilder() {
    final entry = findAppEntry(state.parsed.values);
    final parsed = entry.file == null ? null : state.parsed[entry.file!];
    if (parsed == null || entry.nodeId == null) return null;
    for (final c in parsed.classes) {
      for (final n in c.root?.descendants ?? const <LoomNode>[]) {
        if (n.id != entry.nodeId) continue;
        // `builder:` is a closure: parsed as a builder slot, not a prop.
        final span = n.slots.where((x) => x.name == 'builder').firstOrNull?.valueSpan;
        final src = state.buffers[entry.file!]!;
        return (
          builder:
              n.props['builder']?.source ??
              (span == null ? null : src.substring(span.offset, span.end)),
          entry: entry,
        );
      }
    }
    return null;
  }

  /// Configurações do app › Tela de carregamento: writes the launch screen
  /// with [s] ([imageFile] is copied into the assets). The first time, the
  /// helper is created and MaterialApp shows it through `builder:`.
  Future<bool> setAppSplash(AppSplashSettings s, {String? imageFile}) async {
    final root = state.root;
    if (root == null) return false;
    final app = _appBuilder();
    if (app == null) {
      _message(tr('Não encontrei o MaterialApp do app em lib/main.dart.'));
      return false;
    }
    var settings = s;
    if (imageFile != null) {
      final added = await addAssets([imageFile]);
      if (added.isEmpty) return false;
      settings = s.copyWith(image: added.single);
    }
    final file = p.normalize(p.join(root, appSplashFile));
    final cur = state.buffers[file];
    final had = cur != null && cur != deletedFile;
    var out = setAppSplashSettings(had ? cur : appSplashSource, settings);
    // A theme color (`AppTheme.of(context).primary`) needs the theme's import.
    final theme = _projectFile('lib/theme/app_theme.dart');
    if (theme != null && settings.color.contains('AppTheme.')) {
      out = ensureImport(out, relativeImport(from: file, to: theme));
    }
    if (out != cur) _commit(tr('Tela de carregamento'), {file: out}, coalesceKey: 'splash');
    if (showsSplash(app.builder)) return true;
    final main = app.entry.file!;
    final ok = apply(
      tr('Tela de carregamento'),
      (c) => WidgetOps.setProp(c, app.entry.nodeId!, 'builder', splashBuilderCode(app.builder)),
      file: main,
    );
    if (!ok) return false;
    final src = state.buffers[main]!;
    final withImport = ensureImport(src, relativeImport(from: main, to: file));
    if (withImport != src) _commit('Import', {main: withImport}, coalesceKey: 'import');
    await _nativeSplashFollows(settings.color);
    return true;
  }

  /// The native splash (shown before Flutter starts on Android, iOS and
  /// Web) takes the launch screen's background, so no white flash comes
  /// before it. A native splash the project set up with its own image is
  /// left as it is. Runs the generator only when the color changes.
  Future<void> _nativeSplashFollows(String colorCode) async {
    final ns = readNativeSplash();
    // A native splash of the project's own is changed only by switching
    // to the launch screen of the app (setSplashMode).
    if (ns == null || ns.configured) return;
    final hex = splashBackgroundHex(colorCode);
    if (hex.light == null) return;
    if (ns.managed &&
        ns.color?.toUpperCase() == hex.light &&
        ns.colorDark?.toUpperCase() == hex.dark) {
      return;
    }
    await setNativeSplash(colorHex: hex.light!, colorDark: hex.dark, managed: true);
  }

  /// Plain apps: the launch screen shown now. A native splash Flutteryx
  /// keeps in step with the app's one doesn't count as one of its own.
  SplashMode get splashMode {
    if (appSplash != null) return SplashMode.app;
    if (readNativeSplash()?.configured ?? false) return SplashMode.native;
    return SplashMode.off;
  }

  /// Configurações do app › Tela de carregamento: turns it on (the launch
  /// screen of the app, unless [mode] says native), switches between the
  /// two (one or the other) or turns it off, leaving no trace of the other.
  Future<bool> setSplashMode(SplashMode mode) async {
    final now = splashMode;
    if (mode == now) return true;
    final ns = readNativeSplash();
    switch (mode) {
      case SplashMode.app:
        // The native splash becomes its background (no image, no flash).
        final color = ns?.color;
        final start = color != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color)
            ? AppSplashSettings(color: 'Color(0xFF${color.substring(1).toUpperCase()})')
            : const AppSplashSettings();
        if (!await setAppSplash(start)) return false;
        if (ns != null && ns.configured) {
          final hex = splashBackgroundHex(start.color);
          await setNativeSplash(
            colorHex: hex.light ?? color ?? '#FFFFFF',
            colorDark: hex.dark,
            managed: true,
            dropImage: true,
          );
        }
        return true;
      case SplashMode.native:
        final color = appSplash?.color;
        if (now == SplashMode.app) removeAppSplash();
        // The background it had becomes the project's own native splash.
        final hex = color == null ? null : splashBackgroundHex(color);
        final current = readNativeSplash();
        return setNativeSplash(
          colorHex: hex?.light ?? current?.color ?? '#FFFFFF',
          colorDark: hex?.dark ?? current?.colorDark,
          managed: false,
        );
      case SplashMode.off:
        if (now == SplashMode.app) removeAppSplash();
        return removeNativeSplash();
    }
  }

  /// Flutter's default native splash back (`flutter_native_splash:remove`)
  /// and its config deleted.
  Future<bool> removeNativeSplash() async {
    final ns = readNativeSplash();
    if (ns == null || (ns.color == null && ns.image == null)) return true;
    if (ns.installed && !await runDart(['run', 'flutter_native_splash:remove'])) return false;
    await applyAppConfig(tr('Remover splash nativo'), (plan) {
      if (ns.file == 'pubspec.yaml') {
        plan.removePubspecKey('flutter_native_splash');
      } else {
        plan.delete(ns.file);
      }
    });
    return true;
  }

  /// [code] (a launch screen background) as #RRGGBB in the light theme and,
  /// when the app has a dark mode, in the dark one; null when it can't be
  /// worked out (a variable…).
  ({String? light, String? dark}) splashBackgroundHex(String code) {
    final c = code.replaceAll(RegExp(r'\s'), '');
    String? hex(Color? x) => x == null
        ? null
        : '#${(x.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    final entry = findAppEntry(state.parsed.values);
    final colors = {
      for (final x in appColors?.colors ?? const <ThemeColorEntry>[]) x.name: Color(x.value),
    };
    Color? ofTheme(String? source) {
      final t = readProjectTheme(source, appColors: colors);
      if (c == 'Theme.of(context).scaffoldBackgroundColor') return t.scaffoldBackgroundColor;
      final role = RegExp(r'^Theme\.of\(context\)\.colorScheme\.(\w+)$').firstMatch(c)?[1];
      return role == null ? null : colorSchemeRole(t.colorScheme, role);
    }

    final parsed = parseExpression(code);
    final light =
        projectColors[c] ??
        ofTheme(entry.themeSource) ??
        (parsed == null ? null : evalAs<Color>(parsed, EvalEnv(appColors: colors)));
    final dark = darkModeEnabled
        ? projectDarkColors[c] ??
              (entry.darkThemeSource == null ? null : ofTheme(entry.darkThemeSource))
        : null;
    return (light: hex(light), dark: hex(dark));
  }

  /// Takes the launch screen out: MaterialApp's builder goes back to what it
  /// was, and the helper and its import are removed.
  void removeAppSplash() {
    final root = state.root;
    final app = _appBuilder();
    if (root == null || app == null) return;
    final file = p.normalize(p.join(root, appSplashFile));
    final main = app.entry.file!;
    if (showsSplash(app.builder)) {
      apply(
        tr('Remover tela de carregamento'),
        (c) =>
            WidgetOps.setProp(c, app.entry.nodeId!, 'builder', builderWithoutSplash(app.builder!)),
        file: main,
      );
    }
    final src = state.buffers[main]!;
    _commit(tr('Remover tela de carregamento'), {
      main: dropImport(src, relativeImport(from: main, to: file)),
      if (_projectFile(appSplashFile) != null) file: deletedFile,
    });
  }

  /// FlutterFlow: the spinner its loading builders use now.
  ({String type, String color, double size})? get ffLoading {
    for (final e in state.buffers.entries) {
      if (e.value == deletedFile || !e.key.endsWith('.dart')) continue;
      final l = ffLoadingOf(e.value);
      if (l != null) return l;
    }
    return null;
  }

  /// Configurações do app › Indicador de carregamento. Plain apps get the
  /// helper (written on first use) with [s]; FlutterFlow projects have
  /// every spinner of their loading builders switched (as FlutterFlow does
  /// when the setting changes), with [ffColor] as the color code.
  void setLoading(LoadingSettings s, {String? ffColor}) {
    final root = state.root;
    if (root == null) return;
    if (isFlutterFlowProject) {
      final cur = ffLoading;
      final color = ffColor ?? cur?.color ?? 'FlutterFlowTheme.of(context).primary';
      final changes = <String, String>{};
      for (final e in state.buffers.entries) {
        if (e.value == deletedFile || !e.value.contains('SpinKit')) continue;
        final out = ffApplyLoading(e.value, s.type, color, s.size);
        if (out != e.value) changes[e.key] = out;
      }
      if (changes.isNotEmpty) {
        _commit(tr('Indicador de carregamento'), changes, coalesceKey: 'loading');
      }
      return;
    }
    final file = p.normalize(p.join(root, appLoadingFile));
    final cur = state.buffers[file];
    final out = setLoadingSettings(cur == null || cur == deletedFile ? appLoadingSource : cur, s);
    if (out != cur) _commit(tr('Indicador de carregamento'), {file: out}, coalesceKey: 'loading');
  }

  /// What a query shows while it loads: the app's indicator (its helper
  /// written and imported into [file] when needed) or FlutterFlow's spinner.
  String loadingCodeFor(String file) {
    if (isFlutterFlowProject) {
      final l = ffLoading;
      return loadingIndicatorCode(
        ff: true,
        ffType: l?.type ?? 'circular',
        ffColor: l?.color,
        size: l?.size ?? 50,
      );
    }
    final root = state.root;
    if (root == null) return 'const CircularProgressIndicator()';
    final helper = p.normalize(p.join(root, appLoadingFile));
    if (_projectFile(appLoadingFile) == null) {
      _commit(tr('Indicador de carregamento'), {helper: appLoadingSource}, coalesceKey: 'import');
    }
    final src = state.buffers[file];
    if (src != null && !p.equals(file, helper)) {
      final out = ensureImport(src, relativeImport(from: file, to: helper));
      if (out != src) _commit('Import', {file: out}, coalesceKey: 'import');
    }
    return loadingIndicatorCode(ff: false);
  }

  /// Configurações do app › Barra de rolagem (null: none set).
  ScrollbarSettings? get scrollbarSettings {
    final main = _mainPath;
    return main == null ? null : scrollbarSettingsOf(state.buffers[main] ?? '');
  }

  /// The app's scrollbar in every ThemeData of main.dart (null: Flutter's
  /// default).
  void setScrollbar(ScrollbarSettings? s) {
    final main = _mainPath;
    final src = main == null ? null : state.buffers[main];
    if (main == null || src == null) return;
    final out = setScrollbarTheme(src, s, ff: isFlutterFlowProject);
    if (out != src) _commit(tr('Barra de rolagem'), {main: out}, coalesceKey: 'scrollbar');
  }

  /// main.dart has a ThemeData the scrollbar can go into.
  bool get hasThemeData {
    final main = _mainPath;
    return main != null && themeDataArgLists(state.buffers[main] ?? '').isNotEmpty;
  }

  // Material 3 -------------------------------------------------------------

  /// The app uses Material 3 (the `useMaterial3:` of its ThemeData). Null
  /// when main.dart has no ThemeData to change.
  bool? get material3 {
    final main = _mainPath;
    return main == null ? null : material3Of(state.buffers[main] ?? '');
  }

  /// Tema › Material 3: on or off in every ThemeData of main.dart.
  void setMaterial3(bool on) {
    final main = _mainPath;
    final src = main == null ? null : state.buffers[main];
    if (main == null || src == null) return;
    final out = setMaterial3In(src, on);
    if (out != src) _commit(on ? tr('Ativar Material 3') : tr('Desativar Material 3'), {main: out});
  }

  // Dark mode --------------------------------------------------------------

  /// The project has a dark mode (FlutterFlow's DarkModeTheme, or the
  /// AppThemeMode of a Flutteryx app).
  bool get darkModeEnabled {
    if (isFlutterFlowProject) {
      final t = flutterFlowThemePath;
      return t != null && ffHasDarkMode(state.buffers[t] ?? '');
    }
    final main = findAppEntry(state.parsed.values).file;
    return _projectFile(appThemeModeFile) != null &&
        (state.buffers[main] ?? '').contains('AppThemeMode.mode');
  }

  /// Turns the project's dark mode on/off (Tema › Modo escuro).
  void setDarkModeEnabled(bool on) {
    final r = state.root;
    if (r == null || on == darkModeEnabled) return;
    final changes = <String, String>{};
    if (isFlutterFlowProject) {
      final t = flutterFlowThemePath;
      if (t == null) return;
      final src = state.buffers[t]!;
      changes[t] = on ? ffEnableDarkMode(src) : ffDisableDarkMode(src);
      final main = _mainPath;
      if (on && main != null && state.buffers[main] != null) {
        changes[main] = ffMainDarkMode(state.buffers[main]!);
      }
      changes.removeWhere((k, v) => state.buffers[k] == v);
      if (changes.isNotEmpty) {
        _commit(on ? tr('Ativar modo escuro') : tr('Desativar modo escuro'), changes);
      }
      return;
    }
    final entry = findAppEntry(state.parsed.values);
    final main = entry.file;
    if (main == null || entry.nodeId == null) {
      _message(tr('Não encontrei um MaterialApp simples para alterar o tema.'));
      return;
    }
    final helper = p.normalize(p.join(r, appThemeModeFile));
    void mainProp(String key, String? value) => apply(
      tr('Modo escuro'),
      (c) => WidgetOps.setProp(c, entry.nodeId!, key, value),
      file: main,
    );
    if (on) {
      if (_projectFile(appThemeModeFile) == null) {
        _commit(tr('Ativar modo escuro'), {helper: appThemeModeSource});
      }
      // The theme colors get their dark side (created with presets if missing).
      final themeFile = p.normalize(p.join(r, appThemeFile));
      final cur = _projectFile(appThemeFile) == null ? null : state.buffers[themeFile];
      final next = cur == null
          ? appThemeSource(dark: true)
          : ffEnableDarkMode(cur, base: 'AppTheme', persist: false);
      if (next != cur) _commit(tr('Ativar modo escuro'), {themeFile: next});
      mainProp('darkTheme', flutteryxDarkTheme(entry.themeSource));
      mainProp('themeMode', 'AppThemeMode.mode.value');
      var src = state.buffers[main]!;
      src = ensureImport(flutteryxRunAppDarkMode(src), relativeImport(from: main, to: helper));
      _commit(tr('Ativar modo escuro'), {main: src}, coalesceKey: 'import');
    } else {
      final themeFile = _projectFile(appThemeFile);
      if (themeFile != null) {
        _commit(tr('Desativar modo escuro'), {
          themeFile: ffDisableDarkMode(state.buffers[themeFile]!),
        });
      }
      mainProp('darkTheme', null);
      mainProp('themeMode', null);
      _commit(tr('Desativar modo escuro'), {main: flutteryxRunAppLightOnly(state.buffers[main]!)});
    }
  }

  /// Creates the Flutteryx theme colors (`AppTheme`, FlutterFlow's presets).
  void createAppTheme() {
    final r = state.root;
    if (r == null || isFlutterFlowProject || _projectFile(appThemeFile) != null) return;
    _commit(tr('Criar cores do tema'), {
      p.normalize(p.join(r, appThemeFile)): appThemeSource(dark: darkModeEnabled),
    });
  }

  /// Moves the app's `AppColors` into the theme colors (AppTheme.of(context)),
  /// rewriting their uses; returns how many uses were left (no context).
  int migrateAppColorsToTheme() {
    final r = state.root;
    final colors = appColorsPath;
    final src = colors == null ? null : state.buffers[colors];
    if (r == null || src == null || src == deletedFile || isFlutterFlowProject) return 0;
    final themePath = appThemePathIn(r);
    final m = migrateAppColors(
      sources: {
        for (final e in state.buffers.entries)
          if (e.value != deletedFile && !p.equals(e.key, colors!)) e.key: e.value,
      },
      appColorsSource: src,
      themePath: themePath,
      themeSource: _projectFile(appThemeFile) == null ? null : state.buffers[themePath],
    );
    final changes = {...m.files, if (m.kept == 0) colors!: deletedFile};
    if (changes.isNotEmpty) _commit(tr('Converter cores para o tema'), changes);
    return m.kept;
  }

  /// The file that says whether the app starts in the device's mode.
  String? get _deviceModeFile =>
      isFlutterFlowProject ? flutterFlowThemePath : _projectFile(appThemeModeFile);

  /// The app follows the device's light/dark setting when it starts.
  bool get followsDevice {
    final f = _deviceModeFile;
    return f != null && followsDeviceMode(state.buffers[f] ?? '');
  }

  void setFollowsDevice(bool on) {
    final f = _deviceModeFile;
    if (f == null) return;
    final out = setFollowDeviceMode(state.buffers[f]!, on);
    if (out != state.buffers[f]) {
      _commit(on ? tr('Seguir o modo do aparelho') : tr('Começar no modo claro'), {f: out});
    }
  }

  // Authentication ----------------------------------------------------------

  String? _projectFile(String rel) {
    final r = state.root;
    if (r == null) return null;
    final f = p.normalize(p.join(r, rel));
    final src = state.buffers[f];
    return src == null || src == deletedFile ? null : f;
  }

  /// The file with `authManager` and `currentUserUid`: FlutterFlow's
  /// `auth_util.dart`, or the helper Flutteryx generates. Null = no auth.
  String? get authFile => isFlutterFlowProject
      ? _projectFile('lib/auth/supabase_auth/auth_util.dart')
      : _projectFile(authHelperFile);

  bool get authEnabled => authFile != null;

  String? get _navFile => _projectFile('lib/flutter_flow/nav/nav.dart');

  static final _ffAuthHome = RegExp(r'appStateNotifier\.loggedIn\s*\?\s*(\w+)\(\)\s*:\s*(\w+)\(\)');

  /// Page shown when signed out (entry) and when signed in.
  ({String? entry, String? loggedIn}) get authPages {
    if (isFlutterFlowProject) {
      final nav = _navFile;
      final m = nav == null ? null : _ffAuthHome.firstMatch(state.buffers[nav]!);
      return (entry: m?[2], loggedIn: m?[1]);
    }
    final main = findAppEntry(state.parsed.values).file;
    final m = main == null ? null : authGateHome.firstMatch(state.buffers[main] ?? '');
    return (entry: m?[2], loggedIn: m?[1]);
  }

  String _pageCall(String cls) {
    final info = state.classes[cls];
    final args = _requiredArgsOf(info);
    return '${args.isEmpty ? 'const ' : ''}$cls($args)';
  }

  String _requiredArgsOf(WidgetClassInfo? info) => [
    for (final w in info?.params ?? const <WidgetParam>[])
      if (w.isRequired && w.name != 'key')
        '${w.isNamed ? '${w.name}: ' : ''}${placeholderFor(w.type)}',
  ].join(', ');

  /// Sets the entry and signed-in pages (FlutterFlow's nav.dart, or the
  /// `AuthGate` home of a Flutteryx app).
  void setAuthPages({required String entry, required String loggedIn}) {
    if (isFlutterFlowProject) {
      final nav = _navFile;
      if (nav == null) return;
      final src = state.buffers[nav]!;
      final out = src.replaceAllMapped(
        _ffAuthHome,
        (_) => 'appStateNotifier.loggedIn ? $loggedIn() : $entry()',
      );
      if (out != src) _commit(tr('Páginas da autenticação'), {nav: out});
      return;
    }
    final entryInfo = findAppEntry(state.parsed.values);
    final main = entryInfo.file;
    if (main == null || entryInfo.nodeId == null || authFile == null) {
      _message(tr('Não encontrei um MaterialApp simples para alterar a página inicial.'));
      return;
    }
    final ok = apply(
      tr('Páginas da autenticação'),
      (c) => WidgetOps.setProp(
        c,
        entryInfo.nodeId!,
        'home',
        'AuthGate(loggedIn: ${_pageCall(loggedIn)}, loggedOut: ${_pageCall(entry)})',
      ),
      file: main,
    );
    if (!ok) return;
    var src = state.buffers[main]!;
    final orig = src;
    for (final cls in {entry, loggedIn, null}) {
      final to = cls == null ? authFile! : state.classes[cls]?.file;
      if (to != null && !p.equals(to, main)) {
        src = ensureImport(src, relativeImport(from: main, to: to));
      }
    }
    if (src != orig) _commit('Import', {main: src}, coalesceKey: 'import');
  }

  /// Turns Supabase authentication on in a Flutteryx app: writes
  /// [authHelperFile] (login, sign up, sign out… and the signed-in user) and
  /// makes the app open on [entry], or on [loggedIn] when signed in.
  bool enableAuth({required String entry, required String loggedIn}) {
    final r = state.root;
    if (r == null || isFlutterFlowProject) return false;
    if (supabaseConfig == null) {
      _message(tr('Configure o Supabase antes de ativar a autenticação.'));
      return false;
    }
    final file = p.normalize(p.join(r, authHelperFile));
    if (authFile == null) {
      _commit(tr('Ativar autenticação'), {file: supabaseAuthHelper});
    }
    setAuthPages(entry: entry, loggedIn: loggedIn);
    return true;
  }

  // Pages -------------------------------------------------------------------

  String? get _libDir => state.root == null ? null : p.join(state.root!, 'lib');

  /// Creates `lib/pages/<name>_page.dart`. Returns the class name.
  String? createPage(String rawName) {
    final s = state;
    final lib = _libDir;
    if (lib == null) return null;
    var base = safeIdentifier(pascalCase(asciiFold(rawName)), type: true);
    if (base.isEmpty) {
      _message(tr('Nome de página inválido.'));
      return null;
    }
    if (RegExp(r'^[0-9]').hasMatch(base)) base = 'P$base';
    final cls = base.endsWith('Page') ? base : '${base}Page';
    if (s.classes.containsKey(cls)) {
      _message(trf('Já existe uma classe {0}.', [cls]));
      return null;
    }
    final file = p.join(lib, 'pages', '${snakeCase(cls)}.dart');
    final title = rawName.trim();
    final src =
        "import 'package:flutter/material.dart';\n"
        '\n'
        // Stateful from the start: "Ao carregar" and page state need it.
        'class $cls extends StatefulWidget {\n'
        '  const $cls({super.key});\n'
        '\n'
        '  @override\n'
        '  State<$cls> createState() => _${cls}State();\n'
        '}\n'
        '\n'
        'class _${cls}State extends State<$cls> {\n'
        '  @override\n'
        '  Widget build(BuildContext context) {\n'
        '    return Scaffold(\n'
        "      appBar: AppBar(title: Text(${_q(title)})),\n"
        "      body: Center(child: Text(${_q(title)})),\n"
        '    );\n'
        '  }\n'
        '}\n';
    final formatted = _formatter.tryFormat(src) ?? src;
    _commit(trf('Nova página {0}', [cls]), {file: formatted}, selectId: cls, currentClass: cls);
    return cls;
  }

  /// Creates a component in `lib/components/`: FlutterFlow's widget + model
  /// pair in FlutterFlow projects, a plain StatelessWidget otherwise.
  /// Returns the class name.
  String? createComponent(String rawName) {
    final s = state;
    final lib = _libDir;
    if (lib == null) return null;
    var base = safeIdentifier(pascalCase(asciiFold(rawName)), type: true);
    if (base.isEmpty) {
      _message(tr('Nome de componente inválido.'));
      return null;
    }
    if (RegExp(r'^[0-9]').hasMatch(base)) base = 'C$base';
    final ff = isFlutterFlowProject;
    if (ff && base.endsWith('Widget')) base = base.substring(0, base.length - 6);
    final cls = ff ? '${base}Widget' : base;
    final model = '${base}Model';
    if (s.classes.containsKey(cls) || (ff && s.classes.containsKey(model))) {
      _message(trf('Já existe uma classe {0}.', [cls]));
      return null;
    }
    final dir = p.join(lib, 'components');
    final snake = snakeCase(base);
    final files = <String, String>{};
    if (ff) {
      files[p.join(dir, '${snake}_model.dart')] =
          "import '/flutter_flow/flutter_flow_util.dart';\n"
          "import '${snake}_widget.dart' show $cls;\n"
          "import 'package:flutter/material.dart';\n"
          '\n'
          'class $model extends FlutterFlowModel<$cls> {\n'
          '  @override\n'
          '  void initState(BuildContext context) {}\n'
          '\n'
          '  @override\n'
          '  void dispose() {}\n'
          '}\n';
      files[p.join(dir, '${snake}_widget.dart')] =
          "import '/flutter_flow/flutter_flow_theme.dart';\n"
          "import '/flutter_flow/flutter_flow_util.dart';\n"
          "import 'package:flutter/material.dart';\n"
          "import '${snake}_model.dart';\n"
          "export '${snake}_model.dart';\n"
          '\n'
          'class $cls extends StatefulWidget {\n'
          '  const $cls({super.key});\n'
          '\n'
          '  @override\n'
          '  State<$cls> createState() => _${cls}State();\n'
          '}\n'
          '\n'
          'class _${cls}State extends State<$cls> {\n'
          '  late $model _model;\n'
          '\n'
          '  @override\n'
          '  void setState(VoidCallback callback) {\n'
          '    super.setState(callback);\n'
          '    _model.onUpdate();\n'
          '  }\n'
          '\n'
          '  @override\n'
          '  void initState() {\n'
          '    super.initState();\n'
          '    _model = createModel(context, () => $model());\n'
          '  }\n'
          '\n'
          '  @override\n'
          '  void dispose() {\n'
          '    _model.maybeDispose();\n'
          '\n'
          '    super.dispose();\n'
          '  }\n'
          '\n'
          '  @override\n'
          '  Widget build(BuildContext context) {\n'
          '    return Container(\n'
          '      width: double.infinity,\n'
          '      padding: EdgeInsets.all(16.0),\n'
          '      decoration: BoxDecoration(\n'
          '        color: FlutterFlowTheme.of(context).secondaryBackground,\n'
          '        borderRadius: BorderRadius.circular(12.0),\n'
          '      ),\n'
          '      child: Text(${_q(rawName.trim())}),\n'
          '    );\n'
          '  }\n'
          '}\n';
    } else {
      // With state, like FlutterFlow components: "Ao carregar" works.
      files[p.join(dir, '$snake.dart')] =
          "import 'package:flutter/material.dart';\n"
          '\n'
          'class $cls extends StatefulWidget {\n'
          '  const $cls({super.key});\n'
          '\n'
          '  @override\n'
          '  State<$cls> createState() => _${cls}State();\n'
          '}\n'
          '\n'
          'class _${cls}State extends State<$cls> {\n'
          '  @override\n'
          '  Widget build(BuildContext context) {\n'
          '    return Container(\n'
          '      width: double.infinity,\n'
          '      padding: const EdgeInsets.all(16),\n'
          '      decoration: BoxDecoration(\n'
          '        color: Theme.of(context).colorScheme.surfaceContainerHighest,\n'
          '        borderRadius: BorderRadius.circular(12),\n'
          '      ),\n'
          '      child: Text(${_q(rawName.trim())}),\n'
          '    );\n'
          '  }\n'
          '}\n';
    }
    for (final f in files.keys) {
      if (s.buffers.containsKey(f) && s.buffers[f] != deletedFile || File(f).existsSync()) {
        _message(trf('O arquivo {0} já existe.', [p.relative(f, from: s.root)]));
        return null;
      }
    }
    _commit(
      trf('Novo componente {0}', [cls]),
      {for (final e in files.entries) e.key: _formatter.tryFormat(e.value) ?? e.value},
      selectId: cls,
      currentClass: cls,
    );
    return cls;
  }

  /// Creates a page or component from [model] (a screen of the project
  /// templates), named [rawName] (empty: the model's name), straight from
  /// its code — no AI. Brings the App State variables, sample data and
  /// components it uses; colors follow the project's theme. Returns the
  /// class name, or null (with a message) when it couldn't.
  Future<String?> createFromModel(PageModel model, String rawName) async {
    final lib = _libDir;
    final root = state.root;
    if (lib == null || root == null) return null;
    final ff = isFlutterFlowProject;
    final name = rawName.trim().isEmpty ? model.name : rawName.trim();
    var base = safeIdentifier(pascalCase(asciiFold(name)), type: true);
    if (base.isEmpty) base = model.cls;
    if (RegExp(r'^[0-9]').hasMatch(base)) base = 'M$base';
    String cls;
    String target;
    if (model.component) {
      if (ff && base.endsWith('Widget')) base = base.substring(0, base.length - 6);
      cls = ff ? '${base}Widget' : base;
      target = 'components/${snakeCase(base)}${ff ? '_widget' : ''}.dart';
    } else {
      cls = base.endsWith('Page') ? base : '${base}Page';
      target = 'pages/${snakeCase(cls)}.dart';
    }
    if (state.classes.containsKey(cls)) {
      _message(trf('Já existe uma classe {0}.', [cls]));
      return null;
    }
    // The template's files, in the editor's language like a new project.
    final raw = await loadTemplateFiles(model.template);
    final pt = appLanguage == AppLanguage.pt ? await loadTemplateTranslations() : null;
    final tpl = {
      for (final e in raw.entries)
        if (e.key.startsWith('lib/'))
          e.key.substring(4): pt == null ? e.value : translateTemplate(e.value, pt),
    };
    String libRel(String abs) => p.relative(abs, from: lib).replaceAll(r'\', '/');
    final classFiles = {
      for (final c in state.classes.values)
        if (p.isWithin(lib, c.file)) c.name: libRel(c.file),
    };
    String? themeFile;
    if (!ff) {
      for (final e in state.buffers.entries) {
        if (e.value != deletedFile &&
            p.isWithin(lib, e.key) &&
            e.value.contains('abstract class AppTheme')) {
          themeFile = libRel(e.key);
          break;
        }
      }
    }
    bool exists(String rel) {
      final f = p.normalize(p.join(lib, rel));
      final b = state.buffers[f];
      return b != null && b != deletedFile || File(f).existsSync();
    }

    final usesState = RegExp(r'\bAppState\(\)').hasMatch(tpl[model.file] ?? '');
    if (usesState && appState == null && !ff) enableAppState();
    final plan = planModelImport(
      tpl: tpl,
      file: model.file,
      newClass: cls,
      target: target,
      template: model.template,
      ff: ff,
      classFiles: classFiles,
      exists: exists,
      appStateClass: appStateClass ?? (ff ? 'FFAppState' : 'AppState'),
      appStateFile: appStatePath == null ? 'app_state.dart' : libRel(appStatePath!),
      themeFile: themeFile,
    );
    if (exists(plan.mainFile)) {
      _message(trf('O arquivo {0} já existe.', ['lib/${plan.mainFile}']));
      return null;
    }
    final files = <String, String>{};
    for (final e in plan.files.entries) {
      final f = p.normalize(p.join(lib, e.key));
      final out = _formatter.tryFormat(e.value) ?? e.value;
      if (parseDartFile(f, out).hasErrors) {
        _message(trf('Não consegui montar o modelo ({0}).', [e.key]));
        return null;
      }
      files[f] = out;
    }
    // The App State variables it reads, as the template declares them.
    final tplState = AppStateFile.parse(tpl['app_state.dart'] ?? '');
    for (final f in plan.appStateFields) {
      if (appState?.byName(f) != null) continue;
      final v = tplState?.byName(f);
      if (v != null) {
        appStateAdd(v.name, v.type, v.defaultSource.isEmpty ? 'null' : v.defaultSource);
      }
    }
    _commit(trf('Modelo {0}', [model.name]), files, selectId: cls, currentClass: cls);
    return cls;
  }

  // Import from another project -------------------------------------------

  /// Reads the project at [root] for "Importar de outro projeto". Null (with
  /// a message) when it isn't a Flutter project, is the open one, or is of
  /// the other kind (FlutterFlow / not FlutterFlow).
  Future<ImportSource?> readImportSource(String root) async {
    final open = state.root;
    if (open == null) return null;
    if (p.equals(p.normalize(root), open)) {
      _message(tr('Escolha outro projeto: este é o que está aberto.'));
      return null;
    }
    final pubspec = File(p.join(root, 'pubspec.yaml'));
    if (!pubspec.existsSync() || !Directory(p.join(root, 'lib')).existsSync()) {
      _message(tr('Essa pasta não é um projeto Flutter.'));
      return null;
    }
    final ProjectSnapshot snap;
    try {
      snap = await loadProject(root);
    } catch (e) {
      _message(trf('Não consegui ler o projeto ({0}).', [e]));
      return null;
    }
    final src = importSourceFrom(
      snap,
      await pubspec.readAsString(),
      designFile: const EditorState().isDesignFile,
    );
    if (src.ff != isFlutterFlowProject) {
      _message(
        src.ff
            ? tr('Projeto de outro tipo: só dá para importar entre projetos do mesmo tipo.')
            : tr(
                'O projeto aberto é do FlutterFlow e esse não: só dá para importar entre projetos do mesmo tipo.',
              ),
      );
      return null;
    }
    return src;
  }

  ImportTarget get _importTarget {
    final lib = _libDir!;
    String rel(String abs) => p.relative(abs, from: lib).replaceAll(r'\', '/');
    return ImportTarget(
      packageName: state.pubspec?.name ?? p.basename(state.root!),
      ff: isFlutterFlowProject,
      read: (r) {
        final f = p.normalize(p.join(lib, r));
        final b = state.buffers[f];
        if (b == deletedFile) return null;
        if (b != null) return b;
        final file = File(f);
        return file.existsSync() ? file.readAsStringSync() : null;
      },
      classFiles: {
        for (final c in state.classes.values)
          if (p.isWithin(lib, c.file) && state.buffers[c.file] != deletedFile) c.name: rel(c.file),
      },
      appStateVars: {for (final v in appState?.vars ?? const <AppStateVar>[]) v.name},
      dependencies: state.pubspec?.dependencies ?? const {},
      assetExists: (r) => File(p.join(state.root!, r)).existsSync(),
    );
  }

  /// Whether [item] (of another project) has a name the open project
  /// already uses, or a file where the project has one already.
  bool importNameTaken(ImportItem item) =>
      (item.kind == ImportKind.action
          ? customActions().any((a) => a.name == item.name)
          : state.classes.containsKey(item.name)) ||
      _importTarget.read(item.file) != null;

  /// The name [item] gets when typed as [raw] (empty: its own), following
  /// the project's conventions (`…Widget` in FlutterFlow, `…Page` pages).
  String importName(ImportItem item, String raw) {
    if (raw.trim().isEmpty) return item.name;
    if (item.kind == ImportKind.action) return _camel(raw);
    var base = safeIdentifier(pascalCase(asciiFold(raw)), type: true);
    if (base.isEmpty) return item.name;
    if (RegExp(r'^[0-9]').hasMatch(base)) base = 'W$base';
    if (item.name.endsWith('Widget')) {
      return base.endsWith('Widget') ? base : '${base}Widget';
    }
    if (item.kind == ImportKind.page && item.name.endsWith('Page')) {
      return base.endsWith('Page') ? base : '${base}Page';
    }
    return base;
  }

  /// What importing [item] of [src] brings (see [planProjectImport]).
  ImportPlan planImport(
    ImportSource src,
    ImportItem item, {
    String? newName,
    Set<String> leaveOut = const {},
  }) => planProjectImport(
    src: src,
    item: item,
    target: _importTarget,
    newName: newName,
    leaveOut: leaveOut,
  );

  /// Writes [plan] into the project: its files (one undo step), App State
  /// variables, assets and packages. Returns whether it did.
  Future<bool> applyImport(ImportSource src, ImportPlan plan) async {
    final lib = _libDir;
    final root = state.root;
    if (lib == null || root == null) return false;
    final item = plan.item;
    final taken = item.kind == ImportKind.action
        ? customActions().any((a) => a.name == plan.mainName)
        : state.classes.containsKey(plan.mainName);
    if (taken) {
      _message(trf('Já existe {0} neste projeto. Dê outro nome.', [plan.mainName]));
      return false;
    }
    if (_importTarget.read(plan.mainFile) != null) {
      _message(trf('O arquivo {0} já existe.', ['lib/${plan.mainFile}']));
      return false;
    }
    final files = <String, String>{};
    for (final e in plan.files.entries) {
      final f = p.normalize(p.join(lib, e.key));
      var out = e.value;
      if (f.endsWith('.dart')) {
        out = _formatter.tryFormat(out) ?? out;
        if (parseDartFile(f, out).hasErrors) {
          _message(trf('Não consegui importar ({0}).', ['lib/${e.key}']));
          return false;
        }
      }
      files[f] = out;
    }
    final main = p.normalize(p.join(lib, plan.mainFile));
    final design = item.kind == ImportKind.page || item.kind == ImportKind.component;
    _commit(
      trf('Importar {0}', [plan.mainName]),
      files,
      selectId: design ? plan.mainName : null,
      currentClass: design ? plan.mainName : null,
    );
    // App State variables, as the other project declares them.
    if (plan.appState.isNotEmpty && appState == null && !isFlutterFlowProject) enableAppState();
    for (final v in plan.appState) {
      if (appState?.byName(v.name) != null) continue;
      appStateAdd(
        v.name,
        v.type,
        v.defaultSource.isEmpty ? 'null' : v.defaultSource,
        persisted: v.persisted && appStateCanPersist(v.type),
      );
    }
    // Assets.
    for (final a in plan.assets) {
      final from = File(p.join(src.root, a));
      if (!from.existsSync()) continue;
      final to = File(p.join(root, a));
      await to.parent.create(recursive: true);
      await from.copy(to.path);
      await _rewritePubspec(
        (t) => ensurePubspecAssetDir(t, p.posix.dirname(a)),
        trf('pasta {0}', [p.posix.dirname(a)]),
      );
    }
    // Packages, with the other project's versions.
    for (final pkg in plan.packages) {
      if (pkg.sdk != null) {
        await _rewritePubspec((t) => setSdkDep(t, pkg.name), '${pkg.name}: sdk');
      } else {
        await setDependency(pkg.section, pkg.name, pkg.version ?? 'any');
      }
    }
    if (plan.packages.isNotEmpty) unawaited(pubGet());
    _console.success(trf('{0} importado de {1}.', [plan.mainName, src.packageName]));
    for (final w in plan.warnings) {
      _console.warn(trf('Não importado automaticamente: {0}', [w]));
    }
    if (!design) openCodeFile(main);
    return true;
  }

  String _q(String s) =>
      "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";

  void renamePage(String oldClass, String rawNewName) {
    final s = state;
    final lib = _libDir;
    final info = s.classes[oldClass];
    if (lib == null || info == null) return;
    var base = safeIdentifier(pascalCase(asciiFold(rawNewName)), type: true);
    if (base.isEmpty) return;
    final newClass = oldClass.endsWith('Page') && !base.endsWith('Page') ? '${base}Page' : base;
    if (newClass == oldClass) return;
    if (s.classes.containsKey(newClass)) {
      _message(trf('Já existe uma classe {0}.', [newClass]));
      return;
    }
    final oldFile = info.file;
    final renameFile = p.basenameWithoutExtension(oldFile) == snakeCase(oldClass);
    final newFile = renameFile
        ? p.join(p.dirname(oldFile), '${snakeCase(newClass)}.dart')
        : oldFile;
    final texts = <String, String>{};
    for (final f in s.buffers.keys) {
      final t = s.buffers[f]!;
      if (t == deletedFile) continue;
      var out = renameIdentifier(t, oldClass, newClass);
      if (renameFile) {
        out = retargetImports(
          out,
          filePath: f == oldFile ? newFile : f,
          oldPath: oldFile,
          newPath: newFile,
          packageName: s.projectName,
          libDir: lib,
        );
      }
      if (out != t || f == oldFile) texts[f] = out;
    }
    if (renameFile) {
      texts[newFile] = texts.remove(oldFile)!;
      texts[oldFile] = deletedFile;
    }
    _commit(
      'Renomear $oldClass',
      texts,
      selectId: newClass,
      currentClass: s.currentClass == oldClass ? newClass : null,
    );
  }

  // Page and component folders ------------------------------------------------
  //
  // A folder in Páginas is a real folder of the project: lib/pages/<folder>/
  // and lib/components/<folder>/ (FlutterFlow keeps its page folders right in
  // lib/: lib/<folder>/<page>/<page>_widget.dart). Folders go inside folders,
  // `/` between the levels.

  /// Where new page ([pages]) or component folders are made.
  String folderHome({required bool pages}) {
    final lib = _libDir!;
    if (!pages) return p.join(lib, 'components');
    return isFlutterFlowProject ? lib : p.join(lib, 'pages');
  }

  /// The files or folder that hold [info] and move with it: FlutterFlow's
  /// page folder (`x/x_widget.dart` + `x_model.dart`), else its file and the
  /// FlutterFlow model next to it.
  List<String> folderUnit(WidgetClassInfo info) {
    final s = state;
    final lib = _libDir!;
    final dir = p.dirname(info.file);
    final name = p.basename(dir);
    final stem = p.basenameWithoutExtension(info.file);
    final bases = [lib, p.join(lib, 'pages'), p.join(lib, 'components')];
    if (isFlutterFlowProject && stem == '${name}_widget' && !bases.any((b) => p.equals(b, dir))) {
      bool own(String f) => p.equals(p.dirname(f), dir) && p.basename(f).startsWith('${name}_');
      final inside = <String>[
        for (final e in s.buffers.entries)
          if (e.value != deletedFile && p.isWithin(dir, e.key)) e.key,
        if (Directory(dir).existsSync())
          for (final e in Directory(dir).listSync(recursive: true))
            if (e is File) e.path,
      ];
      if (inside.every(own)) return [dir];
    }
    final out = [info.file];
    if (stem.endsWith('_widget')) {
      final model = p.join(dir, '${stem.substring(0, stem.length - 7)}_model.dart');
      if (s.buffers[model] case final t? when t != deletedFile) out.add(model);
    }
    return out;
  }

  /// The folder [info] is in ('' = none).
  String folderOf(WidgetClassInfo info) {
    final lib = _libDir;
    if (lib == null) return '';
    final at = p.dirname(folderUnit(info).first);
    for (final base in [p.join(lib, info.isPage ? 'pages' : 'components'), lib]) {
      if (_isInside(at, base)) {
        return p.equals(at, base) ? '' : p.posix.joinAll(p.split(p.relative(at, from: base)));
      }
    }
    return '';
  }

  /// The project folder of page ([pages]) or component [folder].
  String folderDir(String folder, {required bool pages}) {
    final lib = _libDir!;
    final rel = p.joinAll(folder.split('/'));
    for (final base in [p.join(lib, pages ? 'pages' : 'components'), lib]) {
      final d = p.join(base, rel);
      if (Directory(d).existsSync()) return d;
    }
    return p.join(folderHome(pages: pages), rel);
  }

  /// Page ([pages]) or component folders with no file in them yet, so a new
  /// folder shows before anything goes in.
  List<String> emptyFolders({required bool pages}) {
    final lib = _libDir;
    if (lib == null) return const [];
    final home = folderHome(pages: pages);
    if (!Directory(home).existsSync()) return const [];
    // lib/ itself (FlutterFlow): its code folders are not page folders.
    const code = {'flutter_flow', 'custom_code', 'backend', 'auth', 'components', 'pages'};
    final out = <String>[];
    try {
      for (final top in Directory(home).listSync().whereType<Directory>()) {
        if (p.equals(home, lib) && code.contains(p.basename(top.path))) continue;
        final all = top.listSync(recursive: true);
        final files = [
          for (final e in all)
            if (e is File) e.path,
        ];
        for (final d in [top, ...all.whereType<Directory>()]) {
          if (files.any((f) => p.isWithin(d.path, f))) continue;
          out.add(p.posix.joinAll(p.split(p.relative(d.path, from: home))));
        }
      }
    } catch (_) {}
    return out;
  }

  /// A folder name that works in import paths: `Minhas Telas` → `minhas_telas`.
  static String folderName(String raw) =>
      asciiFold(raw.trim())
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');

  /// Creates folder [name] inside [parent] ('' = top) among the pages
  /// ([pages]) or components. Null when it worked, else why not.
  String? createFolder(String parent, String name, {required bool pages}) {
    if (state.root == null) return tr('Escolha uma pasta do projeto.');
    final n = folderName(name);
    if (n.isEmpty) return tr('Nome de pasta inválido.');
    final at = parent.isEmpty ? folderHome(pages: pages) : folderDir(parent, pages: pages);
    final error = createProjectPath(p.join(at, n), folder: true);
    // Páginas reads its empty folders again.
    if (error == null) state = state.copyWith(revision: state.revision + 1);
    return error;
  }

  /// Renames page/component [folder]; the imports follow.
  String? renameFolder(String folder, String name, {required bool pages}) {
    final n = folderName(name);
    if (n.isEmpty) return tr('Nome de pasta inválido.');
    return renameProjectPath(folderDir(folder, pages: pages), n);
  }

  /// Moves page/component [cls] into [folder] ('' = out of the folders), with
  /// its model or page folder, and points the imports at the new place.
  /// Null when it worked, else why not.
  String? moveToFolder(String cls, String folder) {
    final s = state;
    final info = s.classes[cls];
    if (s.root == null || info == null || folderOf(info) == folder) return null;
    final unit = folderUnit(info);
    if (unit.any(isEssentialPath)) {
      return tr('O projeto precisa dele neste lugar; não dá para mover.');
    }
    final pages = info.isPage;
    final to = folder.isEmpty ? folderHome(pages: pages) : folderDir(folder, pages: pages);
    final moves = {for (final u in unit) u: p.join(to, p.basename(u))};
    for (final t in moves.values) {
      final taken = FileSystemEntity.typeSync(t) != FileSystemEntityType.notFound;
      if (taken || (s.buffers[t] != null && s.buffers[t] != deletedFile)) {
        return trf('Já existe {0} nessa pasta.', [p.basename(t)]);
      }
    }
    return _relocate(moves, failed: tr('Não foi possível mover: pode estar em uso.'));
  }

  /// Removes page/component [folder]: what is inside goes one folder up
  /// (nothing is deleted). Null when it worked, else why not.
  String? deleteFolder(String folder, {required bool pages}) {
    final s = state;
    final dir = folderDir(folder, pages: pages);
    final up = p.dirname(dir);
    final inside = <String>{
      if (Directory(dir).existsSync())
        for (final e in Directory(dir).listSync()) e.path,
      for (final e in s.buffers.entries)
        if (e.value != deletedFile && p.equals(p.dirname(e.key), dir)) e.key,
    };
    final moves = {for (final f in inside) f: p.join(up, p.basename(f))};
    for (final t in moves.values) {
      if (FileSystemEntity.typeSync(t) != FileSystemEntityType.notFound) {
        return trf('Já existe {0} na pasta de cima.', [p.basename(t)]);
      }
    }
    if (moves.isNotEmpty) {
      final err = _relocate(moves, failed: tr('Não foi possível mover: pode estar em uso.'));
      if (err != null) return err;
    }
    try {
      if (Directory(dir).existsSync()) Directory(dir).deleteSync(recursive: true);
    } catch (_) {
      return tr('Não foi possível excluir a pasta: pode estar em uso.');
    }
    return null;
  }

  /// Where [cls] is still used outside its own code (the app's start,
  /// the login pages, navigations, other pages): file names, or empty.
  List<String> usesOfPage(String cls) {
    final s = state;
    final info = s.classes[cls];
    if (info == null) return const [];
    final word = RegExp('\\b${RegExp.escape(cls)}\\b');
    final out = <String>[];
    for (final e in s.buffers.entries) {
      if (e.value == deletedFile || !e.key.endsWith('.dart')) continue;
      var text = e.value;
      if (p.equals(e.key, info.file)) {
        // Its own class (and State) don't count.
        final spans = [
          info.span,
          for (final c in s.parsed[info.file]?.classes ?? const <WidgetClassInfo>[])
            if (c.name == info.stateClassName) c.span,
        ]..sort((a, b) => b.offset.compareTo(a.offset));
        for (final sp in spans) {
          text = text.replaceRange(sp.offset, sp.end, '');
        }
        // Its State class (`extends State<X>`) goes with it.
        text = text.replaceAll('State<$cls>', '');
      }
      // Imports and comments don't count either.
      text = text
          .replaceAll(RegExp(r'''^import\s+['"][^'"]+['"][^\n]*''', multiLine: true), '')
          .replaceAll(RegExp(r'//[^\n]*'), '');
      if (word.hasMatch(text)) out.add(p.basename(e.key));
    }
    return out;
  }

  /// The files that import [file], without those imports.
  Map<String, String> _withoutImportsOf(String file) {
    final s = state;
    final lib = _libDir;
    final out = <String, String>{};
    if (lib == null) return out;
    final re = RegExp(r'''^import\s+(['"])([^'"]+)\1[^\n]*;[^\n]*\n''', multiLine: true);
    for (final e in s.buffers.entries) {
      if (e.value == deletedFile || p.equals(e.key, file)) continue;
      final text = e.value.replaceAllMapped(re, (m) {
        final r = resolveImport(
          m.group(2)!,
          filePath: e.key,
          packageName: s.projectName,
          libDir: lib,
        );
        return r != null && p.equals(r, file) ? '' : m.group(0)!;
      });
      if (text != e.value) out[e.key] = text;
    }
    return out;
  }

  /// Deletes page/component [cls]. Refused (with the reason) while it is
  /// the app's start, a login page or used by another screen, so the
  /// project never breaks: choose another start page / change those uses
  /// first. Returns whether it was deleted.
  bool deletePage(String cls) {
    final s = state;
    final info = s.classes[cls];
    final lib = _libDir;
    if (info == null || lib == null) return false;
    final auth = authPages;
    if (cls == homeClass || cls == auth.entry || cls == auth.loggedIn) {
      _message(
        trf(
          '{0} é a página inicial ou uma página do login (Banco de dados › Autenticação). '
          'Escolha outra página inicial antes de excluir.',
          [cls],
        ),
      );
      return false;
    }
    final uses = usesOfPage(cls);
    if (uses.isNotEmpty) {
      _message(
        trf('{0} ainda é usada em: {1}. Tire essas navegações/usos antes de excluir.', [
          cls,
          uses.join(', '),
        ]),
      );
      return false;
    }
    final fileClasses = s.parsed[info.file]?.classes.map((c) => c.name).toSet() ?? {};
    final texts = <String, String>{};
    if (fileClasses.length <= 1) {
      texts[info.file] = deletedFile;
      texts.addAll(_withoutImportsOf(info.file));
    } else {
      // The class and its State class, with their doc comments.
      texts[info.file] = removeWidgetClass(s.buffers[info.file]!, cls);
    }
    _commit(trf('Excluir {0}', [cls]), texts);
    return true;
  }

  /// `home:` of MaterialApp. With Supabase login on, the start page is the
  /// login's entry page (Banco de dados › Autenticação shows the same).
  void setHomePage(String cls) {
    final s = state;
    final auth = authPages;
    if (auth.entry != null && auth.loggedIn != null) {
      setAuthPages(entry: cls, loggedIn: auth.loggedIn!);
      return;
    }
    final entry = findAppEntry(s.parsed.values);
    final target = s.classes[cls];
    if (entry.file == null || entry.nodeId == null || target == null) {
      _message(tr('Não encontrei um MaterialApp simples para alterar a página inicial.'));
      return;
    }
    final ok = apply(
      tr('Página inicial'),
      (c) => WidgetOps.setProp(c, entry.nodeId!, 'home', 'const $cls()'),
      file: entry.file,
    );
    if (!ok) return;
    if (!p.equals(entry.file!, target.file)) {
      final src = state.buffers[entry.file!]!;
      final out = ensureImport(src, relativeImport(from: entry.file!, to: target.file));
      if (out != src) _commit('Import', {entry.file!: out}, coalesceKey: 'import');
    }
  }

  String? get homeClass => findAppEntry(state.parsed.values).homeClass;

  // Versions ---------------------------------------------------------------

  /// Bumped when the version list changes (the Versões page listens).
  final versionsRevision = ValueNotifier<int>(0);

  /// Once a day, the project as it is on disk becomes a version.
  Future<void> _dailyVersion() async {
    final store = versions;
    if (store == null || !ref.read(settingsProvider).dailyVersion) return;
    bool gone() => !ref.mounted || versions != store;
    try {
      if (!await store.dailyDue() || gone()) return;
      final d = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final made = await store.save(
        trf('Salvamento automático {0}/{1}/{2}', [two(d.day), two(d.month), d.year]),
        auto: true,
      );
      if (gone()) return;
      if (made != null) {
        _console.info(tr('Versão automática do dia salva (Versões).'));
        versionsRevision.value++;
      }
    } catch (e) {
      if (!gone()) _console.warn(trf('Não foi possível salvar a versão do dia: {0}', [e]));
    }
  }

  /// Saves the open files, then the whole project as a version. Returns
  /// false when nothing changed since the last version.
  Future<bool> saveVersion(String message) async {
    final store = versions;
    if (store == null) return false;
    if (!await save()) throw GitException(tr('Não foi possível salvar os arquivos abertos.'));
    final made = await store.save(message);
    versionsRevision.value++;
    if (made != null) _console.success(trf('Versão salva: {0}', [message.trim()]));
    return made != null;
  }

  /// Puts the project back as it was in [v] and reopens it.
  Future<void> restoreVersion(ProjectVersion v) async {
    final store = versions;
    final root = state.root;
    if (store == null || root == null) return;
    await save();
    await store.restore(v.sha, v.message);
    _console.success(trf('Projeto restaurado para "{0}".', [v.message]));
    await openProject(root);
    setView(EditorView.versions);
    versionsRevision.value++;
  }

  // Project files ------------------------------------------------------------

  /// Saves a file opened in the Files tab: Dart files the editor tracks go
  /// through its buffers (undo, analysis); anything else is written to disk
  /// after a backup.
  Future<void> writeProjectFile(String path, String text, {bool quiet = false}) async {
    final root = state.root;
    if (root == null) return;
    if (state.buffers.containsKey(path)) {
      setFileText(path, text);
      await save();
      return;
    }
    await _backup?.backupBeforeWrite(path);
    await File(path).writeAsString(text);
    if (p.equals(path, p.join(root, 'pubspec.yaml'))) {
      state = state.copyWith(pubspec: PubspecInfo.read(root));
    }
    // Autosaves don't fill the log.
    if (!quiet) _console.success(trf('Salvo: {0}', [p.relative(path, from: root)]));
  }

  // App settings -------------------------------------------------------------

  /// Bumped when app settings change on disk (the page re-reads them).
  final appConfigRevision = ValueNotifier<int>(0);

  /// Platform folders of the open project (build and run only offer these).
  final platforms = ValueNotifier<Set<String>>(const {});

  bool hasPlatform(String platform) => platforms.value.contains(platform);

  AppConfig? readAppConfig() {
    final root = state.root;
    return root == null ? null : AppConfig.read(root);
  }

  String? _readRel(String rel) {
    final f = File(p.join(state.root!, rel));
    return f.existsSync() ? f.readAsStringSync() : null;
  }

  /// Dart files of the project (relative, posix), for package renames.
  List<String> projectDartFiles() {
    final root = state.root!;
    return [
      for (final d in ['lib', 'test', 'integration_test', 'test_driver', 'bin'])
        if (Directory(p.join(root, d)).existsSync())
          for (final f in Directory(p.join(root, d)).listSync(recursive: true).whereType<File>())
            if (f.path.endsWith('.dart')) p.relative(f.path, from: root).replaceAll(r'\', '/'),
    ];
  }

  /// Saves a version, backs up and writes [plan] (pubspec, platform files...),
  /// then reopens the project. Returns the number of files changed.
  Future<int> applyAppConfig(String label, void Function(AppConfigPlan plan) build) async {
    final root = state.root;
    if (root == null) return 0;
    await save();
    final plan = AppConfigPlan(_readRel);
    build(plan);
    if (plan.changes.isEmpty && plan.moves.isEmpty && plan.deletes.isEmpty) return 0;
    try {
      await versions?.save(trf('Antes de: {0}', [label]), auto: true);
    } catch (_) {}
    for (final rel in [...plan.changes.keys, ...plan.moves.keys, ...plan.deletes]) {
      await _backup?.backupBeforeWrite(p.join(root, rel));
    }
    final touched = applyPlan(root, plan);
    _console.success(trf('{0}: {1} arquivo(s) alterado(s).', [label, touched.length]));
    final view = state.view;
    await openProject(root);
    setView(view);
    appConfigRevision.value++;
    return touched.length;
  }

  Future<int> renameProject(String newName) {
    final old = readAppConfig()?.name;
    if (old == null || old == newName) return Future.value(0);
    return applyAppConfig(
      trf('Renomear projeto para {0}', [newName]),
      (plan) => plan.renameProject(old, newName, projectDartFiles()),
    );
  }

  // Android internet permission ----------------------------------------------

  /// Adds `android.permission.INTERNET` to the Android manifest when the
  /// project uses something that goes online and the manifest lacks it
  /// (without it the installed app can't reach the database or the web).
  void ensureInternetPermission() {
    final root = state.root;
    if (root == null) return;
    final file = File(p.join(root, manifestFile));
    if (!file.existsSync()) return;
    final manifest = file.readAsStringSync();
    if (hasInternetPermission(manifest)) return;
    final dart = [
      for (final e in state.buffers.entries)
        if (e.value != deletedFile) e.value,
    ];
    if (!usesInternet(_readRel('pubspec.yaml'), dart)) return;
    final out = withInternetPermission(manifest);
    if (out == manifest) return;
    file.writeAsStringSync(out);
    _console.success(tr('Permissão de internet adicionada ao Android (o app usa a internet).'));
  }

  Future<int> setPackageId(String newId) {
    final old = readAppConfig()?.packageId;
    if (old == null || old == newId) return Future.value(0);
    return applyAppConfig(
      'Pacote $newId',
      (plan) => plan.setPackageId(old, newId, mainActivity: findMainActivity(state.root!)),
    );
  }

  /// Configurações do app › Animações, as the project has them.
  AppAnimations readAppAnimations() => AppAnimations.read(
    helper: state.root == null ? null : _readRel(animationsFile),
    ffNav: state.root == null ? null : _readRel(ffNav),
  );

  /// Whether the page transition lives in FlutterFlow's nav.dart.
  bool get ffPageTransitions {
    final nav = state.root == null ? null : _readRel(ffNav);
    return nav != null && AppAnimations.hasFfDefault(nav);
  }

  /// Saves [a]: the helper file, the page transition (FlutterFlow's
  /// nav.dart or MaterialApp's theme) and, with [existingSheets], every
  /// bottom sheet of the project made to use the app animation.
  Future<int> setAppAnimations(AppAnimations a, {bool existingSheets = false}) =>
      applyAppConfig(tr('Animações'), (plan) {
        plan.set(animationsFile, _animationsHelper(a));
        final nav = plan.text(ffNav);
        if (nav != null && AppAnimations.hasFfDefault(nav)) {
          plan.set(ffNav, a.writeFfNav(nav));
        } else {
          final main = plan.text(ffMain);
          final hooked = main == null ? null : hookPageTransitions(main);
          if (hooked == null) {
            _console.warn(
              'MaterialApp não encontrado em lib/main.dart: adicione '
              'pageTransitionsTheme: loomPageTransitions ao ThemeData.',
            );
          } else if (hooked != main) {
            plan.set(ffMain, hooked);
          }
        }
        if (!existingSheets) return;
        for (final rel in projectDartFiles()) {
          if (!rel.startsWith('lib/') || rel == animationsFile) continue;
          final t = plan.text(rel);
          if (t == null || !t.contains('showModalBottomSheet')) continue;
          final (out, n) = animateBottomSheets(t);
          if (n == 0) continue;
          final uri = p.posix.relative(animationsFile, from: p.posix.dirname(rel));
          plan.set(rel, ensureImport(out, uri));
        }
      });

  /// flutteryx-check.exe next to the running app (tests override it).
  static String? Function() checkExePath = () {
    final f = p.join(p.dirname(Platform.resolvedExecutable), 'flutteryx-check.exe');
    return File(f).existsSync() ? f : null;
  };

  /// What the AI guide says about the open project.
  AiGuideInfo aiGuideInfo() {
    final s = state;
    String rel(String f) => p.relative(f, from: s.root).replaceAll(r'\', '/');
    final colors = projectColors.keys.toList();
    final dot = colors.isEmpty ? -1 : colors.first.lastIndexOf('.');
    return AiGuideInfo(
      projectName: s.projectName,
      flutterFlow: isFlutterFlowProject,
      pages: [for (final c in s.pages) (c.name, rel(c.file))],
      components: [for (final c in s.components) (c.name, rel(c.file))],
      appStateClass: appState?.className ?? (isFlutterFlowProject ? null : 'AppState'),
      appState: [for (final v in appState?.vars ?? const <AppStateVar>[]) (v.name, v.type)],
      colorsClass: dot < 0 ? null : colors.first.substring(0, dot),
      colors: [for (final c in colors) c.substring(dot + 1)],
      supabase: s.pubspec?.dependencies.contains('supabase_flutter') ?? false,
      firebase: firebaseOptions.isNotEmpty,
      checkExe: checkExePath(),
      iconPacks: [for (final x in _iconPacks) (x.classes.map((c) => c.name).join(', '), x.import)],
    );
  }

  bool get aiGuideOptedOut =>
      state.root != null && File(p.join(state.root!, optOutFile)).existsSync();

  bool get hasAiGuide => state.root != null && File(p.join(state.root!, guideFile)).existsSync();

  /// Writes/refreshes the AI guide files (only those that changed), on open
  /// and after each save. Skipped when the project opted out, unless [force]
  /// (which clears the opt-out).
  Future<int> writeAiGuide({bool force = false}) async {
    final root = state.root;
    if (root == null) return 0;
    final out = File(p.join(root, optOutFile));
    if (out.existsSync()) {
      if (!force) return 0;
      out.deleteSync();
    }
    var n = 0;
    try {
      final files = aiGuideFiles(aiGuideInfo(), _readRel);
      for (final e in files.entries) {
        if (_readRel(e.key) == e.value) continue;
        // Synchronous: a few small files, done before the project can close.
        final f = File(p.join(root, e.key));
        f.parent.createSync(recursive: true);
        f.writeAsStringSync(e.value);
        n++;
      }
    } catch (e) {
      _console.warn(trf('Instruções para IA não atualizadas: {0}', [e]));
    }
    return n;
  }

  /// Removes the guide (keeping the rest of CLAUDE.md / AGENTS.md) and
  /// stops writing it for this project.
  Future<void> removeAiGuide() async {
    final root = state.root;
    if (root == null) return;
    for (final name in ['CLAUDE.md', 'AGENTS.md']) {
      final f = File(p.join(root, name));
      if (!f.existsSync()) continue;
      final t = f.readAsStringSync();
      final left = removeBlock(t);
      if (left == null) {
        f.deleteSync();
      } else if (left != t) {
        f.writeAsStringSync(left);
      }
    }
    for (final rel in [guideFile, checkCmdFile, checkShFile]) {
      final f = File(p.join(root, rel));
      if (f.existsSync()) f.deleteSync();
    }
    File(p.join(root, optOutFile))
      ..createSync(recursive: true)
      ..writeAsStringSync(tr('O Flutteryx não gera instruções para IA neste projeto.\n'));
  }

  static const ffMain = 'lib/main.dart';
  static const ffNav = 'lib/flutter_flow/nav/nav.dart';

  /// FlutterFlow launch image settings, or null when the project has none.
  FfSplash? readFfSplash() =>
      state.root == null ? null : FfSplash.read(_readRel(ffMain), _readRel(ffNav));

  NativeSplash? readNativeSplash() {
    if (state.root == null) return null;
    final pub = _readRel('pubspec.yaml') ?? '';
    final has = RegExp(r'^[ \t]+flutter_native_splash:[ \t]*\S', multiLine: true).hasMatch(pub);
    return NativeSplash.read(_readRel, hasPackage: has);
  }

  /// Changes the FlutterFlow launch image ([imageFile] is copied into the
  /// assets), its background [color] (Dart code) and [durationMs].
  Future<int> setFfSplash({String? imageFile, String? color, int? durationMs, double? size}) async {
    String? asset;
    if (imageFile != null) {
      final added = await addAssets([imageFile]);
      if (added.isEmpty) return 0;
      asset = added.single;
    }
    return applyAppConfig(tr('Tela de carregamento'), (plan) {
      final main = plan.text(ffMain);
      if (main != null && durationMs != null) {
        plan.set(ffMain, FfSplash.setDuration(main, durationMs));
      }
      var nav = plan.text(ffNav);
      if (nav == null) return;
      if (asset != null) nav = FfSplash.setImage(nav, asset);
      if (color != null) nav = FfSplash.setColor(nav, color);
      if (size != null) nav = FfSplash.setSize(nav, size);
      plan.set(ffNav, nav);
    });
  }

  /// Writes the flutter_native_splash config and runs its generator.
  Future<bool> setNativeSplash({
    required String colorHex,
    String? imageFile,
    SplashFit? fit,
    Map<String, bool>? platforms,
    String? colorDark,

    /// true: kept in step with the launch screen of the app (marked);
    /// false: the project's own; null: as it is.
    bool? managed,

    /// Leaves the image out (it becomes just a background).
    bool dropImage = false,
  }) async {
    final root = state.root;
    final ns = readNativeSplash();
    if (root == null || ns == null) return false;
    // The generator is a dev dependency: added the first time.
    if (!ns.installed) {
      final sdk = await _projectSdk();
      if (sdk == null) {
        _console.error(S.sdkNotFound);
        return false;
      }
      await save();
      final code = await FlutterCli(
        sdk,
        root,
      ).run(['pub', 'add', 'dev:flutter_native_splash'], _console.add);
      if (code != 0) return false;
    }
    var image = dropImage ? null : ns.image;
    if (imageFile != null) {
      final dir = Directory(p.join(root, 'assets', 'splash'));
      await dir.create(recursive: true);
      final name = freeName(dir.path, p.basename(imageFile));
      await File(imageFile).copy(p.join(dir.path, name));
      image = 'assets/splash/$name';
    }
    await applyAppConfig(tr('Splash nativo'), (plan) {
      var text = ns.write(
        plan.text(ns.file),
        color: colorHex,
        image: image,
        fit: fit,
        platforms: platforms,
        colorDark: colorDark,
      );
      if (managed != null && ns.file != 'pubspec.yaml') {
        text = markNativeSplash(text, managed: managed);
      }
      plan.set(ns.file, text);
    });
    return runDart(['run', 'flutter_native_splash:create']);
  }

  Future<bool> runDart(List<String> args) async {
    final root = state.root;
    final sdk = await _projectSdk();
    if (root == null) return false;
    if (sdk == null) {
      _console.error(S.sdkNotFound);
      return false;
    }
    return await FlutterCli(sdk, root).run(args, _console.add, dart: true) == 0;
  }

  /// App icons (Android, iOS, macOS, Windows) or the web icons from one image.
  Future<int> generateIcons(String imageFile, {required bool web}) async {
    final root = state.root;
    if (root == null) return 0;
    await save();
    try {
      await versions?.save(
        web ? tr('Antes de trocar o ícone da web') : tr('Antes de trocar o ícone'),
        auto: true,
      );
    } catch (_) {}
    final gen = await IconGenerator.fromBytes(await File(imageFile).readAsBytes());
    try {
      final out = web ? await gen.writeWebIcons(root) : await gen.writeAppIcons(root);
      _console.success(
        trf('{0}: {1} imagem(ns) gerada(s).', [
          web ? tr('Ícone da web') : tr('Ícone do app'),
          out.length,
        ]),
      );
      appConfigRevision.value++;
      return out.length;
    } finally {
      gen.dispose();
    }
  }

  /// Runs `flutter create` for [platform], then removes what it adds outside
  /// the platform folder (README, test/widget_test.dart...).
  Future<bool> addPlatform(String platform) async {
    final root = state.root;
    if (root == null) return false;
    // flutter.bat runs through cmd.exe: a pubspec name with & or | would run
    // another command, so only a valid Dart package name goes to flutter create.
    final cfg = AppConfig.read(root);
    final nameError = validatePackageName(cfg.name);
    if (nameError != null) {
      _console.error(
        trf('Nome do pacote inválido no pubspec.yaml ("{0}"): {1}', [cfg.name, nameError]),
      );
      return false;
    }
    final sdk = await _projectSdk();
    if (sdk == null) {
      _console.error(S.sdkNotFound);
      return false;
    }
    await save();
    try {
      await versions?.save(trf('Antes de adicionar {0}', [platform]), auto: true);
    } catch (_) {}
    final extras = [
      'README.md',
      'analysis_options.yaml',
      '.gitignore',
      'test/widget_test.dart',
      'lib/main.dart',
      '.idea',
      '${cfg.name}.iml',
    ];
    bool exists(String rel) => FileSystemEntity.typeSync(p.join(root, rel)) != .notFound;
    final existed = {for (final e in extras) e: exists(e)};
    // Without android, the iOS bundle id gives the app's id.
    final rawId =
        cfg.packageId ??
        RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = ([\w.]+);')
            .firstMatch(_readRel('ios/Runner.xcodeproj/project.pbxproj') ?? '')
            ?.group(1);
    // Same reason: an id outside com.empresa.app is not passed as --org.
    final id = rawId != null && validatePackageId(rawId) == null ? rawId : null;
    final org = id != null && id.contains('.') ? id.substring(0, id.lastIndexOf('.')) : null;
    final code = await FlutterCli(sdk, root).run([
      'create',
      '--platforms=$platform',
      '--project-name',
      cfg.name,
      if (org != null) ...['--org', org],
      '.',
    ], _console.add);
    for (final e in extras) {
      if (existed[e]! || !exists(e)) continue;
      try {
        final path = p.join(root, e);
        FileSystemEntity.isDirectorySync(path)
            ? Directory(path).deleteSync(recursive: true)
            : File(path).deleteSync();
      } catch (_) {}
    }
    // A new android folder gets org.name: keep the project's application id.
    if (code == 0 && platform == 'android' && id != null) {
      final now = AppConfig.read(root).packageId;
      if (now != null && now != id) {
        final plan = AppConfigPlan(_readRel)
          ..setPackageId(now, id, mainActivity: findMainActivity(root));
        applyPlan(root, plan);
      }
    }
    await openProject(root);
    setView(EditorView.appSettings);
    appConfigRevision.value++;
    return code == 0;
  }

  /// Moves the [platform] folder to the backups (recoverable), not deleted.
  Future<bool> removePlatform(String platform) async {
    final root = state.root;
    final backup = _backup;
    if (root == null) return false;
    final dir = Directory(p.join(root, platform));
    if (!dir.existsSync()) return false;
    await save();
    try {
      await versions?.save(trf('Antes de remover {0}', [platform]), auto: true);
    } catch (_) {}
    final target = p.join(
      backup?.projectDir ?? p.join(ref.read(appDataDirProvider), 'backups'),
      'platforms',
      '${DateTime.now().millisecondsSinceEpoch}',
      platform,
    );
    try {
      await Directory(p.dirname(target)).create(recursive: true);
      try {
        await dir.rename(target);
      } on FileSystemException {
        await copyDirectory(dir, Directory(target));
        await dir.delete(recursive: true);
      }
    } catch (e) {
      _console.error(trf('Não foi possível remover {0}: {1}', [platform, e]));
      return false;
    }
    _console.success(trf('Plataforma {0} removida (cópia em {1}).', [platform, target]));
    platforms.value = AppConfig.platformsOf(root);
    appConfigRevision.value++;
    return true;
  }

  // Save -------------------------------------------------------------------

  void _scheduleAutoSave() {
    if (!ref.read(settingsProvider).autoSave) return;
    _autoSave?.cancel();
    _autoSave = Timer(const Duration(seconds: 1), save);
  }

  Future<bool> save() async {
    final s = state;
    if (s.root == null) return false;
    // Saving is when the project reaches the disk: Android gets the
    // internet permission it now needs.
    try {
      ensureInternetPermission();
    } catch (_) {}
    final dirty = s.dirtyFiles.toList();
    if (dirty.isEmpty) return true;
    final formatOnSave = ref.read(settingsProvider).formatOnSave;
    // What was written, per file (deletedFile = removed); buffer text before
    // formatting, to merge into the state as it is after the awaits.
    final wrote = <String, String>{};
    final before = <String, String>{};
    final written = <String>[];
    // The buffers are re-read here: the user may edit while files are
    // written, and a formatted buffer must be parsed again, or the next edit
    // would use the offsets of the unformatted text and land in the wrong place.
    void merge() {
      final cur = state;
      final disk = {...cur.disk};
      final buffers = {...cur.buffers};
      final parsed = {...cur.parsed};
      wrote.forEach((f, out) {
        if (out == deletedFile) {
          disk.remove(f);
          if (buffers[f] == deletedFile) buffers.remove(f);
          return;
        }
        disk[f] = out;
        final old = before[f]!;
        if (out != old && buffers[f] == old) {
          buffers[f] = out;
          parsed[f] = parseDartFile(f, out, projectWidgets: cur.widgetNames);
          _undo.replaceLastAfter(f, old, out);
        }
      });
      state = cur.copyWith(
        disk: disk,
        buffers: buffers,
        parsed: parsed,
        revision: cur.revision + 1,
      );
    }

    try {
      for (final f in dirty) {
        final text = s.buffers[f]!;
        await _backup?.backupBeforeWrite(f);
        if (text == deletedFile) {
          final file = File(f);
          if (await file.exists()) await file.delete();
          wrote[f] = deletedFile;
          continue;
        }
        var out = text;
        if (formatOnSave && (s.formatted[f] ?? false)) {
          out = _formatter.tryFormat(out) ?? out;
        }
        final file = File(f);
        await file.parent.create(recursive: true);
        await file.writeAsString(out, flush: true);
        before[f] = text;
        wrote[f] = out;
        written.add(f);
      }
    } catch (e) {
      if (!ref.mounted) return false;
      _console.error(trf('Erro ao salvar: {0}', [e]));
      _message(trf('Erro ao salvar: {0}', [e]));
      merge();
      return false;
    }
    // The editor was closed while the files were written (they are on disk).
    if (!ref.mounted) return true;
    merge();
    _fixSelection();
    _console.success(
      trf('Salvo: {0}', [written.map((f) => p.relative(f, from: s.root)).join(', ')]),
    );
    unawaited(analyzeProject(afterSave: true));
    // New pages, components, App State or colors reach the AI guide.
    if (ref.read(settingsProvider).aiGuide) await writeAiGuide();
    await onSaved?.call();
    return true;
  }

  int _analysisRun = 0;
  Timer? _analyzeTimer;
  bool _analyzeAgain = false;

  /// Analyzes again soon: changes close together (an AI editing many files,
  /// several saves) make a single run, and a run never overlaps another
  /// (the next one starts when it ends, with the latest code).
  void scheduleAnalyze({Duration delay = const Duration(milliseconds: 1500)}) {
    _analyzeTimer?.cancel();
    _analyzeTimer = Timer(delay, () {
      if (!ref.mounted) return;
      if (analyzing.value) {
        _analyzeAgain = true;
        return;
      }
      unawaited(analyzeProject());
    });
  }

  /// True while the project is being checked (the problems balloon shows
  /// it).
  final analyzing = ValueNotifier<bool>(false);

  /// The live check (Dart analysis server) is starting for this project:
  /// the cold `dart analyze` waits for it (and runs if it fails).
  bool liveCheckPending = false;

  /// The live check publishes the problems: after a save only `pub get`
  /// runs here when needed.
  bool liveCheckActive = false;

  /// `dart analyze lib` in the background; results feed the issues badge.
  /// [afterSave]: new errors compared to before are blamed on the last edit
  /// (offers "Desfazer"). With the live check on, the analysis server
  /// already follows the changes: only missing packages are fetched, unless
  /// [full] ("Verificar tudo de novo").
  Future<void> analyzeProject({bool afterSave = false, bool full = false}) async {
    if (!full && (liveCheckPending || liveCheckActive)) {
      await _ensurePackages();
      return;
    }
    final before = _console.analyzerProblems.where((x) => x.severity == 'error').length;
    // Only the latest run of the project still open may publish results
    // (a big project can take a minute; the user may open another meanwhile).
    final run = ++_analysisRun;
    final sdk = await _projectSdk();
    if (!ref.mounted) return;
    final root = state.root;
    if (sdk == null || root == null) return;
    analyzing.value = true;
    // Packages first: missing ones would show up as hundreds of errors.
    await _ensurePackages();
    if (run != _analysisRun) return;
    try {
      final dart = p.join(sdk.root, 'bin', Platform.isWindows ? 'dart.bat' : 'dart');
      final r = await Process.run(
        dart,
        ['analyze', '--format=machine', 'lib'],
        workingDirectory: root,
        runInShell: true,
      );
      final problems = <Problem>[];
      for (final line in '${r.stdout}\n${r.stderr}'.split('\n')) {
        final parts = line.trim().split('|');
        if (parts.length < 8) continue;
        problems.add(
          Problem(
            file: parts[3],
            line: int.tryParse(parts[4]) ?? 0,
            column: int.tryParse(parts[5]) ?? 0,
            message: parts.sublist(7).join('|'),
            severity: parts[0].toLowerCase(),
            source: 'analyzer',
            code: parts[2].toLowerCase(),
          ),
        );
      }
      if (run != _analysisRun || state.root == null || !p.equals(state.root!, root)) return;
      final errors = problems.where((x) => x.severity == 'error').length;
      // Errors of packages not downloaded: get them and check again.
      if (problems.any(_missingPackage) && await _ensurePackages(force: true)) {
        if (run == _analysisRun) {
          analyzing.value = false;
          await analyzeProject(afterSave: afterSave);
        }
        return;
      }
      _console.setAnalyzerProblems(problems, causedByEdit: afterSave && errors > before);
      if (afterSave && errors > before) {
        _console.error(
          trf('{0} ({1} erro(s)) — veja Problemas.', [S.compileErrorsAfterEdit, errors]),
        );
      }
    } catch (_) {
    } finally {
      if (run == _analysisRun) analyzing.value = false;
      if (_analyzeAgain && run == _analysisRun) {
        _analyzeAgain = false;
        scheduleAnalyze(delay: const Duration(milliseconds: 200));
      }
    }
  }

  /// Syntax problems of loaded files.
  List<Problem> get syntaxProblems => [
    for (final f in state.parsed.values)
      for (final e in f.syntaxErrors)
        Problem(file: f.path, line: e.line, column: e.column, message: e.message, offset: e.offset),
    ...layoutProblems,
  ];

  (Object, List<Problem>)? _layoutCache;

  /// Lists and fields with no limit on a side they fill (a ListView straight
  /// in a Row): the app throws there. Listed in "Erros"; clicking one selects
  /// the widget so it can be fixed or deleted.
  List<Problem> get layoutProblems {
    final parsed = state.parsed;
    final cached = _layoutCache;
    if (cached != null && identical(cached.$1, parsed)) return cached.$2;
    final out = <Problem>[];
    for (final f in parsed.values) {
      for (final cls in f.classes) {
        final root = cls.root;
        if (root == null) continue;
        for (final u in unboundedLayouts(root)) {
          final at = u.node.span.offset;
          final before = f.source.substring(0, at.clamp(0, f.source.length));
          final line = '\n'.allMatches(before).length + 1;
          final column = at - (before.lastIndexOf('\n') + 1) + 1;
          out.add(
            Problem(
              file: f.path,
              line: line,
              column: column,
              message: unboundedMessage(u),
              offset: at,
              source: 'layout',
            ),
          );
        }
      }
    }
    _layoutCache = (parsed, out);
    return out;
  }

  int get undoDepth => _undo.length;
}

final editorProvider = NotifierProvider<EditorController, EditorState>(EditorController.new);

/// Reads pub.dev icon packages (dep, folder) — runs in a background isolate.
List<IconPack?> _readIconPackages(List<(String, String)> deps) => [
  for (final (dep, dir) in deps) readPackageIconPack(dep, dir),
];
