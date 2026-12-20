import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../assets/media_player.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/code/text_checks.dart';
import '../code/code_editor.dart';
import '../code/lsp_controller.dart' show filesRevealRequest;
import '../code/code_tabs.dart';
import '../code/code_workspace.dart';
import '../code/project_search_panel.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../../app/ui_kit.dart';
import '../editor/widgets.dart';
import '../settings/settings_controller.dart';

import '../../app/i18n.dart';

/// Asks the Arquivos tab to create a file (false) or a folder (true) in its
/// current folder; the int makes each request new.
final filesCreateRequest = ValueNotifier<(bool, int)?>(null);

/// Folders never shown (generated, caches, VCS).
const _hiddenDirs = {
  'build',
  '.dart_tool',
  '.git',
  '.idea',
  '.vscode',
  '.vs',
  '.gradle',
  '.fvm',
  'Pods',
  '.symlinks',
  'ephemeral',
  'node_modules',
  '.pub-cache',
};

const _imageExts = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp', '.ico'};

const _textExts = {
  '.dart', '.yaml', '.yml', '.json', '.md', '.txt', '.xml', '.gradle', '.kts', '.kt', '.java', //
  '.swift', '.m', '.h', '.cpp', '.cc', '.c', '.cmake', '.plist', '.html', '.css', '.js', '.ts',
  '.properties', '.gitignore', '.metadata', '.iml', '.arb', '.svg', '.rc', '.manifest', '.sh',
  '.bat', '.ps1', '.toml', '.lock', '.xcconfig', '.pbxproj', '.storyboard', '.env', '.csv',
  '.sql', '.ini', '.cfg', '.pro', '.entitlements', '.xcscheme', '.xcworkspacedata', '',
};

/// Text files larger than this are not opened in the editor.
const _maxTextBytes = 2 * 1024 * 1024;

IconData _iconFor(String path, {required bool dir, required bool open}) {
  if (dir) return open ? TablerIcons.folder_open : TablerIcons.folder;
  final ext = p.extension(path).toLowerCase();
  if (ext == '.dart') return TablerIcons.code;
  if (_imageExts.contains(ext) || ext == '.svg') return TablerIcons.photo;
  final media = mediaKindOf(path);
  if (media != null) return media == MediaKind.audio ? TablerIcons.music : TablerIcons.movie;
  if (ext == '.yaml' || ext == '.yml' || ext == '.json') return TablerIcons.braces;
  if (_textExts.contains(ext)) return TablerIcons.file_text;
  return TablerIcons.file;
}

/// Folders by name: what is inside them (android → the Android robot). Null:
/// the Flutter logo.
const _folderIcons = <String, IconData?>{
  'android': TablerIcons.brand_android,
  'ios': TablerIcons.device_mobile,
  'macos': TablerIcons.device_laptop,
  'web': TablerIcons.world,
  'windows': TablerIcons.device_desktop,
  'linux': TablerIcons.terminal_2,
  'lib': null,
  'flutter_flow': null,
  'assets': TablerIcons.photo_video,
  'images': TablerIcons.photo_video,
  'res': TablerIcons.photo_video,
  'fonts': TablerIcons.typography,
  'test': TablerIcons.flask,
  'integration_test': TablerIcons.flask,
  'custom_code': TablerIcons.bolt,
  'actions': TablerIcons.bolt,
  'widgets': TablerIcons.puzzle,
  'components': TablerIcons.puzzle,
  'pages': TablerIcons.app_window,
  'auth': TablerIcons.lock,
  'backend': TablerIcons.database,
  'models': TablerIcons.braces,
  'l10n': TablerIcons.language,
  '.flutteryx': TablerIcons.adjustments_horizontal,
};

/// Generated or rarely edited: shown faded.
const _quietDirs = {'flutter_flow', 'gradle', '.flutteryx', 'Flutter', 'Runner.xcodeproj'};

/// Files by name, then by extension. Null: the Flutter logo.
IconData? _fileIcon(String path) {
  final name = p.basename(path);
  switch (name) {
    case 'pubspec.yaml' || 'pubspec.lock':
      return null;
    case 'main.dart':
      return TablerIcons.player_play;
    case 'app_state.dart':
      return TablerIcons.braces;
    case 'AndroidManifest.xml':
      return TablerIcons.brand_android;
    case 'Info.plist':
      return TablerIcons.device_mobile;
    case 'analysis_options.yaml':
      return TablerIcons.list_check;
    case 'proguard-rules.pro':
      return TablerIcons.shield;
  }
  final ext = p.extension(path).toLowerCase();
  if (ext == '.gradle' || name.endsWith('.gradle.kts')) return TablerIcons.tool;
  if (ext == '.properties') return TablerIcons.settings;
  if (ext == '.kt' || ext == '.java' || ext == '.swift') return TablerIcons.code;
  if (ext == '.md') return TablerIcons.file_text;
  return _iconFor(path, dir: false, open: false);
}

