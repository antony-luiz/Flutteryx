import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/pick_folder.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/codec/expr_eval.dart';
import '../../core/preview/interpreter.dart';
import '../../core/preview/node_marker.dart';
import '../../core/preview/theme_reader.dart';
import '../../core/project/project_import.dart';
import '../settings/settings_controller.dart';
import 'editor_controller.dart';

/// "Importar de outro projeto": pick a project, one of its pages,
/// components, custom actions or custom widgets ([kind] first), and confirm
/// what it needs to work (created along, or used from this project).
Future<void> showImportFromProjectDialog(BuildContext context, {required ImportKind kind}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ImportDialog(kind: kind),
    );

String _kindLabel(ImportKind k) => switch (k) {
  ImportKind.page => tr('Páginas'),
  ImportKind.component => tr('Componentes'),
  ImportKind.action => tr('Custom actions'),
  ImportKind.widget => tr('Custom widgets'),
};

/// Whether the project at [root] comes from FlutterFlow (a quick look).
bool _isFlutterFlowFolder(String root) =>
    File(p.join(root, 'lib', 'flutter_flow', 'flutter_flow_theme.dart')).existsSync();

class _ImportDialog extends ConsumerStatefulWidget {
  const _ImportDialog({required this.kind});
  final ImportKind kind;

  @override
  ConsumerState<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends ConsumerState<_ImportDialog> {
  late ImportKind _kind = widget.kind;
  ImportSource? _src;
  ImportItem? _item;
  ImportPlan? _plan;
  final _leaveOut = <String>{};
  final _name = TextEditingController();
  final _search = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _search.dispose();
    super.dispose();
  }

  EditorController get _ctrl => ref.read(editorProvider.notifier);

