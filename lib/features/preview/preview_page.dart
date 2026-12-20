import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:webview_windows/webview_windows.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/debug_entry.dart';
import '../../core/flutter_cli/flutter_process.dart';
import '../../core/preview/webview_environment.dart';
import '../canvas/canvas_view.dart' show DeviceKind, canvasProvider;
import '../debug/debug_controller.dart';
import '../debug/debug_views.dart';
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';
import '../../app/links.dart';
import '../../core/toolchain/toolchain.dart' show canCreateEmulator;

/// How the app is framed inside the editor.
enum PreviewFrame { phone, desktop, free }

/// The side panel of Depurar: what the app prints, the variables where it
/// stopped, the project's breakpoints.
enum DebugSideTab { output, variables, breakpoints }

/// The "Depurar" frame for the canvas size of the top bar: phone and
/// computer as they are; tablet and custom in the free frame at the
/// canvas' size (returned with it).
(PreviewFrame, Size?) frameForCanvas(DeviceKind device, Size size) => switch (device) {
  DeviceKind.phone => (PreviewFrame.phone, null),
  DeviceKind.desktop => (PreviewFrame.desktop, null),
  DeviceKind.tablet || DeviceKind.custom => (PreviewFrame.free, size),
};

/// How a [page] with the frame's [insets] around it fits, centered, in
/// [box]: the scale and where the frame starts. The page falls on whole
/// screen pixels ([dpr] per logical one), so the app drawn at this scale is
/// shown pixel by pixel instead of being resized (which blurs its text).
({double scale, Offset offset}) fitPreview({
  required Size box,
  required Size page,
  required EdgeInsets insets,
  required double dpr,
}) {
  final outer = insets.inflateSize(page);
  final most = math.min(box.width / outer.width, box.height / outer.height);
  if (most <= 0) return (scale: 0, offset: Offset.zero);
  // Of the nearest whole heights, the one whose width is also the closest to
  // whole (the largest, when they tie).
  final tallest = (page.height * most * dpr + 1e-6).floor();
  var scale = most;
  var best = double.infinity;
  for (var h = tallest; h > 0 && h > tallest - 12; h--) {
    final s = h / page.height;
    final w = page.width * s;
    final off = (w - w.roundToDouble()).abs();
    if (off < best - 1e-6) {
      best = off;
      scale = s / dpr;
    }
  }
  double start(double space, double size, double inset) {
    final at = (space - size * scale) / 2 + inset * scale;
    return (at * dpr).roundToDouble() / dpr - inset * scale;
  }

  return (
    scale: scale,
    offset: Offset(
      start(box.width, outer.width, insets.left),
      start(box.height, outer.height, insets.top),
    ),
  );
}

/// "Depurar": the app running in debug inside the editor (a web page in a
/// phone or desktop frame), what it prints beside it, and the ways to run
/// it outside (Chrome, Edge, a Windows window, a phone…).
class PreviewPage extends ConsumerStatefulWidget {
  const PreviewPage({super.key});

