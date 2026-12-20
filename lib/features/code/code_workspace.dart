import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/strings.dart';
import '../../app/analyzer_pt.dart';
import '../../app/theme.dart';
import '../editor/editor_controller.dart';
import '../settings/settings_controller.dart';
import '../editor/widgets.dart';
import 'code_editor.dart';

import '../../app/i18n.dart';

/// A Dart file the editor tracks (its buffer): edits go through the
/// editor's undo and are saved with the project (Ctrl+S).
class DartFileEditor extends ConsumerStatefulWidget {
  const DartFileEditor({super.key, required this.path});
  final String path;

  @override
  ConsumerState<DartFileEditor> createState() => _DartFileEditorState();
}

class _DartFileEditorState extends ConsumerState<DartFileEditor> {
  final _editor = GlobalKey<LoomCodeEditorState>();

  /// From the analysis server; empty while it is not running.
  List<CodeProblem> _problems = const [];

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final text = ref.watch(editorProvider.select((s) => s.buffers[widget.path])) ?? '';
    final errors = ref.watch(
      editorProvider.select((s) => s.parsed[widget.path]?.syntaxErrors ?? const []),
    );
    final dirty = ref.watch(
      editorProvider.select((s) => s.buffers[widget.path] != s.disk[widget.path]),
    );
    final ctrl = ref.read(editorProvider.notifier);
    return Container(
      color: c.code,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeader(
            title: '${p.basename(widget.path)}${dirty ? '  •' : ''}',
            leading: const Icon(TablerIcons.code, size: 14),
            actions: [
              IconButton(
                tooltip: tr('Buscar no arquivo (Ctrl+F)'),
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                onPressed: () => _editor.currentState?.openFind(),
                icon: const Icon(TablerIcons.search),
              ),
              // The server's errors and warnings; without it, the
              // editor's own syntax check.
              CodeProblemsSummary(
                problems: _problems.isNotEmpty
                    ? _problems
                    : [
                        for (final e in errors)
                          (line: e.line, message: trAnalyzer(e.message), error: true),
                      ],
              ),
              // With autosave on, the file is written a second after typing.
              if (dirty && !ref.watch(settingsProvider.select((s) => s.autoSave)))
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilledButton(onPressed: ctrl.save, child: Text(S.save)),
                )
              // With autosave there is no key to remember.
              else if (!ref.watch(settingsProvider.select((s) => s.autoSave)))
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    tr('Ctrl+S salva'),
                    style: TextStyle(fontSize: 11, color: c.textMuted),
                  ),
                ),
            ],
          ),
          Expanded(
            child: LoomCodeEditor(
              key: _editor,
              text: text,
              path: widget.path,
              // Each change is committed (typing coalesces into one undo
              // step), so Ctrl+S always saves what is on screen.
              onChanged: (t) => ctrl.setFileText(widget.path, t),
              onSave: ctrl.save,
              onProblems: (x) => setState(() => _problems = x),
            ),
          ),
        ],
      ),
    );
  }
}
