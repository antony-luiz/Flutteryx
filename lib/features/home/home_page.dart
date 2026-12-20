import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:path/path.dart' as p;

import '../../app/pick_folder.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/app_state/app_state_codec.dart';
import '../../core/flutter_cli/flutter_process.dart';
import '../../core/project/project_splash.dart';
import '../../core/project/project_scanner.dart';
import '../../core/project/recycle_bin.dart';
import '../../core/project/project_templates.dart';
import '../../core/theme/material3.dart' show setMaterial3In;
import '../../core/theme/dark_mode.dart' show appThemeSource;
import '../console/console_model.dart';
import '../editor/editor_controller.dart';
import '../editor/title_bar.dart';
import '../editor/widgets.dart' show SearchField;
import '../flutter_sdk/flutter_page.dart';
import '../../core/project/settings.dart';
import '../settings/settings_controller.dart';
import '../../app/ui_kit.dart';
import '../../app/links.dart';
import '../settings/settings_page.dart';

import '../../app/i18n.dart';

/// Scans the projects root folder (in an isolate).
final projectsProvider = FutureProvider<List<ProjectInfo>>((ref) async {
  final root = ref.watch(settingsProvider.select((s) => s.projectsRoot));
  if (root == null) return const [];
  return scanProjects(root);
});