  @override
  ConsumerState<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends ConsumerState<PreviewPage> {
  /// Kept while the editor is open (switching tabs keeps the choice).
  static PreviewFrame _frame = PreviewFrame.phone;

  /// Size of the free frame (dragged by its edges).
  static Size _freeSize = const Size(600, 800);

  /// "Erros e avisos" by default: errors, warnings and what the app itself
  /// does (prints, pages, App State and page state changes), without the
  /// Flutter tool's lines. Kept while the editor is open.
  static bool _errorsOnly = true;

  /// The side panel's tab (Saída, Variáveis, Pontos), kept while the editor
  /// is open; Variáveis comes forward when the app stops.
  static DebugSideTab _sideTab = DebugSideTab.output;

  /// The page keeps its state (the running app) when the frame changes.
  final _webKey = GlobalKey();

  late final DebugController _debug = ref.read(debugProvider);
  bool _wasPaused = false;

  void _onDebug() {
    final paused = _debug.pause != null;
    if (paused && !_wasPaused && mounted) {
      setState(() => _sideTab = DebugSideTab.variables);
    }
    _wasPaused = paused;
  }

  /// The frame of the canvas size chosen in the top bar (phone, tablet,
  /// computer, custom), set each time the tab opens.
  void _frameFromCanvas() {
    final canvas = ref.read(canvasProvider);
    final (frame, free) = frameForCanvas(canvas.device, canvas.size);
    _frame = frame;
    if (free != null) _freeSize = free;
  }

  @override
  void initState() {
    super.initState();
    _frameFromCanvas();
    _debug.addListener(_onDebug);
    // The devices for "Rodar fora" (Chrome, Edge, Windows, phones…).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(runProvider).devices.isEmpty) {
        unawaited(ref.read(runProvider.notifier).refreshDevices());
        unawaited(ref.read(runProvider.notifier).refreshEmulators());
      }
    });
  }

  @override
  void dispose() {
    _debug.removeListener(_onDebug);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    // The page stays alive while the app runs: opening the tab again takes
    // the canvas size again.
    ref.listen(editorProvider.select((s) => s.view), (before, now) {
      if (now == EditorView.preview && before != EditorView.preview) {
        setState(_frameFromCanvas);
      }
    });
    final run = ref.watch(runProvider);
    final runCtrl = ref.read(runProvider.notifier);
    final active = run.state != RunState.idle;
    final hasWeb = ref.watch(
      editorProvider.select((_) => ref.read(editorProvider.notifier).hasPlatform('web')),
    );
    return ListenableBuilder(
      listenable: _debug,
      builder: (context, _) => Material(
        color: c.bg,
        child: Column(
          children: [
            _toolbar(context, run, runCtrl, active),
            Divider(height: 1, color: c.border),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _stage(context, run, runCtrl, active, hasWeb)),
                  VerticalDivider(width: 1, color: c.border),
                  SizedBox(width: 380, child: _sidePanel(context, run, runCtrl)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(BuildContext context, RunUiState run, RunController runCtrl, bool active) {
    final c = LoomColors.of(context);
    final status = switch (run.state) {
      _ when _debug.pause != null => (tr('Pausado'), Loom.warning),
      RunState.idle => (tr('Parado'), c.textMuted),
      RunState.starting => (tr('Compilando…'), Loom.warning),
      RunState.running => (tr('Rodando'), Loom.success),
      RunState.reloading => (tr('Atualizando…'), Loom.warning),
      RunState.stopping => (tr('Parando…'), Loom.warning),
    };
    final where = run.embedded
        ? tr('dentro do Flutteryx')
        : (run.device?.name ?? tr('fora do Flutteryx'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
      child: Row(
        children: [
          Icon(TablerIcons.bug, size: 18, color: c.textSecondary),
          const SizedBox(width: 8),
          Text(tr('Depurar'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(width: 14),
          StatusDot(color: status.$2, size: 7),
          const SizedBox(width: 6),
          Text(
            active ? '${status.$1} · $where' : status.$1,
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
          const Spacer(),
          Segmented<PreviewFrame>(
            value: _frame,
            onChanged: (f) => setState(() => _frame = f),
            items: [
              Segment(
                PreviewFrame.phone,
                const Icon(TablerIcons.device_mobile, size: 15),
                tooltip: tr('Celular'),
              ),
              Segment(
                PreviewFrame.desktop,
                const Icon(TablerIcons.device_desktop, size: 15),
                tooltip: tr('Computador'),
              ),
              Segment(
                PreviewFrame.free,
                const Icon(TablerIcons.arrows_maximize, size: 15),
                tooltip: tr('Tamanho livre (arraste as bordas)'),
              ),
            ],
          ),
          const SizedBox(width: 10),
          const DebugControls(),
          _TargetMenu(run: run, runCtrl: runCtrl),
          const SizedBox(width: 4),
          if (active) ...[
            IconButton(
              tooltip: tr('Atualizar (hot reload)'),
              icon: const Icon(TablerIcons.bolt, size: 18),
              onPressed: run.state == RunState.running ? runCtrl.hotReload : null,
            ),
            IconButton(
              tooltip: tr('Parar'),
              icon: const Icon(TablerIcons.player_stop, size: 18, color: Loom.error),
              onPressed: runCtrl.stop,
            ),
            const SizedBox(width: 4),
          ],
          FilledButton.icon(
            key: const ValueKey('debug-run'),
            onPressed: run.state == RunState.starting
                ? null
                : active
                ? runCtrl.hotRestart
                : runCtrl.execute,
            icon: Icon(active ? TablerIcons.rotate : TablerIcons.player_play, size: 16),
            label: Text(active ? tr('Reiniciar') : tr('Executar')),
          ),
        ],
      ),
    );
  }

  Widget _stage(
    BuildContext context,
    RunUiState run,
    RunController runCtrl,
    bool active,
    bool hasWeb,
  ) {
    final c = LoomColors.of(context);
    Widget message(IconData icon, String title, String body, {Widget? action}) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: c.textMuted),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: c.textMuted),
            ),
            if (action != null) ...[const SizedBox(height: 16), action],
          ],
        ),
      ),
    );

    if (!hasWeb) {
      return message(
        TablerIcons.browser_off,
        tr('O app ainda não roda na web'),
        tr(
          'Para rodar dentro do Flutteryx, o app precisa da plataforma Web (a pasta web/). '
          'Ative-a em Configurações do app › Plataformas; ela não muda o app no celular.',
        ),
        // Turned on in the app settings, where the other platforms are.
        action: FilledButton.icon(
          onPressed: () {
            appSettingsSectionRequest.value = 'platforms';
            ref.read(editorProvider.notifier).setView(EditorView.appSettings);
          },
          icon: const Icon(TablerIcons.devices, size: 16),
          label: Text(tr('Abrir Plataformas')),
        ),
      );
    }
    final pause = _debug.pause;
    final frame = _debug.currentFrame;
    // Where it stopped, above the app (inside) or in its place (outside).
    final paused = pause == null || frame == null
        ? null
        : PausedCode(
            frame: frame,
            reason: pauseReason(pause),
            lines: run.embedded ? 3 : 10,
            breakpoints: frame.path == null ? const {} : _debug.breakpointsOf(frame.path!),
          );
    // Breakpoints that this run will not stop at: the app inside the editor
    // is a page served by `web-server`, without the debugger.
    final noStops = _debug.breakpoints.isNotEmpty && run.runInside && (!active || run.embedded);
    if (active && !run.embedded) {
      if (paused != null) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Align(alignment: Alignment.topCenter, child: paused),
        );
      }
      return message(
        TablerIcons.external_link,
        trf('O app está rodando em {0}', [run.device?.name ?? '']),
        tr(
          'Salvar atualiza o app lá. Quando ele parar num ponto de parada, o código aparece '
          'aqui e as variáveis ao lado.',
        ),
        action: OutlinedButton(
          onPressed: runCtrl.runEmbedded,
          child: Text(tr('Rodar aqui dentro')),
        ),
      );
    }
    if (!active && run.startFailed) {
      return message(
        TablerIcons.alert_circle,
        tr('O app parou antes de abrir'),
        tr(
          'Tentei duas vezes. O motivo está em "Erros e avisos", ao lado; corrija e '
          'clique em Executar aqui de novo.',
        ),
        action: FilledButton.icon(
          onPressed: runCtrl.execute,
          icon: const Icon(TablerIcons.player_play, size: 16),
          label: Text(tr('Executar')),
        ),
      );
    }
    final runButton = FilledButton.icon(
      onPressed: runCtrl.execute,
      icon: const Icon(TablerIcons.player_play, size: 16),
      label: Text(tr('Executar')),
    );
    if (!active && !run.runInside && run.device != null) {
      return message(
        TablerIcons.external_link,
        trf('Rode o app em {0}', [run.device!.name]),
        tr(
          'O app abre fora do Flutteryx e para nos pontos de parada: o código aparece aqui e as '
          'variáveis ao lado. Ao salvar, ele se atualiza sozinho.',
        ),
        action: runButton,
      );
    }
    if (!active) {
      return message(
        TablerIcons.player_play,
        tr('Rode o app aqui dentro'),
        tr(
          'O app abre dentro do Flutteryx, com moldura de celular ou de computador. Ao salvar, '
          'ele se atualiza sozinho. Para parar nos pontos de parada, ou usar câmera, mapa e '
          'outros recursos do aparelho, escolha Windows, navegador ou celular em "Onde".',
        ),
        action: noStops
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [runButton, const SizedBox(height: 14), _noStopsBanner(run, runCtrl)],
              )
            : runButton,
      );
    }
    final url = run.webUrl;
    if (url == null) {
      return message(
        TablerIcons.hourglass_high,
        tr('Compilando o app…'),
        tr('A primeira vez demora um pouco; as próximas são mais rápidas.'),
        action: const SizedBox(width: 160, child: LinearProgressIndicator(minHeight: 2)),
      );
    }
    Widget framed(Widget app) {
      if (paused == null && !noStops) return app;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: paused ?? Center(child: _noStopsBanner(run, runCtrl)),
          ),
          Expanded(child: app),
        ],
      );
    }

    Widget web([double scale = 1]) => _AppWebView(
      key: _webKey,
      url: url,
      reloads: run.reloads,
      scale: scale,
      onConsole: runCtrl.addAppLog,
    );
    if (_frame == PreviewFrame.free) {
      return framed(
        _FreeFrame(size: _freeSize, onResize: (s) => setState(() => _freeSize = s), child: web()),
      );
    }
    // The canvas' phone and computer sizes.
    final phone = _frame == PreviewFrame.phone;
    final size = phone ? const Size(390, 844) : const Size(1440, 900);
    final insets = phone ? _PhoneFrame.insets : _DesktopFrame.insets;
    final outer = insets.inflateSize(size);
    return framed(
      Padding(
        padding: const EdgeInsets.all(24),
        child: LayoutBuilder(
          builder: (context, box) {
            final fit = fitPreview(
              box: box.biggest,
              page: size,
              insets: insets,
              dpr: MediaQuery.devicePixelRatioOf(context),
            );
            final page = SizedBox.fromSize(size: size, child: web(fit.scale));
            return Stack(
              children: [
                Positioned(
                  left: fit.offset.dx,
                  top: fit.offset.dy,
                  width: outer.width * fit.scale,
                  height: outer.height * fit.scale,
                  child: FittedBox(
                    child: SizedBox.fromSize(
                      size: outer,
                      child: phone
                          ? _PhoneFrame(child: page)
                          : _DesktopFrame(url: url, child: page),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Breakpoints that the app inside the editor will not stop at: run it on
  /// Windows or Chrome instead.
  Widget _noStopsBanner(RunUiState run, RunController runCtrl) {
    final c = LoomColors.of(context);
    FlutterDevice? find(String id) => run.devices.where((d) => d.id == id).firstOrNull;
    final windows = find('windows');
    final chrome = find('chrome') ?? find('edge');
    final count = _debug.breakpoints.values.fold<int>(0, (a, b) => a + b.length);
    return Container(
      key: const ValueKey('no-stops'),
      constraints: const BoxConstraints(maxWidth: 440),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Loom.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Loom.warning.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(TablerIcons.alert_triangle, size: 16, color: Loom.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trf(
                    'Você tem {0} ponto(s) de parada, mas aqui dentro o app não para neles. Para '
                    'parar, rode no Windows ou no navegador.',
                    [count],
                  ),
                  style: TextStyle(fontSize: 12, color: c.text),
                ),
                if (windows != null || chrome != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (windows != null)
                        OutlinedButton.icon(
                          onPressed: () => runCtrl.runOn(windows),
                          icon: const Icon(TablerIcons.device_desktop, size: 15),
                          label: Text(tr('Rodar no Windows')),
                        ),
                      if (chrome != null)
                        OutlinedButton.icon(
                          onPressed: () => runCtrl.runOn(chrome),
                          icon: const Icon(TablerIcons.world, size: 15),
                          label: Text(trf('Rodar no {0}', [chrome.name])),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidePanel(BuildContext context, RunUiState run, RunController runCtrl) {
    final c = LoomColors.of(context);
    final points = _debug.breakpoints.values.fold<int>(0, (a, b) => a + b.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 2),
          child: Segmented<DebugSideTab>(
            expand: true,
            value: _sideTab,
            onChanged: (t) => setState(() => _sideTab = t),
            items: [
              Segment(DebugSideTab.output, Text(tr('Saída'))),
              Segment(
                DebugSideTab.variables,
                Text.rich(
                  TextSpan(
                    text: tr('Variáveis'),
                    children: [
                      // The app is paused: there is something to see.
                      if (_debug.pause != null)
                        const WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: StatusDot(color: Loom.warning, size: 6),
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Segment(
                DebugSideTab.breakpoints,
                Text(points == 0 ? tr('Pontos') : trf('Pontos ({0})', [points])),
              ),
            ],
          ),
        ),
        Divider(height: 13, color: c.border),
        Expanded(
          child: TabFade(
            tabKey: _sideTab,
            child: switch (_sideTab) {
              DebugSideTab.output => _outputPanel(context, run, runCtrl),
              DebugSideTab.variables => const DebugVariablesView(),
              DebugSideTab.breakpoints => const BreakpointsView(),
            },
          ),
        ),
      ],
    );
  }

  /// Saída: what the app prints (errors and warnings, or everything).
  Widget _outputPanel(BuildContext context, RunUiState run, RunController runCtrl) {
    final c = LoomColors.of(context);
    final lines = _errorsOnly ? run.appLog.where(isDebugPanelLine).toList() : run.appLog;
    final errors = run.appLog.where((l) => l.level == LogLevel.error).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 8, 8),
          child: Row(
            children: [
              Expanded(child: SectionLabel(tr('O QUE O APP ESTÁ FAZENDO'))),
              IconButton(
                tooltip: tr('Limpar'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(TablerIcons.trash_x, size: 16),
                onPressed: run.appLog.isEmpty ? null : runCtrl.clearAppLog,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _Info(
                tr('Onde'),
                run.embedded ? tr('Dentro do Flutteryx (web)') : run.device?.name ?? '—',
              ),
              if (run.webUrl != null) _Info(tr('Endereço'), run.webUrl!),
              _Info(tr('Erros'), '$errors', color: errors > 0 ? Loom.error : null),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: Segmented<bool>(
            expand: true,
            value: _errorsOnly,
            onChanged: (v) => setState(() => _errorsOnly = v),
            items: [Segment(false, Text(tr('Tudo'))), Segment(true, Text(tr('Erros e avisos')))],
          ),
        ),
        Expanded(
          child: lines.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Center(
                    child: Text(
                      _errorsOnly
                          ? tr(
                              'Nada ainda. Aqui aparecem erros, avisos, o que o app imprime '
                              '(print, debugPrint), as páginas abertas e as mudanças de App State '
                              'e do estado das páginas.',
                            )
                          : tr(
                              'Nada ainda. O que o app imprimir (print, debugPrint, erros) aparece aqui.',
                            ),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                  ),
                )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                  itemCount: lines.length,
                  itemBuilder: (context, i) {
                    final l = lines[lines.length - 1 - i];
                    final color = switch (l.level) {
                      LogLevel.error => Loom.error,
                      LogLevel.warning => Loom.warning,
                      LogLevel.success => Loom.success,
                      LogLevel.command => c.textMuted,
                      LogLevel.info => c.textSecondary,
                    };
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: SelectableText(l.text, style: monoStyle(size: 11.5, color: color)),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.label, this.value, {this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.border),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label  ',
              style: TextStyle(color: c.textMuted),
            ),
            TextSpan(
              text: value,
              style: monoStyle(size: 11, color: color),
            ),
          ],
        ),
        style: const TextStyle(fontSize: 11),
      ),
    );
  }
}

/// "Onde": inside the editor or outside it (a browser, a Windows window, a
/// phone…), for the Executar button. Phones and emulators are in their own
/// balloon. While the app runs, picking another place runs it there.
class _TargetMenu extends StatelessWidget {
  const _TargetMenu({required this.run, required this.runCtrl});
  final RunUiState run;
  final RunController runCtrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    // Browsers and this computer; phones and emulators go in the balloon.
    final devices = run.devices
        .where((d) => d.id != 'web-server' && !d.platform.startsWith('android'))
        .toList();
    final active = run.state != RunState.idle;
    final inside = run.runInside || run.device == null;
    final label = inside ? tr('Aqui dentro') : run.device!.name;
    final icon = inside ? TablerIcons.app_window : _deviceIcon(run.device!);
    PopupMenuItem<String> item(String value, IconData i, String text, bool selected) =>
        PopupMenuItem(
          value: value,
          height: 32,
          child: Row(
            children: [
              Icon(i, size: 15, color: selected ? c.accent : null),
              const SizedBox(width: 8),
              Expanded(
                child: Text(text, style: TextStyle(color: selected ? c.accent : null)),
              ),
              if (selected) Icon(TablerIcons.check, size: 14, color: c.accent),
            ],
          ),
        );
    return PopupMenuButton<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      key: const ValueKey('debug-target'),
      tooltip: tr('Onde rodar o app'),
      position: PopupMenuPosition.under,
      onSelected: (v) {
        if (v == 'phones') {
          showPhonesBalloon(context, runCtrl);
        } else if (v == 'browser' && run.webUrl != null) {
          openUrl(run.webUrl!);
        } else if (v == 'inside') {
          active ? runCtrl.runEmbedded() : runCtrl.chooseInside();
        } else {
          final d = devices.where((d) => d.id == v).firstOrNull;
          if (d == null) return;
          active ? runCtrl.runOn(d) : runCtrl.chooseDevice(d);
        }
      },
      itemBuilder: (_) => [
        item('inside', TablerIcons.app_window, tr('Aqui dentro (no Flutteryx)'), inside),
        for (final d in devices)
          item(d.id, _deviceIcon(d), d.name, !inside && run.device?.id == d.id),
        if (devices.isEmpty && run.loadingDevices)
          PopupMenuItem(enabled: false, height: 32, child: Text(tr('Procurando dispositivos…'))),
        const PopupMenuDivider(height: 6),
        PopupMenuItem(
          key: const ValueKey('outside-phones'),
          value: 'phones',
          height: 32,
          child: Row(
            children: [
              const Icon(TablerIcons.device_mobile, size: 15),
              const SizedBox(width: 8),
              Text(tr('Procurar celulares e emuladores')),
            ],
          ),
        ),
        if (run.webUrl != null)
          PopupMenuItem(
            value: 'browser',
            height: 32,
            child: Row(
              children: [
                const Icon(TablerIcons.external_link, size: 15),
                const SizedBox(width: 8),
                Text(tr('Abrir este app no navegador')),
              ],
            ),
          ),
      ],
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border.all(color: c.borderStrong),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${tr('Onde')}:', style: TextStyle(fontSize: 12, color: c.textMuted)),
            const SizedBox(width: 6),
            Icon(icon, size: 14, color: c.textSecondary),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 12, color: c.text2)),
            const SizedBox(width: 4),
            Icon(TablerIcons.chevron_down, size: 14, color: c.textDim),
          ],
        ),
      ),
    );
  }

  static IconData _deviceIcon(FlutterDevice d) => switch (d.platform) {
    final p when p.startsWith('web') => TablerIcons.world,
    'windows' || 'macos' || 'linux' => TablerIcons.device_desktop,
    _ => TablerIcons.device_mobile,
  };
}

/// The balloon of phones and emulators, under the button at [anchor]: it
/// searches as it opens (getting Flutteryx's own adb when there is no
/// Android SDK).
void showPhonesBalloon(BuildContext anchor, RunController runCtrl) {
  final box = anchor.findRenderObject() as RenderBox?;
  final overlay = Overlay.of(anchor).context.findRenderObject() as RenderBox?;
  var right = 16.0, top = 80.0;
  if (box != null && overlay != null && box.hasSize) {
    final at = box.localToGlobal(Offset(box.size.width, box.size.height), ancestor: overlay);
    right = (overlay.size.width - at.dx).clamp(8.0, overlay.size.width - 8);
    top = at.dy + 6;
  }
  unawaited(runCtrl.findPhones());
  showDialog<void>(
    context: anchor,
    barrierColor: Colors.transparent,
    builder: (_) => Stack(
      children: [Positioned(right: right, top: top, child: const PhonesBalloon())],
    ),
  );
}

/// Phones plugged in and emulators: pick one to run the app on it, install
/// the app, open or create an emulator, search again.
class PhonesBalloon extends ConsumerWidget {
  const PhonesBalloon({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final run = ref.watch(runProvider);
    final ctrl = ref.read(runProvider.notifier);
    final phones = run.devices.where((d) => d.platform.startsWith('android')).toList();
    final running = {for (final d in phones) d.name.toLowerCase()};
    final closed = [
      for (final e in run.emulators)
        if (!running.contains(e.name.toLowerCase())) e,
    ];
    final canCreate = canCreateEmulator();
    Widget row({
      required IconData icon,
      required String title,
      String? sub,
      bool selected = false,
      required List<Widget> trailing,
      Key? key,
    }) => Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: selected ? c.accent.withValues(alpha: 0.08) : c.surface2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: selected ? c.accent : c.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: selected ? c.accent : c.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5),
                ),
                if (sub != null)
                  Text(
                    sub,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(size: 10.5, color: c.textMuted),
                  ),
              ],
            ),
          ),
          ...trailing,
        ],
      ),
    );
    return Material(
      color: c.surface,
      elevation: 8,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 360,
        constraints: const BoxConstraints(maxHeight: 460),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.borderStrong),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Celulares e emuladores'),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
                if (run.loadingDevices)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionLabel(tr('Conectados')),
                    const SizedBox(height: 6),
                    if (phones.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          run.loadingDevices
                              ? tr('Procurando…')
                              : tr(
                                  'Nenhum celular encontrado. No celular, ligue a Depuração USB '
                                  '(Opções do desenvolvedor), conecte o cabo e aceite o aviso na tela.',
                                ),
                          style: TextStyle(fontSize: 11.5, color: c.textMuted),
                        ),
                      ),
                    for (final d in phones)
                      row(
                        key: ValueKey('phone:${d.id}'),
                        icon: d.emulator ? TablerIcons.device_mobile : TablerIcons.device_mobile,
                        title: d.name,
                        sub: d.emulator ? tr('Emulador') : d.id,
                        selected: run.device?.id == d.id,
                        trailing: [
                          IconButton(
                            tooltip: trf('Instalar o app em {0}', [d.name]),
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(TablerIcons.device_mobile_down, size: 16),
                            onPressed: () {
                              Navigator.pop(context);
                              ctrl.installOn(d);
                            },
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.pop(context);
                              ctrl.runOn(d);
                            },
                            child: Text(tr('Usar')),
                          ),
                        ],
                      ),
                    if (closed.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SectionLabel(tr('Emuladores')),
                      const SizedBox(height: 6),
                      for (final e in closed)
                        row(
                          key: ValueKey('emu:${e.id}'),
                          icon: TablerIcons.device_mobile,
                          title: e.name,
                          sub: tr('Fechado'),
                          trailing: [
                            TextButton(
                              onPressed: () => ctrl.launchEmulator(e.id),
                              child: Text(tr('Abrir')),
                            ),
                          ],
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (canCreate)
                  TextButton.icon(
                    key: const ValueKey('phones-create'),
                    onPressed: run.loadingDevices ? null : ctrl.createEmulator,
                    icon: const Icon(TablerIcons.plus, size: 16),
                    label: Text(tr('Criar emulador')),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('phones-search'),
                  onPressed: run.loadingDevices ? null : ctrl.findPhones,
                  icon: const Icon(TablerIcons.refresh, size: 16),
                  label: Text(tr('Procurar aparelhos')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A phone around the app: dark bezel, rounded screen, a notch.
class _PhoneFrame extends StatelessWidget {
  const _PhoneFrame({required this.child});

  /// What the frame adds around the app: the bezel and its border.
  static const insets = EdgeInsets.all(14);

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFF0B0B0D),
      borderRadius: BorderRadius.circular(52),
      border: Border.all(color: const Color(0xFF2A2A30), width: 2),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(40),
      child: Stack(
        children: [
          child,
          Positioned(
            top: 10,
            left: 0,
            right: 0,
            child: Center(
              child: IgnorePointer(
                child: Container(
                  width: 110,
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B0B0D),
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A browser window around the app (the desktop / web size).
class _DesktopFrame extends StatelessWidget {
  const _DesktopFrame({required this.url, required this.child});

  /// What the frame adds around the app: the border and the address bar.
  static const insets = EdgeInsets.fromLTRB(1, 37, 1, 1);

  final String url;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 36,
            child: Row(
              children: [
                const SizedBox(width: 14),
                for (final _ in [0, 1, 2]) ...[
                  StatusDot(color: c.textMuted, size: 10),
                  const SizedBox(width: 6),
                ],
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    height: 22,
                    margin: const EdgeInsets.only(right: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(6)),
                    child: Text(url, style: monoStyle(size: 11, color: c.textMuted)),
                  ),
                ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// The served app in WebView2. Loads [url]; refreshes when [reloads] grows
/// (the tool asked the page to refresh after a recompile).
class _AppWebView extends StatefulWidget {
  const _AppWebView({
    super.key,
    required this.url,
    required this.reloads,
    this.scale = 1,
    this.onConsole,
  });
  final String url;
  final int reloads;

  /// How much the frame shrinks (or grows) the page on screen: it is drawn
  /// at that resolution, so its text stays sharp.
  final double scale;

  /// What the page writes to its console (the app's print, errors); null
  /// when `flutter run` already prints it (debugger connected).
  final void Function(LogLine line)? onConsole;

  @override
  State<_AppWebView> createState() => _AppWebViewState();
}

class _AppWebViewState extends State<_AppWebView> {
  final _ctrl = WebviewController();
  bool _ready = false;
  String? _error;
  StreamSubscription<dynamic>? _messages;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    try {
      await ensureWebviewEnvironment();
      await _ctrl.initialize();
      // The app's print / debugPrint / errors go to the page's console:
      // sent here (a web-server app has no debug connection to the tool).
      await _ctrl.addScriptToExecuteOnDocumentCreated(consoleBridgeJs);
      _messages = _ctrl.webMessage.listen((m) {
        final onConsole = widget.onConsole;
        if (m is! Map || onConsole == null) return;
        final kind = '${m['k']}';
        final text = '${m['m']}';
        onConsole(
          LogLine(
            text,
            kind == 'error'
                ? LogLevel.error
                : kind == 'warn'
                ? LogLevel.warning
                : LogLevel.info,
            // The web loader's own lines are not the app's.
            fromApp: !_loaderLine.hasMatch(text),
          ),
        );
      });
      await _ctrl.loadUrl(widget.url);
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = trf(
            'Não consegui abrir o navegador embutido (WebView2): {0}. Use "Rodar fora".',
            ['$e'],
          ),
        );
      }
    }
  }

  @override
  void didUpdateWidget(covariant _AppWebView old) {
    super.didUpdateWidget(old);
    if (!_ready) return;
    if (old.url != widget.url) {
      unawaited(_ctrl.loadUrl(widget.url));
    } else if (old.reloads != widget.reloads) {
      unawaited(_ctrl.reload());
    }
  }

  @override
  void dispose() {
    unawaited(_messages?.cancel());
    unawaited(_ctrl.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    if (_error != null) {
      return ColoredBox(
        color: c.surface2,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.textMuted),
            ),
          ),
        ),
      );
    }
    if (!_ready) {
      return ColoredBox(
        color: Colors.white,
        child: Center(child: CircularProgressIndicator(color: c.accent, strokeWidth: 2)),
      );
    }
    final resolution = MediaQuery.devicePixelRatioOf(context) * widget.scale;
    // The plugin only reads the resolution when the view is created.
    return KeyedSubtree(
      key: ValueKey(resolution),
      child: Webview(_ctrl, scaleFactor: resolution),
    );
  }
}

/// Lines the debug web loader writes before the app starts.
final _loaderLine = RegExp(
  r'^(DDC is about to load|Injecting <script>|Starting application from main method)',
);

/// Sends what the page writes to its console (`console.log` / `warn` /
/// `error`, uncaught errors) to the editor through WebView2's postMessage.
const consoleBridgeJs = r"""
(function () {
  if (window.__flutteryxConsole) return;
  window.__flutteryxConsole = true;
  function send(k, args) {
    try {
      var text = Array.prototype.map.call(args, function (x) {
        if (typeof x === 'string') return x;
        try { return JSON.stringify(x); } catch (e) { return String(x); }
      }).join(' ');
      window.chrome.webview.postMessage({ k: k, m: text });
    } catch (e) {}
  }
  ['log', 'info', 'warn', 'error', 'debug'].forEach(function (k) {
    var original = console[k];
    console[k] = function () {
      send(k, arguments);
      return original.apply(console, arguments);
    };
  });
  window.addEventListener('error', function (e) { send('error', [e.message]); });
  window.addEventListener('unhandledrejection', function (e) {
    send('error', [String(e.reason)]);
  });
})();
""";

/// A frame of any size: the app at real pixels, resized by dragging its
/// right edge, bottom edge or corner (like resizing a window).
class _FreeFrame extends StatelessWidget {
  const _FreeFrame({required this.size, required this.onResize, required this.child});
  final Size size;
  final ValueChanged<Size> onResize;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        // Never larger than the space there is.
        final maxW = (box.maxWidth - 64).clamp(240.0, 4000.0);
        final maxH = (box.maxHeight - 64).clamp(240.0, 4000.0);
        final w = size.width.clamp(240.0, maxW);
        final h = size.height.clamp(240.0, maxH);
        void drag(Offset d, {bool x = false, bool y = false}) => onResize(
          Size(
            x ? (w + d.dx * 2).clamp(240.0, maxW) : w,
            y ? (h + d.dy * 2).clamp(240.0, maxH) : h,
          ),
        );
        Widget handle({
          required MouseCursor cursor,
          required GestureDragUpdateCallback onDrag,
          required double width,
          required double height,
          bool corner = false,
        }) => MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: onDrag,
            child: SizedBox(
              width: width,
              height: height,
              child: Center(
                child: Container(
                  width: corner ? 12 : (width > height ? 36 : 4),
                  height: corner ? 12 : (width > height ? 4 : 36),
                  decoration: BoxDecoration(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(corner ? 3 : 2),
                  ),
                ),
              ),
            ),
          ),
        );
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${w.round()} × ${h.round()}', style: monoStyle(size: 11, color: c.textMuted)),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: w,
                        height: h,
                        decoration: BoxDecoration(border: Border.all(color: c.borderStrong)),
                        child: child,
                      ),
                      handle(
                        cursor: SystemMouseCursors.resizeUpDown,
                        onDrag: (d) => drag(d.delta, y: true),
                        width: w,
                        height: 14,
                      ),
                    ],
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      handle(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        onDrag: (d) => drag(d.delta, x: true),
                        width: 14,
                        height: h,
                      ),
                      handle(
                        cursor: SystemMouseCursors.resizeUpLeftDownRight,
                        onDrag: (d) => drag(d.delta, x: true, y: true),
                        width: 14,
                        height: 14,
                        corner: true,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
