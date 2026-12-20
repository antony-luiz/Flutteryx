import '../../core/check/accessibility.dart';
import '../../core/schema/widget_schema.dart' show specFor;

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/strings.dart';
import '../../app/analyzer_pt.dart';
import '../../app/theme.dart';
import '../../core/flutter_cli/flutter_process.dart';
import '../../core/model/loom_node.dart';
import '../actions/actions_panel.dart' show openFlowAt;
import '../code/lsp_controller.dart' show revealProjectFile;
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';
import 'anchored_balloon.dart';
import 'terminal_balloon.dart';
import 'console_model.dart';
import 'problem_groups.dart';

import '../../app/i18n.dart';

/// Opens [file]:[line] where it can be fixed without code: the page or
/// component in the canvas, with the widget that has the problem selected
/// and shown in the tree; inside an action, its Action Flow Editor on that
/// block. A FlutterFlow model file opens its page. Only files that aren't a
/// page, component or model open in the "Código" tab.
void revealLocation(
  WidgetRef ref,
  String file,
  int line, {
  int column = 1,
  BuildContext? flowContext,
}) {
  final s = ref.read(editorProvider);
  final root = s.root;
  if (root == null) return;
  final abs = p.isAbsolute(file) ? p.normalize(file) : p.normalize(p.join(root, file));
  final match = s.parsed.keys.where(
    (k) =>
        p.equals(k, abs) ||
        k.toLowerCase().endsWith(file.replaceAll('/', p.separator).toLowerCase()),
  );
  if (match.isEmpty) {
    // Not Dart (pubspec.yaml, the manifest…): the file itself, at the line.
    if (File(abs).existsSync()) revealProjectFile(ref, abs, line, column);
    return;
  }
  final path = match.first;
  final src = s.buffers[path] ?? '';
  var offset = 0;
  for (var i = 1; i < line && offset >= 0; i++) {
    offset = src.indexOf('\n', offset) + 1;
    if (offset == 0) break;
  }
  final f = s.parsed[path]!;
  final ctrl = ref.read(editorProvider.notifier);
  // The exact place (the column), so the deepest widget there is found.
  final at = (offset + column - 1).clamp(0, src.length);
  final owner = classAtOffset(f.classes, src, at);
  final views = [...s.pages, ...s.components];
  final home = owner != null && views.contains(owner) ? owner : null;
  if (home == null) {
    // FlutterFlow keeps a page's state and fields in `<page>_model.dart`.
    final page = views.where((c) => p.equals(ctrl.modelPathOf(c.file), path)).firstOrNull;
    if (page == null) {
      // In Código do projeto when listed there, otherwise in Arquivos.
      revealProjectFile(ref, path, line, column);
      return;
    }
    ctrl.setView(EditorView.build);
    ctrl.openClass(page.name);
    ctrl.select(page.name);
    ctrl.revealInTree.value++;
    ctrl.notify(
      trf('O problema está no model de {0} (linha {1}), não em um widget.', [
        page.displayName,
        line,
      ]),
    );
    return;
  }
  ctrl.setView(EditorView.build);
  ctrl.openClass(home.name);
  String? best;
  for (final n in home.root?.descendants ?? const Iterable<LoomNode>.empty()) {
    if (n.span.contains(at)) best = n.id;
  }
  ctrl.select(best ?? home.name);
  ctrl.revealInTree.value++;
  // Inside an action (a tap, "Ao carregar"…): its Action Flow Editor, on
  // the block with the problem.
  if (flowContext != null && flowContext.mounted) {
    final end = src.indexOf('\n', offset);
    final text = src.substring(offset, end < 0 ? src.length : end);
    if (openFlowAt(flowContext, ref, at, text)) return;
  }
  if (best == null) {
    ctrl.notify(
      trf('O problema está em {0} (linha {1}), fora dos widgets da tela.', [
        home.displayName,
        line,
      ]),
    );
  }
}

/// The widget class whose code holds [offset]: its own class or its State
/// (where FlutterFlow and stateful widgets keep build() and the actions).
WidgetClassInfo? classAtOffset(List<WidgetClassInfo> classes, String src, int offset) {
  for (final c in classes) {
    if (c.span.contains(offset)) return c;
  }
  final unit = parseString(content: src, throwIfDiagnostics: false).unit;
  for (final d in unit.declarations) {
    if (d is! ClassDeclaration || offset < d.offset || offset >= d.end) continue;
    final ext = d.extendsClause?.superclass;
    final args = ext?.typeArguments?.arguments;
    if (ext?.name.lexeme != 'State' || args == null || args.length != 1) return null;
    final widget = args.single.toSource();
    return classes.where((c) => c.name == widget).firstOrNull;
  }
  return null;
}

