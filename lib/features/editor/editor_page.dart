import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../versions/versions_page.dart';
import '../storyboard/storyboard_page.dart';
import '../files/files_page.dart';
import '../app_settings/app_settings_page.dart';
import '../../app/app.dart' show confirmUnsaved;
import '../../app/icons.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/flutter_process.dart';
import '../../core/project/app_config.dart';
import '../../core/edits/component_variants.dart' show editingVariantName;
import '../canvas/canvas_view.dart';
import '../console/terminal_balloon.dart';
import '../console/console_panel.dart';
import '../palette/palette_panel.dart';
import '../properties/properties_panel.dart';
import '../flutter_sdk/project_sdk.dart';
import '../settings/settings_controller.dart';
import '../settings/settings_page.dart';
import '../tree/tree_panel.dart';
import '../data_types/data_area.dart';
import '../assets/assets_page.dart';
import '../dependencies/dependencies_page.dart';
import '../api/api_page.dart';
import '../supabase/database_page.dart';
import '../theme/theme_page.dart';
import '../ai/ai_notice.dart';
import 'build_notice.dart';
import '../../core/i18n/translations.dart' show languageName;
import '../ai/ai_controller.dart';
import '../ai/ai_page.dart';
import '../preview/preview_page.dart';
import 'command_palette.dart';
import 'dialogs.dart';
import 'editor_controller.dart';
import 'editor_shortcuts.dart';
import 'pages_panel.dart';
import 'run_controller.dart';
import 'title_bar.dart';
import 'widgets.dart';

import '../../app/i18n.dart';

class EditorPage extends ConsumerStatefulWidget {
  const EditorPage({super.key});

  @override
  ConsumerState<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends ConsumerState<EditorPage> {
  late double _left = _size('left', 270);
  late double _right = _size('right', 320);
  StreamSubscription<String>? _messages;

  double _size(String k, double d) => ref.read(settingsProvider).panelSizes[k] ?? d;

  void _saveSizes() => ref
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(panelSizes: {...s.panelSizes, 'left': _left, 'right': _right}));

