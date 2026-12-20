import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/icons.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/codec/expr_eval.dart';
import '../../core/edits/rename.dart' show asciiFold;
import '../../core/parser/dart_parser.dart';
import '../../core/schema/widget_schema.dart';
import '../api/api_page.dart' show apiAddRequest;
import '../files/files_page.dart' show filesCreateRequest;
import '../canvas/canvas_view.dart';
import '../properties/color_picker.dart';
import '../properties/properties_panel.dart'
    show inspectorTabIcon, inspectorTabLabel, inspectorTabProvider;
import 'dialogs.dart';
import '../../core/project/project_import.dart';
import 'editor_controller.dart';
import 'widgets.dart' show InspectorTab;
import 'import_project_dialog.dart';
import 'pages_panel.dart' show newFolder;
import 'run_controller.dart';
import '../settings/settings_controller.dart' show settingsTabRequest;
import '../versions/git_panel.dart' show GitSide, gitSide;
import '../versions/versions_page.dart' show versionsTab;
import '../debug/action_breakpoints.dart' show showAddBreakpointDialog;
import 'widget_icons.dart';

/// One entry of the command palette: "Categoria: Nome".
class PaletteCommand {
  const PaletteCommand(
    this.category,
    this.label,
    this.icon,
    this.run, {
    this.subtitle,
    this.shortcut,
    this.keywords = '',
  });

  final String category;
  final String label;
  final IconData icon;
  final String? subtitle;

  /// Keyboard shortcut shown on the right (`Ctrl+S`).
  final String? shortcut;

  /// Extra words that find it (English names, synonyms).
  final String keywords;

  /// Runs with the editor's context (the palette is already closed).
  final FutureOr<void> Function(BuildContext context, WidgetRef ref) run;

  String get text => '$category: $label';
}

String _fold(String s) => asciiFold(s).toLowerCase();

/// Commands matching every word of [query] (accents and case ignored),
/// best first: label starting with the query, then label, then the rest.
List<PaletteCommand> filterPalette(List<PaletteCommand> all, String query) {
  final words = _fold(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return all;
  final q = words.join(' ');
  int rank(PaletteCommand c) {
    final label = _fold(c.label);
    if (label.startsWith(q)) return 0;
    if (label.contains(q)) return 1;
    if (_fold(c.text).contains(q)) return 2;
    return 3;
  }

  final hits = [
    for (final c in all)
      if (words.every((w) => _fold('${c.text} ${c.subtitle ?? ''} ${c.keywords}').contains(w))) c,
  ];
  final order = {for (final (i, c) in hits.indexed) c: i};
  hits.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : order[a]!.compareTo(order[b]!);
  });
  return hits;
}

