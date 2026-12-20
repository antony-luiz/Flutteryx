import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:xterm/xterm.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/flutter_process.dart' show LogLevel, RunState;
import '../debug/debug_controller.dart';
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';
import 'console_model.dart';
import 'anchored_balloon.dart';
import 'console_panel.dart' show revealLocation;
import 'terminal_session.dart';

enum TerminalTab { output, terminal }

/// Where the terminal icon is (the balloon points to it).
final terminalButtonKey = GlobalKey(debugLabel: 'terminal-button');

/// The balloon of the terminal icon: Saída (build and run logs) and Terminal
/// (PowerShell); the debugger is in the Depurar tab ("Depurar ›" goes
/// there). It opens next to the icon, can be resized and closes when
/// clicking outside it.
class TerminalBalloonModel extends ChangeNotifier {
  bool open = false;
  TerminalTab tab = TerminalTab.output;

  /// The balloon's size (Configurações keep nothing: it lasts while the app runs).
  final size = BalloonSize(760, 440, minWidth: 420);

  void show(TerminalTab t) {
    open = true;
    tab = t;
    notifyListeners();
  }

  /// The terminal icon: opens the balloon, or closes it when it already
  /// shows [t].
  void toggle(TerminalTab t) {
    if (open && tab == t) {
      open = false;
    } else {
      open = true;
      tab = t;
    }
    notifyListeners();
  }

  void close() {
    if (!open) return;
    open = false;
    notifyListeners();
  }
}

final terminalBalloonProvider = Provider<TerminalBalloonModel>((ref) {
  final m = TerminalBalloonModel();
  ref.onDispose(m.dispose);
  return m;
});

/// Shows the balloon (a dialog that closes when clicking outside) whenever
/// the model is opened: by the icon or a build.
class TerminalBalloonHost extends ConsumerStatefulWidget {
  const TerminalBalloonHost({super.key});

  @override
  ConsumerState<TerminalBalloonHost> createState() => _TerminalBalloonHostState();
}

