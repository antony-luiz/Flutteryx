import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../editor/editor_controller.dart';

/// "Variantes" of a component (Primário, Secundário…): each one is a way
/// it looks. Pick one in the canvas (the button above it) and the property
/// panel edits only that variant; where the component is used, its
/// "variant" parameter picks one.
class VariantsSection extends ConsumerWidget {
  const VariantsSection({super.key, required this.className});
  final String className;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(editorProvider.select((s) => s.revision));
    final ctrl = ref.read(editorProvider.notifier);
    final c = LoomColors.of(context);
    final variants = ctrl.variantsOf(className);
    final editing = ctrl.editingVariant;

    void save(List<({String? from, String to})> items) {
      if (!ctrl.setVariants(className, items)) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(ctrl.lastMessage ?? tr('Não foi possível salvar.'))),
        );
      }
    }

    List<({String? from, String to})> current() => [for (final v in variants) (from: v, to: v)];

    Future<void> add() async {
      final name = await _askName(context, tr('Nova variante'), '');
      if (name == null) return;
      // The first time, the way it looks now becomes the first variant.
      save([
        if (variants.isEmpty) (from: null, to: tr('padrao')),
        ...current(),
        (from: null, to: name),
      ]);
    }

    Future<void> rename(String v) async {
      final name = await _askName(context, tr('Renomear variante'), v);
      if (name == null || name == v) return;
      save([for (final x in variants) (from: x, to: x == v ? name : x)]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          variants.isEmpty
              ? tr(
                  'Variantes são jeitos diferentes do mesmo componente (ex.: primário, '
                  'secundário, perigo). Cada uso escolhe uma.',
                )
              : tr(
                  'Escolha a variante no canvas (acima do aparelho): as mudanças no painel '
                  'valem só para ela. Em "Todas", valem para todas.',
                ),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
        const SizedBox(height: 6),
        for (final v in variants)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Row(
              children: [
                ListDot(square: true, active: v == editing),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: () => ctrl.setEditingVariant(v == editing ? null : v),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        v == variants.first ? '$v  (${tr('padrão')})' : v,
                        style: monoStyle(size: 12.5, color: v == editing ? c.accent : c.text),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Renomear'),
                  iconSize: 15,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => rename(v),
                  icon: const Icon(TablerIcons.pencil),
                ),
                IconButton(
                  tooltip: tr('Remover variante'),
                  iconSize: 15,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => save([
                    for (final x in variants)
                      if (x != v) (from: x, to: x),
                  ]),
                  icon: const Icon(TablerIcons.x),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: add, child: Text(tr('+ Adicionar variante'))),
        ),
      ],
    );
  }
}

Future<String?> _askName(BuildContext context, String title, String initial) async {
  final text = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: text,
        autofocus: true,
        decoration: InputDecoration(labelText: tr('Nome'), hintText: tr('ex.: secundario')),
        onSubmitted: (v) => Navigator.pop(d, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Cancelar'))),
        FilledButton(onPressed: () => Navigator.pop(d, text.text), child: Text(tr('Salvar'))),
      ],
    ),
  );
  text.dispose();
  final t = r?.trim();
  return t == null || t.isEmpty ? null : t;
}
