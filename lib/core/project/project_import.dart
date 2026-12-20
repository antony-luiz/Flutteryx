// A page, component, custom action or custom widget of another project
// brought into the open one ("Importar de outro projeto"), with everything it
// needs to work: the files it imports (components, models, custom code, data
// types, helpers), the App State variables it reads, the packages and assets
// it uses, the FlutterFlow routes of the pages it brings and the texts of its
// translations. What the open project already has is used as it is; the
// pages it opens can be left out (their navigation is taken away).

import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../app_state/app_state_codec.dart';
import '../edits/flow_vars.dart';
import '../edits/rename.dart';
import '../model/loom_node.dart';
import 'flutter_project.dart';
import 'pubspec_deps.dart';

enum ImportKind { page, component, action, widget }

/// Something of the other project that can be imported.
class ImportItem {
  const ImportItem(this.kind, this.name, this.file);
  final ImportKind kind;

  /// Class (pages, components, custom widgets) or function (custom actions).
  final String name;

  /// Its file, inside `lib/` (`/` separators).
  final String file;
}

/// The other project, read for importing.
class ImportSource {
  ImportSource({
    required this.root,
    required this.packageName,
    required this.files,
    required this.pubspec,
    required this.items,
    this.classes = const {},
    this.themeSource,
  });

  final String root;
  final String packageName;

  /// Its `.dart` files (path inside `lib/` → text).
  final Map<String, String> files;
  final String pubspec;
  final List<ImportItem> items;

  /// Its widget classes by name (to draw the previews).
  final Map<String, WidgetClassInfo> classes;

  /// `theme:` of its MaterialApp (previews in its colors).
  final String? themeSource;

  /// Its theme file with the colors (FlutterFlow's, or the AppTheme of a
  /// Flutteryx project), for the previews.
  String? get paletteSource =>
      files['flutter_flow/flutter_flow_theme.dart'] ?? files['theme/app_theme.dart'];

  /// Whether it comes from FlutterFlow.
  bool get ff => isFlutterFlowSource(files);
}

