import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/debug/vm_debugger.dart';
import '../code/lsp_controller.dart' show codeRevealRequest;
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';
import 'action_breakpoints.dart';
import 'debug_controller.dart';

/// Pieces of the debugger shown in the Depurar tab: the stepping buttons of
/// its toolbar, the code where the app stopped, the call stack and variables,
/// and the project's breakpoints.

/// Why the app is paused, in words.
String pauseReason(DebugPause pause) =>
    pause.exception ??
    switch (pause.reason) {
      'PauseBreakpoint' => tr('Parado num ponto de parada'),
      'PauseException' => tr('Parado numa exceção'),
      _ => tr('Pausado'),
    };

/// Continuar / Pausar, Passar por cima, Entrar, Sair da função and DevTools
/// (only while the debugger is connected).
class DebugControls extends ConsumerWidget {
  const DebugControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debug = ref.watch(debugProvider);
    final devTools = ref.watch(runProvider.select((r) => r.devToolsUrl));
    return ListenableBuilder(
      listenable: debug,
      builder: (context, _) {
        if (!debug.connected) return const SizedBox.shrink();
        final c = LoomColors.of(context);
        final paused = debug.pause != null;
        Widget icon(IconData i, String tip, VoidCallback? on, {Color? color, Key? key}) =>
            IconButton(
              key: key,
              tooltip: tip,
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              onPressed: on,
              icon: Icon(i, color: on == null ? null : color),
            );
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (paused)
              icon(
                TablerIcons.player_play,
                tr('Continuar'),
                debug.resume,
                color: Loom.success,
                key: const ValueKey('debug-resume'),
              )
            else
              icon(
                TablerIcons.player_pause,
                tr('Pausar'),
                debug.pauseApp,
                key: const ValueKey('debug-pause'),
              ),
            icon(
              TablerIcons.arrow_forward_up,
              tr('Passar por cima'),
              paused ? debug.stepOver : null,
            ),
            icon(TablerIcons.corner_down_right, tr('Entrar'), paused ? debug.stepInto : null),
            icon(TablerIcons.corner_down_left, tr('Sair da função'), paused ? debug.stepOut : null),
            PopupMenuButton<String>(
              popUpAnimationStyle: LoomMotion.popupStyle,
              enabled: devTools != null,
              tooltip: tr('DevTools: Widget Inspector, desempenho e memória'),
              onSelected: debug.openDevTools,
              itemBuilder: (_) => [
                PopupMenuItem(value: 'inspector', child: Text(tr('Widget Inspector'))),
                PopupMenuItem(value: 'performance', child: Text(tr('Desempenho'))),
                PopupMenuItem(value: 'cpu-profiler', child: Text(tr('CPU'))),
                PopupMenuItem(value: 'memory', child: Text(tr('Memória'))),
                PopupMenuItem(value: 'network', child: Text(tr('Rede'))),
                PopupMenuItem(value: 'logging', child: Text(tr('Logs'))),
                PopupMenuItem(value: '', child: Text(tr('Abrir o DevTools'))),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  TablerIcons.chart_line,
                  size: 17,
                  color: devTools != null ? c.textSecondary : c.textDim,
                ),
              ),
            ),
            Container(
              width: 1,
              height: 18,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              color: c.border,
            ),
          ],
        );
      },
    );
  }
}

/// The lines around where the app stopped (the frame shown), the current one
/// marked; "Abrir no editor" opens the file there.
class PausedCode extends StatelessWidget {
  const PausedCode({
    super.key,
    required this.frame,
    required this.reason,
    this.lines = 3,
    this.breakpoints = const {},
  });
  final DebugFrame frame;
  final String reason;

  /// Lines of the file with a breakpoint (a red dot beside them).
  final Set<int> breakpoints;

  /// Lines shown before and after the current one.
  final int lines;

  static final _cache = <String, (DateTime, List<String>)>{};

