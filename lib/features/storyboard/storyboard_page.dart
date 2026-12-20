import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show PathMetric;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart'
    show BoxHitTestResult, RenderProxyBox, RenderRepaintBoundary, TransformLayer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/icons.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/codec/expr_eval.dart';
import '../../core/model/loom_node.dart';
import '../../core/preview/interpreter.dart';
import '../../core/preview/node_marker.dart';
import '../../core/preview/theme_reader.dart';
import '../../core/project/flutter_project.dart';
import '../../core/project/storyboard.dart';
import '../../core/theme/theme_codec.dart' show ThemeColorEntry;
import '../canvas/canvas_view.dart' show CanvasScrollbars, canvasProvider;
import '../editor/editor_controller.dart';
import '../editor/new_page_dialog.dart';
import '../editor/widgets.dart' show SearchField;

/// The page's name over its picture.
const _headerH = 28.0;

/// The components on a page: a grid of tiles beside its picture.
const _sideGap = 12.0;
const _tileW = 86.0;
const _tileH = 64.0;
const _tileGap = 6.0;

/// A folder of components in the grid: a box with its name on top.
const _groupPad = 6.0;
const _groupLabelH = 22.0;
const _groupGap = 10.0;

/// The miniature inside a tile.
const _miniW = _tileW - 8;
const _miniH = 38.0;

/// Largest picture of a page: the screen size of the canvas fits in it.
const _maxThumb = Size(360, 390);

/// Below this zoom the components' tiles show only their names.
const _tileDetailZoom = 0.4;

/// Below this zoom the pages show only their frame and name.
const _pageDetailZoom = 0.2;

/// A component opened as a dialog or sheet is drawn smaller than a page.
const _popupScale = 0.75;

/// A folder of components beside a page and the components of it there.
typedef _TileGroup = ({String folder, List<String> comps});

/// Sizes of the cards on the board: pages (in the canvas' screen size, with
/// their components' grid beside, grouped by folder) and components opened
/// as pop-ups.
class _Geo {
  _Geo(this.screen, this.tiles, this.popups)
    : thumb = Size(screen.width * _scaleOf(screen), screen.height * _scaleOf(screen)),
      _sig = [
        for (final e in tiles.entries)
          '${e.key}:${[for (final g in e.value) '${g.folder}=${g.comps.length}'].join('/')}',
        ...popups,
      ].join(',');

  final Size screen;
  final Size thumb;

  /// Page → its components by folder (in the order of the grid).
  final Map<String, List<_TileGroup>> tiles;

  /// Components opened as a dialog or bottom sheet (cards of their own).
  final Set<String> popups;
  final String _sig;

  static double _scaleOf(Size s) =>
      math.min(_maxThumb.width / s.width, _maxThumb.height / s.height);

  Size get popupThumb => thumb * _popupScale;

  /// Tiles per column inside a folder box: as many as fit beside the picture.
  int get rows => math.max(
    1,
    ((thumb.height - _groupLabelH - 2 * _groupPad + _tileGap) / (_tileH + _tileGap)).floor(),
  );

  int columnsOf(_TileGroup g) => (g.comps.length / rows).ceil();

  /// Loose components (no folder) have no box around them.
  static double padOf(String folder) => folder.isEmpty ? 0 : _groupPad;

  double groupWidth(_TileGroup g) =>
      2 * padOf(g.folder) + columnsOf(g) * (_tileW + _tileGap) - _tileGap;

  /// Width of the components' boxes beside [n] (0: none).
  double gridWidth(String n) {
    final gs = popups.contains(n) ? const <_TileGroup>[] : tiles[n] ?? const [];
    if (gs.isEmpty) return 0;
    return gs.fold(0.0, (w, g) => w + groupWidth(g)) + (gs.length - 1) * _groupGap;
  }

  /// Width of the picture of [n].
  double pictureW(String n) => popups.contains(n) ? popupThumb.width : thumb.width;
  double pictureH(String n) => popups.contains(n) ? popupThumb.height : thumb.height;

  double widthOf(String n) {
    final grid = gridWidth(n);
    return pictureW(n) + (grid == 0 ? 0 : _sideGap + grid);
  }

  double heightOf(String n) => _headerH + pictureH(n);

  /// Middle of the picture of [n], from the card's top.
  double midOf(String n) => _headerH + pictureH(n) / 2;

  Rect? rect(String n, Map<String, StoryPoint> pos) {
    final p = pos[n];
    return p == null ? null : Rect.fromLTWH(p.x, p.y, widthOf(n), heightOf(n));
  }