  Future<void> _open(String root) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ctrl = _ctrl;
    ctrl.lastMessage = null;
    final src = await ctrl.readImportSource(root);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _src = src;
      _search.clear();
      if (src == null) _error = ctrl.lastMessage;
    });
  }

  Future<void> _pickFolder() async {
    final dir = await pickFolder(dialogTitle: tr('Projeto de onde importar'));
    if (dir != null) await _open(dir);
  }

  void _choose(ImportItem item) {
    _item = item;
    _leaveOut.clear();
    _name.clear();
    _replan();
  }

  bool get _taken => _item != null && _ctrl.importNameTaken(_item!) && _name.text.trim().isEmpty;

  void _replan() {
    final item = _item;
    final src = _src;
    if (item == null || src == null) return;
    setState(() {
      _plan = _ctrl.planImport(
        src,
        item,
        newName: _name.text.trim().isEmpty ? null : _ctrl.importName(item, _name.text),
        leaveOut: _leaveOut,
      );
    });
  }

  Future<void> _apply() async {
    final src = _src;
    final plan = _plan;
    if (src == null || plan == null) return;
    setState(() => _busy = true);
    final ok = await _ctrl.applyImport(src, plan);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _error = _ctrl.lastMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final Widget body;
    final String title;
    if (_src == null) {
      title = tr('Importar de outro projeto');
      body = _projects();
    } else if (_plan == null) {
      title = trf('Importar de {0}', [_src!.packageName]);
      body = _items();
    } else {
      title = trf('Importar {0}', [_item!.name]);
      body = _confirm();
    }
    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          // The cards of pages and components need room.
          maxWidth: _src != null && _plan == null ? 920 : 640,
          maxHeight: (size.height - 80).clamp(360, 760),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              Expanded(child: body),
              if (_busy) const LinearProgressIndicator(minHeight: 2),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(fontSize: 12, color: Loom.error)),
              ],
              const SizedBox(height: 12),
              _buttons(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buttons() {
    final back = _src == null
        ? null
        : TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _error = null;
                    if (_plan != null) {
                      _plan = null;
                      _item = null;
                    } else {
                      _src = null;
                    }
                  }),
            child: Text(tr('Voltar')),
          );
    return Row(
      children: [
        if (_src == null)
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickFolder,
            icon: const Icon(TablerIcons.folder_open, size: 16),
            label: Text(tr('Escolher pasta…')),
          ),
        ?back,
        const Spacer(),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
        if (_plan != null) ...[
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _busy || _taken ? null : _apply,
            child: Text(tr('Criar e adicionar')),
          ),
        ],
      ],
    );
  }

  // Step 1: the project.
  Widget _projects() {
    final c = LoomColors.of(context);
    final open = ref.read(editorProvider).root;
    final ff = _ctrl.isFlutterFlowProject;
    final settings = ref.watch(settingsProvider);
    // Like the home screen: hidden projects are not offered.
    final recent = [
      for (final r in settings.recent)
        if (open == null || !p.equals(r.path, open))
          if (!settings.isHidden(r.path) && Directory(r.path).existsSync()) r,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'Escolha o projeto de onde trazer. O que o item usa para funcionar (componentes, '
            'App State, tipos de dados, pacotes, imagens) vem junto; o que este projeto já '
            'tem é usado como está.',
          ),
          style: TextStyle(fontSize: 12, color: c.textMuted),
        ),
        const SizedBox(height: 14),
        SectionLabel(tr('Projetos recentes'), count: recent.length),
        const SizedBox(height: 6),
        Expanded(
          child: recent.isEmpty
              ? Center(
                  child: Text(
                    tr('Nenhum outro projeto recente. Use "Escolher pasta…".'),
                    style: TextStyle(fontSize: 12, color: c.textMuted),
                  ),
                )
              : ListView(
                  children: [
                    for (final r in recent)
                      Builder(
                        builder: (context) {
                          final other = _isFlutterFlowFolder(r.path) != ff;
                          return ListTile(
                            dense: true,
                            enabled: !other && !_busy,
                            leading: Icon(TablerIcons.folder, size: 18, color: c.textSecondary),
                            title: Text(r.name, style: const TextStyle(fontSize: 13)),
                            subtitle: Text(
                              other
                                  ? (ff
                                        ? tr(
                                            'Não é do FlutterFlow: só dá para importar entre projetos do mesmo tipo.',
                                          )
                                        : tr(
                                            'Projeto de outro tipo: só dá para importar entre projetos do mesmo tipo.',
                                          ))
                                  : r.path,
                              overflow: TextOverflow.ellipsis,
                              style: other
                                  ? const TextStyle(fontSize: 11, color: Loom.warning)
                                  : monoStyle(size: 11, color: c.textMuted),
                            ),
                            onTap: () => _open(r.path),
                          );
                        },
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  // Step 2: the item.
  Widget _items() {
    final c = LoomColors.of(context);
    final q = _search.text.trim().toLowerCase();
    final items = [
      for (final i in _src!.items)
        if (i.kind == _kind && (q.isEmpty || i.name.toLowerCase().contains(q))) i,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmented<ImportKind>(
          expand: true,
          value: _kind,
          onChanged: (k) => setState(() => _kind = k),
          items: [
            for (final k in ImportKind.values)
              Segment(k, Text('${_kindLabel(k)} ${_src!.items.where((i) => i.kind == k).length}')),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _search,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(TablerIcons.search, size: 16),
            hintText: tr('Buscar'),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: TabFade(
            tabKey: _kind,
            child: items.isEmpty
                ? Center(
                    child: Text(
                      tr('Nada aqui neste projeto.'),
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                  )
                : _kind == ImportKind.page || _kind == ImportKind.component
                // Pages and components: a card with the drawn preview, like
                // the models of Nova página.
                ? GridView.builder(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: _kind == ImportKind.page ? 170 : 280,
                      mainAxisExtent: _kind == ImportKind.page ? 290 : 190,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount: items.length,
                    itemBuilder: (context, n) => _ItemCard(
                      src: _src!,
                      item: items[n],
                      onTap: _busy ? null : () => _choose(items[n]),
                    ),
                  )
                : ListView(
                    children: [
                      for (final i in items)
                        ListTile(
                          dense: true,
                          enabled: !_busy,
                          leading: _kindDot(i.kind),
                          minLeadingWidth: 10,
                          title: Text(i.name, style: const TextStyle(fontSize: 13)),
                          subtitle: Text(
                            'lib/${i.file}',
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(size: 11, color: c.textMuted),
                          ),
                          trailing: Icon(TablerIcons.chevron_right, size: 16, color: c.textMuted),
                          onTap: () => _choose(i),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _kindDot(ImportKind? k) => switch (k) {
    ImportKind.page => const ListDot(active: false),
    ImportKind.component => const ListDot(active: false, square: true),
    ImportKind.action => Icon(
      TablerIcons.bolt,
      size: 13,
      color: LoomColors.of(context).textSecondary,
    ),
    ImportKind.widget => Icon(
      TablerIcons.puzzle,
      size: 13,
      color: LoomColors.of(context).textSecondary,
    ),
    null => Icon(TablerIcons.file_text, size: 13, color: LoomColors.of(context).textSecondary),
  };

  // Step 3: what comes along.
  Widget _confirm() {
    final c = LoomColors.of(context);
    final plan = _plan!;
    final item = _item!;
    final taken = _ctrl.importNameTaken(item);
    Widget line(Widget lead, String text, {String? detail}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 18, child: Center(child: lead)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(text, overflow: TextOverflow.ellipsis, style: monoStyle(size: 12)),
          ),
          if (detail != null) ...[
            const SizedBox(width: 8),
            Text(detail, style: TextStyle(fontSize: 11, color: c.textMuted)),
          ],
        ],
      ),
    );
    Widget section(String label, int count, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(label, count: count),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
    final created = plan.created.entries.toList()
      ..sort((a, b) => (a.value?.index ?? 9).compareTo(b.value?.index ?? 9));
    final changed = [
      for (final f in plan.files.keys)
        if (!plan.created.containsKey(f)) f,
    ];
    return ListView(
      children: [
        if (taken) ...[
          Text(
            trf('Este projeto já tem {0}. Dê outro nome para o importado:', [item.name]),
            style: const TextStyle(fontSize: 12, color: Loom.warning),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(isDense: true, labelText: tr('Nome neste projeto')),
            onChanged: (_) => _replan(),
          ),
        ] else
          Text(
            tr('Para funcionar, isto precisa do que está abaixo. Tudo é criado junto.'),
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
        section(tr('Será criado'), created.length, [
          for (final e in created) line(_kindDot(e.value), 'lib/${e.key}'),
        ]),
        if (plan.pages.isNotEmpty)
          section(tr('Páginas que ele abre'), plan.pages.length, [
            Text(
              tr('Desmarque para não trazer: a navegação para ela é retirada.'),
              style: TextStyle(fontSize: 11, color: c.textMuted),
            ),
            for (final pg in plan.pages.keys)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: !_leaveOut.contains(pg),
                title: Text(pg, style: monoStyle(size: 12)),
                onChanged: _busy
                    ? null
                    : (v) {
                        v == true ? _leaveOut.remove(pg) : _leaveOut.add(pg);
                        _replan();
                      },
              ),
          ]),
        if (plan.appState.isNotEmpty)
          section(tr('Variáveis do App State'), plan.appState.length, [
            for (final v in plan.appState)
              line(
                Icon(TablerIcons.braces, size: 13, color: c.textSecondary),
                v.name,
                detail: v.type,
              ),
          ]),
        if (plan.packages.isNotEmpty)
          section(tr('Pacotes'), plan.packages.length, [
            for (final pk in plan.packages)
              line(
                Icon(TablerIcons.package, size: 13, color: c.textSecondary),
                pk.name,
                detail: pk.sdk != null ? 'sdk: ${pk.sdk}' : (pk.version ?? 'any'),
              ),
          ]),
        if (plan.assets.isNotEmpty)
          section(tr('Imagens e arquivos'), plan.assets.length, [
            for (final a in plan.assets)
              line(Icon(TablerIcons.photo, size: 13, color: c.textSecondary), a),
          ]),
        if (plan.translations.isNotEmpty)
          section(tr('Traduções'), plan.translations.length, [
            Text(
              trf('{0} textos traduzidos vão para internationalization.dart.', [
                plan.translations.length,
              ]),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
          ]),
        if (plan.themeColors.isNotEmpty)
          section(tr('Cores do tema'), plan.themeColors.length, [
            for (final t in plan.themeColors)
              line(Icon(TablerIcons.palette, size: 13, color: c.textSecondary), t),
          ]),
        if (changed.isNotEmpty)
          section(tr('Arquivos do projeto que recebem acréscimos'), changed.length, [
            for (final f in changed)
              line(Icon(TablerIcons.pencil, size: 13, color: c.textSecondary), 'lib/$f'),
          ]),
        if (plan.reused.isNotEmpty)
          section(tr('Já existe no projeto (será usado)'), plan.reused.length, [
            for (final r in plan.reused)
              line(const Icon(TablerIcons.check, size: 13, color: Loom.success), r),
          ]),
        if (plan.warnings.isNotEmpty)
          section(tr('Não importado automaticamente'), plan.warnings.length, [
            Text(
              tr('Confira depois na aba Problemas; ajuste à mão se faltar.'),
              style: TextStyle(fontSize: 11, color: c.textMuted),
            ),
            for (final w in plan.warnings)
              line(const Icon(TablerIcons.alert_triangle, size: 13, color: Loom.warning), w),
          ]),
        if (plan.packages.isNotEmpty || plan.assets.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            tr('Pacotes e imagens não saem com Desfazer.'),
            style: TextStyle(fontSize: 11, color: c.textMuted),
          ),
        ],
      ],
    );
  }
}

/// A page or component of the other project: its preview (drawn like the
/// canvas draws it), name and file.
class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.src, required this.item, required this.onTap});
  final ImportSource src;
  final ImportItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final page = item.kind == ImportKind.page;
    return Material(
      color: c.surface2,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Container(
                  color: c.bg,
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                  alignment: page ? Alignment.topCenter : Alignment.center,
                  child: ImportItemPreview(src: src, item: item),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ListDot(active: false, square: !page),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'lib/${item.file}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(size: 10.5, color: c.textMuted),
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

/// [item] of [src] drawn in miniature by the canvas' interpreter, in that
/// project's theme: a phone screen for pages, the widget for components.
class ImportItemPreview extends StatelessWidget {
  const ImportItemPreview({super.key, required this.src, required this.item});
  final ImportSource src;
  final ImportItem item;

  static const _phone = Size(390, 844);

  @override
  Widget build(BuildContext context) {
    final cls = src.classes[item.name];
    final root = cls?.root;
    if (cls == null || root == null) {
      return Center(
        child: Icon(
          item.kind == ImportKind.page ? TablerIcons.device_mobile : TablerIcons.components,
          size: 30,
          color: LoomColors.of(context).textMuted,
        ),
      );
    }
    final theme = readProjectTheme(src.themeSource);
    final palette = src.paletteSource;
    final env = EvalEnv(
      theme: theme,
      screenSize: _phone,
      flutterFlow: palette == null ? null : FlutterFlowPalette.fromSource(palette),
    );
    final scope = PreviewScope(
      classes: src.classes,
      registry: MarkerRegistry(),
      theme: theme,
      projectRoot: src.root,
      markIds: false,
      env: EvalEnv(
        theme: theme,
        screenSize: _phone,
        flutterFlow: env.flutterFlow,
        vars: classConstants(cls, env),
      ),
    );
    final page = item.kind == ImportKind.page;
    final content = const Interpreter().build(root, scope);
    final screen = MediaQuery(
      data: const MediaQueryData(size: _phone, devicePixelRatio: 1),
      child: Theme(
        data: theme,
        child: DefaultTextStyle(
          style: theme.textTheme.bodyMedium ?? const TextStyle(),
          child: Material(
            color: theme.scaffoldBackgroundColor,
            // A page fills the phone; a component takes the phone's width and its
            // own height, then the card scales it to fit.
            child: page
                ? SizedBox.fromSize(size: _phone, child: content)
                // As in a list of the phone (like the models' pictures).
                : Padding(
                    padding: const EdgeInsets.all(8),
                    child: SizedBox(width: _phone.width - 32, child: content),
                  ),
          ),
        ),
      ),
    );
    return IgnorePointer(
      child: ExcludeFocus(
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(top: Radius.circular(page ? 12 : 6)),
          // Pages fill the card's width (the bottom is cut, like the
          // models' pictures); components fit whole.
          child: page
              ? SizedBox.expand(
                  child: FittedBox(
                    fit: BoxFit.fitWidth,
                    alignment: Alignment.topCenter,
                    clipBehavior: Clip.hardEdge,
                    child: screen,
                  ),
                )
              : SizedBox.expand(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FittedBox(fit: BoxFit.contain, child: screen),
                  ),
                ),
        ),
      ),
    );
  }
}