  static List<String> _read(String path) {
    try {
      final f = File(path);
      final at = f.lastModifiedSync();
      final hit = _cache[path];
      if (hit != null && hit.$1 == at) return hit.$2;
      final text = f.readAsLinesSync();
      _cache[path] = (at, text);
      return text;
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final path = frame.path;
    final all = path == null ? const <String>[] : _read(path);
    final first = (frame.line - lines).clamp(1, all.isEmpty ? 1 : all.length);
    final last = (frame.line + lines).clamp(1, all.isEmpty ? 1 : all.length);
    return Container(
      key: const ValueKey('paused-code'),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(
              children: [
                const StatusDot(color: Loom.warning, size: 7),
                const SizedBox(width: 8),
                Text(reason, style: const TextStyle(fontSize: 12, color: Loom.warning)),
                if (path != null) ...[
                  Text('  ·  ', style: TextStyle(fontSize: 12, color: c.textDim)),
                  Text(
                    '${p.basename(path)}:${frame.line}',
                    style: monoStyle(size: 11.5, color: c.textSecondary),
                  ),
                ],
                const Spacer(),
                if (path != null)
                  Consumer(
                    builder: (context, ref, _) => TextButton(
                      onPressed: () => ref.read(debugProvider).revealFrame(),
                      child: Text(tr('Abrir no editor')),
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: c.border),
          if (all.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                path == null ? frame.name : tr('Não consegui ler o arquivo.'),
                style: monoStyle(size: 12, color: c.textMuted),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var n = first; n <= last; n++)
                    Container(
                      color: n == frame.line ? Loom.warning.withValues(alpha: 0.12) : null,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 14,
                            child: n == frame.line
                                ? const Icon(TablerIcons.caret_right, size: 14, color: Loom.warning)
                                : breakpoints.contains(n)
                                ? const Center(child: StatusDot(color: Loom.error, size: 7))
                                : null,
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              '$n',
                              textAlign: TextAlign.right,
                              style: monoStyle(size: 11.5, color: c.textDim),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              all[n - 1],
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              softWrap: false,
                              style: monoStyle(
                                size: 11.5,
                                color: n == frame.line ? c.textStrong : c.textSecondary,
                              ),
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
    );
  }
}

/// "Variáveis" of the Depurar tab: the call stack and the variables of the
/// frame shown, while the app is paused.
class DebugVariablesView extends ConsumerWidget {
  const DebugVariablesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debug = ref.watch(debugProvider);
    return ListenableBuilder(
      listenable: debug,
      builder: (context, _) {
        final c = LoomColors.of(context);
        final pause = debug.pause;
        if (pause == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                debug.connected
                    ? tr('App rodando. Ele para nos pontos de parada (ou em Pausar).')
                    : tr(
                        'Rode o app e ele para nos pontos de parada: aqui aparecem as variáveis '
                        'e a pilha de chamadas.',
                      ),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
            ),
          );
        }
        final frame = debug.currentFrame;
        return ListView(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: SectionLabel(tr('Variáveis')),
            ),
            if (frame == null || frame.vars.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  tr('Sem variáveis aqui.'),
                  style: TextStyle(fontSize: 12, color: c.textMuted),
                ),
              )
            else
              for (final v in frame.vars)
                VarTile(key: ValueKey('${frame.index}-${v.name}'), v: v, depth: 0),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
              child: SectionLabel(tr('Pilha de chamadas')),
            ),
            for (final f in pause.frames)
              InkWell(
                onTap: () => debug.selectFrame(f.index),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  decoration: BoxDecoration(
                    color: identical(f, frame) ? c.selected : null,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          f.name,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(size: 11.5, color: f.path == null ? c.textDim : c.text),
                        ),
                      ),
                      if (f.path != null)
                        Text(
                          '${p.basename(f.path!)}:${f.line}',
                          style: monoStyle(size: 11, color: c.textMuted),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// "Pontos" of the Depurar tab: every breakpoint of the project; a click
/// opens its line, the cross removes it.
class BreakpointsView extends ConsumerWidget {
  const BreakpointsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debug = ref.watch(debugProvider);
    final root = ref.watch(editorProvider.select((s) => s.root));
    return ListenableBuilder(
      listenable: debug,
      builder: (context, _) {
        final c = LoomColors.of(context);
        final points = [
          for (final e in debug.breakpoints.entries)
            for (final l in e.value.toList()..sort()) (e.key, l),
        ]..sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
        final add = TextButton(
          onPressed: () => showAddBreakpointDialog(context, ref),
          child: Text('+ ${tr('Adicionar ponto de parada')}'),
        );
        if (points.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr(
                      'Nenhum ponto de parada. Escolha uma ação para o app pausar nela e '
                      'mostrar as variáveis.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: c.textMuted),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => showAddBreakpointDialog(context, ref),
                    child: Text(tr('Adicionar ponto de parada')),
                  ),
                ],
              ),
            ),
          );
        }
        String rel(String path) =>
            root == null ? p.basename(path) : p.relative(path, from: root).replaceAll(r'\', '/');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                    child: SectionLabel(tr('Pontos de parada')),
                  ),
                  for (final (path, line) in points)
                    InkWell(
                      key: ValueKey('bp-${rel(path)}:$line'),
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        ref.read(editorProvider.notifier).openCodeFile(path);
                        codeRevealRequest.value = (path: path, line: line, column: 1);
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 2, 0, 2),
                        child: Row(
                          children: [
                            const StatusDot(color: Loom.error, size: 8),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(text: '${rel(path)}:'),
                                    TextSpan(
                                      text: '$line',
                                      style: TextStyle(color: c.accent),
                                    ),
                                  ],
                                ),
                                overflow: TextOverflow.ellipsis,
                                style: monoStyle(size: 12, color: c.text),
                              ),
                            ),
                            IconButton(
                              tooltip: tr('Remover'),
                              iconSize: 15,
                              visualDensity: VisualDensity.compact,
                              onPressed: () => debug.toggleBreakpoint(path, line),
                              icon: Icon(TablerIcons.x, color: c.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Row(
                children: [
                  add,
                  const Spacer(),
                  TextButton(onPressed: debug.clearBreakpoints, child: Text(tr('Remover todos'))),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One variable; a click shows its fields or items.
class VarTile extends ConsumerStatefulWidget {
  const VarTile({super.key, required this.v, required this.depth});
  final DebugVar v;
  final int depth;

  @override
  ConsumerState<VarTile> createState() => _VarTileState();
}

class _VarTileState extends ConsumerState<VarTile> {
  List<DebugVar>? _children;
  bool _open = false;

  Future<void> _toggle() async {
    if (!widget.v.expandable) return;
    setState(() => _open = !_open);
    if (_open && _children == null) {
      final list = await ref.read(debugProvider).children(widget.v.objectId!);
      if (mounted) setState(() => _children = list);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final v = widget.v;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: _toggle,
          child: Padding(
            padding: EdgeInsets.fromLTRB(4 + widget.depth * 14.0, 3, 8, 3),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  child: v.expandable
                      ? Icon(
                          _open ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                          size: 14,
                          color: c.textMuted,
                        )
                      : null,
                ),
                Text(v.name, style: monoStyle(size: 12, color: c.textSecondary)),
                Text(' = ', style: monoStyle(size: 12, color: c.textDim)),
                Expanded(
                  child: SelectableText(
                    v.value,
                    maxLines: 1,
                    style: monoStyle(size: 12, color: c.accent),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_open && _children == null)
          const Padding(
            padding: EdgeInsets.all(4),
            child: Center(
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.5),
              ),
            ),
          ),
        if (_open)
          for (final ch in _children ?? const <DebugVar>[])
            VarTile(key: ValueKey('${v.objectId}-${ch.name}'), v: ch, depth: widget.depth + 1),
      ],
    );
  }
}