/// Everything the palette offers for the open project.
List<PaletteCommand> buildPaletteCommands(WidgetRef ref) {
  final s = ref.read(editorProvider);
  final ctrl = ref.read(editorProvider.notifier);
  final add = tr('Adicionar');
  final go = tr('Ir para');
  final cmd = tr('Comando');
  final settings = tr('Configurações do app');
  void view(EditorView v) => ctrl.setView(v);

  return [
    // Add -------------------------------------------------------------------
    PaletteCommand(
      add,
      tr('Página'),
      TablerIcons.plus,
      (c, r) => createPageOrComponent(c, r, page: true),
      keywords: 'page nova pagina tela screen',
    ),
    PaletteCommand(
      add,
      tr('Componente'),
      TablerIcons.plus,
      (c, r) => createPageOrComponent(c, r, page: false),
      keywords: 'component novo',
    ),
    // Páginas › new folder (Construir panel, Páginas in front).
    for (final page in [true, false])
      PaletteCommand(
        add,
        page ? tr('Pasta de páginas') : tr('Pasta de componentes'),
        LoomIcons.newFolder,
        (c, r) {
          view(EditorView.build);
          newFolder(c, r, page: page);
        },
        keywords: page
            ? 'nova pasta paginas new folder pages organizar organize'
            : 'nova pasta componentes new folder components organizar organize',
      ),
    PaletteCommand(add, tr('Widget'), LoomIcons.add, (c, r) {
      view(EditorView.build);
      ctrl.openWidgetPicker.value++;
    }, keywords: 'widget adicionar add picker lista de widgets'),
    for (final t in InspectorTab.values)
      PaletteCommand(
        go,
        trf('Propriedades: {0}', [inspectorTabLabel(t)]),
        inspectorTabIcon(t),
        (c, r) {
          view(EditorView.build);
          r.read(inspectorTabProvider.notifier).set(t);
        },
        keywords:
            'inspetor inspector properties propriedades ${t.name}'
            '${t == InspectorTab.layout ? ' visibilidade visibility condicao condition' : ''}',
      ),
    PaletteCommand(
      add,
      'Custom widget',
      TablerIcons.plus,
      (c, r) => createCustomWidget(c, r),
      keywords: 'widget codigo code',
    ),
    PaletteCommand(add, tr('Chamada de API'), TablerIcons.plus, (c, r) {
      apiAddRequest.value = true;
      view(EditorView.api);
    }, keywords: 'api call http rest endpoint'),
    PaletteCommand(add, tr('Cor do tema'), TablerIcons.plus, (c, r) async {
      final name = await showTextInput(c, tr('Nova cor'), hint: 'ex.: destaque', action: S.create);
      if (name == null || name.trim().isEmpty || !c.mounted) return;
      final code = await pickColor(c, showProjectColors: false);
      final col = code == null ? null : evalAs<Color>(parseExpression(code), const EvalEnv());
      if (col != null) ctrl.themeAddColor(name, col.toARGB32());
    }, keywords: 'color cor theme'),
    PaletteCommand(
      add,
      tr('Fonte'),
      TablerIcons.plus,
      (c, r) => view(EditorView.theme),
      keywords: 'font',
    ),
    PaletteCommand(
      add,
      tr('Pacote de ícones'),
      TablerIcons.plus,
      (c, r) => view(EditorView.theme),
      keywords: 'icons icones icon pack pacote fonte ttf pub.dev phosphor lucide',
    ),
    PaletteCommand(
      add,
      tr('Variável do estado do app'),
      TablerIcons.plus,
      (c, r) => view(EditorView.appState),
      keywords: 'app state variable global',
    ),
    PaletteCommand(
      add,
      'Asset',
      TablerIcons.plus,
      (c, r) => view(EditorView.assets),
      keywords: 'imagem image arquivo',
    ),
    PaletteCommand(
      add,
      tr('Pacote'),
      TablerIcons.plus,
      (c, r) => view(EditorView.dependencies),
      keywords: 'package pub dependency',
    ),
    // Código › Arquivos › +: in the folder chosen there (lib/ at first).
    for (final folder in [false, true])
      PaletteCommand(
        add,
        folder ? tr('Nova pasta') : tr('Novo arquivo'),
        folder ? TablerIcons.folder_plus : TablerIcons.file_plus,
        (c, r) {
          view(EditorView.files);
          filesCreateRequest.value = (folder, DateTime.now().microsecondsSinceEpoch);
        },
        keywords: folder ? 'new folder pasta diretorio directory' : 'new file arquivo criar create',
      ),
    PaletteCommand(add, tr('Ação personalizada'), TablerIcons.plus, (c, r) async {
      final n = await showTextInput(
        c,
        tr('Nova custom action'),
        hint: 'ex.: enviarRelatorio',
        action: S.create,
        onImport: () => showImportFromProjectDialog(c, kind: ImportKind.action),
      );
      if (n != null && n.trim().isNotEmpty) ctrl.createCustomAction(n);
    }, keywords: 'custom action acao'),
    // Widgets of the palette: inserted next to / inside the selection.
    for (final w in paletteSpecs)
      PaletteCommand(tr('Inserir widget'), w.name, iconNamed(w.icon), (c, r) {
        view(EditorView.build);
        ctrl.insertSmart(w.template);
      }, keywords: 'insert widget ${w.category.name}'),

    // Navigate --------------------------------------------------------------
    for (final (v, label, icon, kw) in [
      (EditorView.build, tr('Construir'), LoomIcons.build, 'build canvas editor'),
      (
        EditorView.storyboard,
        tr('Storyboard'),
        LoomIcons.storyboard,
        'storyboard fluxo flow mapa map navegacao navigation telas screens paginas pages setas arrows',
      ),
      (
        EditorView.preview,
        tr('Depurar'),
        LoomIcons.debug,
        'debug depurador executar run saida output variaveis variables pontos de parada '
            'breakpoints erros avisos errors warnings logs print',
      ),
      (
        EditorView.appState,
        tr('Variáveis do app'),
        LoomIcons.data,
        'dados data estado do app app state variaveis variables globais',
      ),
      (
        EditorView.dataTypes,
        tr('Tipos de dados'),
        TablerIcons.schema,
        'dados data types struct classe class model enum',
      ),
      (EditorView.theme, tr('Tema'), TablerIcons.contrast, 'theme cores fonte colors icones icons'),
      (EditorView.assets, 'Assets', TablerIcons.photo, 'imagens'),
      (EditorView.dependencies, tr('Pacotes'), TablerIcons.package, 'packages pubspec'),
      (
        EditorView.supabase,
        tr('Banco de dados'),
        TablerIcons.database,
        'database supabase firebase firestore',
      ),
      (EditorView.api, 'API', TablerIcons.api, 'calls http'),
      (EditorView.files, tr('Arquivos'), TablerIcons.folder, 'files codigo code pastas folders'),
      (EditorView.versions, tr('Versões'), LoomIcons.versions, 'versions historico backup'),
      (EditorView.code, tr('Código'), LoomIcons.code, 'code main custom'),
      (EditorView.ai, tr('IA'), LoomIcons.ai, 'ai ia chat openrouter claude codex'),
    ])
      PaletteCommand(go, label, icon, (c, r) => view(v), keywords: kw),
    PaletteCommand(
      go,
      tr('Git e GitHub'),
      TablerIcons.file_diff,
      (c, r) {
        gitSide.value = GitSide.changes;
        versionsTab.value = 1;
        view(EditorView.versions);
      },
      keywords:
          'git github alteracoes changes push pull enviar receber branch mesclar merge conflito '
          'conflict diff repositorio repository versoes versions',
    ),
    PaletteCommand(go, tr('Commits'), TablerIcons.git_commit, (c, r) {
      gitSide.value = GitSide.commits;
      versionsTab.value = 1;
      view(EditorView.versions);
    }, keywords: 'git github commits historico history log versoes versions'),
    for (final (sec, label, kw) in [
      ('details', tr('Detalhes do app'), 'nome versao name version'),
      ('platforms', tr('Plataformas'), 'android ios web windows'),
      ('web', tr('Web'), 'site pwa navegador browser seo'),
      ('flutter', 'Flutter', 'sdk versao fixar version pin flutter e pacotes packages'),
      ('build', 'Build', 'compilar apk aab exe release assinatura signing'),
      (
        'build',
        tr('Assinatura Android'),
        'android signing assinatura chave key keystore jks play store loja aab app bundle '
            'upload sha1 sha256',
      ),
      ('publish', tr('Publicar'), 'deploy site hosting firebase netlify vercel'),
      (
        'publish',
        tr('Domínio do site'),
        'publicar dominio proprio dns registro.br custom domain vercel',
      ),
      ('deepLinks', tr('Links diretos'), 'deep link url esquema dominio web e links'),
      ('icons', tr('Ícones'), 'icon launcher icone e abertura'),
      ('splash', tr('Tela de carregamento'), 'splash icone e abertura launch'),
      ('animations', tr('Animações'), 'transicao bottom sheet animacoes e efeitos effects'),
      ('loading', tr('Indicador de carregamento'), 'loading spinner progress animacoes e efeitos'),
      ('scrollbar', tr('Barra de rolagem'), 'scrollbar rolagem scroll animacoes e efeitos'),
      ('languages', tr('Idiomas'), 'languages traducao translation i18n localizacao'),
      (
        'permissions',
        tr('Permissões'),
        'permissions camera localizacao location personalizada custom adicionar add android manifest ios plist',
      ),
      ('push', tr('Notificações push'), 'push notifications fcm onesignal'),
      ('ai', tr('Assistentes de IA'), 'claude codex ai guia'),
    ])
      PaletteCommand(settings, label, TablerIcons.settings, (c, r) {
        appSettingsSectionRequest.value = sec;
        view(EditorView.appSettings);
      }, keywords: 'app settings $kw'),

    // Project content ---------------------------------------------------------
    for (final p in s.pages)
      PaletteCommand(
        tr('Página'),
        p.displayName,
        TablerIcons.app_window,
        (c, r) {
          view(EditorView.build);
          ctrl.openClass(p.name);
        },
        subtitle: p.name,
        keywords: 'page abrir',
      ),
    for (final p in s.components)
      PaletteCommand(
        tr('Componente'),
        p.displayName,
        TablerIcons.puzzle,
        (c, r) {
          view(EditorView.build);
          ctrl.openClass(p.name);
        },
        subtitle: p.name,
        keywords: 'component abrir',
      ),
    for (final w in s.customWidgets)
      PaletteCommand(
        'Custom widget',
        w.name,
        TablerIcons.puzzle,
        (c, r) => ctrl.openCodeFile(w.file),
      ),
    for (final g in s.codeFiles.entries)
      if (g.key != 'Custom widgets')
        for (final f in g.value)
          PaletteCommand(
            tr('Código'),
            f.split(RegExp(r'[\\/]')).last,
            TablerIcons.file_text,
            (c, r) => ctrl.openCodeFile(f),
            subtitle: g.key,
            keywords: 'code arquivo file',
          ),
    for (final a in ctrl.apiCalls)
      PaletteCommand(
        'API',
        a.name,
        TablerIcons.api,
        (c, r) => view(EditorView.api),
        subtitle: '${a.method} ${a.url}',
      ),
    if (s.current?.root != null)
      for (final n in s.current!.root!.descendants)
        PaletteCommand(
          tr('Widget na página'),
          n.type,
          iconForNode(n),
          (c, r) {
            view(EditorView.build);
            ctrl.select(n.id);
          },
          subtitle: n.id,
          keywords: 'selecionar select arvore tree',
        ),

    // Commands ----------------------------------------------------------------
    PaletteCommand(
      cmd,
      tr('Salvar'),
      TablerIcons.device_floppy,
      (c, r) => ctrl.save(),
      shortcut: 'Ctrl+S',
      keywords: 'save',
    ),
    PaletteCommand(
      cmd,
      S.undo,
      TablerIcons.arrow_back_up,
      (c, r) => ctrl.undo(),
      shortcut: 'Ctrl+Z',
      keywords: 'undo',
    ),
    PaletteCommand(
      cmd,
      S.redo,
      TablerIcons.arrow_forward_up,
      (c, r) => ctrl.redo(),
      shortcut: 'Ctrl+Y',
      keywords: 'redo',
    ),
    PaletteCommand(
      cmd,
      tr('Executar o app'),
      TablerIcons.player_play,
      (c, r) => r.read(runProvider.notifier).run(),
      shortcut: 'F5',
      keywords: 'run rodar',
    ),
    PaletteCommand(
      cmd,
      tr('Parar o app'),
      TablerIcons.player_stop,
      (c, r) => r.read(runProvider.notifier).stop(),
      shortcut: 'Shift+F5',
      keywords: 'stop',
    ),
    PaletteCommand(
      cmd,
      tr('Adicionar ponto de parada'),
      TablerIcons.target,
      (c, r) => showAddBreakpointDialog(c, r),
      keywords: 'breakpoint depurar debug parar pausar stop pause',
    ),
    PaletteCommand(
      cmd,
      'Hot reload',
      TablerIcons.bolt,
      (c, r) => r.read(runProvider.notifier).hotReload(),
      shortcut: 'Ctrl+R',
    ),
    PaletteCommand(
      cmd,
      'Hot restart',
      TablerIcons.reload,
      (c, r) => r.read(runProvider.notifier).hotRestart(),
      shortcut: 'Ctrl+Shift+R',
    ),
    PaletteCommand(
      cmd,
      tr('Ajustar zoom à tela'),
      TablerIcons.maximize,
      (c, r) => r.read(canvasProvider.notifier).fit(),
      shortcut: 'Ctrl+0',
      keywords: 'zoom fit',
    ),
    for (final d in DeviceKind.values)
      if (d != DeviceKind.custom)
        PaletteCommand(
          tr('Dispositivo'),
          d.label,
          TablerIcons.devices,
          (c, r) => r.read(canvasProvider.notifier).setDevice(d),
          keywords: 'device mobile tablet desktop',
        ),
    PaletteCommand(
      cmd,
      tr('Envolver com…'),
      TablerIcons.text_wrap,
      (c, r) => showWrapDialog(c, r),
      shortcut: 'Ctrl+Shift+W',
      keywords: 'wrap',
    ),
    PaletteCommand(
      cmd,
      tr('Atalhos de teclado'),
      TablerIcons.keyboard,
      (c, r) => showShortcutsList(c),
      shortcut: 'Ctrl+/',
      keywords: 'shortcuts teclas',
    ),
    PaletteCommand(
      cmd,
      S.settings,
      TablerIcons.settings,
      (c, r) => view(EditorView.settings),
      keywords: 'settings preferencias idioma tema escuro',
    ),
    for (final (tab, label, kw) in [
      ('general', tr('Geral'), 'general sdk flutter pasta folder idioma language'),
      ('editor', tr('Editor'), 'editor salvar save formatar format'),
      ('appearance', tr('Aparência'), 'appearance tema escuro claro dark light'),
      ('ai', tr('IA'), 'ai chave key openrouter claude codex'),
      ('about', tr('Sobre'), 'about versao version creditos credits autor author antony portfolio'),
    ])
      PaletteCommand(S.settings, label, TablerIcons.settings, (c, r) {
        settingsTabRequest.value = tab;
        view(EditorView.settings);
      }, keywords: 'settings preferencias $kw'),
  ];
}