/// [snap] (another project, read by [loadProject]) for importing.
/// [designFile]: whether a widget class in that file is one of its pages or
/// components (not a support file).
ImportSource importSourceFrom(
  ProjectSnapshot snap,
  String pubspec, {
  required bool Function(String file) designFile,
}) {
  final lib = p.join(snap.root, 'lib');
  String rel(String f) => p.relative(f, from: lib).replaceAll(r'\', '/');
  final files = {for (final f in snap.files.values) rel(f.path): f.source};
  final items = <ImportItem>[];
  for (final f in snap.files.values) {
    final r = rel(f.path);
    if (r == 'main.dart' || r.endsWith('/index.dart') || r == 'index.dart') continue;
    if (r.startsWith('custom_code/actions/')) {
      for (final a in customActionsIn(f.source)) {
        items.add(ImportItem(ImportKind.action, a.name, r));
      }
      continue;
    }
    for (final c in f.classes) {
      if (r.startsWith('custom_code/widgets/')) {
        items.add(ImportItem(ImportKind.widget, c.name, r));
      } else if (designFile(f.path)) {
        items.add(ImportItem(c.isPage ? ImportKind.page : ImportKind.component, c.name, r));
      }
    }
  }
  items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return ImportSource(
    root: snap.root,
    packageName: snap.pubspec.name,
    files: files,
    pubspec: pubspec,
    items: items,
    classes: {
      for (final f in snap.files.values)
        for (final c in f.classes) c.name: c,
    },
    themeSource: findAppEntry(snap.files.values).themeSource,
  );
}

/// Whether [libFiles] (path inside `lib/` → text) are a FlutterFlow project.
bool isFlutterFlowSource(Map<String, String> libFiles) =>
    libFiles.containsKey('flutter_flow/flutter_flow_theme.dart') ||
    (libFiles['app_state.dart']?.contains('class FFAppState') ?? false);

/// The open project, as the planner sees it.
class ImportTarget {
  const ImportTarget({
    required this.packageName,
    required this.ff,
    required this.read,
    required this.classFiles,
    required this.appStateVars,
    required this.dependencies,
    required this.assetExists,
  });

  final String packageName;
  final bool ff;

  /// Text of a file inside `lib/`, null when it doesn't have it.
  final String? Function(String libRel) read;

  /// Widget classes it has → their file inside `lib/`.
  final Map<String, String> classFiles;
  final Set<String> appStateVars;

  /// Packages of its pubspec (any section).
  final Set<String> dependencies;

  /// Whether it has the asset [rel] (`assets/images/x.png`).
  final bool Function(String rel) assetExists;
}

/// An App State variable to add (as the other project declares it).
class ImportStateVar {
  const ImportStateVar(this.name, this.type, this.defaultSource, this.persisted);
  final String name;
  final String type;
  final String defaultSource;
  final bool persisted;
}

/// A package to add to the pubspec.
class ImportPackage {
  const ImportPackage(this.name, this.section, {this.version, this.sdk});
  final String name;
  final DepSection section;

  /// The other project's constraint (hosted packages).
  final String? version;

  /// `flutter` for SDK packages (flutter_localizations…).
  final String? sdk;
}

/// What importing an item does.
class ImportPlan {
  ImportPlan({required this.item, required this.mainFile, required this.mainName});

  final ImportItem item;

  /// Where the item goes and its name there (renamed when taken).
  final String mainFile;
  final String mainName;

  /// Files to write inside `lib/` (new ones and the ones it changes).
  final files = <String, String>{};

  /// New files by kind, for the confirmation (path inside `lib/`).
  final created = <String, ImportKind?>{};

  /// What the project already has and will be used (names or paths).
  final reused = <String>{};

  /// Pages the item opens that the project doesn't have (class → file):
  /// brought along unless left out.
  final pages = <String, String>{};

  final appState = <ImportStateVar>[];
  final packages = <ImportPackage>[];

  /// Assets to copy (`assets/…`, from the other project's folder).
  final assets = <String>[];

  /// Translation texts (FlutterFlow) brought along.
  final translations = <String>[];

  /// Colors of the FlutterFlow theme brought along.
  final themeColors = <String>[];

  /// What couldn't be brought automatically.
  final warnings = <String>[];
}

const _skippedFiles = {'main.dart', 'app_state.dart'};
const _sdkPackages = {'flutter', 'flutter_test', 'flutter_localizations', 'flutter_web_plugins'};

/// Plans importing [item] of [src] into [target]. [newName]: the item's
/// name in the project (when its own is taken). [leaveOut]: pages (class
/// names of [ImportPlan.pages]) not to bring; their navigation goes away.
ImportPlan planProjectImport({
  required ImportSource src,
  required ImportItem item,
  required ImportTarget target,
  String? newName,
  Set<String> leaveOut = const {},
}) {
  final files = src.files;
  final decls = {for (final e in files.entries) e.key: declarationsIn(e.value)};
  final pageFiles = {
    for (final i in src.items)
      if (i.kind == ImportKind.page) i.file: i.name,
  };
  final kindOf = {for (final i in src.items) i.file: i.kind};

  // Renaming the item: its classes, the FlutterFlow model and route, and the
  // files next to it named after it.
  final idRenames = <String, String>{};
  final pathMap = <String, String>{};
  var mainName = item.name;
  if (newName != null && newName != item.name) {
    mainName = newName;
    idRenames[item.name] = newName;
    final oldBase = _base(item.name);
    final newBase = _base(newName);
    if (item.name.endsWith('Widget') && newName.endsWith('Widget')) {
      idRenames['${oldBase}Model'] = '${newBase}Model';
    }
    final stem = _stem(item.file);
    final newStem = item.kind == ImportKind.action
        ? snakeCase(newName)
        : snakeCase(item.kind == ImportKind.page && !src.ff ? newName : newBase);
    final dir = p.posix.dirname(item.file);
    final renameDir = p.posix.basename(dir) == stem;
    for (final f in files.keys) {
      if (p.posix.dirname(f) != dir || !p.posix.basename(f).startsWith(stem)) continue;
      final rest = p.posix.basename(f).substring(stem.length);
      if (!const {'.dart', '_widget.dart', '_model.dart'}.contains(rest)) continue;
      final newDir = renameDir ? p.posix.join(p.posix.dirname(dir), newStem) : dir;
      pathMap[f] = p.posix.normalize(p.posix.join(newDir, '$newStem$rest'));
    }
  }
  String to(String f) => pathMap[f] ?? f;

  final plan = ImportPlan(item: item, mainFile: to(item.file), mainName: mainName);

  // Walk: each file brought looks at what it uses of the files it imports.
  final copy = <String>{};
  final appended = <String, List<String>>{}; // existing file → declarations added
  final skippedPages = <String, String>{}; // file → class
  final usedFields = <String>{};
  final queue = <(String file, String text)>[];
  void bring(String f) {
    if (copy.add(f)) queue.add((f, files[f]!));
  }

  bring(item.file);
  while (queue.isNotEmpty) {
    final (f, text) = queue.removeLast();
    final code = _withoutComments(text);
    final words = _words(code);
    for (final g in _visible(f, files, src.packageName)) {
      if (g == f || _skippedFiles.contains(g)) continue;
      final used = decls[g]!.where(words.contains).toSet();
      if (used.isEmpty) continue;
      if (copy.contains(g) || skippedPages.containsKey(g)) continue;
      final kind = kindOf[g];
      final existing = target.read(to(g));
      if (existing != null) {
        if (kind != null) {
          plan.reused.add(to(g));
          continue;
        }
        // FlutterFlow's own files: the project's version is used.
        if (_frameworkFile(g)) {
          final have = declarationsIn(existing);
          for (final d in used.where((d) => !have.contains(d))) {
            plan.warnings.add(trf('{0} em lib/{1}', [d, g]));
          }
          continue;
        }
        // A helper file the project has too: the declarations it lacks.
        final have = declarationsIn(existing, private: true);
        final all = declarationsIn(files[g]!, private: true);
        final added = appended.putIfAbsent(g, () => []);
        final todo = [...used.where((d) => !have.contains(d) && !added.contains(d))];
        while (todo.isNotEmpty) {
          final d = todo.removeLast();
          if (added.contains(d)) continue;
          final body = declarationSource(files[g]!, d);
          if (body == null) continue;
          added.add(d);
          queue.add((g, body));
          // Its helpers in the same file.
          final inner = _words(_withoutComments(body));
          for (final o in all) {
            if (o != d && inner.contains(o) && !have.contains(o) && !added.contains(o)) {
              todo.add(o);
            }
          }
        }
        if (added.isEmpty) appended.remove(g);
        if (added.isEmpty && used.any(have.contains)) plan.reused.add(g);
        continue;
      }
      // The same class somewhere else in the project.
      final elsewhere = [for (final d in used) ?target.classFiles[d]];
      if (elsewhere.isNotEmpty) {
        pathMap.putIfAbsent(g, () => elsewhere.first);
        plan.reused.add(elsewhere.first);
        continue;
      }
      final page = pageFiles[g];
      if (page != null && g != item.file) {
        plan.pages[page] = g;
        if (leaveOut.contains(page)) {
          skippedPages[g] = page;
          continue;
        }
      }
      bring(g);
    }
    // App State variables it reads.
    for (final name in appStateFieldsIn(text)) {
      if (usedFields.add(name)) {
        // Data types of the variable.
        final v = AppStateFile.parse(files['app_state.dart'] ?? '')?.byName(name);
        if (v == null) continue;
        for (final w in _words(v.type)) {
          for (final e in decls.entries) {
            if (!e.value.contains(w) || _skippedFiles.contains(e.key)) continue;
            if (target.read(to(e.key)) != null) continue;
            if (target.classFiles.containsKey(w)) continue;
            bring(e.key);
          }
        }
      }
    }
  }

  // The item's model of FlutterFlow is a file of its own the walk brought;
  // the page files of the item's sibling pages too. Now the texts.
  final stateFile = AppStateFile.parse(files['app_state.dart'] ?? '');
  for (final name in usedFields.toList()..sort()) {
    if (target.appStateVars.contains(name)) {
      plan.reused.add('App State: $name');
      continue;
    }
    final v = stateFile?.byName(name);
    if (v == null) {
      plan.warnings.add(trf('Variável do App State {0}', [name]));
      continue;
    }
    plan.appState.add(ImportStateVar(v.name, v.type, v.defaultSource, v.persisted));
  }

  final stripClasses = skippedPages.values.toSet();
  final stripFiles = skippedPages.keys.toSet();
  String fix(String from, String text) {
    var out = _retargetDirectives(
      text,
      from: from,
      to: to(from),
      map: to,
      srcPackage: src.packageName,
      targetPackage: target.packageName,
      drop: stripFiles,
    );
    for (final cls in stripClasses) {
      out = stripNavigationTo(out, cls);
    }
    for (final e in idRenames.entries) {
      if (RegExp('\\b${e.key}\\b').hasMatch(out)) out = renameIdentifier(out, e.key, e.value);
    }
    return out;
  }

  for (final f in copy) {
    var text = fix(f, files[f]!);
    if (f == item.file && newName != null && newName != item.name) {
      final base = _base(newName);
      text = text
          .replaceFirstMapped(
            RegExp(r"(static\s+String\s+routeName\s*=\s*)'[^']*'"),
            (m) => "${m[1]}'${_lowerFirst(base)}'",
          )
          .replaceFirstMapped(
            RegExp(r"(static\s+String\s+routePath\s*=\s*)'[^']*'"),
            (m) => "${m[1]}'/${_lowerFirst(base)}'",
          );
    }
    plan.files[to(f)] = text;
    plan.created[to(f)] = kindOf[f];
  }
  for (final e in appended.entries) {
    final have = target.read(e.key)!;
    final add = [for (final d in e.value) fix(e.key, declarationSource(files[e.key]!, d)!)]
        .join('\n\n');
    plan.files[e.key] = '${have.trimRight()}\n\n$add\n';
    plan.reused.add(e.key);
  }

  // Barrels (index.dart…) that export what was brought.
  final barrels = <String, List<String>>{};
  for (final e in files.entries) {
    if (copy.contains(e.key)) continue;
    for (final m in _exportRe.allMatches(e.value)) {
      final r = _resolve(e.key, m[2]!, src.packageName);
      if (r == null || !copy.contains(r)) continue;
      var line = fix(e.key, m[0]!);
      // A custom action in a file with others: only it is exported (the
      // others may be in the project already).
      if (r == item.file && item.kind == ImportKind.action) {
        final shown = RegExp(r'\bshow\s+([\w\s,]+);').firstMatch(m[0]!)?[1];
        if (shown != null && !shown.split(',').map((s) => s.trim()).contains(item.name)) continue;
        line = line.replaceFirst(RegExp(r'\s+show\s+[\w\s,]+;'), ' show $mainName;');
      }
      (barrels[e.key] ??= []).add(line);
    }
  }
  // A custom action its project didn't export: exported here, so it can be
  // called (`actions.x(…)`).
  const actionsIndex = 'custom_code/actions/index.dart';
  if (item.kind == ImportKind.action &&
      !(barrels[actionsIndex]?.any((l) => RegExp('\\b$mainName\\b').hasMatch(l)) ?? false)) {
    final rel = p.posix.relative(plan.mainFile, from: p.posix.dirname(actionsIndex));
    (barrels[actionsIndex] ??= []).add("export '$rel' show $mainName;");
  }
  final importedByCopies = <String>{
    for (final f in copy)
      for (final m in _directiveRe.allMatches(files[f]!)) ?_resolve(f, m[3]!, src.packageName),
  };
  for (final e in barrels.entries) {
    final have = plan.files[e.key] ?? target.read(e.key);
    if (have == null && !importedByCopies.contains(e.key) && e.key != actionsIndex) continue;
    final lines = [
      for (final l in e.value)
        if (have == null || !have.contains(l.split(RegExp(r'\s'))[1])) l,
    ];
    if (lines.isEmpty) continue;
    plan.files[e.key] = have == null
        ? '${lines.join('\n')}\n'
        : '${have.trimRight()}\n${lines.join('\n')}\n';
    if (have != null) plan.reused.add(e.key);
  }

  // FlutterFlow routes of the pages brought.
  if (src.ff && target.ff) {
    const nav = 'flutter_flow/nav/nav.dart';
    final srcNav = files[nav];
    var navText = plan.files[nav] ?? target.read(nav);
    if (srcNav != null && navText != null) {
      for (final f in copy) {
        final cls = pageFiles[f];
        if (cls == null) continue;
        final route = ffRouteOf(srcNav, cls);
        if (route == null) {
          plan.warnings.add(trf('Rota da página {0}', [cls]));
          continue;
        }
        var r = route;
        for (final e in idRenames.entries) {
          r = r.replaceAll(RegExp('\\b${e.key}\\b'), e.value);
        }
        final withRoute = insertFfRoute(navText!, r);
        if (withRoute == null) {
          plan.warnings.add(trf('Rota da página {0}', [cls]));
        } else {
          navText = withRoute;
        }
      }
      if (navText != (plan.files[nav] ?? target.read(nav))) plan.files[nav] = navText!;
    }

    // Translations (FFLocalizations getText).
    const intl = 'flutter_flow/internationalization.dart';
    final srcIntl = files[intl];
    final targetIntl = target.read(intl);
    if (srcIntl != null && targetIntl != null) {
      final entries = <String>[];
      for (final f in copy) {
        for (final m in RegExp(r"getText\(\s*'([^']+)'").allMatches(files[f]!)) {
          final key = m[1]!;
          if (targetIntl.contains("'$key':") || plan.translations.contains(key)) continue;
          final entry = translationEntryOf(srcIntl, key);
          if (entry == null) continue;
          entries.add(entry);
          plan.translations.add(key);
        }
      }
      if (entries.isNotEmpty) {
        final out = addTranslationEntries(targetIntl, entries);
        if (out == null) {
          plan.warnings.add(tr('Textos traduzidos'));
          plan.translations.clear();
        } else {
          plan.files[intl] = out;
        }
      }
    }
  }

  // Packages.
  final deps = readDeps(src.pubspec);
  final pkgs = <String>{
    for (final f in plan.files.keys)
      for (final m in RegExp(r'''['"]package:(\w+)/''').allMatches(plan.files[f]!)) m[1]!,
  }..removeAll({target.packageName, src.packageName});
  for (final name in pkgs.toList()..sort()) {
    if (target.dependencies.contains(name)) continue;
    final d = deps.where((d) => d.name == name).firstOrNull;
    if (d != null && d.source == DepSource.sdk) {
      plan.packages.add(ImportPackage(name, d.section, sdk: 'flutter'));
    } else if (d != null && d.source == DepSource.hosted) {
      plan.packages.add(ImportPackage(name, d.section, version: d.version));
    } else if (_sdkPackages.contains(name)) {
      plan.packages.add(ImportPackage(name, DepSection.dependencies, sdk: 'flutter'));
    } else if (d != null) {
      plan.warnings.add(trf('Pacote {0} ({1})', [name, d.detail ?? d.source.name]));
    } else if (name != 'flutter') {
      plan.packages.add(ImportPackage(name, DepSection.dependencies));
    }
  }

  // Assets.
  final assets = <String>{
    for (final f in copy)
      for (final m in RegExp(r'''['"](assets/[^'"$\s]+\.\w+)['"]''').allMatches(files[f]!)) m[1]!,
  };
  for (final a in assets.toList()..sort()) {
    if (!target.assetExists(a)) plan.assets.add(a);
  }

  // Theme colors of FlutterFlow the project's theme lacks.
  if (src.ff && target.ff) {
    const theme = 'flutter_flow/flutter_flow_theme.dart';
    final before = target.read(theme) ?? '';
    var have = before;
    final fields = <String>{
      for (final f in plan.files.keys)
        for (final m in RegExp(
          r'FlutterFlowTheme\.of\(context\)\.(\w+)',
        ).allMatches(plan.files[f]!))
          m[1]!,
    };
    for (final f in fields.toList()..sort()) {
      if (RegExp('\\b$f\\b').hasMatch(have)) continue;
      final added = addFfThemeColor(have, files[theme] ?? '', f);
      if (added == null) {
        plan.warnings.add(trf('Cor do tema {0}', [f]));
      } else {
        have = added;
        plan.themeColors.add(f);
      }
    }
    if (have != before) plan.files[theme] = have;
  }
  return plan;
}

/// [theme] (the project's flutter_flow_theme.dart) with the color [name] of
/// [source] (the other project's): declared in `FlutterFlowTheme` and set in
/// each theme class (light, dark). Null when [source] doesn't have it.
String? addFfThemeColor(String theme, String source, String name) {
  if (!RegExp('^\\s*late Color $name;', multiLine: true).hasMatch(source)) return null;
  // Class bodies: from `class X …{` to the next top-level class.
  Map<String, (int, int)> classes(String s) {
    final starts = RegExp(
      r'^(?:abstract\s+)?class\s+(\w+)[^{]*\{',
      multiLine: true,
    ).allMatches(s).toList();
    return {
      for (var i = 0; i < starts.length; i++)
        starts[i][1]!: (starts[i].end, i + 1 < starts.length ? starts[i + 1].start : s.length),
    };
  }

  final srcClasses = classes(source);
  var out = theme;
  // From the last class up, so the offsets before stay valid.
  for (final entry in classes(theme).entries.toList().reversed) {
    final (start, end) = entry.value;
    final body = out.substring(start, end);
    final abstract = entry.key == 'FlutterFlowTheme';
    final last = RegExp(
      abstract ? r'^[ \t]*late Color \w+;[^\n]*' : r'^[ \t]*late Color \w+ =[^;]*;[^\n]*',
      multiLine: true,
    ).allMatches(body).lastOrNull;
    if (last == null) continue;
    String? line;
    if (abstract) {
      line = '  late Color $name;';
    } else {
      final sc = srcClasses[entry.key] ?? srcClasses['LightModeTheme'];
      if (sc == null) continue;
      line = RegExp(
        '^[ \\t]*late Color $name\\s*=[^;]*;',
        multiLine: true,
      ).firstMatch(source.substring(sc.$1, sc.$2))?[0]?.trimLeft();
      if (line == null) continue;
      line = '  $line';
    }
    final at = start + last.end;
    out = '${out.substring(0, at)}\n$line${out.substring(at)}';
  }
  return out == theme ? null : out;
}

// ---------------------------------------------------------------- helpers

/// FlutterFlow's generated support files (the open project's are used).
bool _frameworkFile(String f) =>
    (f.startsWith('flutter_flow/') && f != 'flutter_flow/custom_functions.dart') ||
    f.startsWith('backend/schema/util/') ||
    f.startsWith('auth/');

String _base(String cls) =>
    cls.endsWith('Widget') && cls.length > 6 ? cls.substring(0, cls.length - 6) : cls;

String _lowerFirst(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

/// `planos/planos_widget.dart` → `planos`; `pages/home_page.dart` → `home_page`.
String _stem(String file) {
  final b = p.posix.basenameWithoutExtension(file);
  return b.endsWith('_widget') ? b.substring(0, b.length - 7) : b;
}

final _directiveRe = RegExp(r'''^\s*(import|export|part)\s+(['"])([^'"]+)\2''', multiLine: true);
final _exportRe = RegExp(r'''^export\s+(['"])([^'"]+)\1[^;]*;''', multiLine: true);

/// Path inside `lib/` that [uri] (in file [from]) points to, or null for
/// `dart:` and other packages.
String? _resolve(String from, String uri, String package) {
  if (uri.startsWith('dart:')) return null;
  if (uri.startsWith('package:')) {
    final prefix = 'package:$package/';
    return uri.startsWith(prefix) ? p.posix.normalize(uri.substring(prefix.length)) : null;
  }
  if (uri.startsWith('/')) return p.posix.normalize(uri.substring(1));
  return p.posix.normalize(p.posix.join(p.posix.dirname(from), uri));
}

/// Files whose declarations [f] sees: what it imports, and what those
/// export (index.dart files).
Set<String> _visible(String f, Map<String, String> files, String package) {
  final out = <String>{};
  void add(String g) {
    if (!out.add(g)) return;
    final text = files[g];
    if (text == null) return;
    for (final m in _directiveRe.allMatches(text)) {
      if (m[1] != 'export') continue;
      final r = _resolve(g, m[3]!, package);
      if (r != null && files.containsKey(r)) add(r);
    }
  }

  for (final m in _directiveRe.allMatches(files[f] ?? '')) {
    final r = _resolve(f, m[3]!, package);
    if (r != null && files.containsKey(r)) add(r);
  }
  return out;
}

String _withoutComments(String s) =>
    s.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ').replaceAll(RegExp(r'//[^\n]*'), ' ');

Set<String> _words(String s) => {for (final m in RegExp(r'[A-Za-z_]\w*').allMatches(s)) m[0]!};

final _declRe = RegExp(
  r'^(?:(?:abstract|sealed|base|final|interface|mixin)\s+)*(?:class|enum|mixin|extension|typedef)\s+(\w+)'
  r'|^(?!(?:import|export|part|library|return|if|for|while|switch)\b)'
  r'(?:(?:final|const|late|var|static)\s+)*[A-Za-z_][\w<>?,\s\[\]]*?\s+(\w+)\s*(?:<[^>()]*>)?\s*(?:\(|=|;)',
  multiLine: true,
);

/// Top-level names declared in [source] (classes, enums, functions,
/// variables…).
Set<String> declarationsIn(String source, {bool private = false}) {
  final code = _withoutComments(source);
  final out = <String>{};
  for (final m in _declRe.allMatches(code)) {
    final n = m[1] ?? m[2];
    if (n != null && (private || !n.startsWith('_'))) out.add(n);
  }
  return out;
}

/// Source of the top-level declaration [name] in [source] (with its doc
/// comment and annotations), or null.
String? declarationSource(String source, String name) {
  final re = RegExp(
    '^(?:(?:abstract|sealed|base|final|interface|mixin)\\s+)*(?:class|enum|mixin|extension|typedef)\\s+$name\\b'
    '|^(?!(?:import|export|part|library)\\b)[A-Za-z_][\\w<>?,\\s\\[\\]]*?\\s+$name\\s*(?:<[^>()]*>)?\\s*(?:\\(|=)',
    multiLine: true,
  );
  final m = re.firstMatch(source);
  if (m == null) return null;
  var start = m.start;
  // Doc comments and annotations just above it.
  final lines = source.substring(0, start).split('\n');
  lines.removeLast();
  while (lines.isNotEmpty) {
    final l = lines.last.trim();
    if (l.startsWith('///') || l.startsWith('@')) {
      start -= lines.removeLast().length + 1;
    } else {
      break;
    }
  }
  // Up to the end of its body: `{…}` or `;`, whichever comes first at depth 0.
  var depth = 0;
  for (var i = source[m.end - 1] == '(' ? m.end - 1 : m.end; i < source.length; i++) {
    final ch = source[i];
    if (ch == "'" || ch == '"') {
      i = _skipString(source, i);
      continue;
    }
    if (ch == '/' && i + 1 < source.length && source[i + 1] == '/') {
      final nl = source.indexOf('\n', i);
      i = nl < 0 ? source.length : nl;
      continue;
    }
    if (ch == '(' || ch == '[' || ch == '{') depth++;
    if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
      if (depth == 0 && ch == '}') {
        // `=> {…};` / a map: a `;` may follow.
        var j = i + 1;
        while (j < source.length && (source[j] == ' ' || source[j] == '\t')) {
          j++;
        }
        final end = j < source.length && source[j] == ';' ? j + 1 : i + 1;
        if (_bodyEnds(source, m.end, i)) return source.substring(start, end);
      }
    }
    if (ch == ';' && depth == 0) return source.substring(start, i + 1);
  }
  return null;
}

/// Whether the `}` at [close] ends the declaration that starts at [from]
/// (a function or class body, not a `{…}` default inside the parameters).
bool _bodyEnds(String s, int from, int close) {
  var depth = 0;
  for (var i = close; i >= from; i--) {
    final ch = s[i];
    if (ch == '}') depth++;
    if (ch == '{') {
      depth--;
      if (depth == 0) {
        // What's before the opening brace: `)`, `async`, a class header…
        final before = s.substring(from, i).trimRight();
        return !before.endsWith('(') && !before.endsWith(',');
      }
    }
  }
  return true;
}

int _skipString(String s, int i) {
  final q = s[i];
  final triple = s.startsWith(q * 3, i);
  if (triple) {
    final end = s.indexOf(q * 3, i + 3);
    return end < 0 ? s.length : end + 2;
  }
  for (var j = i + 1; j < s.length; j++) {
    if (s[j] == r'\') {
      j++;
      continue;
    }
    if (s[j] == q || s[j] == '\n') return j;
  }
  return s.length;
}

/// App State variables [source] reads (`FFAppState().x`, `addToX`…).
Set<String> appStateFieldsIn(String source) {
  final out = <String>{};
  final re = RegExp(
    r'(?:\b(?:FF)?AppState\(\)|\bAppState\.watch\(context\)|context\.watch<(?:FF)?AppState>\(\))'
    r'\s*\.\s*(\w+)',
  );
  for (final m in re.allMatches(source)) {
    final name = m[1]!;
    if (name == 'update' || name == 'notifyListeners' || name == 'watch') continue;
    final list = RegExp(
      r'^(?:addTo|removeFrom|removeAtIndexFrom|insertAtIndexIn|clear)([A-Z]\w*)$|^update([A-Z]\w*)AtIndex$',
    ).firstMatch(name);
    if (list != null) {
      final f = list[1] ?? list[2]!;
      out.add(f[0].toLowerCase() + f.substring(1));
    } else {
      out.add(name);
    }
  }
  return out;
}

/// [text] with its imports and exports pointing where the files went.
String _retargetDirectives(
  String text, {
  required String from,
  required String to,
  required String Function(String) map,
  required String srcPackage,
  required String targetPackage,
  required Set<String> drop,
}) {
  final re = RegExp(
    r'''^(\s*)(import|export|part)\s+(['"])([^'"]+)\3[^;]*;[ \t]*\r?\n?''',
    multiLine: true,
  );
  return text.replaceAllMapped(re, (m) {
    final uri = m[4]!;
    final r = _resolve(from, uri, srcPackage);
    if (r == null) return m[0]!;
    if (drop.contains(r)) return '';
    final dest = map(r);
    final String nu;
    if (uri.startsWith('package:')) {
      nu = 'package:$targetPackage/$dest';
    } else if (uri.startsWith('/')) {
      nu = '/$dest';
    } else {
      final dir = p.posix.dirname(to);
      nu = p.posix.relative(dest, from: dir == '.' ? '' : dir);
    }
    if (nu == uri) return m[0]!;
    return m[0]!.replaceFirst(uri, nu);
  });
}

/// [src] with every navigation to page [cls] taken out (`Navigator.…`,
/// FlutterFlow's `context.pushNamed(X.routeName…)`): as a statement it goes
/// away (a comment says why), in `=> …` it becomes `null`.
String stripNavigationTo(String src, String cls) {
  var out = src;
  var from = 0;
  final start = RegExp(r'Navigator\.\w+|context\.(?:push|go)Named(?:Auth)?');
  final target = RegExp('\\b$cls(?:\\(|\\.route)');
  while (true) {
    final m = start.firstMatch(out.substring(from));
    if (m == null) break;
    final at = from + m.start;
    final open = out.indexOf('(', at + m[0]!.length);
    if (open < 0) break;
    var depth = 0;
    var end = -1;
    for (var i = open; i < out.length; i++) {
      final ch = out[i];
      if (ch == "'" || ch == '"') {
        i = _skipString(out, i);
        continue;
      }
      if (ch == '(') depth++;
      if (ch == ')') {
        depth--;
        if (depth == 0) {
          end = i + 1;
          break;
        }
      }
    }
    if (end < 0) break;
    if (!target.hasMatch(out.substring(at, end))) {
      from = end;
      continue;
    }
    var s = at;
    final before = out.substring(0, s).trimRight();
    if (before.endsWith('await')) s = out.lastIndexOf('await', s);
    final arrow = out.substring(0, s).trimRight().endsWith('=>');
    final after = out.substring(end).trimLeft();
    if (!arrow && after.startsWith(';')) {
      final semi = out.indexOf(';', end) + 1;
      out = '${out.substring(0, s)}// $cls was not imported.${out.substring(semi)}';
      from = s;
    } else {
      out = '${out.substring(0, s)}null${out.substring(end)}';
      from = s + 4;
    }
  }
  return out;
}

/// Index just past the `)` that closes the `(` at [open].
int _closeParen(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    final ch = s[i];
    if (ch == "'" || ch == '"') {
      i = _skipString(s, i);
      continue;
    }
    if (ch == '(' || ch == '{' || ch == '[') depth++;
    if (ch == ')' || ch == '}' || ch == ']') {
      depth--;
      if (depth == 0) return i + 1;
    }
  }
  return -1;
}