  /// Where the tile of [comp] is beside [page] (null: not on it).
  Rect? tileRect(String page, String comp, Map<String, StoryPoint> pos) {
    final p = pos[page];
    if (p == null) return null;
    var x = p.x + thumb.width + _sideGap;
    for (final g in tiles[page] ?? const <_TileGroup>[]) {
      final i = g.comps.indexOf(comp);
      if (i >= 0) {
        return Rect.fromLTWH(
          x + padOf(g.folder) + (i ~/ rows) * (_tileW + _tileGap),
          p.y + _headerH + _groupLabelH + _groupPad + (i % rows) * (_tileH + _tileGap),
          _tileW,
          _tileH,
        );
      }
      x += groupWidth(g) + _groupGap;
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is _Geo && other.screen == screen && other._sig == _sig;

  @override
  int get hashCode => Object.hash(screen, _sig);
}

/// Storyboard: every page of the app in miniature (in the canvas' screen
/// size), with arrows for the navigations between them, the components of
/// each page in a grid beside it, the components opened as dialogs or sheets
/// as cards of their own and the pages grouped by folder. Cards are dragged
/// around (positions kept in `.flutteryx/storyboard.json`); a click on a
/// component lights the arrows that go through it; a double click opens the
/// page, the component or the widget that navigates in Construir.
class StoryboardPage extends ConsumerStatefulWidget {
  const StoryboardPage({super.key});

  @override
  ConsumerState<StoryboardPage> createState() => _StoryboardPageState();
}

class _StoryboardPageState extends ConsumerState<StoryboardPage> {
  Offset _pan = Offset.zero;
  double _zoom = 0.6;
  Size _viewport = Size.zero;
  bool _fitted = false;
  Size? _fittedScreen;

  /// Positions the user chose (all pages, once one was moved).
  Map<String, StoryPoint> _saved = {};
  String? _loadedRoot;

  String? _selected;

  /// The component whose arrows are lit (the other cards fade).
  String? _component;

  /// The arrow clicked (lit, with its details in the status line).
  StoryLink? _link;
  String? _dragging;
  Offset? _dragStart;
  Map<String, StoryPoint>? _dragOrigin;
  DateTime _lastTap = DateTime(0);
  StoryLink? _lastTapLink;

  /// Search of pages.
  final _search = TextEditingController();
  String _query = '';
  int _match = 0;

  /// Links, components and pictures, rebuilt when the code changes.
  int _linksRevision = -1;
  List<StoryLink> _links = const [];
  Map<String, List<StoryUse>> _uses = const {};

  /// Page → components on it → the component it comes inside of (null: on
  /// the page itself). Pop-ups are not in it.
  Map<String, Map<String, String?>> _all = const {};

  /// Components opened as a dialog or bottom sheet.
  List<String> _popups = const [];
  Map<String, String> _folders = const {};

  /// Component → its folder ('' = none), as in the Construir panel.
  Map<String, String> _compFolders = const {};
  String? _start;
  Object? _thumbKey;
  final _thumbs = <String, Widget>{};
  final _minis = <String, Widget>{};
  final _popupPictures = <String, Widget>{};

  /// Pictures already drawn, kept as images: moving and zooming the board
  /// only shows them (redrawn when the code, theme or size changes).
  final _images = <String, ui.Image>{};

  void _clearImages() {
    for (final i in _images.values) {
      i.dispose();
    }
    _images.clear();
  }

  final _registry = MarkerRegistry();

  EditorController get _ctrl => ref.read(editorProvider.notifier);

  @override
  void dispose() {
    _clearImages();
    _registry.dispose();
    _search.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ data

  Map<String, String> _buffers(EditorState s) => {
    for (final e in s.buffers.entries)
      if (e.value != deletedFile && e.key.endsWith('.dart')) e.key: e.value,
  };

  void _sync(EditorState s, List<WidgetClassInfo> pageInfos) {
    if (s.root != _loadedRoot) {
      _loadedRoot = s.root;
      _saved = s.root == null ? {} : {...StoryboardLayout.read(s.root!).positions};
      _fitted = false;
      _selected = null;
      _component = null;
    }
    if (s.revision != _linksRevision) {
      _linksRevision = s.revision;
      final buffers = _buffers(s);
      final set = {for (final pg in pageInfos) pg.name};
      _start = storyStartPage(buffers: buffers, pages: set, home: _ctrl.homePageClass);
      _uses = storyComponents(
        classes: s.classes,
        buffers: buffers,
        pages: set,
        components: {for (final c in s.components) c.name},
      );
      // A component opened as a dialog or sheet has a card of its own and
      // is not repeated in the grid of the page.
      final split = storyPopups(_uses, set);
      _uses = split.uses;
      _popups = split.popups;
      _links = storyLinks(
        classes: s.classes,
        buffers: buffers,
        pages: set,
        uses: _uses,
        popups: _popups.toSet(),
      );
      final inline = {
        for (final e in _uses.entries)
          e.key: [
            for (final u in e.value)
              if (!u.popup) u,
          ],
      };
      _all = {for (final pg in set) pg: storyAllComponents(pg, inline)};
      _folders = {for (final pg in pageInfos) pg.name: _ctrl.folderOf(pg)};
      _compFolders = {for (final c in s.components) c.name: _ctrl.folderOf(c)};
      // A pop-up goes with the first page that opens it.
      for (final pp in _popups) {
        final by = _links.where((l) => l.opens && l.to == pp && set.contains(l.from));
        _folders[pp] = by.isEmpty ? '' : _folders[by.first.from] ?? '';
      }
      if (_component != null && !s.classes.containsKey(_component)) _component = null;
    }
  }

  /// [comps] by folder: each folder where its first component is, the
  /// components of a folder together in their order.
  List<_TileGroup> _groupsOf(List<String> comps) {
    final by = <String, List<String>>{};
    for (final c in comps) {
      (by[_compFolders[c] ?? ''] ??= []).add(c);
    }
    // The folders next to the page, the loose components after them.
    return [
      for (final e in by.entries)
        if (e.key.isNotEmpty) (folder: e.key, comps: e.value),
      if (by[''] case final loose?) (folder: '', comps: loose),
    ];
  }

  Map<String, StoryPoint> _positions(List<String> nodes, _Geo geo) => autoStoryLayout(
    pages: nodes,
    links: _links,
    start: _start,
    saved: _saved,
    folders: _folders,
    heights: {for (final n in nodes) n: geo.heightOf(n)},
    widths: {for (final n in nodes) n: geo.widthOf(n)},
    cell: (w: 90, h: 60),
  );

  void _save() {
    final root = _loadedRoot;
    if (root != null) StoryboardLayout(_saved).write(root);
  }

  /// Back to the automatic layout (by folder and navigation).
  void _arrange() {
    setState(() {
      _saved = {};
      _fitted = false;
    });
    _save();
  }

  // ------------------------------------------------------------ view

  /// Folder → the area around its pages (with room for its name on top).
  Map<String, Rect> _groups(Map<String, StoryPoint> pos, _Geo geo) {
    final out = <String, Rect>{};
    for (final e in _folders.entries) {
      if (e.value.isEmpty) continue;
      final r = geo.rect(e.key, pos);
      if (r == null) continue;
      out[e.value] = out[e.value]?.expandToInclude(r) ?? r;
    }
    return {
      for (final e in out.entries)
        e.key: Rect.fromLTRB(
          e.value.left - 20,
          e.value.top - 50,
          e.value.right + 20,
          e.value.bottom + 20,
        ),
    };
  }

  Rect _bounds(Map<String, StoryPoint> pos, _Geo geo) {
    Rect? r;
    for (final pg in pos.keys) {
      final c = geo.rect(pg, pos)!;
      r = r == null ? c : r.expandToInclude(c);
    }
    for (final g in _groups(pos, geo).values) {
      r = r == null ? g : r.expandToInclude(g);
    }
    return r ?? Rect.zero;
  }

  void _fit(Map<String, StoryPoint> pos, _Geo geo) {
    if (_viewport.isEmpty || pos.isEmpty) return;
    // 60px around, more than the scrollbars' margin: nothing to scroll after a fit.
    final b = _bounds(pos, geo);
    final z = math
        .min((_viewport.width - 120) / b.width, (_viewport.height - 120) / b.height)
        .clamp(0.1, 1.0);
    _zoom = z;
    _pan = Offset(
      (_viewport.width - b.width * z) / 2 - b.left * z,
      (_viewport.height - b.height * z) / 2 - b.top * z,
    );
  }

  void _zoomAt(Offset focal, double factor) {
    final z = (_zoom * factor).clamp(0.1, 4.0);
    setState(() {
      _pan = focal - (focal - _pan) * (z / _zoom);
      _zoom = z;
    });
  }

  Offset _toWorld(Offset local) => (local - _pan) / _zoom;

  /// As on the canvas: the wheel zooms where the mouse is; Shift + wheel
  /// moves sideways.
  void _onSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    if (HardwareKeyboard.instance.isShiftPressed) {
      setState(() => _pan += Offset(-e.scrollDelta.dy, 0));
    } else if (e.scrollDelta.dy != 0) {
      _zoomAt(e.localPosition, e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1);
    }
  }

  /// Moves the view so [page] is in the middle (zooming in when it would
  /// be too small to see).
  void _centerOn(String page, Map<String, StoryPoint> pos, _Geo geo) {
    final r = geo.rect(page, pos);
    if (r == null) return;
    setState(() {
      _selected = page;
      if (_zoom < 0.5) _zoom = 0.5;
      _pan = Offset(_viewport.width / 2, _viewport.height / 2) - r.center * _zoom;
    });
  }

  // ----------------------------------------------------------- search

  List<String> _matches(List<WidgetClassInfo> pages) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return [
      for (final pg in pages)
        if (pg.name.toLowerCase().contains(q) || pg.displayName.toLowerCase().contains(q)) pg.name,
    ];
  }

  void _onSearch(String q, List<WidgetClassInfo> pages, Map<String, StoryPoint> pos, _Geo geo) {
    _query = q;
    _match = 0;
    final m = _matches(pages);
    if (m.isNotEmpty) {
      _centerOn(m.first, pos, geo);
    } else {
      setState(() {});
    }
  }

  void _nextMatch(List<WidgetClassInfo> pages, Map<String, StoryPoint> pos, _Geo geo) {
    final m = _matches(pages);
    if (m.isEmpty) return;
    _match = (_match + 1) % m.length;
    _centerOn(m[_match], pos, geo);
  }

  // ----------------------------------------------------------- open

  void _openClass(String cls) {
    _ctrl.openClass(cls);
    _ctrl.setView(EditorView.build);
  }

  /// Opens the class whose code navigates and selects the widget that does it.
  void _openLink(StoryLink l) {
    final cls = l.via ?? l.from;
    _ctrl.openClass(cls);
    final root = ref.read(editorProvider).classes[cls]?.root;
    final at = l.offset;
    if (root != null && at != null) {
      LoomNode? best;
      for (final n in root.descendants) {
        if (n.span.contains(at) && (best == null || n.span.length < best.span.length)) best = n;
      }
      if (best != null && best.id != root.id) _ctrl.select(best.id);
    }
    _ctrl.setView(EditorView.build);
  }

  // --------------------------------------------------------- pictures

  /// The interpreted build of [cls] (empty when it can't be drawn).
  Widget _content(EditorState s, String cls, ThemeData theme, EvalEnv base) {
    final info = s.classes[cls];
    final root = info?.root;
    if (info == null || root == null) return const SizedBox.shrink();
    try {
      var env = base.child(classConstants(info, base));
      if (info.buildPrelude.isNotEmpty) env = env.child(runPrelude(info.buildPrelude, env));
      final scope = PreviewScope(
        classes: s.classes,
        registry: _registry,
        theme: theme,
        projectRoot: s.root,
        markIds: false,
        env: env,
        visibility: s.previewVisibility,
      );
      return const Interpreter().build(root, scope);
    } catch (_) {
      return const SizedBox.shrink();
    }
  }

  /// [child] drawn on a [size] screen in the project's theme and language,
  /// kept as an image ([id]) once drawn.
  Widget _screen(String id, ThemeData theme, Size size, Widget child, {Color? color}) {
    Widget screen = MediaQuery(
      data: MediaQueryData(size: size, devicePixelRatio: 1, textScaler: TextScaler.noScaling),
      child: Theme(
        data: theme,
        child: DefaultTextStyle(
          style: theme.textTheme.bodyMedium ?? const TextStyle(),
          child: Material(
            color: color ?? Colors.transparent,
            child: SizedBox.fromSize(size: size, child: child),
          ),
        ),
      ),
    );
    final locale = _ctrl.previewLocale;
    if (locale != null && GlobalMaterialLocalizations.delegate.isSupported(locale)) {
      screen = Localizations.override(
        context: context,
        locale: locale,
        delegates: GlobalMaterialLocalizations.delegates,
        child: screen,
      );
    }
    return _Snapshot(
      id: id,
      cache: _images,
      child: IgnorePointer(
        child: ExcludeFocus(
          child: FittedBox(fit: BoxFit.contain, child: screen),
        ),
      ),
    );
  }

  Widget _thumb(EditorState s, String page, ThemeData theme, EvalEnv env, Size screen) =>
      _thumbs[page] ??= _screen(
        'page:$page',
        theme,
        screen,
        _content(s, page, theme, env),
        color: theme.scaffoldBackgroundColor,
      );

  /// A component in miniature: centered on a strip as wide as the screen
  /// (the shape of its tile), on a clear background so one without a
  /// background of its own shows as it is. One taller than the strip is
  /// shrunk to fit instead of being cut.
  Widget _mini(EditorState s, String comp, ThemeData theme, EvalEnv env, Size screen) =>
      _minis[comp] ??= _screen(
        'mini:$comp',
        theme,
        Size(screen.width, screen.width * _miniH / _miniW),
        _FitTall(maxHeight: screen.height, child: _content(s, comp, theme, env)),
      );

  /// A component opened as a dialog or sheet: over the dimmed screen, as the
  /// app shows it (Flutter's default barrier).
  Widget _popupPicture(EditorState s, String comp, ThemeData theme, EvalEnv env, Size screen) =>
      _popupPictures[comp] ??= _screen(
        'popup:$comp',
        theme,
        screen,
        ColoredBox(
          color: Colors.black54,
          child: Center(child: _content(s, comp, theme, env)),
        ),
        color: theme.scaffoldBackgroundColor,
      );

  FlutterFlowPalette? _palette(EditorState s) {
    for (final e in s.buffers.entries) {
      final n = e.key.replaceAll('\\', '/');
      if ((n.endsWith('/flutter_flow/flutter_flow_theme.dart') ||
              n.endsWith('/lib/theme/app_theme.dart')) &&
          e.value != deletedFile) {
        return FlutterFlowPalette.fromSource(e.value);
      }
    }
    return null;
  }

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => (s.revision, s.root, s.previewVisibility)));
    // The pages are drawn in the canvas' screen size (phone, tablet, desktop…).
    final screen = ref.watch(canvasProvider.select((cs) => cs.size));
    final s = ref.read(editorProvider);
    final pageInfos = s.pages;
    final pages = [for (final pg in pageInfos) pg.name];
    _sync(s, pageInfos);
    final geo = _Geo(screen, {
      for (final pg in pages) pg: _groupsOf([...?_all[pg]?.keys]),
    }, _popups.toSet());
    if (_fittedScreen != screen) {
      _fittedScreen = screen;
      _fitted = false;
    }
    final pos = _positions([...pages, ..._popups], geo);
    final names = {
      for (final pg in pageInfos) pg.name: pg.displayName,
      for (final pp in _popups) pp: s.classes[pp]?.displayName ?? pp,
    };
    final linked = <String>{
      for (final l in _links) ...[l.from, l.to],
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(c, pageInfos, pos, geo),
        Divider(height: 1, color: c.border),
        Expanded(
          child: pages.isEmpty
              ? _empty(c)
              : LayoutBuilder(
                  builder: (context, box) {
                    _viewport = box.biggest;
                    if (!_fitted) {
                      _fitted = true;
                      _fit(pos, geo);
                      // The header was built before: show the new zoom.
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() {});
                      });
                    }
                    return _board(c, s, pageInfos, pos, geo, names, linked);
                  },
                ),
        ),
      ],
    );
  }

  Widget _header(
    LoomColors c,
    List<WidgetClassInfo> pageInfos,
    Map<String, StoryPoint> pos,
    _Geo geo,
  ) {
    final count = pageInfos.length;
    Widget zoomButton(String label, String tip, VoidCallback onTap) => Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: SizedBox(
          width: 26,
          height: 24,
          child: Center(
            child: Text(label, style: TextStyle(fontSize: 14, color: c.text2)),
          ),
        ),
      ),
    );
    final center = Offset(_viewport.width / 2, _viewport.height / 2);
    final matches = _matches(pageInfos);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 16, 12),
      child: Row(
        children: [
          Icon(LoomIcons.storyboard, size: 18, color: c.textSecondary),
          const SizedBox(width: 8),
          Text(tr('Storyboard'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(width: 14),
          Expanded(
            child: Tooltip(
              message: tr('O tamanho de tela é o do canvas: troque na barra de cima.'),
              child: Text(
                trf('{0} páginas · {1} navegações · {2}', [
                  count,
                  _links.where((l) => !l.opens).length,
                  '${geo.screen.width.round()}×${geo.screen.height.round()}',
                ]),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
            ),
          ),
          if (count > 0) ...[
            SizedBox(
              width: 220,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.enter): () =>
                      _nextMatch(pageInfos, pos, geo),
                  const SingleActivator(LogicalKeyboardKey.escape): () {
                    _search.clear();
                    _onSearch('', pageInfos, pos, geo);
                  },
                },
                child: SearchField(
                  controller: _search,
                  hint: tr('Buscar página'),
                  onChanged: (q) => _onSearch(q, pageInfos, pos, geo),
                ),
              ),
            ),
            if (_query.trim().isNotEmpty) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: tr('Enter vai para a próxima'),
                child: Text(
                  matches.isEmpty ? '0' : '${_match + 1}/${matches.length}',
                  style: monoStyle(size: 11.5, color: c.textMuted),
                ),
              ),
            ],
            const SizedBox(width: 10),
            Tooltip(
              message: tr('Volta a organizar as páginas por pasta e pela ordem da navegação'),
              child: OutlinedButton.icon(
                onPressed: _saved.isEmpty ? null : _arrange,
                icon: const Icon(TablerIcons.layout_distribute_vertical, size: 15),
                label: Text(tr('Organizar')),
              ),
            ),
            const SizedBox(width: 10),
            ControlGroup(
              children: [
                zoomButton('−', tr('Diminuir zoom'), () => _zoomAt(center, 1 / 1.2)),
                Tooltip(
                  message: tr('Ajustar à tela'),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => setState(() => _fit(pos, geo)),
                    child: SizedBox(
                      width: 46,
                      height: 24,
                      child: Center(
                        child: Text(
                          '${(_zoom * 100).round()}%',
                          style: monoStyle(size: 12, color: c.text2),
                        ),
                      ),
                    ),
                  ),
                ),
                zoomButton('+', tr('Aumentar zoom'), () => _zoomAt(center, 1.2)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _empty(LoomColors c) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LoomIcons.storyboard, size: 30, color: c.textMuted),
        const SizedBox(height: 12),
        Text(
          tr('Crie a primeira página para ver o fluxo do app aqui.'),
          style: TextStyle(fontSize: 13, color: c.textMuted),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () => showNewPageDialog(context, ref, page: true),
          child: Text(tr('Criar página')),
        ),
      ],
    ),
  );

  StoryLink? _linkAt(Offset world, Map<String, StoryPoint> pos, _Geo geo) {
    final tol = 7 / _zoom;
    StoryLink? best;
    var bestD = tol;
    for (final l in _links) {
      final curve = _curveOf(l, pos, _links, geo);
      if (curve == null) continue;
      var prev = curve.at(0);
      for (var i = 1; i <= 24; i++) {
        final cur = curve.at(i / 24);
        final d = _distToSegment(world, prev, cur);
        if (d < bestD) {
          bestD = d;
          best = l;
        }
        prev = cur;
      }
    }
    return best;
  }

  /// Starts moving [pages] (one page, or every page of a folder).
  void _startDrag(List<String> pages, Offset global, Map<String, StoryPoint> pos) {
    setState(() {
      // From now on the layout is the user's: keep every page put.
      if (_saved.isEmpty) _saved = {...pos};
      _dragging = pages.length == 1 ? pages.single : null;
      if (pages.length == 1) _selected = pages.single;
      _dragStart = global;
      _dragOrigin = {
        for (final pg in pages)
          if (pos[pg] != null) pg: pos[pg]!,
      };
    });
  }

  void _updateDrag(Offset global) {
    final o = _dragOrigin;
    final st = _dragStart;
    if (o == null || st == null) return;
    final d = (global - st) / _zoom;
    setState(() {
      for (final e in o.entries) {
        _saved[e.key] = (x: e.value.x + d.dx, y: e.value.y + d.dy);
      }
    });
  }

  void _endDrag() {
    setState(() {
      _dragging = null;
      _dragStart = null;
      _dragOrigin = null;
    });
    _save();
  }

  /// The arrows that go through [comp]: its navigations (on a page or as a
  /// pop-up) and the pages that open it.
  List<StoryLink> _linksOf(String comp) => [
    for (final l in _links)
      if (l.via == comp || l.from == comp || l.to == comp) l,
  ];

  Widget _board(
    LoomColors c,
    EditorState s,
    List<WidgetClassInfo> pageInfos,
    Map<String, StoryPoint> pos,
    _Geo geo,
    Map<String, String> names,
    Set<String> linked,
  ) {
    final comp = _component;
    final compLinks = comp == null ? null : _linksOf(comp);
    // With a component chosen, the cards its arrows touch (and the pages it is on).
    final involved = compLinks == null
        ? null
        : {
            ?comp,
            for (final l in compLinks) ...[l.from, l.to],
            for (final e in _all.entries)
              if (e.value.containsKey(comp)) e.key,
          };
    final found = _query.trim().isEmpty ? null : _matches(pageInfos).toSet();
    String compName(String cls) => s.classes[cls]?.displayName ?? cls;

    // Pictures: one theme per frame; rebuilt when the code, theme or size changes.
    final entry = findAppEntry(s.parsed.values);
    final appColors = <String, Color>{
      for (final e in _ctrl.appColors?.colors ?? const <ThemeColorEntry>[]) e.name: Color(e.value),
    };
    final key = (
      s.revision,
      entry.themeSource,
      s.previewVisibility,
      PreviewTranslations.language,
      geo.screen,
    );
    if (key != _thumbKey) {
      _thumbKey = key;
      _thumbs.clear();
      _minis.clear();
      _popupPictures.clear();
      _clearImages();
    }
    final theme = readProjectTheme(entry.themeSource, appColors: appColors);
    ProjectData.use(s.parsed.values);
    final env = EvalEnv(
      theme: theme,
      screenSize: geo.screen,
      flutterFlow: _palette(s),
      appColors: appColors,
    );

    // Only cards on screen are drawn; the others show their frame.
    final visible = Rect.fromPoints(
      _toWorld(Offset.zero),
      _toWorld(_viewport.bottomRight(Offset.zero)),
    ).inflate(200);
    final groups = _groups(pos, geo);
    final bounds = _bounds(pos, geo).inflate(400);
    final origin = bounds.topLeft;

    final groupWidgets = <Widget>[
      for (final g in groups.entries)
        Positioned(
          left: g.value.left - origin.dx,
          top: g.value.top - origin.dy,
          width: g.value.width,
          height: g.value.height,
          child: _FolderGroup(
            name: g.key,
            count: [
              for (final pg in pageInfos)
                if (_folders[pg.name] == g.key) pg,
            ].length,
            onDragStart: (global) => _startDrag(
              [
                for (final e in _folders.entries)
                  if (e.value == g.key) e.key,
              ],
              global,
              pos,
            ),
            onDragUpdate: _updateDrag,
            onDragEnd: _endDrag,
          ),
        ),
    ];

    final popups = _popups.toSet();
    final active = <String>{?_selected, ?_dragging};
    final cards = <Widget>[
      for (final e in pos.entries)
        Positioned(
          left: e.value.x - origin.dx,
          top: e.value.y - origin.dy,
          width: geo.widthOf(e.key),
          height: geo.heightOf(e.key),
          child: _PageCard(
            name: names[e.key] ?? e.key,
            thumb: Size(geo.pictureW(e.key), geo.pictureH(e.key)),
            rows: geo.rows,
            popup: popups.contains(e.key),
            selected: _selected == e.key || comp == e.key,
            start: e.key == _start,
            loose: !linked.contains(e.key) && e.key != _start,
            dim:
                (involved != null && !involved.contains(e.key)) ||
                (found != null && !found.contains(e.key)),
            components: [
              for (final g in geo.tiles[e.key] ?? const <_TileGroup>[])
                (
                  folder: g.folder,
                  rows: [
                    for (final cl in g.comps)
                      _CompRow(
                        cl,
                        compName(cl),
                        via: _all[e.key]?[cl] == null ? null : compName(_all[e.key]![cl]!),
                      ),
                  ],
                ),
            ],
            activeComponent: comp,
            onComponent: (cl) => setState(() {
              _link = null;
              _component = _component == cl ? null : cl;
              _selected = null;
            }),
            onOpenComponent: _openClass,
            // Far away (or very small) only the frame is drawn.
            picture: _zoom >= _pageDetailZoom && visible.overlaps(geo.rect(e.key, pos)!)
                ? popups.contains(e.key)
                      ? _popupPicture(s, e.key, theme, env, geo.screen)
                      : _thumb(s, e.key, theme, env, geo.screen)
                : null,
            mini: _zoom < _tileDetailZoom ? null : (cl) => _mini(s, cl, theme, env, geo.screen),
            onTap: () => setState(() {
              _link = null;
              _selected = e.key;
              _component = popups.contains(e.key) ? e.key : null;
            }),
            onDoubleTap: () => _openClass(e.key),
            onDragStart: (g) => _startDrag([e.key], g, pos),
            onDragUpdate: _updateDrag,
            onDragEnd: _endDrag,
          ),
        ),
    ];

    final world = Transform(
      transform: Matrix4.identity()
        ..translateByDouble(_pan.dx + origin.dx * _zoom, _pan.dy + origin.dy * _zoom, 0, 1)
        ..scaleByDouble(_zoom, _zoom, 1, 1),
      child: SizedBox(
        width: bounds.width,
        height: bounds.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ...groupWidgets,
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _LinksPainter(
                    links: _links,
                    pos: pos,
                    origin: origin,
                    zoom: _zoom,
                    active: active,
                    component: comp,
                    hover: _link,
                    color: c.textDim,
                    accent: c.accent,
                    geo: geo,
                    lit: false,
                  ),
                ),
              ),
            ),
            ...cards,
            // The lit arrows over the cards, so none hides behind a page.
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _LinksPainter(
                    links: _links,
                    pos: pos,
                    origin: origin,
                    zoom: _zoom,
                    active: active,
                    component: comp,
                    hover: _link,
                    color: c.textDim,
                    accent: c.accent,
                    geo: geo,
                    lit: true,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final hover = _link;
    final status = hover != null
        ? [
            hover.opens
                ? trf('{0} abre {1} em diálogo ou folha', [
                    names[hover.from] ?? hover.from,
                    names[hover.to] ?? hover.to,
                  ])
                : trf('{0} → {1}', [names[hover.from] ?? hover.from, names[hover.to] ?? hover.to]),
            if (hover.via != null) trf('pelo componente {0}', [compName(hover.via!)]),
            if (hover.replace) tr('sem voltar'),
            tr('duplo clique abre a ação'),
          ].join(' · ')
        : comp != null
        ? compLinks!.isEmpty
              ? trf('{0} não leva a nenhuma página · duplo clique abre no Construir', [
                  compName(comp),
                ])
              : compLinks.length == 1
              ? trf('{0}: 1 caminho passa por ele · duplo clique abre no Construir', [
                  compName(comp),
                ])
              : trf('{0}: {1} caminhos passam por ele · duplo clique abre no Construir', [
                  compName(comp),
                  compLinks.length,
                ])
        : tr(
            'Roda: zoom · Shift+roda: para os lados · arraste o fundo para mover · '
            'clique num componente para ver para onde ele leva',
          );
    final b = _bounds(pos, geo);

    return Listener(
      onPointerSignal: _onSignal,
      // Arrows are only looked for on a click (not while the mouse moves).
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => setState(() => _pan += d.delta),
        // Double clicks are timed here: a double-tap recognizer would
        // hold every click on the board (and its buttons) for 300 ms.
        onTapUp: (d) {
          final l = _linkAt(_toWorld(d.localPosition), pos, geo);
          final now = DateTime.now();
          final double =
              l != null &&
              identical(l, _lastTapLink) &&
              now.difference(_lastTap) < kDoubleTapTimeout;
          _lastTap = now;
          _lastTapLink = l;
          if (double) {
            _openLink(l);
            return;
          }
          setState(() {
            _link = l;
            _selected = null;
            _component = null;
          });
        },
        child: ClipRect(
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: c.canvas,
                  child: CustomPaint(painter: DotGridPainter(c.canvasDot)),
                ),
              ),
              Positioned.fill(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: 0,
                  minHeight: 0,
                  maxWidth: double.infinity,
                  maxHeight: double.infinity,
                  child: world,
                ),
              ),
              // Scrollbars when part of the board is out of view (as on the canvas).
              Positioned.fill(
                child: CanvasScrollbars(
                  viewport: _viewport,
                  content: Rect.fromLTWH(
                    _pan.dx + b.left * _zoom,
                    _pan.dy + b.top * _zoom,
                    b.width * _zoom,
                    b.height * _zoom,
                  ),
                  onPan: (d) => setState(() => _pan += d),
                  onGrab: () {},
                ),
              ),
              Positioned(
                left: 14,
                bottom: 10,
                right: 14,
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        status,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(size: 11, color: c.textMuted),
                      ),
                    ),
                    if (_links.isEmpty) ...[
                      const SizedBox(width: 12),
                      Text(
                        tr('Nenhuma navegação ainda: adicione a ação Navegar a um botão.'),
                        style: TextStyle(fontSize: 12, color: c.text2),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => _ctrl.setView(EditorView.build),
                        child: Text(tr('Abrir o Construir')),
                      ),
                    ],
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

