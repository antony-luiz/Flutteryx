import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/icons.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/model/loom_node.dart';
import 'dialogs.dart';
import 'drag_payload.dart';
import 'editor_controller.dart';
import 'widgets.dart';

import '../../app/i18n.dart';

/// Asks the name of a new page ([page]) or component folder inside [parent]
/// ('' = top) and creates it (Páginas and the search's "Adicionar › Pasta").
Future<void> newFolder(
  BuildContext context,
  WidgetRef ref, {
  required bool page,
  String parent = '',
}) async {
  final name = await showTextInput(
    context,
    page ? tr('Nova pasta de páginas') : tr('Nova pasta de componentes'),
    hint: tr('ex.: cadastro'),
    action: S.create,
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final error = ref.read(editorProvider.notifier).createFolder(parent, name, pages: page);
  if (error != null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(error)));
  }
}

class PagesPanel extends ConsumerStatefulWidget {
  const PagesPanel({super.key, this.search = true});

  /// Shows the search field (the Construir panel opens it from its toolbar).
  final bool search;

  /// Clock used to pair the two clicks of a double click; tests swap it so a
  /// busy machine can't stretch the gap past 400 ms.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  @override
  ConsumerState<PagesPanel> createState() => _PagesPanelState();
}

/// A page or component being dragged onto a folder.
class _PageDrag {
  const _PageDrag(this.cls, this.page);
  final String cls;
  final bool page;
}

/// A folder of pages or components with what is inside it.
class _Folder {
  _Folder(this.path);
  final String path;
  final sub = <String, _Folder>{};
  final items = <WidgetClassInfo>[];

  String get name => path.split('/').last;
  int get count => items.length + sub.values.fold(0, (n, f) => n + f.count);

  _Folder at(String folder) {
    var f = this;
    if (folder.isEmpty) return f;
    for (final part in folder.split('/')) {
      final path = f.path.isEmpty ? part : '${f.path}/$part';
      f = f.sub.putIfAbsent(part, () => _Folder(path));
    }
    return f;
  }
}

class _PagesPanelState extends ConsumerState<PagesPanel> {
  String _q = '';
  final _closed = <String>{};
  DateTime? _lastTap;
  String? _lastTapName;

  /// The empty folders on disk, read again when the project changes.
  ({Object key, List<String> pages, List<String> comps})? _empty;

  /// The folder a page is being dragged over ('p:' / 'c:' + path).
  String? _dropOn;

  // A click opens the page; a double click (same row, 400 ms like the tree)
  // also shows its widgets in the "Árvore". Done by hand so the single click
  // doesn't wait for the double-click timeout.
  void _tap(EditorController ctrl, String name) {
    final now = PagesPanel.now();
    final isDouble =
        name == _lastTapName &&
        _lastTap != null &&
        now.difference(_lastTap!) < const Duration(milliseconds: 400);
    _lastTap = isDouble ? null : now;
    _lastTapName = name;
    ctrl.openClass(name);
    if (isDouble) ctrl.revealInTree.value++;
  }

  @override
  void didUpdateWidget(PagesPanel old) {
    super.didUpdateWidget(old);
    if (!widget.search && _q.isNotEmpty) _q = '';
  }

  bool _matches(WidgetClassInfo i) {
    final q = _q.trim().toLowerCase();
    return q.isEmpty || i.displayName.toLowerCase().contains(q) || i.name.toLowerCase().contains(q);
  }