/// The icon of a row of the tree (folder or file), as a widget.
Widget _rowIcon(String path, {required bool dir, required bool open, required Color color}) {
  final name = p.basename(path);
  final IconData? icon = dir
      ? (_folderIcons.containsKey(name)
            ? _folderIcons[name]
            : _iconFor(path, dir: true, open: open))
      : _fileIcon(path);
  return SizedBox(
    width: 16,
    child: icon == null ? FlutterGlyph(size: 14, color: color) : Icon(icon, size: 15, color: color),
  );
}

/// `.flutteryx/shortcuts.json` of the project at [root]: what the user pinned
/// to ATALHOS.
File shortcutsFile(String root) => File(p.join(root, '.flutteryx', 'shortcuts.json'));

/// The files and folders pinned to ATALHOS (absolute paths, in order). The
/// file keeps them relative to the project (`lib/pages`).
List<String> readShortcuts(String root) {
  try {
    final list = jsonDecode(shortcutsFile(root).readAsStringSync());
    if (list is! List) return const [];
    return [
      for (final x in list)
        if (x is String && x.isNotEmpty) p.normalize(p.join(root, x)),
    ];
  } catch (_) {
    return const [];
  }
}

/// Saves the pinned [paths]; no file when there are none.
void writeShortcuts(String root, List<String> paths) {
  final f = shortcutsFile(root);
  try {
    if (paths.isEmpty) {
      if (f.existsSync()) f.deleteSync();
      return;
    }
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(
      const JsonEncoder.withIndent('  ')
          .convert([for (final x in paths) p.relative(x, from: root).replaceAll(r'\', '/')]),
    );
  } catch (_) {}
}

/// Nonce of the last search request the code page opened (one each).
int? _searchSeen;

/// Código: the project's shortcuts (main, app state, custom code) above the
/// whole folder tree; code and text files open in an editor, images in a
/// viewer.
class FilesPage extends ConsumerStatefulWidget {
  const FilesPage({super.key});

  @override
  ConsumerState<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends ConsumerState<FilesPage> {
  final _open = <String>{};
  String? _selected;

  /// Where "+ Novo arquivo / Nova pasta" creates: the folder clicked last, or
  /// the selected file's folder (lib/ at first).
  String? _folder;

  /// The code file opened from elsewhere ("Editar código", a problem…) last seen.
  String? _seenCodeFile;

  /// The search across the code replaces the tree.
  bool _searching = false;
  bool _replace = false;

  /// ATALHOS open, and its groups (Custom actions…) opened by hand.
  bool _shortcuts = true;
  final _openGroups = <String>{};

  @override
  void initState() {
    super.initState();
    filesRevealRequest.addListener(_onReveal);
    filesCreateRequest.addListener(_onCreate);
    projectSearchRequest.addListener(_onSearch);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onReveal();
      _onCreate();
      _onSearch();
    });
  }

  @override
  void dispose() {
    filesRevealRequest.removeListener(_onReveal);
    filesCreateRequest.removeListener(_onCreate);
    projectSearchRequest.removeListener(_onSearch);
    super.dispose();
  }

  /// Ctrl+Shift+F / the magnifier: the search replaces the tree.
  void _onSearch() {
    final r = projectSearchRequest.value;
    if (r == null || r.$2 == _searchSeen || !mounted) return;
    _searchSeen = r.$2;
    setState(() {
      _searching = true;
      _replace = r.$1;
    });
  }

  /// Selects [path] and opens its folders.
  void _show(String path, String root) {
    _selected = path;
    _folder = p.dirname(path);
    var dir = p.dirname(path);
    while (p.isWithin(root, dir)) {
      _open.add(dir);
      dir = p.dirname(dir);
    }
  }

  void _onCreate() {
    final r = filesCreateRequest.value;
    final root = ref.read(editorProvider).root;
    if (r == null || root == null || !mounted) return;
    filesCreateRequest.value = null;
    _create(_target(root), folder: r.$1);
  }

  /// A file to show (a problem's, a definition's): selected, its folders open.
  void _onReveal() {
    final path = filesRevealRequest.value;
    final root = ref.read(editorProvider).root;
    if (path == null || root == null || !mounted) return;
    filesRevealRequest.value = null;
    setState(() => _show(path, root));
  }

  String _q = '';
  int _rev = 0;

  List<FileSystemEntity> _children(String dir) {
    try {
      final list = Directory(dir).listSync(followLinks: false).where((e) {
        final name = p.basename(e.path);
        return !(e is Directory && _hiddenDirs.contains(name));
      }).toList();
      list.sort((a, b) {
        final da = a is Directory, db = b is Directory;
        if (da != db) return da ? -1 : 1;
        return p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase());
      });
      return list;
    } catch (_) {
      return const [];
    }
  }

  /// Right click on a file or folder.
  Future<void> _menu(FileSystemEntity e, Offset at) async {
    Widget item(IconData icon, String label) => Row(
      children: [
        Icon(icon, size: 16),
        const SizedBox(width: 10),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    );
    final size = MediaQuery.sizeOf(context);
    final choice = await showMenu<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
      items: [
        if (e is Directory) ...[
          PopupMenuItem(
            value: 'file',
            height: 34,
            child: item(TablerIcons.file_plus, tr('Novo arquivo')),
          ),
          PopupMenuItem(
            value: 'folder',
            height: 34,
            child: item(TablerIcons.folder_plus, tr('Nova pasta')),
          ),
          const PopupMenuDivider(height: 9),
        ],
        _pins.contains(e.path)
            ? PopupMenuItem(
                value: 'unpin',
                height: 34,
                child: item(TablerIcons.pin, tr('Remover dos atalhos')),
              )
            : PopupMenuItem(
                value: 'pin',
                height: 34,
                child: item(TablerIcons.pin, tr('Adicionar aos atalhos')),
              ),
        PopupMenuItem(
          value: 'explorer',
          height: 34,
          child: item(TablerIcons.folder_open, tr('Abrir no Explorador de Arquivos')),
        ),
        // lib/, main.dart and pubspec.yaml keep their names.
        if (!ref.read(editorProvider.notifier).isEssentialPath(e.path) &&
            !p.equals(e.path, p.join(ref.read(editorProvider).root!, 'lib')))
          PopupMenuItem(
            value: 'rename',
            height: 34,
            child: item(TablerIcons.forms, tr('Renomear')),
          ),
        PopupMenuItem(value: 'delete', height: 34, child: item(TablerIcons.trash, S.delete)),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'file' || 'folder':
        await _create(e.path, folder: choice == 'folder');
      case 'pin' || 'unpin':
        _pin(e.path, on: choice == 'pin');
      case 'rename':
        await _rename(e.path);
      case 'explorer':
        await Process.run('explorer', e is Directory ? [e.path] : ['/select,', e.path]);
      case 'delete':
        await _delete(e);
    }
  }

  /// The files and folders pinned to ATALHOS (absolute), saved in the project.
  List<String> _pins = const [];
  String? _pinsRoot;

  /// Pins [path] to ATALHOS, or takes it out.
  void _pin(String path, {required bool on}) {
    final root = ref.read(editorProvider).root!;
    setState(() {
      _pins = on ? [..._pins, path] : [..._pins.where((x) => x != path)];
      _shortcuts = true;
    });
    writeShortcuts(root, _pins);
  }

  /// After a rename or delete: the pins follow [moved] (null: gone).
  void _movePins(String root, String? Function(String) moved) {
    final next = [for (final x in _pins) ?moved(x)];
    if (next.length == _pins.length && next.indexed.every((e) => e.$2 == _pins[e.$1])) return;
    _pins = next;
    writeShortcuts(root, _pins);
  }

  /// Asks the new name of [path]; the imports that point at it follow it.
  Future<void> _rename(String path) async {
    final root = ref.read(editorProvider).root!;
    final name = await showTextInput(
      context,
      trf('Renomear {0}', [p.basename(path)]),
      initial: p.basename(path),
      action: tr('Renomear'),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final error = ref.read(editorProvider.notifier).renameProjectPath(path, name);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (error != null) {
      messenger?.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    final target = p.join(p.dirname(path), name.trim());
    String moved(String f) => p.equals(f, path) || p.isWithin(path, f)
        ? p.normalize(p.join(target, p.relative(f, from: path)))
        : f;
    setState(() {
      final open = _open.map(moved).toList();
      _open
        ..clear()
        ..addAll(open);
      if (_selected != null) _selected = moved(_selected!);
      if (_folder != null) _folder = moved(_folder!);
      _movePins(root, moved);
      _rev++;
    });
    // Outside lib/ nothing is fixed: say where the old name is still used.
    final rel = p.relative(path, from: root).replaceAll(r'\', '/');
    final pubspec = File(p.join(root, 'pubspec.yaml'));
    if (pubspec.existsSync() && pubspec.readAsStringSync().contains(rel)) {
      messenger?.showSnackBar(
        SnackBar(content: Text(trf('O pubspec.yaml ainda usa o nome antigo: {0}', [rel]))),
      );
    }
  }

  /// Asks the name of a new file or folder inside [dir] and creates it; a
  /// new file is opened.
  Future<void> _create(String dir, {required bool folder}) async {
    final root = ref.read(editorProvider).root!;
    final rel = p.relative(dir, from: root);
    final name = await showTextInput(
      context,
      folder ? tr('Nova pasta') : tr('Novo arquivo'),
      hint: folder ? tr('ex.: servicos') : tr('ex.: utils.dart'),
      action: S.create,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final path = p.join(dir, name.trim());
    final error = ref.read(editorProvider.notifier).createProjectPath(path, folder: folder);
    if (error != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() {
      if (rel != '.') _open.add(dir);
      var d = p.dirname(dir);
      while (p.isWithin(root, d)) {
        _open.add(d);
        d = p.dirname(d);
      }
      if (folder) {
        _open.add(path);
        _folder = path;
      } else {
        _selected = path;
        _folder = dir;
      }
      _rev++;
    });
  }

  /// The folder "+" creates in, as the menu shows it (`lib/`).
  String _target(String root) {
    final dir = _folder ?? (_selected != null ? p.dirname(_selected!) : p.join(root, 'lib'));
    return Directory(dir).existsSync() ? dir : root;
  }

  /// Asks first, saying what would break; the item goes to the Recycle Bin.
  /// A custom action or widget leaves with its export and imports (Ctrl+Z
  /// brings it back).
  Future<void> _delete(FileSystemEntity e) async {
    final ctrl = ref.read(editorProvider.notifier);
    final groups = ref.read(editorProvider).codeFiles;
    for (final (group, delete) in [
      ('Custom actions', ctrl.deleteCustomAction),
      ('Custom widgets', ctrl.deleteCustomWidget),
    ]) {
      if (!(groups[group] ?? const []).contains(e.path)) continue;
      final name = p.basenameWithoutExtension(e.path);
      final ok = await confirm(
        context,
        trf('Excluir {0}?', [name]),
        tr('Dá para desfazer com Ctrl+Z enquanto o projeto estiver aberto.'),
      );
      if (!ok || !mounted) return;
      delete(e.path);
      setState(() {
        if (_selected == e.path) _selected = null;
        _movePins(ref.read(editorProvider).root!, (x) => x == e.path ? null : x);
        _rev++;
      });
      return;
    }
    final importers = ctrl.importersOf(e.path);
    final body = [
      e is Directory
          ? tr('A pasta e tudo o que há nela vão para a Lixeira.')
          : tr('O arquivo vai para a Lixeira.'),
      if (ctrl.isEssentialPath(e.path)) tr('Sem isso o projeto deixa de funcionar.'),
      if (importers.isNotEmpty)
        trf('Ainda é usado por: {0}. O projeto vai mostrar erros até você corrigir.', [
          importers.join(', '),
        ]),
    ].join('\n\n');
    final ok = await confirm(context, trf('Excluir {0}?', [p.basename(e.path)]), body);
    if (!ok || !mounted) return;
    final done = await ctrl.deleteProjectPath(e.path);
    if (!mounted) return;
    if (!done) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(tr('Não foi possível excluir: pode estar em uso.'))));
      return;
    }
    bool inside(String f) => p.equals(f, e.path) || p.isWithin(e.path, f);
    setState(() {
      _open.removeWhere(inside);
      if (_selected != null && inside(_selected!)) _selected = null;
      _movePins(ref.read(editorProvider).root!, (x) => inside(x) ? null : x);
      _rev++;
    });
  }

  /// Files whose name matches the search (walks the tree once).
  List<File> _search(String root) {
    final q = _q.toLowerCase();
    final out = <File>[];
    void walk(String dir, int depth) {
      if (depth > 12 || out.length >= 300) return;
      for (final e in _children(dir)) {
        if (e is Directory) {
          walk(e.path, depth + 1);
        } else if (e is File && p.basename(e.path).toLowerCase().contains(q)) {
          out.add(e);
        }
      }
    }

    walk(root, 0);
    return out;
  }

  /// [_target] relative to the project, with a slash (`lib/`, `/` for the root).
  String _where(String root) {
    final rel = p.relative(_target(root), from: root);
    return rel == '.' ? '/' : '${rel.replaceAll(r'\', '/')}/';
  }

  /// Right click on a custom function (they share one file): delete it.
  Future<void> _functionMenu(String name, Offset at) async {
    final size = MediaQuery.sizeOf(context);
    final choice = await showMenu<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
      items: [
        PopupMenuItem(
          value: 'delete',
          height: 34,
          child: Row(
            children: [
              const Icon(TablerIcons.trash, size: 16),
              const SizedBox(width: 10),
              Text(S.delete),
            ],
          ),
        ),
      ],
    );
    if (choice != 'delete' || !mounted) return;
    final ok = await confirm(
      context,
      trf('Excluir {0}?', [name]),
      tr('Dá para desfazer com Ctrl+Z enquanto o projeto estiver aberto.'),
    );
    if (ok) ref.read(editorProvider.notifier).deleteCustomFunction(name);
  }

  /// Opens [path] beside the tree (and tells the editor it is the open file).
  void _openFile(String path, String root) {
    setState(() => _show(path, root));
    _seenCodeFile = path;
    ref.read(editorProvider.notifier).openCodeFile(path);
  }

  /// How many items a folder of code holds (custom actions, components…),
  /// shown beside it; null for the others.
  int? _count(String dir) {
    final name = p.basename(dir);
    final parent = p.basename(p.dirname(dir));
    final code = (name == 'actions' || name == 'widgets') && parent == 'custom_code';
    if (!code && name != 'components' && name != 'pages') return null;
    final n = _children(dir).where((e) {
      final b = p.basename(e.path);
      return e is Directory || (b.endsWith('.dart') && b != 'index.dart');
    }).length;
    return n == 0 ? null : n;
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final root = ref.watch(editorProvider.select((s) => s.root));
    if (root == null) return const SizedBox.shrink();
    final groups = ref.watch(editorProvider.select((s) => s.codeFiles));
    final codeFile = ref.watch(editorProvider.select((s) => s.codeFile));
    final ctrl = ref.read(editorProvider.notifier);
    if (_pinsRoot != root) {
      _pinsRoot = root;
      _pins = readShortcuts(root);
    }
    // A file opened from elsewhere ("Editar código", a problem): selected here.
    if (codeFile != null && codeFile != _seenCodeFile) {
      _seenCodeFile = codeFile;
      _show(codeFile, root);
    }
    // At first: main.dart.
    if (_selected == null && codeFile == null && _rev == 0) {
      final main = p.join(root, 'lib', 'main.dart');
      if (File(main).existsSync()) _show(main, root);
    }
    final rows = <Widget>[];

    Widget line({
      required int depth,
      required Widget icon,
      required String label,
      bool? open,
      int? count,
      bool selected = false,
      bool quiet = false,
      String? tooltip,
      VoidCallback? onTap,
      GestureTapUpCallback? onSecondaryTapUp,
      TextStyle? style,
    }) {
      Widget w = Material(
        color: selected ? c.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          onSecondaryTapUp: onSecondaryTapUp,
          child: Padding(
            padding: EdgeInsets.fromLTRB(6.0 + depth * 14, 5, 8, 5),
            child: Row(
              children: [
                SizedBox(
                  width: 14,
                  child: open == null
                      ? null
                      : Icon(
                          open ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                          size: 14,
                          color: c.textDim,
                        ),
                ),
                const SizedBox(width: 4),
                icon,
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style:
                        style ??
                        TextStyle(
                          fontSize: 12.5,
                          color: selected ? c.textStrong : (quiet ? c.textMuted : c.item),
                        ),
                  ),
                ),
                if (count != null) Text('$count', style: monoStyle(size: 11, color: c.textMuted)),
              ],
            ),
          ),
        ),
      );
      if (tooltip != null) {
        w = Tooltip(message: tooltip, child: w);
      }
      return w;
    }

    Widget row(FileSystemEntity e, int depth, {bool quietParent = false}) {
      final dir = e is Directory;
      final open = _open.contains(e.path);
      final quiet = quietParent || (dir && _quietDirs.contains(p.basename(e.path)));
      final color = quiet ? c.textDim : c.textSecondary;
      return line(
        depth: depth,
        icon: _rowIcon(e.path, dir: dir, open: open, color: color),
        label: p.basename(e.path),
        open: dir ? open : null,
        count: dir ? _count(e.path) : null,
        selected: e.path == _selected,
        quiet: quiet,
        onSecondaryTapUp: (d) => _menu(e, d.globalPosition),
        onTap: dir
            ? () => setState(() {
                open ? _open.remove(e.path) : _open.add(e.path);
                _folder = e.path;
              })
            : () => _openFile(e.path, root),
      );
    }

    Widget section(String title, {bool? open, VoidCallback? onTap}) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 8, 4),
        child: Row(
          children: [
            SizedBox(
              width: 15,
              child: open == null
                  ? null
                  : Icon(
                      open ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                      size: 15,
                      color: c.textDim,
                    ),
            ),
            const SizedBox(width: 4),
            Expanded(child: Text(title.toUpperCase(), style: sectionHeaderStyle(c))),
          ],
        ),
      ),
    );

    void addDir(String dir, int depth, bool quiet) {
      for (final e in _children(dir)) {
        rows.add(row(e, depth, quietParent: quiet));
        if (e is Directory && _open.contains(e.path)) {
          addDir(e.path, depth + 1, quiet || _quietDirs.contains(p.basename(e.path)));
        }
      }
    }

    if (_q.trim().isEmpty) {
      // ATALHOS: what the app is made of, a click away.
      rows.add(
        section(
          tr('Atalhos'),
          open: _shortcuts,
          onTap: () => setState(() => _shortcuts = !_shortcuts),
        ),
      );
      if (_shortcuts) {
        for (final f in groups['App'] ?? const <String>[]) {
          rows.add(
            line(
              depth: 0,
              icon: _rowIcon(f, dir: false, open: false, color: c.textSecondary),
              label: p.basename(f),
              selected: f == _selected,
              tooltip: p.relative(f, from: root),
              onTap: () => _openFile(f, root),
            ),
          );
        }
        // Pinned by the user (right click › Adicionar aos atalhos).
        for (final pin in _pins) {
          final dir = FileSystemEntity.isDirectorySync(pin);
          if (!dir && !File(pin).existsSync()) continue;
          final key = 'pin:$pin';
          final open = _openGroups.contains(key);
          rows.add(
            line(
              depth: 0,
              icon: _rowIcon(pin, dir: dir, open: open, color: c.textSecondary),
              label: p.basename(pin),
              open: dir ? open : null,
              count: dir ? _count(pin) : null,
              selected: pin == _selected,
              tooltip: p.relative(pin, from: root),
              onTap: dir
                  ? () => setState(() => open ? _openGroups.remove(key) : _openGroups.add(key))
                  : () => _openFile(pin, root),
              onSecondaryTapUp: (d) => _menu(dir ? Directory(pin) : File(pin), d.globalPosition),
            ),
          );
          if (dir && open) addDir(pin, 1, _quietDirs.contains(p.basename(pin)));
        }
        for (final (group, icon) in [
          ('Custom actions', TablerIcons.bolt),
          ('Custom widgets', TablerIcons.puzzle),
          ('Custom functions', TablerIcons.math_function),
        ]) {
          final files = groups[group];
          if (files == null) continue;
          final functions = group == 'Custom functions' ? ctrl.customFunctionNames() : null;
          final open = _openGroups.contains(group);
          rows.add(
            line(
              depth: 0,
              icon: SizedBox(width: 16, child: Icon(icon, size: 15, color: c.textSecondary)),
              label: group,
              open: open,
              count: functions?.length ?? files.length,
              onTap: () =>
                  setState(() => open ? _openGroups.remove(group) : _openGroups.add(group)),
            ),
          );
          if (!open) continue;
          if (functions != null) {
            for (final name in functions) {
              rows.add(
                line(
                  depth: 1,
                  icon: SizedBox(
                    width: 16,
                    child: Icon(TablerIcons.math_function, size: 14, color: c.textDim),
                  ),
                  label: name,
                  style: monoStyle(size: 11.5, color: c.text2),
                  onTap: () => _openFile(files.first, root),
                  onSecondaryTapUp: (d) => _functionMenu(name, d.globalPosition),
                ),
              );
            }
          } else {
            for (final f in files) {
              rows.add(
                line(
                  depth: 1,
                  icon: SizedBox(width: 16, child: Icon(icon, size: 14, color: c.textSecondary)),
                  label: p.basenameWithoutExtension(f),
                  selected: f == _selected,
                  tooltip: p.relative(f, from: root),
                  onTap: () => _openFile(f, root),
                  onSecondaryTapUp: (d) => _menu(File(f), d.globalPosition),
                ),
              );
            }
          }
        }
      }
      // The whole project, as on disk.
      rows.add(section(ref.read(editorProvider).projectName));
      addDir(root, 0, false);
    } else {
      for (final f in _search(root)) {
        rows.add(
          Tooltip(
            message: p.relative(f.path, from: root),
            child: row(f, 0),
          ),
        );
      }
    }

    final sel = _selected;
    return Row(
      key: ValueKey(_rev),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: codeSideWidth,
          decoration: BoxDecoration(
            color: c.surface,
            border: Border(right: BorderSide(color: c.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PanelHeader(
                title: tr('Código'),
                actions: [
                  CodeHeaderActions(
                    searching: _searching,
                    onSearch: () => setState(() {
                      _searching = !_searching;
                      _replace = false;
                    }),
                    extra: [
                      for (final folder in [false, true])
                        CodeAddItem(
                          folder ? TablerIcons.folder_plus : TablerIcons.file_plus,
                          folder ? tr('Nova pasta') : tr('Novo arquivo'),
                          () => _create(_target(root), folder: folder),
                          where: trf('em {0}', [_where(root)]),
                        ),
                    ],
                  ),
                  IconButton(
                    tooltip: tr('Recolher tudo'),
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _open.clear();
                      _openGroups.clear();
                    }),
                    icon: const Icon(TablerIcons.fold),
                  ),
                  IconButton(
                    tooltip: tr('Atualizar'),
                    iconSize: 15,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _rev++),
                    icon: const Icon(TablerIcons.refresh),
                  ),
                ],
              ),
              if (_searching)
                Expanded(child: ProjectSearchPanel(replace: _replace))
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
                  child: SearchField(
                    hint: tr('Filtrar arquivos'),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ),
                Expanded(
                  child: rows.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            tr('Nenhum arquivo.'),
                            style: TextStyle(fontSize: 12, color: c.textMuted),
                          ),
                        )
                      : ListView(padding: const EdgeInsets.fromLTRB(6, 0, 6, 16), children: rows),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: sel == null
              ? Center(
                  child: Text(
                    tr('Escolha um arquivo para abrir.'),
                    style: TextStyle(color: c.textMuted),
                  ),
                )
              : _FileView(key: ValueKey('$sel$_rev'), path: sel, root: root),
        ),
      ],
    );
  }
}