/// Centers [child] in the space it is given, like [Center]; when the child
/// needs more height than that (up to [maxHeight]), lays it out at its own
/// height and scales it down to fit, so a tall component is not cut.
class _FitTall extends SingleChildRenderObjectWidget {
  const _FitTall({required this.maxHeight, super.child});

  final double maxHeight;

  @override
  _RenderFitTall createRenderObject(BuildContext context) => _RenderFitTall(maxHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderFitTall renderObject) =>
      renderObject.maxHeight = maxHeight;
}

class _RenderFitTall extends RenderProxyBox {
  _RenderFitTall(this._maxHeight);

  double _maxHeight;
  set maxHeight(double v) {
    if (v == _maxHeight) return;
    _maxHeight = v;
    markNeedsLayout();
  }

  double _scale = 1;
  Offset _offset = Offset.zero;

  @override
  void performLayout() {
    size = constraints.biggest;
    final child = this.child;
    if (child == null) return;
    var height = size.height;
    try {
      // Lists and layout builders can't say their height: they get the strip.
      final need = child.getMinIntrinsicHeight(size.width);
      if (need.isFinite && need > height) height = math.min(need, math.max(_maxHeight, height));
    } catch (_) {}
    child.layout(BoxConstraints(maxWidth: size.width, maxHeight: height), parentUsesSize: true);
    final c = child.size;
    _scale = c.height > size.height ? size.height / c.height : 1;
    _offset = Offset((size.width - c.width * _scale) / 2, (size.height - c.height * _scale) / 2);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (_scale == 1) {
      context.paintChild(child, offset + _offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset + _offset,
      Matrix4.diagonal3Values(_scale, _scale, 1),
      (context, o) => context.paintChild(child, o),
      oldLayer: layer is TransformLayer ? layer as TransformLayer : null,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform
      ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
      ..scaleByDouble(_scale, _scale, 1, 1);
  }

  // Drawn as a picture behind IgnorePointer: nothing to hit.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => false;
}

/// [child] drawn once, then kept in [cache] as an image under [id] (shown
/// instead of the widgets, so moving and zooming the board stays light).
/// The picture is taken a moment after it shows, when its fonts and images
/// have loaded.
class _Snapshot extends StatefulWidget {
  const _Snapshot({required this.id, required this.cache, required this.child});
  final String id;
  final Map<String, ui.Image> cache;
  final Widget child;

  @override
  State<_Snapshot> createState() => _SnapshotState();
}

class _SnapshotState extends State<_Snapshot> {
  final _key = GlobalKey();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_Snapshot old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || old.child != widget.child) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    if (widget.cache.containsKey(widget.id)) return;
    _timer = Timer(const Duration(milliseconds: 400), _take);
  }