/// Opens the palette (search bar of the top bar, Ctrl+K, Ctrl+P).
Future<void> showCommandPalette(BuildContext context, WidgetRef ref) async {
  final commands = buildPaletteCommands(ref);
  final picked = await showGeneralDialog<PaletteCommand>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Fechar'),
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: LoomMotion.popup,
    pageBuilder: (_, _, _) => _PaletteDialog(commands: commands),
    transitionBuilder: loomPopupTransition,
  );
  if (picked != null && context.mounted) await picked.run(context, ref);
}

class _PaletteDialog extends StatefulWidget {
  const _PaletteDialog({required this.commands});
  final List<PaletteCommand> commands;

  @override
  State<_PaletteDialog> createState() => _PaletteDialogState();
}

class _PaletteDialogState extends State<_PaletteDialog> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late var _shown = widget.commands;
  var _index = 0;
  static const _rowHeight = 36.0;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _move(int delta) {
    if (_shown.isEmpty) return;
    setState(() => _index = (_index + delta) % _shown.length);
    // Keep the highlighted row visible.
    final top = _index * _rowHeight;
    final view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > _scroll.offset + view) {
      _scroll.jumpTo(top + _rowHeight - view);
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (k == LogicalKeyboardKey.arrowDown || (k == LogicalKeyboardKey.tab && !shift)) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp || (k == LogicalKeyboardKey.tab && shift)) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (_shown.isNotEmpty) Navigator.pop(context, _shown[_index]);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      Navigator.pop(context);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final size = MediaQuery.sizeOf(context);
    final hint = TextStyle(color: c.textMuted, fontSize: 12);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: size.height * 0.08),
        child: Material(
          color: c.surface,
          elevation: 12,
          shadowColor: Colors.black,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Container(
            width: 640,
            constraints: BoxConstraints(maxHeight: size.height * 0.75),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderStrong),
            ),
            child: Focus(
              onKeyEvent: _key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _search,
                    autofocus: true,
                    style: const TextStyle(fontSize: 15),
                    decoration: InputDecoration(
                      hintText: tr('Buscar comandos, páginas, widgets e configurações'),
                      prefixIcon: Icon(TablerIcons.search, size: 18, color: c.textMuted),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    onChanged: (q) => setState(() {
                      _shown = filterPalette(widget.commands, q);
                      _index = 0;
                      if (_scroll.hasClients) _scroll.jumpTo(0);
                    }),
                  ),
                  Divider(height: 1, color: c.border),
                  Flexible(
                    child: _shown.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              tr('Nada encontrado.'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: c.textMuted),
                            ),
                          )
                        : ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            shrinkWrap: true,
                            itemExtent: _rowHeight,
                            itemCount: _shown.length,
                            itemBuilder: (_, i) => _row(c, _shown[i], i == _index),
                          ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: c.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const KbdHint('TAB'),
                              Text(tr('ou'), style: hint),
                              const KbdHint('↑'),
                              const KbdHint('↓'),
                              Text(tr('para navegar'), style: hint),
                              const SizedBox(width: 8),
                              const KbdHint('ENTER'),
                              Text(tr('para escolher'), style: hint),
                              const SizedBox(width: 8),
                              const KbdHint('ESC'),
                              Text(tr('para fechar'), style: hint),
                            ],
                          ),
                        ),
                        Text(
                          trf('{0} resultados', [_shown.length]),
                          style: monoStyle(size: 11, color: c.textDim),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(LoomColors c, PaletteCommand cmd, bool selected) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Material(
      color: selected ? c.selected : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () => Navigator.pop(context, cmd),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Icon(cmd.icon, size: 17, color: selected ? c.accent : c.textSecondary),
              const SizedBox(width: 12),
              Flexible(
                flex: 0,
                child: Text(
                  '${cmd.category}: ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
              ),
              Flexible(
                child: Text(
                  cmd.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
              if (cmd.subtitle != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    cmd.subtitle!,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(size: 11, color: c.textDim),
                  ),
                ),
              ] else
                const Spacer(),
              if (cmd.shortcut != null) KbdHint(cmd.shortcut!),
              if (selected) ...[
                const SizedBox(width: 8),
                Icon(TablerIcons.corner_down_left, size: 15, color: c.textMuted),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// The search bar of the editor's top bar: opens the palette.
class PaletteSearchBar extends ConsumerWidget {
  const PaletteSearchBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    return Tooltip(
      message: tr('Buscar em tudo (Ctrl+K)'),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showCommandPalette(context, ref),
        child: Container(
          height: 30,
          constraints: const BoxConstraints(maxWidth: 240),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.border),
          ),
          // The shortcut hint only when there is room for it.
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Icon(TablerIcons.search, size: 15, color: c.textMuted),
                if (box.maxWidth > 70) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Buscar…'),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: TextStyle(color: c.textMuted, fontSize: 12.5),
                    ),
                  ),
                ],
                if (box.maxWidth > 170) const KbdHint('Ctrl K'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
