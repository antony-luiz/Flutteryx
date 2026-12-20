import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/codec/dart_writer.dart';
import '../../core/edits/local_state.dart';
import '../../core/edits/typed_value.dart';
import '../editor/editor_controller.dart';

/// State variables of the open page or component (FlutterFlow "Page State"
/// / "Component State"): listed with their type, created and removed here,
/// set in the action flow with "Atualizar estado da página".
class LocalStateSection extends ConsumerWidget {
  const LocalStateSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final vars = ctrl.localStateVars();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (vars.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              tr(
                'Sem variáveis. Guarde aqui valores usados só nesta tela (filtros, listas, contadores).',
              ),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
          ),
        for (final v in vars)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                const ListDot(active: false),
                const SizedBox(width: 8),
                Expanded(child: Text(v.name, overflow: TextOverflow.ellipsis)),
                Text(v.type, style: monoStyle(color: c.textMuted)),
                IconButton(
                  tooltip: S.remove,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(TablerIcons.x, size: 14),
                  onPressed: () async {
                    final name = v.code.split('.').last;
                    final uses = ctrl.localStateUsages(name);
                    if (uses > 0) {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (d) => AlertDialog(
                          title: Text(trf('Remover {0}?', [name])),
                          content: Text(
                            trf(
                              'A variável é usada {0} vez(es) nesta tela; esse código vai parar de compilar.',
                              [uses],
                            ),
                          ),
                          actions: [
                            OutlinedButton(
                              onPressed: () => Navigator.pop(d),
                              child: Text(S.cancel),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(d, true),
                              child: Text(S.remove),
                            ),
                          ],
                        ),
                      );
                      if (ok != true) return;
                    }
                    ctrl.removeLocalStateVar(name);
                  },
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _create(context, ref),
            child: Text(tr('+ Adicionar variável')),
          ),
        ),
      ],
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final ctrl = ref.read(editorProvider.notifier);
    final name = TextEditingController();
    final initial = TextEditingController();
    var type = localStateTypes.first;
    String? error;
    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) {
          final kind = valueKindOf(type);
          void save() {
            final raw = initial.text.trim();
            final init = raw.isEmpty
                ? ''
                : switch (kind) {
                    ValueKind.text => DartWriter.string(initial.text),
                    ValueKind.decimal => raw.replaceAll(',', '.'),
                    _ => raw,
                  };
            final r = ctrl.addLocalStateVar(type, name.text.trim(), initial: init);
            if (r == null) {
              Navigator.pop(d);
            } else {
              set(() => error = r);
            }
          }

          return AlertDialog(
            title: Text(tr('Nova variável de estado')),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: name,
                    autofocus: true,
                    style: monoStyle(),
                    decoration: InputDecoration(labelText: tr('Nome'), errorText: error),
                    onSubmitted: (_) => save(),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    decoration: InputDecoration(labelText: tr('Tipo')),
                    items: [
                      for (final t in [
                        ...localStateTypes,
                        // The app's data types and enums, and lists of them.
                        for (final x in ctrl.dataTypeNames) ...[x, 'List<$x>'],
                      ])
                        DropdownMenuItem(
                          value: t,
                          child: Text(t, style: monoStyle()),
                        ),
                    ],
                    onChanged: (t) => set(() {
                      type = t ?? type;
                      initial.clear();
                    }),
                  ),
                  const SizedBox(height: 10),
                  if (kind == ValueKind.boolean)
                    DropdownButtonFormField<String>(
                      initialValue: initial.text.isEmpty ? null : initial.text,
                      decoration: InputDecoration(labelText: tr('Valor inicial')),
                      items: const [
                        DropdownMenuItem(value: 'true', child: Text('true')),
                        DropdownMenuItem(value: 'false', child: Text('false')),
                      ],
                      onChanged: (v) => initial.text = v ?? '',
                    )
                  else if (kind != ValueKind.list && type != 'DateTime')
                    TextField(
                      controller: initial,
                      keyboardType: kind == ValueKind.text ? null : TextInputType.number,
                      decoration: InputDecoration(
                        labelText: tr('Valor inicial (opcional)'),
                        helperText: kind == ValueKind.text
                            ? tr('Sem aspas: o texto é salvo como está.')
                            : null,
                      ),
                      onSubmitted: (_) => save(),
                    )
                  else
                    Text(
                      kind == ValueKind.list
                          ? tr('Começa como lista vazia.')
                          : tr('Começa vazia (null).'),
                      style: TextStyle(fontSize: 12, color: LoomColors.of(d).textMuted),
                    ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(onPressed: () => Navigator.pop(d), child: Text(S.cancel)),
              FilledButton(onPressed: save, child: Text(tr('Criar'))),
            ],
          );
        },
      ),
    );
    name.dispose();
    initial.dispose();
  }
}