class _TerminalBalloonHostState extends ConsumerState<TerminalBalloonHost> {
  late final TerminalBalloonModel _m = ref.read(terminalBalloonProvider);
  BuildContext? _dialog;
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    _m.addListener(_sync);
  }

  @override
  void dispose() {
    _m.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    if (_m.open && !_showing) {
      _showing = true;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => _show())
        ..scheduleFrame();
    } else if (!_m.open && _dialog != null) {
      final d = _dialog!;
      _dialog = null;
      if (d.mounted) Navigator.of(d).pop();
    }
  }

  Future<void> _show() async {
    if (!mounted || !_m.open) {
      _showing = false;
      return;
    }
    await showAnchoredBalloon(
      context,
      anchor: terminalButtonKey,
      size: _m.size,
      resizeKey: const ValueKey('terminal-resize'),
      onOpen: (ctx) => _dialog = ctx,
      child: const TerminalBalloon(),
    );
    _dialog = null;
    _showing = false;
    _m.close();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class TerminalBalloon extends ConsumerStatefulWidget {
  const TerminalBalloon({super.key});

  @override
  ConsumerState<TerminalBalloon> createState() => _TerminalBalloonState();
}

class _TerminalBalloonState extends ConsumerState<TerminalBalloon> {
  final _scroll = ScrollController();
  final _input = TextEditingController();

  @override
  void dispose() {
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final m = ref.watch(terminalBalloonProvider);
    final run = ref.watch(runProvider);
    final console = ref.watch(consoleProvider);
    final debug = ref.watch(debugProvider);
    final term = ref.watch(terminalProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([m, console, debug, term]),
      builder: (context, _) {
        Widget tab(TerminalTab t, String label) {
          final active = m.tab == t;
          return InkWell(
            key: ValueKey('terminal-tab-${t.name}'),
            onTap: () => m.show(t),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: active ? c.accent : Colors.transparent, width: 2),
                ),
              ),
              child: Text(
                label.toUpperCase(),
                style: sectionHeaderStyle(c).copyWith(color: active ? c.textStrong : c.textMuted),
              ),
            ),
          );
        }

        final paused = debug.pause != null;
        return Container(
          color: c.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 34,
                padding: const EdgeInsets.only(left: 6, right: 4),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.border)),
                ),
                child: Row(
                  children: [
                    tab(TerminalTab.output, S.output),
                    tab(TerminalTab.terminal, tr('Terminal')),
                    const Spacer(),
                    // The debugger lives in the Depurar tab.
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: TextButton.icon(
                        key: const ValueKey('terminal-open-debug'),
                        onPressed: () {
                          m.close();
                          ref.read(editorProvider.notifier).setView(EditorView.preview);
                        },
                        icon: paused
                            ? const StatusDot(color: Loom.warning, size: 7)
                            : const Icon(TablerIcons.bug, size: 15),
                        label: Text('${tr('Depurar')} ›'),
                      ),
                    ),
                    ..._actions(c, m, run, console, debug, term),
                    _icon(TablerIcons.x, tr('Fechar'), m.close),
                  ],
                ),
              ),
              Expanded(
                child: switch (m.tab) {
                  TerminalTab.output => _output(c, console, run),
                  TerminalTab.terminal => _terminal(c, term),
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _icon(IconData icon, String tip, VoidCallback? onTap, {Key? key, Color? color}) =>
      IconButton(
        key: key,
        tooltip: tip,
        iconSize: 17,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        icon: Icon(icon, color: onTap == null ? null : color),
      );

  List<Widget> _actions(
    LoomColors c,
    TerminalBalloonModel m,
    RunUiState run,
    ConsoleModel console,
    DebugController debug,
    TerminalSession term,
  ) {
    final runner = ref.read(runProvider.notifier);
    final running = run.state == RunState.running || run.state == RunState.reloading;
    switch (m.tab) {
      case TerminalTab.output:
        return [
          if (running) ...[
            _icon(TablerIcons.bolt, tr('Hot reload (r)'), runner.hotReload, color: c.accent),
            _icon(TablerIcons.reload, tr('Hot restart (R)'), runner.hotRestart),
            _icon(TablerIcons.player_stop, tr('Parar o app'), runner.stop, color: Loom.error),
          ],
          if (run.lastBuildDir != null)
            _icon(TablerIcons.folder_open, S.openBuildFolder, runner.openBuildFolder),
          _icon(TablerIcons.copy, tr('Copiar tudo'), () {
            Clipboard.setData(ClipboardData(text: console.lines.map((l) => l.text).join('\n')));
          }),
          _icon(TablerIcons.trash_x, S.clear, console.clear),
        ];
      case TerminalTab.terminal:
        return [
          _icon(
            TablerIcons.plus,
            tr('Novo terminal'),
            term.restart,
            key: const ValueKey('term-new'),
          ),
          _icon(TablerIcons.trash, tr('Fechar o terminal'), term.running ? term.kill : null),
        ];
    }
  }

  // ------------------------------------------------------------- Saída

  Widget _output(LoomColors c, ConsoleModel console, RunUiState run) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
    Color color(LogLevel l) => switch (l) {
      LogLevel.error => Loom.error,
      LogLevel.warning => Loom.warning,
      LogLevel.success => Loom.success,
      LogLevel.command => Loom.violet,
      LogLevel.info => c.text,
    };
    final running = run.state != RunState.idle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            color: c.bg,
            child: console.lines.isEmpty
                ? Center(
                    child: Text(
                      tr('Logs de execução e build aparecem aqui.'),
                      style: TextStyle(color: c.textMuted),
                    ),
                  )
                // Selectable: drag over the lines and copy (Ctrl+C).
                : SelectionArea(
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(8),
                      itemCount: console.lines.length,
                      itemExtent: 17,
                      itemBuilder: (_, i) {
                        final l = console.lines[i];
                        final text = Text(
                          l.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: loomMono,
                            fontFamilyFallback: loomMonoFallback,
                            fontSize: 11.5,
                            color: color(l.level),
                            decoration: l.fileRef != null ? TextDecoration.underline : null,
                          ),
                        );
                        if (l.fileRef == null) return text;
                        return InkWell(
                          onTap: () => revealLocation(ref, l.fileRef!, l.line ?? 1),
                          child: text,
                        );
                      },
                    ),
                  ),
          ),
        ),
        // Keys and text for `flutter run` while the app runs.
        if (running)
          Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                Text('flutter run ›', style: monoStyle(size: 12, color: c.accent)),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('run-input'),
                    controller: _input,
                    style: monoStyle(size: 12),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: tr('r recarrega · R reinicia · q encerra · h ajuda'),
                    ),
                    onSubmitted: (t) {
                      ref.read(runProvider.notifier).sendToApp(t.isEmpty ? '\n' : t);
                      _input.clear();
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ----------------------------------------------------------- Terminal

  Widget _terminal(LoomColors c, TerminalSession term) {
    if (!term.supported) {
      return Center(
        child: Text(
          tr('O terminal precisa do Windows 10 (1809) ou mais novo.'),
          style: TextStyle(color: c.textMuted),
        ),
      );
    }
    if (!term.running) {
      WidgetsBinding.instance.addPostFrameCallback((_) => term.ensureStarted());
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            color: c.bg,
            padding: const EdgeInsets.fromLTRB(8, 4, 0, 0),
            child: TerminalView(
              term.terminal,
              key: ObjectKey(term.terminal),
              autofocus: true,
              // The keys themselves (letters, accents, arrows, Ctrl+C) go to
              // the shell; Windows' text input does not reach the terminal.
              hardwareKeyboardOnly: true,
              backgroundOpacity: 0,
              textStyle: const TerminalStyle(
                fontSize: 12.5,
                fontFamily: loomMono,
                fontFamilyFallback: loomMonoFallback,
              ),
              theme: loomTerminalTheme(c, dark: dark),
            ),
          ),
        ),
      ],
    );
  }
}

/// Terminal colors from the app's palette (DESIGN.md: greys, one accent,
/// status colors for red/green/yellow).
TerminalTheme loomTerminalTheme(LoomColors c, {required bool dark}) => TerminalTheme(
  cursor: c.accent,
  selection: c.accent.withValues(alpha: 0.3),
  foreground: c.text,
  background: c.bg,
  black: dark ? const Color(0xFF1B1D21) : const Color(0xFF3A3D43),
  red: Loom.error,
  green: Loom.success,
  yellow: Loom.warning,
  blue: dark ? const Color(0xFF9FC9F0) : const Color(0xFF2F6DB0),
  magenta: dark ? const Color(0xFFC9A3E6) : const Color(0xFF8A4FB8),
  cyan: c.accent,
  white: dark ? const Color(0xFFC9CCD1) : const Color(0xFF6B6F77),
  brightBlack: c.textDim,
  brightRed: Loom.error,
  brightGreen: Loom.success,
  brightYellow: Loom.warning,
  brightBlue: dark ? const Color(0xFFB8D8F5) : const Color(0xFF2F6DB0),
  brightMagenta: dark ? const Color(0xFFDDC2F0) : const Color(0xFF8A4FB8),
  brightCyan: c.accent,
  brightWhite: c.textStrong,
  searchHitBackground: c.accent.withValues(alpha: 0.3),
  searchHitBackgroundCurrent: c.accent.withValues(alpha: 0.6),
  searchHitForeground: c.textStrong,
);