class _FileView extends ConsumerWidget {
  const _FileView({super.key, required this.path, required this.root});
  final String path;
  final String root;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = File(path);
    if (!f.existsSync()) return _Message(tr('O arquivo não existe mais.'));
    final ext = p.extension(path).toLowerCase();
    // Dart files the editor tracks: the same editor as the Code tab.
    if (ref.read(editorProvider).buffers.containsKey(path)) {
      return DartFileEditor(path: path);
    }
    if (_imageExts.contains(ext)) return _ImageView(file: f, root: root);
    if (mediaKindOf(path) != null) return _MediaView(file: f, root: root);
    final size = f.lengthSync();
    final text = size <= _maxTextBytes ? _readText(f, assumeText: _textExts.contains(ext)) : null;
    if (text != null) return TextFileEditor(path: path, initial: text);
    return _BinaryView(
      file: f,
      root: root,
      reason: size > _maxTextBytes
          ? trf('Arquivo grande demais para abrir aqui ({0}).', [_size(size)])
          : trf('Arquivo binário ({0}): não dá para mostrar aqui.', [_size(size)]),
    );
  }

  /// Text if it decodes as UTF-8 and has no NUL bytes.
  static String? _readText(File f, {required bool assumeText}) {
    try {
      final bytes = f.readAsBytesSync();
      final head = bytes.length > 8192 ? bytes.sublist(0, 8192) : bytes;
      if (head.contains(0)) return null;
      return _utf8OrLatin1(bytes);
    } catch (_) {
      return assumeText ? '' : null;
    }
  }

  static String _utf8OrLatin1(List<int> bytes) {
    try {
      return const Utf8Decoder().convert(bytes);
    } on FormatException {
      return const Latin1Decoder().convert(bytes);
    }
  }
}

