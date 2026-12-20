import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/debug/breakpoint_lines.dart';
import '../../core/edits/action_flow.dart';
import '../../core/edits/actions_codec.dart';
import '../../core/model/loom_node.dart';
import '../editor/editor_controller.dart';
import 'debug_controller.dart';

/// Breakpoints put on actions, without reading code: the dot of each action
/// in the properties panel and the list of "+ Adicionar ponto de parada".

const _gestures = [ActionTrigger.tap, ActionTrigger.doubleTap, ActionTrigger.longPress];

/// Where a [BreakpointTarget] comes from: the tabs of "Onde o app deve parar?".
enum BreakpointKind { load, tap, custom }

/// An action the app can stop at.
class BreakpointTarget {
  const BreakpointTarget({
    required this.kind,
    required this.label,
    required this.detail,
    required this.path,
    required this.lines,
    this.widget,
    this.monoDetail = false,
  });

  final BreakpointKind kind;

  /// "Ao clicar", "Ao carregar a página" or the custom action's name.
  final String label;

  /// The widget the action belongs to (shown in mono after [label]).
  final String? widget;

  /// What the action does first, or the custom action's file.
  final String detail;
  final bool monoDetail;
  final String path;
  final ActionLines lines;
}

/// Lines of a widget's gesture action ([t] of [owner]), null without one.
ActionLines? gestureActionLines(String source, LoomNode owner, ActionTrigger t) {
  final prop = owner.props[eventFor(owner, t) ?? argForTrigger(t)];
  if (prop == null) return null;
  return actionLines(source, prop.valueSpan.offset, prop.valueSpan.end);
}

/// Lines of "Ao carregar" of the open page or component, null without one.
ActionLines? pageLoadLines(EditorController ctrl, String source) {
  final call = ctrl.pageLoad?.call;
  return call == null ? null : actionLines(source, call.offset, call.end);
}

/// What a flow does first, in one line (a block's label may hold the code of
/// a condition, with line breaks).
String _firstStep(ActionFlow flow) =>
    flow.nodes.isEmpty ? '' : flowLabel(flow.nodes.first).replaceAll(RegExp(r'\s+'), ' ').trim();