  @override
  void initState() {
    super.initState();
    _messages = ref.read(editorProvider.notifier).messages.stream.listen((m) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 3)));
    });
    ref.read(runProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(runProvider.notifier).refreshDevices(),
    );
  }

  @override
  void dispose() {
    _messages?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final view = ref.watch(editorProvider.select((s) => s.view));
    final keepPreview = ref.watch(runProvider.select((r) => r.state != RunState.idle));
    final conflicts = ref.watch(editorProvider.select((s) => s.conflicts));
    final sdk = ref.watch(projectSdkProvider);
    final sdkInfo = ref.watch(projectSdkInfoProvider).value;
    return EditorShortcuts(
      child: Scaffold(
        body: Stack(
          children: [
            Column(
              children: [
                const _TopBar(),
                if (sdk.hasValue && sdk.value == null)
                  _Banner(
                    color: Loom.warning,
                    text: S.sdkNotFound,
                    actions: [
                      TextButton(
                        onPressed: () =>
                            ref.read(editorProvider.notifier).setView(EditorView.settings),
                        child: Text(S.settings),
                      ),
                    ],
                  ),
                if (sdkInfo?.pinnedMissing ?? false)
                  _Banner(
                    color: Loom.warning,
                    text: trf(
                      'O Flutter {0} fixado neste projeto não está instalado. Usando a versão geral.',
                      [sdkInfo!.pin.version],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () {
                          appSettingsSectionRequest.value = 'flutter';
                          ref.read(editorProvider.notifier).setView(EditorView.appSettings);
                        },
                        child: Text(tr('Resolver')),
                      ),
                    ],
                  ),
                for (final cf in conflicts)
                  _Banner(
                    color: Loom.warning,
                    text: '${p.basename(cf.file)} ${S.changedOnDisk}',
                    actions: [
                      TextButton(
                        onPressed: () =>
                            ref.read(editorProvider.notifier).resolveConflict(cf, reload: true),
                        child: Text(S.reloadFromDisk),
                      ),
                      TextButton(
                        onPressed: () =>
                            ref.read(editorProvider.notifier).resolveConflict(cf, reload: false),
                        child: Text(S.keepMine),
                      ),
                    ],
                  ),
                Expanded(
                  child: Row(
                    children: [
                      const _NavRail(),
                      Expanded(
                        // Depurar stays alive while the app runs: leaving the
                        // tab and coming back doesn't restart it.
                        child: Stack(
                          children: [
                            // Keys: the other tab appearing in front must not
                            // take Depurar's slot (it would rebuild the app).
                            if (view != EditorView.preview)
                              Positioned.fill(
                                key: const ValueKey('editor-view'),
                                child: TabFade(
                                  tabKey: view,
                                  child: switch (view) {
                                    EditorView.appState ||
                                    EditorView.dataTypes => DataArea(view: view),
                                    EditorView.theme => const ThemePage(),
                                    EditorView.assets => const AssetsPage(),
                                    EditorView.dependencies => const DependenciesPage(),
                                    EditorView.supabase => const DatabasePage(),
                                    EditorView.api => const ApiPage(),
                                    EditorView.versions => const VersionsPage(),
                                    EditorView.appSettings => const AppSettingsPage(),
                                    // One tree: shortcuts and every file.
                                    EditorView.code || EditorView.files => const FilesPage(),
                                    EditorView.ai => const AiPage(),
                                    EditorView.settings => const SettingsPage(),
                                    EditorView.build => _buildArea(c),
                                    EditorView.storyboard => const StoryboardPage(),
                                    EditorView.preview => const SizedBox.shrink(),
                                  },
                                ),
                              ),
                            if (view == EditorView.preview || keepPreview)
                              Positioned.fill(
                                key: const ValueKey('preview-slot'),
                                child: Offstage(
                                  offstage: view != EditorView.preview,
                                  child: TickerMode(
                                    enabled: view == EditorView.preview,
                                    child: const PreviewPage(key: ValueKey('preview-page')),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Opens the balloon of the terminal icon (Saída, Terminal,
                // Depurador) when asked, from any tab.
                const TerminalBalloonHost(),
              ],
            ),
            const Positioned(
              right: 16,
              bottom: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [BuildFinishNotice(), SizedBox(height: 8), AiFinishNotice()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArea(LoomColors c) {
    return Row(
      children: [
        SizedBox(width: _left, child: const _LeftPanel()),
        ResizeHandle(
          onDrag: (d) => setState(() => _left = (_left + d).clamp(200, 480)),
          onEnd: _saveSizes,
        ),
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: RepaintBoundary(
                  child: Container(color: c.bg, child: const CanvasView()),
                ),
              ),
            ],
          ),
        ),
        ResizeHandle(
          onDrag: (d) => setState(() => _right = (_right - d).clamp(260, 560)),
          onEnd: _saveSizes,
        ),
        SizedBox(
          width: _right,
          child: Container(color: c.surface, child: const PropertiesPanel()),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.text, this.actions = const []});
  final Color color;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    color: color.withValues(alpha: 0.12),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    child: Row(
      children: [
        Icon(TablerIcons.info_circle, size: 15, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 12, color: color)),
        ),
        ...actions,
      ],
    ),
  );
}

/// The Construir panel (DESIGN.md › Side panels): Páginas and Árvore as icon
/// views, search and the filled `+`. In Árvore the `+` opens the widget
/// picker in place of the tree; in Páginas it creates a page or component.
class _LeftPanel extends ConsumerStatefulWidget {
  const _LeftPanel();

  @override
  ConsumerState<_LeftPanel> createState() => _LeftPanelState();
}

class _LeftPanelState extends ConsumerState<_LeftPanel> {
  var _view = 0; // 0 = Páginas, 1 = Árvore (a project opens in Páginas)
  var _adding = false;
  var _search = false;
  late final EditorController _ctrl = ref.read(editorProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Clicking a problem brings the tree to the front.
    _ctrl.revealInTree.addListener(_showTree);
    _ctrl.canvasPicked.addListener(_canvasPicked);
    _ctrl.openWidgetPicker.addListener(_openPicker);
  }

  @override
  void dispose() {
    _ctrl.revealInTree.removeListener(_showTree);
    _ctrl.canvasPicked.removeListener(_canvasPicked);
    _ctrl.openWidgetPicker.removeListener(_openPicker);
    super.dispose();
  }

  void _show(int view, bool adding) {
    _view = view;
    _adding = adding;
  }

  void _showTree() {
    if (mounted) setState(() => _show(1, false));
  }

  // A widget picked on the canvas shows the tree; the widget picker stays
  // open (it adds into the picked widget).
  void _canvasPicked() {
    if (mounted && !_adding && _view != 1) setState(() => _view = 1);
  }

  void _openPicker() {
    if (mounted) setState(() => _show(1, true));
  }

  @override
  Widget build(BuildContext context) {
    // Every project opens with Páginas in front.
    ref.listen(editorProvider.select((s) => s.root), (prev, next) {
      if (next != null && next != prev) setState(() => _show(0, false));
    });
    final c = LoomColors.of(context);
    final add = _view == 0
        ? PopupMenuButton<String>(
            popUpAnimationStyle: LoomMotion.popupStyle,
            tooltip: tr('Nova página ou componente'),
            position: PopupMenuPosition.under,
            onSelected: (what) => createPageOrComponent(context, ref, page: what == 'page'),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'page', height: 32, child: Text(S.newPage)),
              PopupMenuItem(value: 'component', height: 32, child: Text(S.newComponent)),
            ],
            child: const PanelIconBox(icon: LoomIcons.add, filled: true),
          )
        : PanelIconButton(
            icon: _adding ? TablerIcons.x : LoomIcons.add,
            tooltip: _adding ? tr('Fechar (Esc)') : S.addWidget,
            filled: true,
            onPressed: () => setState(() => _adding = !_adding),
          );
    return Container(
      color: c.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelToolbar(
            leading: Segmented<int>(
              padding: 8,
              value: _view,
              onChanged: (v) => setState(() => _show(v, false)),
              items: iconSegments(_view, [
                (0, LoomIcons.pages, S.pages),
                (1, LoomIcons.tree, S.tree),
              ]),
            ),
            actions: [
              if (!_adding)
                PanelIconButton(
                  icon: LoomIcons.search,
                  tooltip: _view == 0 ? tr('Buscar') : tr('Pesquisar na árvore'),
                  active: _search,
                  onPressed: () => setState(() => _search = !_search),
                ),
              add,
            ],
          ),
          Expanded(
            child: TabFade(
              tabKey: _adding ? -1 : _view,
              child: _adding
                  ? CallbackShortcuts(
                      bindings: {
                        const SingleActivator(LogicalKeyboardKey.escape): () =>
                            setState(() => _adding = false),
                      },
                      child: PalettePanel(onInserted: () => setState(() => _adding = false)),
                    )
                  : IndexedStack(
                      index: _view,
                      sizing: StackFit.expand,
                      children: [
                        PagesPanel(search: _search),
                        TreePanel(search: _search),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar();

  static const _deviceIcons = {
    DeviceKind.phone: TablerIcons.device_mobile,
    DeviceKind.tablet: TablerIcons.device_ipad,
    DeviceKind.desktop: TablerIcons.device_desktop,
    DeviceKind.custom: TablerIcons.crop,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final s = ref.watch(
      editorProvider.select(
        (s) => (
          name: s.projectName,
          dirty: s.isDirty,
          current: s.currentClass,
          canUndo: s.canUndo,
          canRedo: s.canRedo,
        ),
      ),
    );
    final ctrl = ref.read(editorProvider.notifier);
    final run = ref.watch(runProvider);
    final runCtrl = ref.read(runProvider.notifier);
    final canvas = ref.watch(canvasProvider);
    final running = run.state != RunState.idle;
    // The light/dark preview button exists only with the project's dark mode.
    ref.watch(editorProvider.select((s) => s.revision));
    final hasDark = ctrl.darkModeEnabled;

    Widget zoomButton(String text, VoidCallback onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 26,
        height: 26,
        child: Center(
          child: Text(text, style: TextStyle(fontSize: 15, color: c.textSecondary)),
        ),
      ),
    );

    return LoomTitleBar(
      height: 48,
      children: [
        // Left: badge · project · page
        Expanded(
          child: Row(
            children: [
              Tooltip(
                message: S.backToProjects,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  hoverColor: c.selected,
                  onTap: () async {
                    if (ref.read(editorProvider).isDirty) {
                      final choice = await confirmUnsaved(context);
                      if (choice == null) return;
                      if (choice) await ctrl.save();
                    }
                    await runCtrl.stop();
                    await ctrl.closeProject();
                  },
                  // Grey mark like the rail icons, centered over them
                  // (10 left padding + 36 box = rail center 28).
                  child: const SizedBox.square(dimension: 36, child: Center(child: LoomMark())),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  s.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, letterSpacing: -0.13),
                ),
              ),
              const VDivider(margin: 10),
              ToolButton(
                icon: TablerIcons.arrow_back_up,
                tooltip: '${S.undo} (Ctrl+Z)',
                onPressed: s.canUndo ? ctrl.undo : null,
              ),
              ToolButton(
                icon: TablerIcons.arrow_forward_up,
                tooltip: '${S.redo} (Ctrl+Y)',
                onPressed: s.canRedo ? ctrl.redo : null,
              ),
              const SizedBox(width: 10),
              const Flexible(child: PaletteSearchBar()),
              const SizedBox(width: 10),
            ],
          ),
        ),
        // Left and right get the same width; this gap makes up for the
        // window buttons, so the group sits in the middle of the window.
        const SizedBox(width: titleBarWindowButtonsWidth - titleBarLeftPadding),
        // Center: devices · zoom
        ControlGroup(
          children: [
            Segmented<DeviceKind>(
              items: [
                for (final d in DeviceKind.values)
                  Segment(
                    d,
                    // The crop glyph draws smaller than the devices: one step up.
                    Icon(_deviceIcons[d]!, size: d == DeviceKind.custom ? 17 : 15),
                    tooltip: d.label,
                  ),
              ],
              value: canvas.device,
              // Custom: the frame gets handles to drag on the canvas;
              // the size label below opens the exact width × height.
              onChanged: (d) => ref.read(canvasProvider.notifier).setDevice(d),
              height: 26,
            ),
            const VDivider(height: 14, margin: 4),
            zoomButton('−', () => ref.read(canvasProvider.notifier).zoomBy(1 / 1.15)),
            Tooltip(
              message: '${S.fitZoom} (Ctrl+0)',
              child: InkWell(
                onTap: () => ref.read(canvasProvider.notifier).fit(),
                child: SizedBox(
                  width: 42,
                  child: Text(
                    '${(canvas.zoom * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: monoStyle(size: 12, color: LoomColors.of(context).text2),
                  ),
                ),
              ),
            ),
            zoomButton('+', () => ref.read(canvasProvider.notifier).zoomBy(1.15)),
            const VDivider(height: 14, margin: 4),
            Tooltip(
              message: canvas.play
                  ? tr('Parar o teste e voltar a editar')
                  : tr('Testar o app no canvas: clique, digite e rode as ações'),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => ref.read(canvasProvider.notifier).setPlay(!canvas.play),
                child: SizedBox(
                  width: 28,
                  height: 26,
                  child: Icon(
                    canvas.play ? TablerIcons.player_stop : TablerIcons.player_play,
                    size: 18,
                    color: canvas.play ? c.accent : c.textSecondary,
                  ),
                ),
              ),
            ),
            if (hasDark) ...[
              const VDivider(height: 14, margin: 4),
              Tooltip(
                message: canvas.dark ? tr('Ver no modo claro') : tr('Ver no modo escuro'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => ref.read(canvasProvider.notifier).setDark(!canvas.dark),
                  child: SizedBox(
                    width: 28,
                    height: 26,
                    child: Icon(
                      canvas.dark ? TablerIcons.moon : TablerIcons.sun,
                      size: 16,
                      color: canvas.dark ? c.accent : c.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
            // A component with variants: which one the canvas shows and edits.
            if (ref.read(editorProvider.notifier).variantsOf(s.current ?? '') case final variants
                when variants.isNotEmpty) ...[
              const VDivider(height: 14, margin: 4),
              PopupMenuButton<String>(
                popUpAnimationStyle: LoomMotion.popupStyle,
                tooltip: tr('Variante mostrada e editada'),
                onSelected: (v) =>
                    ref.read(editorProvider.notifier).setEditingVariant(v.isEmpty ? null : v),
                itemBuilder: (_) => [
                  PopupMenuItem(value: '', child: Text(tr('Todas (editar todas)'))),
                  for (final v in variants)
                    PopupMenuItem(
                      value: v,
                      child: Text(v, style: monoStyle(size: 12)),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  // Follows the variant picked here or in the panel.
                  child: ValueListenableBuilder(
                    valueListenable: editingVariantName,
                    builder: (context, _, _) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(TablerIcons.brush, size: 15, color: c.textSecondary),
                        const SizedBox(width: 4),
                        Text(
                          ref.read(editorProvider.notifier).editingVariant ?? tr('Todas'),
                          style: monoStyle(
                            size: 12,
                            color: ref.read(editorProvider.notifier).editingVariant == null
                                ? c.textSecondary
                                : c.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            // The app has more than one language: which one the canvas shows.
            if ((ref.read(editorProvider.notifier).translations?.languages.length ?? 0) > 1) ...[
              const VDivider(height: 14, margin: 4),
              _LanguageButton(ctrl: ref.read(editorProvider.notifier)),
            ],
          ],
        ),
        // Right: status · issues · device · build · run. Narrow windows
        // (1366px screens) drop the secondary labels first.
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth < 560;
              final tiny = box.maxWidth < 400;
              // Never overflow: as a last resort the group scales down.
              return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Tooltip(
                      message: '${S.save} (Ctrl+S)',
                      child: InkWell(
                        onTap: s.dirty ? ctrl.save : null,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                          child: Row(
                            children: [
                              StatusDot(color: s.dirty ? Loom.warning : Loom.success),
                              if (!compact) ...[
                                const SizedBox(width: 6),
                                Text(
                                  s.dirty ? S.save : S.saved,
                                  style: TextStyle(fontSize: 12, color: c.textMuted),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const IssuesButtons(),
                    const SizedBox(width: 8),
                    PopupMenuButton<String>(
                      popUpAnimationStyle: LoomMotion.popupStyle,
                      tooltip: S.build,
                      position: PopupMenuPosition.under,
                      onSelected: (v) {
                        switch (v) {
                          case 'pubget':
                            runCtrl.runCommand('pub get', ['pub', 'get']);
                          case 'clean':
                            runCtrl.runCommand('clean', ['clean']);
                          case 'analyze':
                            runCtrl.runCommand('analyze', ['analyze']);
                          default:
                            runCtrl.buildTarget(v);
                        }
                      },
                      itemBuilder: (_) => [
                        for (final (v, label) in const [
                          ('apk', 'APK (release)'),
                          ('appbundle', 'App Bundle (release)'),
                          ('windows', 'Windows (release)'),
                          ('web', 'Web (release)'),
                        ])
                          _buildItem(v, label, ctrl.hasPlatform(platformOfBuild(v)!)),
                        const PopupMenuDivider(height: 6),
                        const PopupMenuItem(
                          value: 'pubget',
                          height: 30,
                          child: Text('flutter pub get'),
                        ),
                        const PopupMenuItem(
                          value: 'clean',
                          height: 30,
                          child: Text('flutter clean'),
                        ),
                        const PopupMenuItem(
                          value: 'analyze',
                          height: 30,
                          child: Text('flutter analyze'),
                        ),
                      ],
                      child: _OutlineChip(text: S.build),
                    ),
                    const SizedBox(width: 8),
                    // Shortcut to the Depurar tab; a dot while the app runs.
                    Tooltip(
                      message: running
                          ? tr('Depurar: o app está rodando')
                          : '${tr('Depurar')} (F5 ${tr('executa')})',
                      child: FilledButton(
                        onPressed: () => ctrl.setView(EditorView.preview),
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.symmetric(horizontal: tiny ? 8 : 12),
                          minimumSize: const Size(34, 30),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(TablerIcons.bug, size: 16),
                            if (!tiny) ...[const SizedBox(width: 6), Text(tr('Depurar'))],
                            if (running) ...[
                              const SizedBox(width: 6),
                              StatusDot(
                                color: run.state == RunState.running ? Loom.success : Loom.warning,
                                size: 7,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (!compact) ...[
                      ToolButton(
                        icon: TablerIcons.keyboard,
                        tooltip: '${S.shortcuts} (Ctrl+/)',
                        onPressed: () => showShortcutsList(context),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Secondary toolbar button look (border, no fill) for popup triggers.
class _OutlineChip extends StatelessWidget {
  const _OutlineChip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      constraints: const BoxConstraints(maxWidth: 180),
      decoration: BoxDecoration(
        border: Border.all(color: c.borderStrong),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: c.text2),
        ),
      ),
    );
  }
}

PopupMenuItem<String> _buildItem(String value, String label, bool enabled) => PopupMenuItem(
  value: value,
  height: 30,
  enabled: enabled,
  child: enabled
      ? Text(label)
      : Tooltip(message: S.platformMissing, child: Text(trf('{0} — sem a plataforma', [label]))),
);

/// Left rail: workspaces as Tabler icons; the active one is filled.
class _NavRail extends ConsumerWidget {
  const _NavRail();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final view = ref.watch(editorProvider.select((s) => s.view));
    final ctrl = ref.read(editorProvider.notifier);
    Widget button(IconData icon, String label, bool active, VoidCallback onTap) => Tooltip(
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
              onTap: onTap,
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
    Widget item(EditorView v, IconData icon, String label) =>
        button(icon, label, view == v, () => ctrl.setView(v));
    final aiUnseen = ref.watch(aiProvider.select((s) => s.unseen || s.status == AiStatus.waiting));

    return Container(
      width: 56,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 8),
          item(EditorView.build, LoomIcons.build, tr('Construir')),
          item(EditorView.storyboard, LoomIcons.storyboard, tr('Storyboard')),
          item(EditorView.preview, LoomIcons.debug, tr('Depurar')),
          // Dados: the app's variables and its data types.
          button(
            LoomIcons.data,
            tr('Dados'),
            view == EditorView.appState || view == EditorView.dataTypes,
            () => ctrl.setView(EditorView.appState),
          ),
          // Código: the project's code and all of its files.
          button(
            LoomIcons.code,
            tr('Código'),
            view == EditorView.code || view == EditorView.files,
            () => ctrl.setView(EditorView.code),
          ),
          item(EditorView.versions, LoomIcons.versions, tr('Versões')),
          item(EditorView.appSettings, LoomIcons.appSettings, tr('Configurações do app')),
          Stack(
            children: [
              item(EditorView.ai, LoomIcons.ai, tr('IA')),
              if (aiUnseen && view != EditorView.ai)
                Positioned(right: 13, top: 9, child: StatusDot(color: c.accent, size: 7)),
            ],
          ),
          const Spacer(),
          item(EditorView.settings, LoomIcons.settings, S.settings),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// The language the canvas shows the app's texts in (only with 2+ languages).
class _LanguageButton extends StatelessWidget {
  const _LanguageButton({required this.ctrl});
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final langs = ctrl.translations?.languages ?? const <String>[];
    final shown = ctrl.previewLanguage.isEmpty ? langs.first : ctrl.previewLanguage;
    return PopupMenuButton<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      tooltip: tr('Idioma exibido no editor'),
      onSelected: ctrl.setPreviewLanguage,
      itemBuilder: (_) => [
        for (final l in langs)
          CheckedPopupMenuItem(value: l, checked: l == shown, child: Text(languageName(l))),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(TablerIcons.language, size: 15, color: c.textSecondary),
            const SizedBox(width: 4),
            Text(shown.toUpperCase(), style: monoStyle(size: 11.5, color: c.text2)),
          ],
        ),
      ),
    );
  }
}