String _size(int b) => b < 1024
    ? '$b B'
    : b < 1048576
    ? '${(b / 1024).toStringAsFixed(1)} KB'
    : '${(b / 1048576).toStringAsFixed(1)} MB';

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Center(
    child: Text(text, style: TextStyle(color: LoomColors.of(context).textMuted)),
  );
}

Widget _header(BuildContext context, String path, String root, {List<Widget> actions = const []}) =>
    PanelHeader(
      title: p.relative(path, from: root).replaceAll(r'\', '/'),
      leading: Icon(_iconFor(path, dir: false, open: false), size: 14),
      actions: actions,
    );

class _ImageView extends StatelessWidget {
  const _ImageView({required this.file, required this.root});
  final File file;
  final String root;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, file.path, root),
        Expanded(
          child: Container(
            color: c.canvas,
            child: CustomPaint(
              painter: DotGridPainter(c.canvasDot),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  // Bytes, not Image.file: an image replaced on disk shows anew.
                  child: Image.memory(
                    file.readAsBytesSync(),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) => Text(
                      tr('Não foi possível abrir a imagem.'),
                      style: TextStyle(color: c.textMuted),
                    ),
                    frameBuilder: (context, child, frame, _) => child,
                  ),
                ),
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.border)),
          ),
          child: _ImageInfo(file: file),
        ),
      ],
    );
  }
}

