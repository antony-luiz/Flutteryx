import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/schema/widget_schema.dart';
import '../../core/project/project_import.dart';
import 'editor_controller.dart';
import 'import_project_dialog.dart';
import 'new_page_dialog.dart';
import 'widget_icons.dart';

import '../../app/i18n.dart';
import '../../app/ui_kit.dart';

/// Searchable picker used by "Envolver com…".
class _PickItem {
  const _PickItem(this.label, this.icon, this.value);
  final String label;
  final IconData icon;
  final String value;
}

Future<String?> _pick(BuildContext context, String title, List<_PickItem> items) =>
    showDialog<String>(
      context: context,
      builder: (_) => _PickerDialog(title: title, items: items),
    );

class _PickerDialog extends StatefulWidget {
  const _PickerDialog({required this.title, required this.items});
  final String title;
  final List<_PickItem> items;

  @override
  State<_PickerDialog> createState() => _PickerDialogState();
}

class _PickerDialogState extends State<_PickerDialog> {
  String _q = '';
  int _index = 0;

  List<_PickItem> get _filtered {
    final q = _q.toLowerCase();
    if (q.isEmpty) return widget.items;
    final starts = widget.items.where((i) => i.label.toLowerCase().startsWith(q));
    final contains = widget.items.where(
      (i) => !i.label.toLowerCase().startsWith(q) && i.label.toLowerCase().contains(q),
    );
    return [...starts, ...contains];
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    if (_index >= items.length) _index = items.isEmpty ? 0 : items.length - 1;
    return Dialog(
      alignment: const Alignment(0, -0.5),
      child: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Focus(
                onKeyEvent: (node, e) {
                  if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
                  if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
                    setState(() => _index = (_index + 1).clamp(0, items.length - 1));
                    return KeyEventResult.handled;
                  }
                  if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
                    setState(() => _index = (_index - 1).clamp(0, items.length - 1));
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: widget.title,
                    prefixIcon: const Icon(TablerIcons.search, size: 16),
                  ),
                  onChanged: (v) => setState(() {
                    _q = v;
                    _index = 0;
                  }),
                  onSubmitted: (_) {
                    if (items.isNotEmpty) Navigator.pop(context, items[_index].value);
                  },
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemExtent: 34,
                itemBuilder: (context, i) {
                  final it = items[i];
                  return InkWell(
                    onTap: () => Navigator.pop(context, it.value),
                    child: Container(
                      color: i == _index ? LoomColors.of(context).selected : null,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Icon(it.icon, size: 15, color: LoomColors.of(context).textMuted),
                          const SizedBox(width: 10),
                          Text(it.label, style: const TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ctrl+Shift+W / "Envolver com…".
Future<void> showWrapDialog(BuildContext context, WidgetRef ref) async {
  final v = await _pick(context, S.wrapWith, [
    for (final w in wrapperSlots.keys) _PickItem(w, iconNamed(specFor(w)?.icon ?? 'widgets'), w),
  ]);
  if (v != null) ref.read(editorProvider.notifier).wrapSelected(v);
}

/// Creates a page or a component: blank right away, or made by the AI
/// from a model, Figma or a description (see [showNewPageDialog]).
Future<void> createPageOrComponent(BuildContext context, WidgetRef ref, {required bool page}) =>
    showNewPageDialog(context, ref, page: page);

/// Asks a name and creates a custom widget (opened in Código do projeto).
Future<void> createCustomWidget(BuildContext context, WidgetRef ref) async {
  final name = await showTextInput(
    context,
    tr('Novo custom widget'),
    hint: tr('ex.: MapaDeLojas'),
    action: S.create,
    onImport: () => showImportFromProjectDialog(context, kind: ImportKind.widget),
  );
  if (name == null || name.trim().isEmpty) return;
  ref.read(editorProvider.notifier).createCustomWidget(name);
}

Future<String?> showTextInput(
  BuildContext context,
  String title, {
  String initial = '',
  String? hint,
  String? action,
  VoidCallback? onImport,
}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => DisposeWith(
      notifiers: [c],
      child: AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 380,
          child: TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(hintText: hint),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ),
        actions: [
          if (onImport != null)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                onImport();
              },
              icon: const Icon(TablerIcons.download, size: 16),
              label: Text(S.importFromProject),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(action ?? S.ok)),
        ],
      ),
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(S.ok)),
        ],
      ),
    ) ??
    false;

final editorShortcutList = [
  ('Ctrl+S', tr('Salvar')),
  ('Ctrl+Z', tr('Desfazer')),
  ('Ctrl+Y / Ctrl+Shift+Z', tr('Refazer')),
  ('Delete', tr('Remover widget')),
  ('Ctrl+D', tr('Duplicar')),
  ('Ctrl+C / X / V', tr('Copiar / recortar / colar')),
  ('Ctrl+↑ / Ctrl+↓', tr('Mover entre irmãos')),
  ('Esc', tr('Selecionar pai (de novo: limpar seleção)')),
  ('F2', tr('Editar texto no canvas')),
  ('Ctrl+Shift+W', tr('Envolver com…')),
  ('Ctrl+K', tr('Buscar em tudo (comandos, páginas, widgets…)')),
  ('Ctrl+P', tr('Buscar em tudo (comandos, páginas, widgets…)')),
  ('F5', tr('Rodar')),
  ('Shift+F5', tr('Parar')),
  ('Ctrl+R', 'Hot reload'),
  ('Ctrl+Shift+R', 'Hot restart'),
  ('Ctrl+0', tr('Ajustar zoom')),
  ('Ctrl+scroll', tr('Zoom no canvas')),
  (tr('Espaço+arrastar / botão do meio'), tr('Mover o canvas')),
  ('Ctrl+/', tr('Esta lista')),
  ('Ctrl+Shift+F', tr('Buscar no projeto inteiro')),
  ('Ctrl+Shift+H', tr('Substituir no projeto inteiro')),
];

/// Keys of the code editor (Código, Arquivos).
final codeShortcutList = [
  (tr('Ao digitar'), tr('Autocompletar (servidor de análise do Dart)')),
  ('F12 / Ctrl+clique', tr('Ir para a definição')),
  ('Shift+F12', tr('Ver referências')),
  ('F9', tr('Pôr ou tirar ponto de parada na linha')),
  ('Ctrl+.', tr('Correções rápidas (lâmpada)')),
  ('Shift+Alt+O', tr('Organizar imports')),
  ('Ctrl+F / Ctrl+H', tr('Buscar / substituir no arquivo')),
  ('Ctrl+D', tr('Selecionar a próxima ocorrência (vários cursores)')),
  ('Alt+clique', tr('Mais um cursor')),
  ('Ctrl+Alt+↑ / ↓', tr('Cursor na linha de cima / de baixo')),
  ('Alt+↑ / Alt+↓', tr('Mover a linha')),
  ('Ctrl+/', tr('Comentar a linha')),
  ('Ctrl+Shift+K', tr('Apagar a linha')),
  ('Esc', tr('Voltar a um cursor só')),
];

Future<void> showShortcutsList(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(S.shortcutsList),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (k, v) in [...editorShortcutList, ('', ''), ...codeShortcutList])
              if (k.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
                  child: SectionLabel(tr('Editor de código')),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 190,
                        child: Text(
                          k,
                          style: TextStyle(
                            fontFamily: loomMono,
                            fontFamilyFallback: loomMonoFallback,
                            fontSize: 12,
                            color: LoomColors.of(context).accent,
                          ),
                        ),
                      ),
                      Expanded(child: Text(v, style: const TextStyle(fontSize: 12.5))),
                    ],
                  ),
                ),
          ],
        ),
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(S.close))],
  ),
);