/// A route in the list (`FFRoute(name: …`), not the class' constructor.
final _routeRe = RegExp(r'FFRoute\((?=\s*name:)');

/// The `FFRoute(…)` of page [cls] in a FlutterFlow nav.dart.
String? ffRouteOf(String nav, String cls) {
  for (final m in _routeRe.allMatches(nav)) {
    final end = _closeParen(nav, m.end - 1);
    if (end < 0) continue;
    final route = nav.substring(m.start, end);
    if (RegExp('name:\\s*$cls\\.routeName').hasMatch(route)) return route;
  }
  return null;
}

/// [nav] with [route] after its last `FFRoute(…)` (null when there is none
/// or the page has one already).
String? insertFfRoute(String nav, String route) {
  final name = RegExp(r'name:\s*(\w+)\.routeName').firstMatch(route)?[1];
  if (name != null && RegExp('name:\\s*$name\\.routeName').hasMatch(nav)) return nav;
  final all = _routeRe.allMatches(nav).toList();
  if (all.isEmpty) return null;
  final end = _closeParen(nav, all.last.end - 1);
  if (end < 0) return null;
  // After its comma (the last route may have none).
  final comma = _commaAfter(nav, end);
  final head = comma < 0 ? '${nav.substring(0, end)},' : nav.substring(0, comma + 1);
  final tail = nav.substring(comma < 0 ? end : comma + 1);
  return '$head\n$route,$tail';
}

/// Index of the `,` right after [from] (spaces skipped), or -1.
int _commaAfter(String s, int from) {
  var i = from;
  while (i < s.length && (s[i] == ' ' || s[i] == '\t')) {
    i++;
  }
  return i < s.length && s[i] == ',' ? i : -1;
}

/// `'key': {…}` of a FlutterFlow translation in internationalization.dart.
String? translationEntryOf(String intl, String key) {
  final m = RegExp("'${RegExp.escape(key)}':\\s*\\{").firstMatch(intl);
  if (m == null) return null;
  final end = _closeParen(intl, m.end - 1);
  return end < 0 ? null : intl.substring(m.start, end);
}

/// [intl] with [entries] added to its `kTranslationsMap` (null when it
/// doesn't have it).
String? addTranslationEntries(String intl, List<String> entries) {
  final m = RegExp(r'kTranslationsMap\s*=\s*<Map<String, Map<String, String>>>\[').firstMatch(intl);
  if (m == null) return null;
  final block = '\n  // Imported\n  {\n${entries.map((e) => '    $e,').join('\n')}\n  },';
  return '${intl.substring(0, m.end)}$block${intl.substring(m.end)}';
}