/// Projects opened from outside the projects folder ("Abrir pasta…"): they
/// are listed with the folder's ones.
final _outsideProjectsProvider = FutureProvider<List<ProjectInfo>>((ref) async {
  final (root, recent) = ref.watch(settingsProvider.select((s) => (s.projectsRoot, s.recent)));
  final paths = [
    for (final r in recent)
      if (root == null || !(p.equals(root, r.path) || p.isWithin(root, r.path))) r.path,
  ];
  if (paths.isEmpty) return const [];
  return Isolate.run(() => [for (final x in paths) ?readProjectInfo(x)]);
});

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';

  /// Platform filter: `all`, `android`, `ios`, `web`, `windows`.
  String _platform = 'all';
  _HomeTab _tab = _HomeTab.projects;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _open(String path) async {
    if (readProjectInfo(path) == null) {
      _snack(S.notAFlutterProject);
      return;
    }
    await ref.read(editorProvider.notifier).openProject(path);
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pickFolder() async {
    final dir = await pickFolder(dialogTitle: S.openFolder);
    if (dir != null) await _open(dir);
  }

  Future<void> _pickRoot() async {
    final dir = await pickFolder(dialogTitle: S.rootFolder);
    if (dir != null) {
      ref.read(settingsProvider.notifier).update((s) => s.copyWith(projectsRoot: dir));
    }
  }

  Future<void> _newProject() async {
    final created = await showDialog<String>(
      context: context,
      builder: (_) => const _NewProjectDialog(),
    );
    if (created != null) await _open(created);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final settings = ref.watch(settingsProvider);
    final projects = ref.watch(projectsProvider);
    final outside = ref.watch(_outsideProjectsProvider);

    return Scaffold(
      body: Column(
        children: [
          LoomTitleBar(
            children: [
              const LoomLogo(),
              const SizedBox(width: 10),
              Text(S.appName, style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              TextButton.icon(
                onPressed: () => openUrl(docsUrl),
                icon: const Icon(TablerIcons.book, size: 16),
                label: Text(tr('Documentação')),
              ),
              TextButton.icon(
                onPressed: () => openUrl(supportUrl),
                icon: const Icon(TablerIcons.help_circle, size: 16),
                label: Text(tr('Suporte')),
              ),
            ],
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _HomeRail(tab: _tab, onChanged: (t) => setState(() => _tab = t)),
                Expanded(
                  child: switch (_tab) {
                    _HomeTab.flutter => const FlutterPage(),
                    _HomeTab.settings => const SettingsPage(),
                    _HomeTab.projects => _projects(context, c, settings, projects, outside),
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// When a project was last touched: opened in Flutteryx or changed on disk.
  DateTime _when(Settings settings, ProjectInfo x) {
    final opened = settings.recent.where((r) => p.equals(r.path, x.path)).firstOrNull?.openedAt;
    return opened != null && opened.isAfter(x.lastModified) ? opened : x.lastModified;
  }

  void _clearFilters() => setState(() {
    _search.clear();
    _query = '';
    _platform = 'all';
  });

  /// Projetos: the projects of the folder and those opened from outside it,
  /// in a grid or a list, filtered by name and platform.
  Widget _projects(
    BuildContext context,
    LoomColors c,
    Settings settings,
    AsyncValue<List<ProjectInfo>> projects,
    AsyncValue<List<ProjectInfo>> outside,
  ) {
    final scanned = projects.value ?? const <ProjectInfo>[];
    final all = [
      ...scanned,
      for (final o in outside.value ?? const <ProjectInfo>[])
        if (!scanned.any((x) => p.equals(x.path, o.path))) o,
    ].where((x) => !settings.isHidden(x.path)).toList();
    final q = _query.trim().toLowerCase();
    final root = settings.projectsRoot;
    bool isOutside(ProjectInfo x) =>
        root == null || !(p.equals(root, x.path) || p.isWithin(root, x.path));
    final items =
        [
          for (final x in all)
            if ((q.isEmpty ||
                    x.name.toLowerCase().contains(q) ||
                    x.path.toLowerCase().contains(q)) &&
                (_platform == 'all' || x.platforms.contains(_platform)))
              _HomeItem(
                info: x,
                when: _when(settings, x),
                pinned: settings.isPinned(x.path),
                outside: isOutside(x),
              ),
        ]..sort((a, b) {
          if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
          return settings.homeSort == 'name'
              ? a.info.name.toLowerCase().compareTo(b.info.name.toLowerCase())
              : b.when.compareTo(a.when);
        });
    final filtering = q.isNotEmpty || _platform != 'all';
    final grid = settings.homeView != 'list';
    void setSettings(Settings Function(Settings) f) =>
        ref.read(settingsProvider.notifier).update(f);

    final Widget body;
    if (root == null && all.isEmpty) {
      body = _Empty(text: S.noRoot, action: S.chooseRoot, onAction: _pickRoot);
    } else if (projects.isLoading && all.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            Text(S.scanning),
          ],
        ),
      );
    } else if (projects.hasError && all.isEmpty) {
      body = _Empty(text: '${projects.error}');
    } else if (all.isEmpty) {
      body = _Empty(text: S.noProjects);
    } else if (items.isEmpty) {
      body = _NoMatch(onClear: _clearFilters);
    } else if (grid) {
      body = _ProjectGrid(
        children: [
          for (final x in items)
            _ProjectCard(
              key: ValueKey('project-card-${x.info.path}'),
              item: x,
              onTap: () => _open(x.info.path),
              onMenu: (at) => _menu(x, at),
            ),
        ],
      );
    } else {
      body = _ProjectList(items: items, onTap: (x) => _open(x.info.path), onMenu: _menu);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _searchFocus.requestFocus,
      },
      child: Focus(
        autofocus: true,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1160),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 56),
              children: [
                // Header: title, count and folder (click to change it), actions.
                Container(
                  padding: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.border)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Projetos'),
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.22,
                                color: c.textStrong,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Text(
                                  '${all.length == 1 ? tr('1 projeto') : trf('{0} projetos', [all.length])} · ',
                                  style: monoStyle(size: 11, color: c.textMuted),
                                ),
                                Flexible(
                                  child: _RootLink(path: root, onTap: _pickRoot),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      TextButton.icon(
                        key: const ValueKey('home-refresh'),
                        onPressed: () {
                          ref.invalidate(projectsProvider);
                          ref.invalidate(_outsideProjectsProvider);
                        },
                        icon: const Icon(TablerIcons.refresh, size: 16),
                        label: Text(tr('Atualizar')),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _pickFolder,
                        icon: const Icon(TablerIcons.folder, size: 16),
                        label: Text(S.openFolder),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _newProject,
                        icon: const Icon(TablerIcons.plus, size: 16),
                        label: Text(S.newProject),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                // Search, platform, order and view.
                Row(
                  children: [
                    Expanded(
                      child: SearchField(
                        hint: S.searchProjects,
                        shortcut: 'Ctrl+K',
                        focusNode: _searchFocus,
                        controller: _search,
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Segmented<String>(
                      key: const ValueKey('home-platform'),
                      items: [
                        Segment('all', Text(tr('Todas'))),
                        const Segment('android', Text('Android')),
                        const Segment('ios', Text('iOS')),
                        const Segment('web', Text('Web')),
                        const Segment('windows', Text('Windows')),
                      ],
                      value: _platform,
                      onChanged: (v) => setState(() => _platform = v),
                    ),
                    const SizedBox(width: 8),
                    Text(tr('Ordenar'), style: TextStyle(fontSize: 12, color: c.textMuted)),
                    const SizedBox(width: 6),
                    _SortBox(
                      value: settings.homeSort,
                      onChanged: (v) => setSettings((s) => s.copyWith(homeSort: v)),
                    ),
                    const SizedBox(width: 8),
                    Segmented<String>(
                      key: const ValueKey('home-view'),
                      items: [
                        Segment('grid', Text(tr('Grade'))),
                        Segment('list', Text(tr('Lista'))),
                      ],
                      value: grid ? 'grid' : 'list',
                      onChanged: (v) => setSettings((s) => s.copyWith(homeView: v)),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    _SectionTitle(S.allProjects),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        filtering ? '${items.length}/${all.length}' : '${all.length}',
                        style: monoStyle(size: 11, color: c.textMuted),
                      ),
                    ),
                  ],
                ),
                body,
                // Folders hidden with right click › Ocultar; one click brings them back.
                if (settings.hiddenProjects.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  _SectionTitle(trf('Pastas ocultas ({0})', [settings.hiddenProjects.length])),
                  for (final h in settings.hiddenProjects)
                    _HiddenRow(path: h, onShow: () => _hide(h, hidden: false)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// ⋮ or right click on a project.
  Future<void> _menu(_HomeItem x, Offset at) async {
    Widget item(IconData icon, String label) =>
        Row(children: [Icon(icon, size: 16), const SizedBox(width: 10), Text(label)]);
    final r = await showMenu<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        PopupMenuItem(value: 'open', height: 34, child: item(TablerIcons.folder_open, tr('Abrir'))),
        PopupMenuItem(
          value: 'explorer',
          height: 34,
          child: item(TablerIcons.external_link, tr('Mostrar no Windows')),
        ),
        PopupMenuItem(
          key: const ValueKey('pin-project'),
          value: 'pin',
          height: 34,
          child: item(
            x.pinned ? TablerIcons.pinned : TablerIcons.pin,
            x.pinned ? tr('Desafixar') : tr('Fixar no topo'),
          ),
        ),
        PopupMenuItem(
          value: 'hide',
          height: 34,
          child: item(TablerIcons.eye_off, tr('Ocultar do Flutteryx')),
        ),
        if (x.outside)
          PopupMenuItem(
            key: const ValueKey('remove-project'),
            value: 'remove',
            height: 34,
            child: item(TablerIcons.x, tr('Remover da lista')),
          ),
        const PopupMenuDivider(height: 6),
        PopupMenuItem(
          key: const ValueKey('delete-project'),
          value: 'delete',
          height: 34,
          child: item(TablerIcons.trash, tr('Excluir projeto…')),
        ),
      ],
    );
    if (!mounted) return;
    final path = x.info.path;
    final settings = ref.read(settingsProvider.notifier);
    switch (r) {
      case 'open':
        await _open(path);
      case 'explorer':
        await Process.run('explorer', [path]);
      case 'pin':
        settings.update((s) => s.withPinned(path, !x.pinned));
      case 'hide':
        _hide(path);
      case 'remove':
        settings.update(
          (s) => s.copyWith(recent: s.recent.where((r) => !p.equals(r.path, path)).toList()),
        );
      case 'delete':
        await _delete(x.info.name, path);
    }
  }

  void _hide(String path, {bool hidden = true}) =>
      ref.read(settingsProvider.notifier).update((s) => s.withHidden(path, hidden));

  /// Right click › Excluir projeto: after the name is typed, the project's
  /// folder goes to the Windows Recycle Bin (it can be brought back there)
  /// and leaves the lists.
  Future<void> _delete(String name, String path) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteProjectDialog(name: name, path: path),
    );
    if (ok != true || !mounted) return;
    final done = await moveToRecycleBin(path);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!done) {
      messenger?.showSnackBar(
        SnackBar(content: Text(tr('Não foi possível excluir: pode estar em uso.'))),
      );
      return;
    }
    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s
              .copyWith(recent: s.recent.where((x) => !p.equals(x.path, path)).toList())
              .withHidden(path, false),
        );
    ref.invalidate(projectsProvider);
    messenger?.showSnackBar(SnackBar(content: Text(trf('{0} foi para a Lixeira.', [name]))));
  }

  /// "há 12 min", "há 3 h", "ontem" or the date, as the projects show it.
  static String ago(DateTime d, [DateTime? now]) {
    final n = now ?? DateTime.now();
    final diff = n.difference(d);
    String two(int v) => v.toString().padLeft(2, '0');
    if (diff.inMinutes < 1) return tr('agora');
    if (diff.inMinutes < 60) return trf('há {0} min', [diff.inMinutes]);
    final today = DateTime(n.year, n.month, n.day);
    if (!d.isBefore(today)) return trf('há {0} h', [diff.inHours]);
    if (!d.isBefore(today.subtract(const Duration(days: 1)))) return tr('ontem');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }
}

enum _HomeTab { projects, flutter, settings }

/// Left rail of the start screen: Projetos and Flutter, as icons like the
/// editor's rail (the active one is filled, the name shows in a tooltip).
class _HomeRail extends StatelessWidget {
  const _HomeRail({required this.tab, required this.onChanged});
  final _HomeTab tab;
  final ValueChanged<_HomeTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    Widget item(_HomeTab t, IconData icon, String label) {
      final active = tab == t;
      return Tooltip(
        message: label,
        preferBelow: false,
        child: SizedBox(
          width: 56,
          height: 42,
          child: Center(
            child: Material(
              color: active ? c.selected : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              child: InkWell(
                onTap: () => onChanged(t),
                borderRadius: BorderRadius.circular(9),
                hoverColor: c.selected,
                child: SizedBox(
                  width: 38,
                  height: 38,
                  child: Icon(icon, size: 18, color: active ? c.textStrong : c.textSecondary),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 56,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 8),
          item(_HomeTab.projects, TablerIcons.folders, tr('Projetos')),
          item(_HomeTab.flutter, FontAwesomeIcons.flutter.data, 'Flutter'),
          const Spacer(),
          item(_HomeTab.settings, TablerIcons.settings, S.settings),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// A hidden project folder at the bottom of the start screen.
class _HiddenRow extends StatelessWidget {
  const _HiddenRow({required this.path, required this.onShow});
  final String path;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final exists = Directory(path).existsSync();
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Icon(TablerIcons.eye_off, size: 16, color: c.textMuted),
          const SizedBox(width: 10),
          Text(p.basename(path), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              exists ? path : trf('{0} (pasta não existe mais)', [path]),
              overflow: TextOverflow.ellipsis,
              style: monoStyle(size: 11, color: c.textDim),
            ),
          ),
          TextButton.icon(
            onPressed: onShow,
            icon: const Icon(TablerIcons.eye, size: 15),
            label: Text(tr('Mostrar')),
          ),
        ],
      ),
    );
  }
}

/// Section header: 11px, uppercase, spaced, muted (as the design system).
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(text.toUpperCase(), style: sectionHeaderStyle(LoomColors.of(context))),
  );
}

/// A project on the start screen.
class _HomeItem {
  const _HomeItem({
    required this.info,
    required this.when,
    required this.pinned,
    required this.outside,
  });
  final ProjectInfo info;

  /// Last opened in Flutteryx or changed on disk.
  final DateTime when;
  final bool pinned;

  /// Opened from outside the projects folder (can leave the list).
  final bool outside;

  /// Phone thumbnail for an app with Android or iOS; computer otherwise.
  bool get phone =>
      info.platforms.isEmpty ||
      info.platforms.contains('android') ||
      info.platforms.contains('ios');

  String get platformsText => info.platforms.length >= 6
      ? trf('todas ({0})', [info.platforms.length])
      : info.platforms.join(' · ');
}

/// The folder in the header; a click picks another one.
class _RootLink extends StatefulWidget {
  const _RootLink({required this.path, required this.onTap});
  final String? path;
  final VoidCallback onTap;

  @override
  State<_RootLink> createState() => _RootLinkState();
}

class _RootLinkState extends State<_RootLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Tooltip(
      message: S.rootFolder,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: const ValueKey('home-root'),
          onTap: widget.onTap,
          child: Text(
            widget.path ?? S.chooseRoot,
            overflow: TextOverflow.ellipsis,
            style: monoStyle(size: 11, color: _hover ? c.textSecondary : c.textMuted).copyWith(
              decoration: _hover ? TextDecoration.underline : null,
              decorationColor: c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Ordenar: Recentes or Nome.
class _SortBox extends StatelessWidget {
  const _SortBox({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border.all(color: c.borderStrong),
        borderRadius: BorderRadius.circular(7),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: const ValueKey('home-sort'),
          value: value,
          isDense: true,
          style: TextStyle(fontFamily: loomFont, fontSize: 12.5, color: c.text),
          items: [
            DropdownMenuItem(value: 'recent', child: Text(tr('Recentes'))),
            DropdownMenuItem(value: 'name', child: Text(tr('Nome'))),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}

/// Cards at least 260 wide, as many per row as fit, 14 apart.
class _ProjectGrid extends StatelessWidget {
  const _ProjectGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cols = ((box.maxWidth + 14) / (260 + 14)).floor().clamp(1, 8);
      final w = (box.maxWidth - (cols - 1) * 14) / cols;
      return Wrap(
        spacing: 14,
        runSpacing: 14,
        children: [for (final c in children) SizedBox(width: w, child: c)],
      );
    },
  );
}

/// ⋮ of a project (opens the same menu as the right click).
class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.onMenu});
  final ValueChanged<Offset> onMenu;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tr('Mais ações'),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTapDown: (d) => onMenu(d.globalPosition),
        onTap: () {},
        child: SizedBox(
          width: 26,
          height: 26,
          child: Icon(
            TablerIcons.dots_vertical,
            size: 16,
            color: LoomColors.of(context).textSecondary,
          ),
        ),
      ),
    ),
  );
}

/// A miniature of the app on the canvas: a phone (390 × 844) or a computer
/// (1280 × 800) screen over the dot grid.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.phone, this.splash, this.image, this.hover = false});
  final bool phone;

  /// The project's launch screen: its background fills the screen, its
  /// image sits in the middle; with only a color, the generic screen is
  /// drawn in it. Null: the generic screen.
  final ProjectSplash? splash;
  final Uint8List? image;
  final bool hover;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    // A launch screen with only a color: the generic screen drawn in it
    // (none when it wouldn't show against the miniature's background).
    final tint = image == null ? splashTint(splash?.color, c.bg) : null;
    final faded = tint?.withValues(alpha: 0.6);
    Widget bar(double h, {double? w, Color? color}) => FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: w ?? 1,
      child: Container(
        height: h,
        decoration: BoxDecoration(
          color: color ?? faded ?? c.segment,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
    Widget block({double? h}) => Container(
      height: h,
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: faded ?? c.border),
        borderRadius: BorderRadius.circular(3),
      ),
    );
    final frame = BoxDecoration(
      color: c.bg,
      border: Border.all(color: tint ?? (hover ? c.textDim : c.borderStrong)),
      borderRadius: BorderRadius.circular(6),
    );
    final strong = tint ?? c.text2.withValues(alpha: 0.5);
    // The project's launch screen with an image: its color fills the
    // screen, its image sits in the middle.
    Widget? launch() {
      final l = splash;
      if (l == null || image == null) return null;
      final w = phone ? 58.0 : 178.0;
      final h = phone ? 112.0 : 104.0;
      final share = l.size ?? 0.5;
      return Container(
        width: w,
        height: h,
        clipBehavior: Clip.antiAlias,
        decoration: frame.copyWith(color: l.color ?? c.bg),
        alignment: Alignment.center,
        child: Image.memory(
          image!,
          width: w * share,
          height: h * share,
          fit: BoxFit.contain,
          cacheWidth: 160,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox(),
        ),
      );
    }

    final screen =
        launch() ??
        (phone
            ? Container(
                width: 58,
                height: 112,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                decoration: frame,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bar(5, w: 0.6),
                    const SizedBox(height: 5),
                    block(h: 30),
                    const SizedBox(height: 5),
                    bar(4, w: 0.8),
                    const SizedBox(height: 5),
                    bar(4, w: 0.55),
                    const Spacer(),
                    Container(
                      height: 10,
                      decoration: BoxDecoration(
                        color: strong,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
              )
            : Container(
                width: 178,
                height: 104,
                clipBehavior: Clip.antiAlias,
                decoration: frame,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                      decoration: BoxDecoration(
                        border: Border(right: BorderSide(color: faded ?? c.border)),
                      ),
                      child: Column(
                        children: [
                          bar(4, color: strong),
                          const SizedBox(height: 5),
                          bar(4),
                          const SizedBox(height: 5),
                          bar(4),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            bar(5, w: 0.45),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(child: block(h: 22)),
                                const SizedBox(width: 4),
                                Expanded(child: block(h: 22)),
                                const SizedBox(width: 4),
                                Expanded(child: block(h: 22)),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Expanded(child: block()),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ));
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: c.canvas,
        border: Border(bottom: BorderSide(color: hover ? c.borderStrong : c.border)),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: DotGridPainter(c.canvasDot))),
          Center(child: screen),
          Positioned(
            left: 8,
            bottom: 6,
            child: Text(
              phone ? '390 × 844' : '1280 × 800',
              style: monoStyle(size: 10.5, color: c.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// A project in the grid: miniature, name, folder, platforms and date.
class _ProjectCard extends StatefulWidget {
  const _ProjectCard({super.key, required this.item, required this.onTap, required this.onMenu});
  final _HomeItem item;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  @override
  State<_ProjectCard> createState() => _ProjectCardState();
}

class _ProjectCardState extends State<_ProjectCard> {
  bool _hover = false;

  /// The project's launch screen (its color and image) in the miniature.
  late ProjectSplash? _splash = readProjectSplash(widget.item.info.path);
  late Uint8List? _image = _imageOf(_splash);

  static Uint8List? _imageOf(ProjectSplash? s) {
    try {
      return s?.image == null ? null : File(s!.image!).readAsBytesSync();
    } catch (_) {
      return null;
    }
  }

  @override
  void didUpdateWidget(covariant _ProjectCard old) {
    super.didUpdateWidget(old);
    if (old.item.info.path != widget.item.info.path) {
      _splash = readProjectSplash(widget.item.info.path);
      _image = _imageOf(_splash);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final x = widget.item;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        onSecondaryTapDown: (d) => widget.onMenu(d.globalPosition),
        child: AnimatedContainer(
          duration: LoomMotion.fast,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: _hover ? c.hover : c.surface2,
            borderRadius: BorderRadius.circular(8),
          ),
          // The border goes over the miniature, so the top corners stay round.
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _hover ? c.textDim : c.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Thumb(phone: x.phone, splash: _splash, image: _image, hover: _hover),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            x.info.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: c.textStrong,
                            ),
                          ),
                        ),
                        if (x.pinned)
                          Tooltip(
                            message: tr('Fixado'),
                            child: Icon(TablerIcons.pin, size: 14, color: c.textSecondary),
                          ),
                        const SizedBox(width: 4),
                        _MoreButton(onMenu: widget.onMenu),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      x.info.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(size: 11, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        x.platformsText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(size: 11, color: c.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _HomePageState.ago(x.when),
                      style: monoStyle(size: 11, color: c.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The projects as rows: name and folder, platforms, date.
class _ProjectList extends StatelessWidget {
  const _ProjectList({required this.items, required this.onTap, required this.onMenu});
  final List<_HomeItem> items;
  final ValueChanged<_HomeItem> onTap;
  final void Function(_HomeItem, Offset) onMenu;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    Widget cols(List<Widget> cells) => Row(
      children: [
        Expanded(flex: 22, child: cells[0]),
        const SizedBox(width: 12),
        Expanded(flex: 16, child: cells[1]),
        const SizedBox(width: 12),
        Expanded(flex: 9, child: cells[2]),
        const SizedBox(width: 12),
        SizedBox(width: 34, child: cells[3]),
      ],
    );
    final head = sectionHeaderStyle(c);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: cols([
              Text(tr('Projeto').toUpperCase(), style: head),
              Text(tr('Plataformas').toUpperCase(), style: head),
              Text(S.modified.toUpperCase(), style: head),
              const SizedBox(),
            ]),
          ),
          for (final (i, x) in items.indexed)
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: ValueKey('project-row-${x.info.path}'),
                hoverColor: c.hover,
                onTap: () => onTap(x),
                onSecondaryTapDown: (d) => onMenu(x, d.globalPosition),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    border: i == items.length - 1
                        ? null
                        : Border(bottom: BorderSide(color: c.border)),
                  ),
                  child: cols([
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: c.dotPage,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      x.info.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 13, color: c.item),
                                    ),
                                  ),
                                  if (x.pinned) ...[
                                    const SizedBox(width: 6),
                                    Icon(TablerIcons.pin, size: 13, color: c.textSecondary),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                x.info.path,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: monoStyle(size: 11, color: c.textMuted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Text(
                      x.platformsText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(size: 11, color: c.textSecondary),
                    ),
                    Text(
                      _HomePageState.ago(x.when),
                      style: monoStyle(size: 11, color: c.textMuted),
                    ),
                    _MoreButton(onMenu: (at) => onMenu(x, at)),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Nothing matches the search or the platform.
class _NoMatch extends StatelessWidget {
  const _NoMatch({required this.onClear});
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Text(
            tr('Nenhum projeto encontrado'),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            tr('Tente outro nome ou outra plataforma.'),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onClear, child: Text(tr('Limpar filtros'))),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      border: Border.all(color: LoomColors.of(context).border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: TextStyle(color: LoomColors.of(context).textMuted)),
        ),
        if (action != null) OutlinedButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

class _NewProjectDialog extends ConsumerStatefulWidget {
  const _NewProjectDialog();

  @override
  ConsumerState<_NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends ConsumerState<_NewProjectDialog> {
  final _name = TextEditingController();
  late final _folder = TextEditingController(text: ref.read(settingsProvider).projectsRoot ?? '');
  bool _busy = false;
  String? _error;
  final _log = <String>[];

  /// Chosen [ProjectTemplate.id]; null = blank project.
  String? _template;

  @override
  void dispose() {
    _name.dispose();
    _folder.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name)) {
      setState(() => _error = S.invalidProjectName);
      return;
    }
    final parent = _folder.text.trim();
    if (parent.isEmpty) {
      setState(() => _error = S.parentFolder);
      return;
    }
    final sdk = await ref.read(sdkProvider.future);
    if (sdk == null) {
      setState(() => _error = S.sdkNotFound);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final console = ref.read(consoleProvider);
    final cli = FlutterCli(sdk, parent);
    final code = await cli.run(['create', '--org', 'com.example', name], (l) {
      console.add(l);
      if (mounted) setState(() => _log.add(l.text));
    }, workingDirectory: parent);
    if (!mounted) return;
    if (code == 0) {
      final dir = p.join(parent, name);
      final template = _template;
      if (template != null) {
        // A ready app: pages, components, colors and App State.
        final files = await loadTemplateFiles(template);
        final pt = appLanguage == AppLanguage.pt ? await loadTemplateTranslations() : null;
        await writeTemplate(dir, name, files, translations: pt);
      } else {
        // Every new project has App State (lib/app_state.dart wired in main.dart)
        // and the theme colors (lib/theme/app_theme.dart, light and dark).
        await File(p.join(dir, 'lib', 'app_state.dart')).writeAsString(appStateTemplate);
        final theme = File(p.join(dir, 'lib', 'theme', 'app_theme.dart'));
        await theme.parent.create(recursive: true);
        await theme.writeAsString(appThemeSource());
        final main = File(p.join(dir, 'lib', 'main.dart'));
        final wired = wireAppStateInMain(await main.readAsString());
        // New Flutteryx projects start with Material 3 on (Tema › Material 3).
        await main.writeAsString(setMaterial3In(wired ?? await main.readAsString(), true));
      }
      if (!mounted) return;
      Navigator.pop(context, dir);
    } else {
      setState(() {
        _busy = false;
        _error = trf('flutter create falhou (código {0}).', [code]);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(S.newProject),
      content: SizedBox(
        width: 900,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: S.projectName, hintText: S.projectNameHint),
              onSubmitted: (_) => _create(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _folder,
                    decoration: InputDecoration(labelText: S.parentFolder),
                  ),
                ),
                IconButton(
                  icon: const Icon(TablerIcons.folder_open),
                  onPressed: () async {
                    final d = await pickFolder();
                    if (d != null) setState(() => _folder.text = d);
                  },
                ),
              ],
            ),
            const SizedBox(height: 18),
            SectionLabel(tr('Modelo')),
            const SizedBox(height: 8),
            // The templates scroll: with their pictures they don't fit a
            // short window.
            Flexible(
              child: SingleChildScrollView(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = (box.maxWidth - 20) / 3;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: w,
                          child: _TemplateCard(
                            icon: TablerIcons.square_plus,
                            name: tr('Em branco'),
                            description: tr('Só a página inicial, para começar do zero'),
                            selected: _template == null,
                            onTap: _busy ? null : () => setState(() => _template = null),
                          ),
                        ),
                        for (final t in projectTemplates)
                          SizedBox(
                            width: w,
                            child: _TemplateCard(
                              icon: t.icon,
                              name: t.name,
                              description: t.description,
                              preview: templatePreviewAsset(t.id),
                              selected: _template == t.id,
                              onTap: _busy ? null : () => setState(() => _template = t.id),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: const TextStyle(color: Loom.error)),
              ),
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(
                _log.isEmpty ? S.creating : _log.last,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(S.cancel)),
        FilledButton(onPressed: _busy ? null : _create, child: Text(S.create)),
      ],
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.icon,
    required this.name,
    required this.description,
    required this.selected,
    required this.onTap,
    this.preview,
  });

  final IconData icon;
  final String name;
  final String description;
  final bool selected;
  final VoidCallback? onTap;

  /// Picture of the template (its first screen, light and dark); null shows
  /// the icon (the blank project).
  final String? preview;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Material(
      color: selected ? c.selected : c.surface2,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? c.accent : c.border, width: selected ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The template's first screen, light and dark.
              Container(
                height: 150,
                color: c.bg,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                child: preview == null
                    ? Center(child: Icon(icon, size: 40, color: c.textMuted))
                    : Image.asset(
                        preview!,
                        fit: BoxFit.fitWidth,
                        alignment: Alignment.topCenter,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (context, error, stack) =>
                            Center(child: Icon(icon, size: 40, color: c.textMuted)),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 18, color: selected ? c.accent : c.textSecondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          const SizedBox(height: 3),
                          SizedBox(
                            height: 46,
                            child: Text(
                              description,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: c.textMuted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for the project's name before deleting it: the button only works
/// once the name typed matches.
class _DeleteProjectDialog extends StatefulWidget {
  const _DeleteProjectDialog({required this.name, required this.path});
  final String name;
  final String path;

  @override
  State<_DeleteProjectDialog> createState() => _DeleteProjectDialogState();
}

class _DeleteProjectDialogState extends State<_DeleteProjectDialog> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  bool get _matches => _typed.text.trim() == widget.name;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return AlertDialog(
      title: Text(trf('Excluir {0}?', [widget.name])),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('A pasta do projeto e tudo o que há nela vão para a Lixeira do Windows:')),
            const SizedBox(height: 6),
            SelectableText(widget.path, style: monoStyle(size: 12, color: c.textSecondary)),
            const SizedBox(height: 16),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: tr('Para confirmar, digite o nome do projeto: ')),
                  TextSpan(
                    text: widget.name,
                    style: monoStyle(size: 12.5, color: c.textStrong),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('delete-project-name'),
              controller: _typed,
              autofocus: true,
              style: monoStyle(size: 13, color: c.text),
              decoration: InputDecoration(hintText: widget.name),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (_matches) Navigator.pop(context, true);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(S.cancel)),
        FilledButton(
          key: const ValueKey('delete-project-confirm'),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: Text(tr('Excluir projeto')),
        ),
      ],
    );
  }
}