/// The actions of the open page or component and the project's custom
/// actions.
List<BreakpointTarget> breakpointTargets(WidgetRef ref) {
  final s = ref.read(editorProvider);
  final ctrl = ref.read(editorProvider.notifier);
  final out = <BreakpointTarget>[];
  final cur = s.current;
  final src = cur == null ? null : s.buffers[cur.file];
  if (cur != null && src != null) {
    if (pageLoadLines(ctrl, src) case final lines?) {
      out.add(
        BreakpointTarget(
          kind: BreakpointKind.load,
          label: cur.isPage ? tr('Ao carregar a página') : tr('Ao carregar o componente'),
          widget: cur.name,
          detail: _firstStep(parseFlow(ctrl.pageLoad?.callback)),
          path: cur.file,
          lines: lines,
        ),
      );
    }
    for (final n in cur.root?.descendants ?? const Iterable<LoomNode>.empty()) {
      final owner = gestureOwner(n);
      if (owner == null || (owner != n && n.parent != owner)) continue;
      if (owner == n && isGestureWrapper(n)) continue;
      for (final t in _gestures) {
        if (!actionsOf(owner).containsKey(t)) continue;
        if (gestureActionLines(src, owner, t) case final lines?) {
          // The widget and what its action does first, as in the Ações panel.
          out.add(
            BreakpointTarget(
              kind: BreakpointKind.tap,
              label: t.label,
              widget: n.type,
              detail: _firstStep(parseFlow(actionsOf(owner)[t])),
              path: cur.file,
              lines: lines,
            ),
          );
        }
      }
    }
  }
  final root = s.root;
  for (final f in s.codeFiles['Custom actions'] ?? const <String>[]) {
    final code = s.buffers[f];
    if (code == null) continue;
    for (final e in functionLines(code).entries) {
      out.add(
        BreakpointTarget(
          kind: BreakpointKind.custom,
          label: e.key,
          detail: root == null ? p.basename(f) : p.relative(f, from: root).replaceAll(r'\', '/'),
          monoDetail: true,
          path: f,
          lines: e.value,
        ),
      );
    }
  }
  return out;
}

/// The dot of an action: red when the app stops there; a click puts or
/// takes the breakpoint.
class BreakpointDot extends ConsumerWidget {
  const BreakpointDot({super.key, required this.path, required this.lines});
  final String path;
  final ActionLines lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debug = ref.watch(debugProvider);
    return ListenableBuilder(
      listenable: debug,
      builder: (context, _) {
        final c = LoomColors.of(context);
        final on = debug.hasBreakpointIn(path, lines);
        return Tooltip(
          message: on
              ? tr('Tirar o ponto de parada')
              : tr('Parar aqui ao depurar: o app pausa quando esta ação rodar'),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => debug.toggleActionBreakpoint(path, lines),
            child: SizedBox(
              width: 22,
              height: 22,
              child: Center(
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? Loom.error : null,
                    border: on ? null : Border.all(color: c.textDim, width: 1.2),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "+ Adicionar ponto de parada": the actions of the open page or component
/// and the custom actions, in tabs, each with its dot. Built like "Importar
/// de outro projeto" (AGENTS.md rule 21).
Future<void> showAddBreakpointDialog(BuildContext context, WidgetRef ref) {
  final targets = breakpointTargets(ref);
  return showDialog<void>(
    context: context,
    builder: (_) => _AddBreakpointDialog(targets: targets),
  );
}

/// The tabs of the dialog: the three [BreakpointKind]s and the marked ones.
enum _Tab { load, tap, custom, marked }

class _AddBreakpointDialog extends ConsumerStatefulWidget {
  const _AddBreakpointDialog({required this.targets});
  final List<BreakpointTarget> targets;

  @override
  ConsumerState<_AddBreakpointDialog> createState() => _AddBreakpointDialogState();
}

class _AddBreakpointDialogState extends ConsumerState<_AddBreakpointDialog> {
  final _search = TextEditingController();
  late _Tab _tab = _firstTab();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _marked(BreakpointTarget t) => ref.read(debugProvider).hasBreakpointIn(t.path, t.lines);

  List<BreakpointTarget> _of(_Tab tab) => [
    for (final t in widget.targets)
      if (tab == _Tab.marked ? _marked(t) : t.kind.index == tab.index) t,
  ];

  /// Opens on the marked ones when there are any, else on the first tab with
  /// actions (the page's taps first: most pages have no load action).
  _Tab _firstTab() {
    if (_of(_Tab.marked).isNotEmpty) return _Tab.marked;
    for (final t in [_Tab.tap, _Tab.load, _Tab.custom]) {
      if (_of(t).isNotEmpty) return t;
    }
    return _Tab.tap;
  }

  String _label(_Tab t) => switch (t) {
    _Tab.load => tr('Ao carregar'),
    _Tab.tap => tr('Toques e cliques'),
    _Tab.custom => 'Custom actions',
    _Tab.marked => tr('Marcados'),
  };

  String _emptyText(bool searching) {
    if (searching) return tr('Nada com esse nome.');
    return switch (_tab) {
      _Tab.load => tr('Esta página não tem "Ao carregar". Crie no painel de propriedades.'),
      _Tab.tap => tr(
        'Nenhum widget desta página tem ação. Adicione uma no painel de propriedades (Ações) '
        'ou abra outra página.',
      ),
      _Tab.custom => tr('O projeto não tem custom actions.'),
      _Tab.marked => tr('Nenhuma ação marcada. Clique na bolinha de uma ação nas outras abas.'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final debug = ref.watch(debugProvider);
    final size = MediaQuery.sizeOf(context);
    return ListenableBuilder(
      listenable: debug,
      builder: (context, _) {
        final q = _search.text.trim().toLowerCase();
        final items = [
          for (final t in _of(_tab))
            if (q.isEmpty || '${t.label} ${t.widget ?? ''} ${t.detail}'.toLowerCase().contains(q))
              t,
        ];
        final marked = _of(_Tab.marked);
        return Dialog(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 640,
              maxHeight: (size.height - 80).clamp(360, 560),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr('Onde o app deve parar?'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    tr('Marque uma ação. Quando ela rodar, o app pausa e mostra as variáveis.'),
                    style: TextStyle(fontSize: 12, color: c.textMuted),
                  ),
                  const SizedBox(height: 12),
                  Segmented<_Tab>(
                    expand: true,
                    value: _tab,
                    onChanged: (t) => setState(() => _tab = t),
                    items: [
                      for (final t in _Tab.values)
                        Segment(t, Text('${_label(t)} ${_of(t).length}')),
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
                      tabKey: _tab,
                      child: items.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 24),
                                child: Text(
                                  _emptyText(q.isNotEmpty),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12, color: c.textMuted),
                                ),
                              ),
                            )
                          : ListView(
                              children: [
                                for (final t in items)
                                  ListTile(
                                    dense: true,
                                    leading: BreakpointDot(path: t.path, lines: t.lines),
                                    minLeadingWidth: 10,
                                    title: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(text: t.label),
                                          if (t.widget != null)
                                            TextSpan(
                                              text: '  ${t.widget}',
                                              style: monoStyle(size: 11.5, color: c.textMuted),
                                            ),
                                        ],
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    subtitle: t.detail.isEmpty
                                        ? null
                                        : Text(
                                            t.detail,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.monoDetail
                                                ? monoStyle(size: 11, color: c.textMuted)
                                                : TextStyle(fontSize: 11.5, color: c.textMuted),
                                          ),
                                    onTap: () => debug.toggleActionBreakpoint(t.path, t.lines),
                                  ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(
                            'Outra linha? No editor de código, clique ao lado do número dela ou F9.',
                          ),
                          style: TextStyle(fontSize: 11, color: c.textMuted),
                        ),
                      ),
                      if (marked.isNotEmpty) ...[
                        TextButton(
                          onPressed: () {
                            for (final t in marked) {
                              debug.toggleActionBreakpoint(t.path, t.lines);
                            }
                          },
                          child: Text(tr('Tirar todos')),
                        ),
                        const SizedBox(width: 8),
                      ],
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(tr('Pronto')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
