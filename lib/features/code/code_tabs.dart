import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/project/project_import.dart' show ImportKind;
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../editor/import_project_dialog.dart';
import 'lsp_controller.dart' show codeRevealRequest;
import 'project_search_panel.dart';

/// Width of the side panel of "Código".
const codeSideWidth = 300.0;

/// Opens the search across the project's code (Código › Buscar).
void openProjectSearch(WidgetRef ref) {
  ref.read(editorProvider.notifier).setView(EditorView.code);
  projectSearchRequest.value = (false, DateTime.now().microsecondsSinceEpoch);
}

/// "Editar código": opens the Código tab on the open page's file, with the
/// cursor on the selected widget (the start of the file when none is).
void openSelectionInCode(WidgetRef ref) {
  final s = ref.read(editorProvider);
  final ctrl = ref.read(editorProvider.notifier);
  final file = s.current?.file;
  if (file == null) {
    ctrl.setView(EditorView.code);
    return;
  }
  ctrl.openCodeFile(file);
  final sel = s.selected;
  if (sel == null) return;
  final src = s.buffers[file] ?? '';
  final before = src.substring(0, sel.span.offset.clamp(0, src.length));
  final line = '\n'.allMatches(before).length + 1;
  final column = before.length - before.lastIndexOf('\n');
  codeRevealRequest.value = (path: file, line: line, column: column);
}

/// Asks a name and creates a custom action.
Future<void> createCustomActionDialog(BuildContext context, WidgetRef ref) async {
  final n = await showTextInput(
    context,
    tr('Nova custom action'),
    hint: 'ex.: enviarRelatorio',
    action: S.create,
    onImport: () => showImportFromProjectDialog(context, kind: ImportKind.action),
  );
  if (n != null && n.trim().isNotEmpty) ref.read(editorProvider.notifier).createCustomAction(n);
}

/// An entry of the "+" menu besides the custom code (Novo arquivo…).
class CodeAddItem {
  const CodeAddItem(this.icon, this.label, this.onTap, {this.where});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Where it is created (`lib/`), shown in mono on the right.
  final String? where;
}

/// The search and "+" buttons of the "Código" header. [searching]: the
/// search is open (the button is shown pressed).
class CodeHeaderActions extends ConsumerWidget {
  const CodeHeaderActions({
    super.key,
    required this.onSearch,
    this.searching = false,
    this.extra = const [],
  });

  final VoidCallback onSearch;
  final bool searching;

  /// Shown first in the "+" menu (Arquivos: new file, new folder).
  final List<CodeAddItem> extra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    Widget button(IconData icon, String tip, VoidCallback onTap, {bool on = false}) => Container(
      margin: const EdgeInsets.only(left: 2),
      decoration: BoxDecoration(
        color: on ? c.selected : null,
        borderRadius: BorderRadius.circular(6),
      ),
      child: IconButton(
        tooltip: tip,
        iconSize: 16,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        icon: Icon(icon),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(TablerIcons.search, tr('Buscar no código (Ctrl+Shift+F)'), onSearch, on: searching),
        Builder(builder: (bc) => button(TablerIcons.plus, tr('Adicionar'), () => _menu(bc, ref))),
      ],
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref) async {
    final c = LoomColors.of(context);
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height));
    final size = MediaQuery.sizeOf(context);
    PopupMenuItem<VoidCallback> item(
      IconData icon,
      String label,
      VoidCallback onTap, [
      String? where,
    ]) => PopupMenuItem(
      value: onTap,
      height: 34,
      child: Row(
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          if (where != null) ...[
            const SizedBox(width: 12),
            Text(where, style: monoStyle(size: 11, color: c.textMuted)),
          ],
        ],
      ),
    );
    final choice = await showMenu<VoidCallback>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 320),
      position: RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
      items: [
        for (final e in extra) item(e.icon, e.label, e.onTap, e.where),
        if (extra.isNotEmpty) const PopupMenuDivider(height: 9),
        item(TablerIcons.bolt, tr('Custom action'), () => createCustomActionDialog(context, ref)),
        item(TablerIcons.puzzle, tr('Custom widget'), () => createCustomWidget(context, ref)),
        const PopupMenuDivider(height: 9),
        item(
          TablerIcons.download,
          tr('Importar de outro projeto…'),
          () => showImportFromProjectDialog(context, kind: ImportKind.action),
        ),
      ],
    );
    choice?.call();
  }
}