/// Problems split as FlutterFlow does: errors block the app, warnings don't.
/// Warnings of generated code are left out unless the user asks for them
/// ([hidden] counts them).
({List<Problem> errors, List<Problem> warnings, int hidden}) splitProblems(WidgetRef ref) {
  final console = ref.read(consoleProvider);
  final ctrl = ref.read(editorProvider.notifier);
  final all = [...ctrl.syntaxProblems, ...console.analyzerProblems];
  final ff = ctrl.isFlutterFlowProject;
  final root = ref.read(editorProvider).root;
  // Lint hints (`info`) are not shown: they never stop the app.
  final warnings = all.where((x) => x.severity == 'warning').toList();
  final generated = warnings
      .where((w) => isGeneratedWarning(w, flutterFlow: ff, root: root))
      .toSet();
  return (
    errors: all.where((x) => x.severity == 'error').toList(),
    warnings: console.showGeneratedWarnings
        ? warnings
        : warnings.where((w) => !generated.contains(w)).toList(),
    hidden: generated.length,
  );
}

/// Top-bar button: issue counters (like FlutterFlow's bug badge) plus a
/// small "output" button for run/build logs. Both open [IssuesPopover].
class IssuesButtons extends ConsumerWidget {
  const IssuesButtons({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final console = ref.watch(consoleProvider);
    final run = ref.watch(runProvider);
    ref.watch(editorProvider.select((s) => s.revision));
    final analyzing = ref.read(editorProvider.notifier).analyzing;
    return ListenableBuilder(
      listenable: Listenable.merge([console, analyzing]),
      builder: (context, _) {
        final pr = splitProblems(ref);
        final hasErrors = pr.errors.isNotEmpty;
        final color = hasErrors
            ? Loom.error
            : pr.warnings.isNotEmpty
            ? Loom.warning
            : Loom.success;
        final count = pr.errors.length + pr.warnings.length;
        final lastError = console.lines.isNotEmpty && console.lines.last.level == LogLevel.error;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // "Build windows…": a click shows its output.
            if (run.busy != null) ...[
              InkWell(
                key: const ValueKey('busy-output'),
                borderRadius: BorderRadius.circular(6),
                onTap: () => ref.read(terminalBalloonProvider).show(TerminalTab.output),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 6),
                      Text(run.busy!, style: const TextStyle(fontSize: 11.5)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
            Tooltip(
              key: issuesButtonKey,
              message: analyzing.value ? tr('Verificando o projeto (dart analyze)…') : S.problems,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showIssues(context, tab: hasErrors ? 0 : 1),
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: LoomColors.of(context).borderStrong),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // While checking, the last result stays (nothing in
                      // front); with no result yet, a neutral icon, not "all
                      // fine". "Verificando…" is inside the balloon.
                      Icon(
                        count > 0
                            ? TablerIcons.bug
                            : analyzing.value
                            ? TablerIcons.bug
                            : TablerIcons.circle_check,
                        key: const ValueKey('issues-icon'),
                        size: 15,
                        color: count == 0 && analyzing.value
                            ? LoomColors.of(context).textMuted
                            : color,
                      ),
                      if (count > 0) ...[
                        const SizedBox(width: 5),
                        Text(
                          '$count',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              key: terminalButtonKey,
              message: tr('Terminal e saída'),
              child: IconButton(
                key: const ValueKey('terminal-button'),
                onPressed: () => ref.read(terminalBalloonProvider).toggle(TerminalTab.output),
                icon: Badge(
                  isLabelVisible: lastError,
                  backgroundColor: Loom.error,
                  smallSize: 7,
                  child: const Icon(TablerIcons.terminal_2, size: 17),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Where the problems icon is (its balloon points to it).
final issuesButtonKey = GlobalKey(debugLabel: 'issues-button');

/// Size of the problems balloon while the app runs.
final _issuesSize = BalloonSize(560, 460);

/// Opens the problems balloon under its icon, like the terminal's:
/// resizable from the corner, closed by a click outside.
Future<void> showIssues(BuildContext context, {int tab = 0}) => showAnchoredBalloon(
  context,
  anchor: issuesButtonKey,
  size: _issuesSize,
  resizeKey: const ValueKey('issues-resize'),
  child: IssuesPopover(initialTab: tab),
);

/// "Problemas" panel: Erros · Avisos · Saída.
class IssuesPopover extends ConsumerStatefulWidget {
  const IssuesPopover({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  ConsumerState<IssuesPopover> createState() => _IssuesPopoverState();
}

class _IssuesPopoverState extends ConsumerState<IssuesPopover> {
  late int _tab = widget.initialTab;
  final _scroll = ScrollController();
  bool _copied = false;

  /// The open tab as text (`lib/x.dart:12:5: message`), to paste into an AI
  /// chat or an issue.
  Future<void> _copy(
    ({List<Problem> errors, List<Problem> warnings, int hidden}) pr,
    ConsoleModel console,
  ) async {
    final root = ref.read(editorProvider).root;
    String rel(String f) =>
        root != null && p.isWithin(root, f) ? p.relative(f, from: root).replaceAll(r'\', '/') : f;
    String list(String title, List<Problem> items) => [
      '$title (${items.length})',
      for (final x in items) '${rel(x.file)}:${x.line}:${x.column}: ${trAnalyzer(x.message)}',
    ].join('\n');
    final text = switch (_tab) {
      0 => list(tr('Erros'), pr.errors),
      1 => list(tr('Avisos'), pr.warnings),
      _ => [
        for (final a in ref.read(editorProvider.notifier).accessibilityOfCurrent)
          '${a.node.type}: ${a.message}',
      ].join('\n'),
    };
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final console = ref.watch(consoleProvider);
    final ctrl = ref.read(editorProvider.notifier);
    // The balloon around it gives the frame and the size.
    return Material(
      color: c.surface,
      child: SizedBox.expand(
        child: ListenableBuilder(
          listenable: console,
          builder: (context, _) {
            final pr = splitProblems(ref);
            // Hints for the open page (texts, touch areas, contrast, widths).
            final access = ctrl.accessibilityOfCurrent;
            final total = pr.errors.length + pr.warnings.length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(
                    children: [
                      const Icon(TablerIcons.bug, size: 18),
                      const SizedBox(width: 8),
                      Text(S.problems, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 6),
                      // Takes the free space so the buttons sit at the right edge.
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                trf('({0} no total)', [total]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: c.textMuted),
                              ),
                            ),
                            const SizedBox(width: 10),
                            // Checking now (the badge outside shows nothing).
                            ValueListenableBuilder(
                              valueListenable: ctrl.analyzing,
                              builder: (context, busy, _) => busy
                                  ? Row(
                                      key: const ValueKey('issues-checking'),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 1.6,
                                            color: c.accent,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          tr('Verificando…'),
                                          style: TextStyle(fontSize: 12, color: c.textMuted),
                                        ),
                                      ],
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      ),
                      // Same buttons as the terminal balloon header.
                      IconButton(
                        key: const ValueKey('issues-full-check'),
                        tooltip: tr('Verificar tudo de novo (dart analyze)'),
                        iconSize: 17,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(TablerIcons.refresh),
                        onPressed: () => ctrl.analyzeProject(full: true),
                      ),
                      IconButton(
                        tooltip: _copied ? tr('Copiado') : tr('Copiar tudo'),
                        iconSize: 17,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _copy(pr, console),
                        icon: Icon(_copied ? TablerIcons.check : TablerIcons.copy),
                      ),
                      IconButton(
                        tooltip: tr('Fechar'),
                        iconSize: 17,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(TablerIcons.x),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      children: [
                        _seg(c, 0, tr('Erros'), pr.errors.length, Loom.error),
                        _seg(c, 1, tr('Avisos'), pr.warnings.length, Loom.warning),
                        _seg(c, 3, tr('Acessibilidade'), access.length, c.accent),
                      ],
                    ),
                  ),
                ),
                if (console.editCausedErrors && _tab == 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: OutlinedButton.icon(
                      onPressed: () {
                        ctrl.undo();
                        console.setAnalyzerProblems(const []);
                      },
                      icon: const Icon(TablerIcons.arrow_back_up, size: 15, color: Loom.error),
                      label: Text(
                        '${S.compileErrorsAfterEdit} ${S.undo}',
                        style: const TextStyle(color: Loom.error),
                      ),
                    ),
                  ),
                Expanded(
                  child: switch (_tab) {
                    0 => _problems(
                      c,
                      pr.errors,
                      tr('Nenhum erro encontrado'),
                      tr('Seu app não tem erros que impeçam de rodar.'),
                    ),
                    1 => _warnings(c, console, pr),
                    _ => _accessibility(c, ctrl, access),
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Acessibilidade: what makes the open page harder to use; a click selects
  /// the widget.
  Widget _accessibility(LoomColors c, EditorController ctrl, List<AccessibilityIssue> items) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr(
              'Nada a apontar nesta tela: textos legíveis, áreas de toque e larguras que cabem '
              'no celular.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: c.textMuted),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, i) {
        final a = items[i];
        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            ctrl.select(a.node.id);
            Navigator.pop(context);
          },
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 8),
                  child: Icon(TablerIcons.accessible, size: 15, color: c.accent),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        specFor(a.node.type)?.displayName ?? a.node.type,
                        style: monoStyle(size: 11.5, color: c.textMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(a.message, style: const TextStyle(fontSize: 12.5, height: 1.35)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _seg(LoomColors c, int i, String label, int? count, Color color) {
    final active = _tab == i;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = i),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          height: 32,
          decoration: BoxDecoration(
            color: active ? c.surface2 : null,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // A narrow balloon shortens the label instead of overflowing.
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                    color: active ? c.text : c.textMuted,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(
                    color: count > 0 ? color : c.border,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: count > 0 ? LoomColors.of(context).bg : c.textMuted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _problems(LoomColors c, List<Problem> list, String emptyTitle, String emptyText) {
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(TablerIcons.check, size: 52, color: c.textMuted),
            const SizedBox(height: 10),
            Text(emptyTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(emptyText, style: TextStyle(color: c.textMuted)),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: list.length,
      itemBuilder: (_, i) => _problemRow(c, list[i]),
    );
  }

  Widget _problemRow(LoomColors c, Problem pr) {
    final isError = pr.severity == 'error';
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () {
        final nav = Navigator.of(context);
        nav.pop();
        revealLocation(ref, pr.file, pr.line, column: pr.column, flowContext: nav.context);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isError ? TablerIcons.alert_circle : TablerIcons.alert_triangle,
              size: 16,
              color: isError ? Loom.error : Loom.warning,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trAnalyzer(pr.message), style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 2),
                  Text(
                    '${p.basename(pr.file)}:${pr.line}',
                    style: TextStyle(fontSize: 11, color: c.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Groups already open (or closed, for small ones) in the Avisos tab.
  final _toggled = <String>{};

  /// Small groups start open; big ones (hundreds of imports…) closed.
  bool _isOpen(WarningGroup g) => _toggled.contains(g.label) != (g.items.length <= 10);

  /// Avisos: grouped by kind; generated-code ones hidden behind a toggle.
  Widget _warnings(
    LoomColors c,
    ConsoleModel console,
    ({List<Problem> errors, List<Problem> warnings, int hidden}) pr,
  ) {
    final groups = groupWarnings(pr.warnings);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pr.hidden > 0)
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              controlAffinity: ListTileControlAffinity.leading,
              value: console.showGeneratedWarnings,
              onChanged: (v) => console.setShowGeneratedWarnings(v ?? false),
              title: Text(
                trf('Mostrar também avisos de código gerado ({0})', [pr.hidden]),
                style: const TextStyle(fontSize: 12.5),
              ),
              subtitle: Text(
                tr('Padrões do código que o FlutterFlow gera; não afetam o app.'),
                style: TextStyle(fontSize: 11.5, color: c.textMuted),
              ),
            ),
          ),
        Expanded(
          child: groups.isEmpty
              ? _problems(c, const [], tr('Nenhum aviso'), tr('Tudo certo por aqui.'))
              : ListView(
                  padding: const EdgeInsets.all(8),
                  children: [
                    for (final g in groups) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => setState(
                          () => _toggled.contains(g.label)
                              ? _toggled.remove(g.label)
                              : _toggled.add(g.label),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                          child: Row(
                            children: [
                              Icon(
                                _isOpen(g) ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                                size: 18,
                                color: c.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      g.label,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (g.help.isNotEmpty)
                                      Text(
                                        g.help,
                                        style: TextStyle(fontSize: 11.5, color: c.textMuted),
                                      ),
                                  ],
                                ),
                              ),
                              Text(
                                '${g.items.length}',
                                style: monoStyle(size: 12, color: Loom.warning),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_isOpen(g))
                        for (final w in g.items) _problemRow(c, w),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
