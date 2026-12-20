import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:re_editor/re_editor.dart' show CodeEditor;

import '../canvas/canvas_view.dart';
import '../code/project_search_panel.dart';
import 'command_palette.dart';
import 'dialogs.dart';
import 'editor_controller.dart';
import 'run_controller.dart';

/// Focus node of the editor surface (canvas/tree); shortcuts live above it.
final editorFocusNode = FocusNode(debugLabel: 'editor');

class _Cmd extends Intent {
  const _Cmd(this.id);
  final String id;
}

/// True when a text field has focus (editing shortcuts then belong to it).
bool _textFocused() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return false;
  if (ctx.widget is EditableText) return true;
  // The code editor is not an EditableText but takes the same keys.
  if (ctx.findAncestorWidgetOfExactType<CodeEditor>() != null) return true;
  return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Commands that also make sense while typing (save, run...).
const _global = {
  'save',
  'run',
  'stop',
  'reload',
  'restart',
  'quickInsert',
  'quickFind',
  'help',
  'fit',
  'projectSearch',
  'projectReplace',
};

class _CmdAction extends Action<_Cmd> {
  _CmdAction(this.run);
  final void Function(String id) run;

  @override
  bool isEnabled(_Cmd intent) => _global.contains(intent.id) || !_textFocused();

  @override
  bool consumesKey(_Cmd intent) => isEnabled(intent);

  @override
  Object? invoke(_Cmd intent) {
    run(intent.id);
    return null;
  }
}

SingleActivator _k(LogicalKeyboardKey k, {bool ctrl = false, bool shift = false}) =>
    SingleActivator(k, control: ctrl, shift: shift);

final _bindings = <ShortcutActivator, Intent>{
  _k(LogicalKeyboardKey.keyS, ctrl: true): const _Cmd('save'),
  _k(LogicalKeyboardKey.keyZ, ctrl: true): const _Cmd('undo'),
  _k(LogicalKeyboardKey.keyY, ctrl: true): const _Cmd('redo'),
  _k(LogicalKeyboardKey.keyZ, ctrl: true, shift: true): const _Cmd('redo'),
  _k(LogicalKeyboardKey.delete): const _Cmd('delete'),
  _k(LogicalKeyboardKey.keyD, ctrl: true): const _Cmd('duplicate'),
  _k(LogicalKeyboardKey.keyC, ctrl: true): const _Cmd('copy'),
  _k(LogicalKeyboardKey.keyX, ctrl: true): const _Cmd('cut'),
  _k(LogicalKeyboardKey.keyV, ctrl: true): const _Cmd('paste'),
  _k(LogicalKeyboardKey.arrowUp, ctrl: true): const _Cmd('up'),
  _k(LogicalKeyboardKey.arrowDown, ctrl: true): const _Cmd('down'),
  _k(LogicalKeyboardKey.escape): const _Cmd('escape'),
  _k(LogicalKeyboardKey.f2): const _Cmd('inline'),
  _k(LogicalKeyboardKey.keyW, ctrl: true, shift: true): const _Cmd('wrap'),
  _k(LogicalKeyboardKey.keyK, ctrl: true): const _Cmd('quickInsert'),
  _k(LogicalKeyboardKey.keyP, ctrl: true): const _Cmd('quickFind'),
  _k(LogicalKeyboardKey.f5): const _Cmd('run'),
  _k(LogicalKeyboardKey.f5, shift: true): const _Cmd('stop'),
  _k(LogicalKeyboardKey.keyR, ctrl: true): const _Cmd('reload'),
  _k(LogicalKeyboardKey.keyR, ctrl: true, shift: true): const _Cmd('restart'),
  _k(LogicalKeyboardKey.digit0, ctrl: true): const _Cmd('fit'),
  _k(LogicalKeyboardKey.keyF, ctrl: true, shift: true): const _Cmd('projectSearch'),
  _k(LogicalKeyboardKey.keyH, ctrl: true, shift: true): const _Cmd('projectReplace'),
  _k(LogicalKeyboardKey.slash, ctrl: true): const _Cmd('help'),
};

/// Wraps the editor with its keyboard shortcuts.
class EditorShortcuts extends ConsumerWidget {
  const EditorShortcuts({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void run(String id) {
      final c = ref.read(editorProvider.notifier);
      final r = ref.read(runProvider.notifier);
      switch (id) {
        case 'save':
          c.save();
        case 'undo':
          c.undo();
        case 'redo':
          c.redo();
        case 'delete':
          c.removeSelected();
        case 'duplicate':
          c.duplicateSelected();
        case 'copy':
          c.copySelected();
        case 'cut':
          c.copySelected(cut: true);
        case 'paste':
          c.paste();
        case 'up':
          c.moveSibling(-1);
        case 'down':
          c.moveSibling(1);
        case 'escape':
          c.selectParent();
        case 'inline':
          inlineEditRequest.value++;
        case 'wrap':
          showWrapDialog(context, ref);
        case 'quickInsert':
        case 'quickFind':
          showCommandPalette(context, ref);
        case 'run':
          r.run();
        case 'stop':
          r.stop();
        case 'reload':
          r.hotReload();
        case 'restart':
          r.hotRestart();
        case 'fit':
          ref.read(canvasProvider.notifier).fit();
        case 'help':
          showShortcutsList(context);
        case 'projectSearch' || 'projectReplace':
          c.setView(EditorView.code);
          projectSearchRequest.value = (
            id == 'projectReplace',
            DateTime.now().microsecondsSinceEpoch,
          );
      }
    }

    return Shortcuts(
      shortcuts: _bindings,
      child: Actions(
        actions: {_Cmd: _CmdAction(run)},
        child: Focus(focusNode: editorFocusNode, autofocus: true, child: child),
      ),
    );
  }
}