  /// Shows [error] (from a folder change), if any, and reads the folders again.
  void _done(String? error) {
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(error)));
    }
    setState(() => _empty = null);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(editorProvider);
    final ctrl = ref.read(editorProvider.notifier);
    final home = ctrl.homeClass;
    final c = LoomColors.of(context);
    final searching = _q.trim().isNotEmpty;
    final key = (s.root, s.revision);
    if (_empty?.key != key) {
      _empty = (
        key: key,
        pages: ctrl.emptyFolders(pages: true),
        comps: ctrl.emptyFolders(pages: false),
      );
    }
    _Folder tree(List<WidgetClassInfo> items, List<String> empty) {
      final root = _Folder('');
      for (final i in items.where(_matches)) {
        root.at(ctrl.folderOf(i)).items.add(i);
      }
      if (!searching) {
        for (final e in empty) {
          root.at(e);
        }
      }
      return root;
    }

    final pages = tree(s.pages, _empty!.pages);
    final comps = tree(s.components, _empty!.comps);

    Widget tile(WidgetClassInfo info, {required bool page}) {
      final selected = info.name == s.currentClass;
      final row = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: GestureDetector(
          onSecondaryTapDown: (d) => _menu(context, ref, info, d.globalPosition),
          child: Material(
            color: selected ? c.selected : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            child: InkWell(
              onTap: () => _tap(ctrl, info.name),
              borderRadius: BorderRadius.circular(7),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            info.displayName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: selected
                                  ? LoomColors.of(context).textStrong
                                  : LoomColors.of(context).item,
                            ),
                          ),
                        ),
                        if (info.name == home)
                          Tooltip(
                            message: S.homePage,
                            child: Icon(TablerIcons.home, size: 13, color: c.textDim),
                          ),
                        SizedBox(
                          width: 22,
                          height: 18,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            iconSize: 14,
                            tooltip: tr('Mais opções'),
                            icon: Icon(TablerIcons.dots, color: c.textDim),
                            onPressed: () {
                              final box = context.findRenderObject() as RenderBox;
                              _menu(
                                context,
                                ref,
                                info,
                                box.localToGlobal(Offset(box.size.width - 20, 0)),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    if (selected)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          p.relative(info.file, from: s.root).replaceAll(r'\', '/'),
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(size: 10.5, color: c.textDim),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      // Dragged onto a folder (or a section's title), it moves there.
      return Draggable<_PageDrag>(
        data: _PageDrag(info.name, page),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: DragChip(info.displayName),
        childWhenDragging: Opacity(opacity: 0.4, child: row),
        child: row,
      );
    }

    // Takes a page/component of the same section dropped on [folder].
    Widget dropOn(String folder, {required bool page, required Widget Function(bool) child}) {
      final id = '${page ? 'p' : 'c'}:$folder';
      return DragTarget<_PageDrag>(
        onWillAcceptWithDetails: (d) {
          final info = s.classes[d.data.cls];
          final ok = d.data.page == page && info != null && ctrl.folderOf(info) != folder;
          if (ok) setState(() => _dropOn = id);
          return ok;
        },
        onLeave: (_) => setState(() => _dropOn = null),
        onAcceptWithDetails: (d) {
          setState(() => _dropOn = null);
          _done(ctrl.moveToFolder(d.data.cls, folder));
        },
        builder: (context, _, _) => child(_dropOn == id),
      );
    }

    Widget header(String t, int count, {required bool page}) {
      final closed = _closed.contains(t);
      return dropOn(
        '',
        page: page,
        child: (hover) => Container(
          color: hover ? c.hover : null,
          child: InkWell(
            onTap: () => setState(() => closed ? _closed.remove(t) : _closed.add(t)),
            child: PanelDivider(
              t,
              detail: '$count',
              padding: const EdgeInsets.fromLTRB(16, 6, 12, 2),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PanelIconButton(
                    icon: LoomIcons.newFolder,
                    tooltip: tr('Nova pasta'),
                    onPressed: () => _newFolder('', page: page),
                  ),
                  Icon(
                    closed ? TablerIcons.chevron_right : TablerIcons.chevron_down,
                    size: 13,
                    color: c.textDim,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget folderRow(_Folder f, {required bool page}) {
      final id = '${page ? 'p' : 'c'}:${f.path}';
      final closed = !searching && _closed.contains(id);
      return dropOn(
        f.path,
        page: page,
        child: (hover) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Builder(
            builder: (context) => GestureDetector(
              onSecondaryTapDown: (d) => _folderMenu(context, f.path, d.globalPosition, page: page),
              child: Material(
                color: hover ? c.selected : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                  side: hover ? BorderSide(color: c.accent) : BorderSide.none,
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(7),
                  onTap: () => setState(() => closed ? _closed.remove(id) : _closed.add(id)),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                    child: Row(
                      children: [
                        Icon(
                          closed ? TablerIcons.chevron_right : TablerIcons.chevron_down,
                          size: 12,
                          color: c.textDim,
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          closed ? LoomIcons.folder : LoomIcons.folderOpen,
                          size: 15,
                          color: c.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            f.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: c.item),
                          ),
                        ),
                        Text('${f.count}', style: monoStyle(size: 11, color: c.textDim)),
                        SizedBox(
                          width: 22,
                          height: 18,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            iconSize: 14,
                            tooltip: tr('Mais opções'),
                            icon: Icon(TablerIcons.dots, color: c.textDim),
                            onPressed: () {
                              final box = context.findRenderObject() as RenderBox;
                              _folderMenu(
                                context,
                                f.path,
                                box.localToGlobal(Offset(box.size.width - 20, 0)),
                                page: page,
                              );
                            },
                          ),
                        ),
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

    // Folders first, then what is right in this folder; inside a folder a
    // thin line on the left shows what belongs to it.
    List<Widget> branch(_Folder f, {required bool page}) {
      final subs = f.sub.values.toList()..sort((a, b) => a.name.compareTo(b.name));
      return [
        for (final sub in subs) ...[
          folderRow(sub, page: page),
          if (searching || !_closed.contains('${page ? 'p' : 'c'}:${sub.path}'))
            Container(
              margin: const EdgeInsets.only(left: 21),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: c.borderStrong)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: branch(sub, page: page),
              ),
            ),
        ],
        for (final i in f.items) tile(i, page: page),
      ];
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (widget.search)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
            child: SearchField(hint: tr('Buscar'), onChanged: (v) => setState(() => _q = v)),
          ),
        header(S.pages, pages.count, page: true),
        if (!_closed.contains(S.pages)) ...branch(pages, page: true),
        header(S.components, comps.count, page: false),
        if (!_closed.contains(S.components)) ...[
          ...branch(comps, page: false),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 8, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => createPageOrComponent(context, ref, page: false),
                child: Text('+ ${S.newComponent}'),
              ),
            ),
          ),
        ],
        if (searching && pages.count == 0 && comps.count == 0)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(tr('Nada encontrado.'), style: TextStyle(color: c.textMuted)),
          ),
      ],
    );
  }

  Future<void> _newFolder(String parent, {required bool page}) async {
    _closed.remove('${page ? 'p' : 'c'}:$parent');
    _closed.remove(page ? S.pages : S.components);
    await newFolder(context, ref, parent: parent, page: page);
  }

  Future<void> _folderMenu(
    BuildContext context,
    String folder,
    Offset at, {
    required bool page,
  }) async {
    final ctrl = ref.read(editorProvider.notifier);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final v = await showMenu<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(value: 'new', height: 30, child: Text(tr('Nova pasta dentro'))),
        PopupMenuItem(value: 'rename', height: 30, child: Text(tr('Renomear pasta'))),
        PopupMenuItem(value: 'delete', height: 30, child: Text(tr('Excluir pasta'))),
      ],
    );
    if (!mounted) return;
    final name = folder.split('/').last;
    switch (v) {
      case 'new':
        await _newFolder(folder, page: page);
      case 'rename':
        final n = await showTextInput(this.context, S.rename, initial: name, action: S.rename);
        if (n != null && n.trim().isNotEmpty && mounted) {
          _done(ctrl.renameFolder(folder, n, pages: page));
        }
      case 'delete':
        final ok = await confirm(
          this.context,
          trf('Excluir a pasta {0}?', [name]),
          page
              ? tr('As páginas dela voltam para a pasta de cima. Nenhuma página é apagada.')
              : tr('Os componentes dela voltam para a pasta de cima. Nenhum é apagado.'),
        );
        if (ok && mounted) _done(ctrl.deleteFolder(folder, pages: page));
    }
  }

  /// "Mover para pasta": the folders of the section, "Sem pasta" and a new one.
  Future<void> _moveMenu(BuildContext context, WidgetClassInfo info, Offset at) async {
    final ctrl = ref.read(editorProvider.notifier);
    final s = ref.read(editorProvider);
    final page = info.isPage;
    final folders = <String>{
      for (final i in page ? s.pages : s.components)
        for (
          var f = ctrl.folderOf(i);
          f.isNotEmpty;
          f = p.posix.dirname(f) == '.' ? '' : p.posix.dirname(f)
        )
          f,
      ...ctrl.emptyFolders(pages: page),
    }.toList()..sort();
    final current = ctrl.folderOf(info);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final v = await showMenu<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(
          enabled: false,
          height: 26,
          child: Text(
            trf('Mover {0} para', [info.displayName]),
            style: TextStyle(fontSize: 11, color: LoomColors.of(context).textMuted),
          ),
        ),
        PopupMenuItem(
          value: '',
          enabled: current.isNotEmpty,
          height: 30,
          child: Text(tr('Sem pasta')),
        ),
        for (final f in folders)
          PopupMenuItem(
            value: f,
            enabled: f != current,
            height: 30,
            child: Row(
              children: [
                Icon(LoomIcons.folder, size: 14, color: LoomColors.of(context).textSecondary),
                const SizedBox(width: 8),
                Text(f, style: monoStyle(size: 12)),
              ],
            ),
          ),
        const PopupMenuDivider(height: 8),
        PopupMenuItem(value: '\u0000new', height: 30, child: Text('+ ${tr('Nova pasta')}')),
      ],
    );
    if (v == null || !mounted) return;
    if (v == '\u0000new') {
      final name = await showTextInput(
        this.context,
        tr('Nova pasta'),
        hint: tr('ex.: cadastro'),
        action: S.create,
      );
      if (name == null || name.trim().isEmpty || !mounted) return;
      final error = ctrl.createFolder('', name, pages: page);
      if (error != null) return _done(error);
      _done(ctrl.moveToFolder(info.name, EditorController.folderName(name)));
      return;
    }
    _done(ctrl.moveToFolder(info.name, v));
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, WidgetClassInfo info, Offset at) async {
    final ctrl = ref.read(editorProvider.notifier);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final v = await showMenu<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(value: 'rename', height: 30, child: Text(S.rename)),
        if (info.isPage) PopupMenuItem(value: 'home', height: 30, child: Text(S.setAsHome)),
        PopupMenuItem(value: 'move', height: 30, child: Text(tr('Mover para pasta'))),
        PopupMenuItem(value: 'delete', height: 30, child: Text(S.delete)),
      ],
    );
    if (!context.mounted) return;
    switch (v) {
      case 'rename':
        final name = await showTextInput(context, S.rename, initial: info.name);
        if (name != null && name.trim().isNotEmpty) ctrl.renamePage(info.name, name);
      case 'home':
        ctrl.setHomePage(info.name);
      case 'move':
        await _moveMenu(context, info, at);
      case 'delete':
        if (await confirm(context, '${S.delete} ${info.name}?', S.confirmDeletePage)) {
          ctrl.deletePage(info.name);
        }
    }
  }
}