/// A sound or video: played on the dotted canvas, like an image is shown.
class _MediaView extends StatelessWidget {
  const _MediaView({required this.file, required this.root});
  final File file;
  final String root;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final video = mediaKindOf(file.path) == MediaKind.video;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, file.path, root),
        Expanded(
          child: Container(
            color: c.canvas,
            child: CustomPaint(
              painter: DotGridPainter(c.canvasDot),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: video
                        ? MediaPlayer(path: file.path)
                        : SizedBox(width: 560, height: 64, child: MediaPlayer(path: file.path)),
                  ),
                ),
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.border)),
          ),
          child: Text(_size(file.lengthSync()), style: monoStyle(size: 11.5, color: c.textMuted)),
        ),
      ],
    );
  }
}

class _ImageInfo extends StatefulWidget {
  const _ImageInfo({required this.file});
  final File file;
  @override
  State<_ImageInfo> createState() => _ImageInfoState();
}

class _ImageInfoState extends State<_ImageInfo> {
  String? _dims;

  @override
  void initState() {
    super.initState();
    decodeImageFromList(widget.file.readAsBytesSync())
        .then((img) {
          if (mounted) setState(() => _dims = '${img.width} × ${img.height}');
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Text(
      [?_dims, _size(widget.file.lengthSync())].join('  ·  '),
      style: monoStyle(size: 11.5, color: c.textMuted),
    );
  }
}

class _BinaryView extends StatelessWidget {
  const _BinaryView({required this.file, required this.root, required this.reason});
  final File file;
  final String root;
  final String reason;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, file.path, root),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(TablerIcons.file, size: 32, color: c.textDim),
                const SizedBox(height: 10),
                Text(reason, style: TextStyle(color: c.text2)),
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: () => Process.run('explorer', [file.path]),
                  child: Text(tr('Abrir no Windows')),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Plain text/code file outside the editor's Dart buffers: edited here and
/// written to disk (with backup) on Salvar / Ctrl+S.
class TextFileEditor extends ConsumerStatefulWidget {
  const TextFileEditor({super.key, required this.path, required this.initial});
  final String path;
  final String initial;

  @override
  ConsumerState<TextFileEditor> createState() => _TextFileEditorState();
}

class _TextFileEditorState extends ConsumerState<TextFileEditor> {
  final _editor = GlobalKey<LoomCodeEditorState>();
  late String _text = widget.initial;
  late String _saved = widget.initial;
  bool _saving = false;
  List<CodeProblem> _problems = const [];
  // Read in initState: dispose can't use ref.
  late final EditorController _ctrl;
  late final String? _root;

  @override
  void initState() {
    super.initState();
    _ctrl = ref.read(editorProvider.notifier);
    _root = ref.read(editorProvider).root;
  }

  /// "Salvar automaticamente" (Configurações › Editor), watched in build so
  /// switching it works at once (and usable in dispose, where ref is not).
  late bool _autoSave = ref.read(settingsProvider).autoSave;
  Timer? _autoTimer;

  /// Writes go one after the other: a later one never lands first.
  Future<void> _writing = Future.value();

  Future<void> _write(String text, {bool quiet = false}) {
    final f = _writing.then((_) => _ctrl.writeProjectFile(widget.path, text, quiet: quiet));
    _writing = f.catchError((_) {});
    return f;
  }

  bool get _dirty => _text != _saved;
  bool get _hasErrors => _problems.any((x) => x.error);

  Future<void> _save({bool quiet = false}) async {
    if (!_dirty || _saving) return;
    _autoTimer?.cancel();
    setState(() => _saving = true);
    final text = _text;
    await _write(text, quiet: quiet);
    if (mounted) {
      setState(() {
        _saved = text;
        _saving = false;
      });
      // Typed while it was being written.
      if (_dirty) _scheduleAutoSave();
    }
  }

  /// One second after the last change, like the Dart files. A file with an
  /// error (a half-typed pubspec.yaml) waits until it is fixed; Ctrl+S
  /// still writes it.
  void _scheduleAutoSave() {
    _autoTimer?.cancel();
    if (!_autoSave || !_dirty) return;
    _autoTimer = Timer(const Duration(seconds: 1), () {
      if (mounted && !_hasErrors) _save(quiet: true);
    });
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    // Leaving the file (another file, another tab) before the timer: the
    // change still reaches the disk.
    // Queued after a write still running, so it lands last.
    // The checks run a moment after typing: checked again here, so an
    // error typed just before leaving is not written.
    if (_dirty && !_hasErrors && _autoSave) {
      final now = checkFileText(widget.path, _text, root: _root);
      if (!now.any((x) => x.error)) _write(_text, quiet: true);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final root = _root ?? '';
    final auto = ref.watch(settingsProvider.select((x) => x.autoSave));
    // Turned on with changes waiting: they go to the disk too.
    if (auto && !_autoSave && _dirty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleAutoSave();
      });
    }
    _autoSave = auto;
    return Container(
      color: c.code,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(
            context,
            widget.path,
            root,
            actions: [
              IconButton(
                tooltip: tr('Buscar no arquivo (Ctrl+F)'),
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                onPressed: () => _editor.currentState?.openFind(),
                icon: const Icon(TablerIcons.search),
              ),
              CodeProblemsSummary(problems: _problems),
              // With autosave the button shows only when an error holds it.
              if (_dirty && (!_autoSave || _hasErrors))
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilledButton(onPressed: _saving ? null : _save, child: Text(S.save)),
                )
              // With autosave there is no key to remember.
              else if (!_autoSave)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    tr('Ctrl+S salva'),
                    style: TextStyle(fontSize: 11, color: c.textMuted),
                  ),
                ),
            ],
          ),
          Expanded(
            child: LoomCodeEditor(
              key: _editor,
              text: _text,
              path: widget.path,
              onChanged: (t) {
                setState(() => _text = t);
                _scheduleAutoSave();
              },
              onSave: _save,
              onProblems: (x) {
                setState(() => _problems = x);
                // Fixed: the waiting change can go to the disk now.
                _scheduleAutoSave();
              },
            ),
          ),
        ],
      ),
    );
  }
}