  void _take() {
    if (!mounted) return;
    if (!widget.cache.containsKey(widget.id)) {
      final box = _key.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) return;
      try {
        // Twice the size: still sharp at 200% zoom.
        widget.cache[widget.id] = box.toImageSync(pixelRatio: 2);
      } catch (_) {
        return;
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.cache[widget.id];
    if (image != null) {
      return RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium);
    }
    return RepaintBoundary(key: _key, child: widget.child);
  }
}

/// The area of a folder of pages: its name on top; dragging the name moves
/// every page of the folder.
class _FolderGroup extends StatefulWidget {
  const _FolderGroup({
    required this.name,
    required this.count,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });
  final String name;
  final int count;
  final ValueChanged<Offset> onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  State<_FolderGroup> createState() => _FolderGroupState();
}

class _FolderGroupState extends State<_FolderGroup> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final w = widget;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface.withValues(alpha: 0.45),
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Tooltip(
            message: tr('Arraste para mover a pasta inteira'),
            child: MouseRegion(
              cursor: SystemMouseCursors.move,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (d) => w.onDragStart(d.globalPosition),
                onPanUpdate: (d) => w.onDragUpdate(d.globalPosition),
                onPanEnd: (_) => w.onDragEnd(),
                onPanCancel: w.onDragEnd,
                child: AnimatedContainer(
                  duration: LoomMotion.fast,
                  curve: LoomMotion.curve,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: _hover ? c.hover : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LoomIcons.folder, size: 15, color: c.textSecondary),
                      const SizedBox(width: 7),
                      Text(
                        w.name,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 8),
                      Text('${w.count}', style: monoStyle(size: 11, color: c.textMuted)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A component in the grid beside a page.
class _CompRow {
  const _CompRow(this.cls, this.name, {this.via});
  final String cls;
  final String name;

  /// Comes inside this component of the page.
  final String? via;
}

/// A page on the storyboard: its name over its picture, and its components
/// in a grid beside it (or a component opened as a pop-up, [popup]).
class _PageCard extends StatefulWidget {
  const _PageCard({
    required this.name,
    required this.thumb,
    required this.rows,
    required this.popup,
    required this.selected,
    required this.start,
    required this.loose,
    required this.dim,
    required this.components,
    required this.activeComponent,
    required this.onComponent,
    required this.onOpenComponent,
    required this.picture,
    required this.mini,
    required this.onTap,
    required this.onDoubleTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });
  final String name;
  final Size thumb;

  /// Tiles per column of the grid.
  final int rows;

  /// A component opened as a dialog or sheet.
  final bool popup;
  final bool selected;
  final bool start;
  final bool loose;

  /// Not what is being looked for (search, component): faded.
  final bool dim;

  /// Its components by folder.
  final List<({String folder, List<_CompRow> rows})> components;
  final String? activeComponent;
  final ValueChanged<String> onComponent;
  final ValueChanged<String> onOpenComponent;

  /// The page drawn (null: off screen, only its frame).
  final Widget? picture;

  /// Null: zoomed too far out, the tiles show only names.
  final Widget Function(String cls)? mini;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final ValueChanged<Offset> onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  State<_PageCard> createState() => _PageCardState();
}

class _PageCardState extends State<_PageCard> {
  bool _hover = false;
  DateTime _lastTap = DateTime(0);

  /// Clicks are timed here, so a single click (and the components' rows)
  /// answer at once instead of waiting for a possible second click.
  void _tap() {
    final now = DateTime.now();
    final double = now.difference(_lastTap) < kDoubleTapTimeout;
    _lastTap = double ? DateTime(0) : now;
    double ? widget.onDoubleTap() : widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final w = widget;
    final border = w.selected
        ? c.accent
        : _hover
        ? c.borderStrong
        : c.border;
    final phone = MouseRegion(
      cursor: SystemMouseCursors.move,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        onPanStart: (d) => w.onDragStart(d.globalPosition),
        onPanUpdate: (d) => w.onDragUpdate(d.globalPosition),
        onPanEnd: (_) => w.onDragEnd(),
        onPanCancel: w.onDragEnd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _headerH,
              child: AnimatedContainer(
                duration: LoomMotion.fast,
                curve: LoomMotion.curve,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  color: _hover ? c.hover : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    ListDot(active: w.selected, square: w.popup),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        w.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: w.selected ? c.textStrong : c.text,
                        ),
                      ),
                    ),
                    if (w.popup)
                      Tooltip(
                        message: tr('Abre em diálogo ou folha, por cima da página'),
                        child: Icon(TablerIcons.app_window, size: 13, color: c.textSecondary),
                      ),
                    if (w.start)
                      Tooltip(
                        message: tr('Página inicial: o app abre nela'),
                        child: Icon(LoomIcons.startPage, size: 13, color: c.textSecondary),
                      ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: w.thumb.height,
              child: AnimatedContainer(
                duration: LoomMotion.fast,
                curve: LoomMotion.curve,
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border.all(color: border, width: w.selected ? 1.5 : 1),
                  borderRadius: BorderRadius.circular(w.popup ? 10 : 14),
                ),
                padding: const EdgeInsets.all(3),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(w.popup ? 7 : 11),
                  child: SizedBox.expand(
                    child:
                        w.picture ??
                        Center(
                          child: Icon(TablerIcons.device_mobile, size: 26, color: c.textMuted),
                        ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final total = w.components.fold(0, (n, g) => n + g.rows.length);
    Widget tile(_CompRow r) => _ComponentTile(
      row: r,
      active: r.cls == w.activeComponent,
      mini: w.picture == null ? null : w.mini?.call(r.cls),
      onTap: () => w.onComponent(r.cls),
      onDoubleTap: () => w.onOpenComponent(r.cls),
    );
    // A folder: its name on top, its components down each column. Loose
    // components (no folder): only the columns, lined up with the boxes'.
    Widget group(({String folder, List<_CompRow> rows}) g) {
      final cols = (g.rows.length / w.rows).ceil();
      final columns = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var col = 0; col < cols; col++)
            Padding(
              padding: EdgeInsets.only(left: col == 0 ? 0 : _tileGap),
              child: Column(
                children: [
                  for (var i = col * w.rows; i < math.min((col + 1) * w.rows, g.rows.length); i++)
                    Padding(
                      padding: EdgeInsets.only(top: i % w.rows == 0 ? 0 : _tileGap),
                      child: tile(g.rows[i]),
                    ),
                ],
              ),
            ),
        ],
      );
      if (g.folder.isEmpty) {
        return SizedBox(
          width: cols * (_tileW + _tileGap) - _tileGap,
          height: w.thumb.height,
          child: Padding(
            padding: const EdgeInsets.only(top: _groupLabelH + _groupPad),
            child: columns,
          ),
        );
      }
      // The border is drawn over the box, so it takes no room from the tiles.
      return Container(
        width: 2 * _groupPad + cols * (_tileW + _tileGap) - _tileGap,
        height: w.thumb.height,
        decoration: BoxDecoration(
          color: c.surface.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(10),
        ),
        foregroundDecoration: BoxDecoration(
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.symmetric(horizontal: _groupPad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: _groupLabelH + _groupPad,
              child: Row(
                children: [
                  Icon(LoomIcons.folder, size: 12, color: c.textSecondary),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      g.folder,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text('${g.rows.length}', style: monoStyle(size: 10, color: c.textMuted)),
                ],
              ),
            ),
            columns,
          ],
        ),
      );
    }

    // As wide as its folder boxes (the count over them is cut to fit).
    final gridW =
        [
          for (final g in w.components)
            2 * _Geo.padOf(g.folder) +
                (g.rows.length / w.rows).ceil() * (_tileW + _tileGap) -
                _tileGap,
        ].fold(0.0, (a, b) => a + b) +
        math.max(0, w.components.length - 1) * _groupGap;
    final card = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: w.thumb.width, child: phone),
        if (total > 0) ...[
          const SizedBox(width: _sideGap),
          SizedBox(
            width: gridW,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: _headerH,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      total == 1 ? tr('1 componente') : trf('{0} componentes', [total]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(size: 10.5, color: c.textMuted),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var k = 0; k < w.components.length; k++) ...[
                      if (k > 0) const SizedBox(width: _groupGap),
                      group(w.components[k]),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
    // Always the same widgets around it, so the tiles keep their state
    // (a double click) when the card fades.
    return Tooltip(
      message: w.loose && !w.dim ? tr('Nenhuma navegação chega nesta página nem sai dela') : '',
      child: AnimatedOpacity(
        opacity: w.dim
            ? 0.3
            : w.loose
            ? 0.5
            : 1,
        duration: LoomMotion.fast,
        curve: LoomMotion.curve,
        child: card,
      ),
    );
  }
}

/// A component beside a page: its miniature and name. A click lights the
/// arrows that go through it; a double click opens it in Construir.
class _ComponentTile extends StatefulWidget {
  const _ComponentTile({
    required this.row,
    required this.active,
    required this.mini,
    required this.onTap,
    required this.onDoubleTap,
  });
  final _CompRow row;
  final bool active;
  final Widget? mini;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  @override
  State<_ComponentTile> createState() => _ComponentTileState();
}

class _ComponentTileState extends State<_ComponentTile> {
  DateTime _lastTap = DateTime(0);

  void _tap() {
    final now = DateTime.now();
    final double = now.difference(_lastTap) < kDoubleTapTimeout;
    _lastTap = double ? DateTime(0) : now;
    double ? widget.onDoubleTap() : widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final w = widget;
    final row = w.row;
    return SizedBox(
      width: _tileW,
      height: _tileH,
      child: Tooltip(
        message: [
          row.name,
          if (row.via != null) trf('dentro de {0}', [row.via!]),
          tr('Clique para ver para onde ele leva · duplo clique abre no Construir'),
        ].join('\n'),
        child: Material(
          color: w.active ? c.selected : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          child: InkWell(
            onTap: _tap,
            borderRadius: BorderRadius.circular(7),
            hoverColor: c.hover,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                border: Border.all(color: w.active ? c.accent : c.border),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The component in miniature.
                  Container(
                    height: _miniH,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(4)),
                    clipBehavior: Clip.antiAlias,
                    child: w.mini ?? Center(child: ListDot(active: w.active, square: true)),
                  ),
                  const Spacer(),
                  Text(
                    row.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(
                      size: 10,
                      color: w.active
                          ? c.textStrong
                          : row.via != null
                          ? c.textSecondary
                          : c.text2,
                    ).copyWith(height: 1.2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A cubic curve from one page to another.
class _Curve {
  const _Curve(this.p0, this.c1, this.c2, this.p3);
  final Offset p0, c1, c2, p3;

  Offset at(double t) {
    final u = 1 - t;
    return p0 * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + p3 * (t * t * t);
  }
}

/// The arrow of [l]: out of the side of the card facing the other one (out
/// of the component's tile when a component of the page navigates). Two
/// cards that open each other get two arrows a little apart.
_Curve? _curveOf(StoryLink l, Map<String, StoryPoint> pos, List<StoryLink> all, _Geo geo) {
  final ra = geo.rect(l.from, pos);
  final rb = geo.rect(l.to, pos);
  if (ra == null || rb == null) return null;
  final tile = l.via == null ? null : geo.tileRect(l.from, l.via!, pos);
  final both = all.any((o) => o.from == l.to && o.to == l.from);
  final shift = both ? (l.from.compareTo(l.to) < 0 ? -14.0 : 14.0) : 0.0;
  // Several arrows leaving the same card: spread them a little.
  final out = [
    for (final o in all)
      if (o.from == l.from && o.via == null) o.to,
  ];
  final spread = tile != null || out.length < 2
      ? 0.0
      : (out.indexOf(l.to) / (out.length - 1) - 0.5) * 60;
  final dx = rb.center.dx - ra.center.dx;
  final dy = rb.center.dy - ra.center.dy;
  Offset p0, p3, d0, d3;
  if (tile != null) {
    // Out of the tile's right side (the grid is right of the page), into
    // the side of the other card that faces it.
    final left = rb.left >= tile.right;
    p0 = Offset(tile.right, tile.center.dy);
    p3 = Offset(left ? rb.left : rb.right, rb.top + geo.midOf(l.to) + shift);
    d0 = const Offset(1, 0);
    d3 = Offset(left ? -1 : 1, 0);
  } else if (dx.abs() >= math.min(ra.width, rb.width) * 0.75) {
    final right = dx > 0;
    p0 = Offset(right ? ra.right : ra.left, ra.top + geo.midOf(l.from) + shift + spread);
    p3 = Offset(right ? rb.left : rb.right, rb.top + geo.midOf(l.to) + shift);
    d0 = Offset(right ? 1 : -1, 0);
    d3 = Offset(right ? -1 : 1, 0);
  } else {
    final down = dy > 0;
    p0 = Offset(
      ra.left + geo.pictureW(l.from) / 2 + shift + spread / 2,
      down ? ra.bottom : ra.top + _headerH,
    );
    p3 = Offset(rb.left + geo.pictureW(l.to) / 2 + shift, down ? rb.top : rb.bottom);
    d0 = Offset(0, down ? 1 : -1);
    d3 = Offset(0, down ? -1 : 1);
  }
  final k = math.max(50.0, (p3 - p0).distance / 2.5);
  return _Curve(p0, p0 + d0 * k, p3 + d3 * k, p3);
}

double _distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len = ab.distanceSquared;
  if (len == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

class _LinksPainter extends CustomPainter {
  _LinksPainter({
    required this.links,
    required this.pos,
    required this.origin,
    required this.zoom,
    required this.active,
    required this.component,
    required this.hover,
    required this.color,
    required this.accent,
    required this.geo,
    required this.lit,
  });
  final _Geo geo;

  /// Draws only the lit arrows (over the cards) or only the others.
  final bool lit;

  /// The component whose arrows are lit (the others fade).
  final String? component;
  final List<StoryLink> links;
  final Map<String, StoryPoint> pos;
  final Offset origin;
  final double zoom;
  final Set<String> active;
  final StoryLink? hover;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(-origin.dx, -origin.dy);
    // Lines stay about as thick on screen at any zoom.
    final w = 1.4 / zoom.clamp(0.4, 1.0);
    // The highlighted ones on top.
    final sorted = [...links]..sort((a, b) => _on(a) ? 1 : (_on(b) ? -1 : 0));
    for (final l in sorted) {
      final on = _on(l);
      if (on != lit) continue;
      final curve = _curveOf(l, pos, links, geo);
      if (curve == null) continue;
      final ink = on
          ? accent
          : component != null
          ? color.withValues(alpha: color.a * 0.35)
          : color;
      final paint = Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = on ? w * 1.4 : w
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(curve.p0.dx, curve.p0.dy)
        ..cubicTo(curve.c1.dx, curve.c1.dy, curve.c2.dx, curve.c2.dy, curve.p3.dx, curve.p3.dy);
      if (l.replace || l.opens) {
        // No way back: dashed; opens a dialog or sheet: dotted.
        final (dash, step) = l.opens ? (2.5, 6.0) : (7.0, 12.0);
        for (final PathMetric m in path.computeMetrics()) {
          for (var d = 0.0; d < m.length; d += step) {
            canvas.drawPath(m.extractPath(d, math.min(d + dash, m.length)), paint);
          }
        }
      } else {
        canvas.drawPath(path, paint);
      }
      // Arrowhead along the curve's last direction.
      final dir = curve.p3 - curve.at(0.96);
      final ang = math.atan2(dir.dy, dir.dx);
      final h = 9 / zoom.clamp(0.4, 1.0);
      final head = Path()
        ..moveTo(curve.p3.dx, curve.p3.dy)
        ..lineTo(curve.p3.dx - h * math.cos(ang - 0.45), curve.p3.dy - h * math.sin(ang - 0.45))
        ..lineTo(curve.p3.dx - h * math.cos(ang + 0.45), curve.p3.dy - h * math.sin(ang + 0.45))
        ..close();
      canvas.drawPath(head, Paint()..color = ink);
      // Start dot.
      canvas.drawCircle(curve.p0, 2.6 / zoom.clamp(0.4, 1.0), Paint()..color = ink);
    }
  }

  bool _on(StoryLink l) =>
      identical(l, hover) ||
      active.contains(l.from) ||
      active.contains(l.to) ||
      (component != null && (l.via == component || l.from == component || l.to == component));

  @override
  bool shouldRepaint(_LinksPainter old) =>
      old.links != links ||
      old.geo != geo ||
      old.pos != pos ||
      old.zoom != zoom ||
      old.hover != hover ||
      old.component != component ||
      old.lit != lit ||
      old.color != color ||
      old.accent != accent ||
      old.active.length != active.length ||
      !old.active.containsAll(active);
}
