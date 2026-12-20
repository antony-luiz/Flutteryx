import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/model/loom_node.dart';
import '../../core/supabase/supabase_codec.dart' show flutterFlowTableClass;
import '../editor/editor_controller.dart';

import '../../app/i18n.dart';

/// Types offered for a new parameter (FlutterFlow's basic ones).
const paramTypes = [
  'String',
  'int',
  'double',
  'bool',
  'DateTime',
  'Color',
  'List<String>',
  'List<int>',
  'dynamic',
];

/// Parameters of the page/component [className], like FlutterFlow's
/// "Page Parameters": name · type, remove, "+ Adicionar parâmetro".
class ParamsSection extends ConsumerWidget {
  const ParamsSection({super.key, required this.className});
  final String className;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final params =
        ref.watch(editorProvider.select((s) => s.classes[className]?.params)) ??
        const <WidgetParam>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (params.isEmpty)
          Text(
            tr(
              'Sem parâmetros. Use-os para receber valores de outra página ou ao abrir o componente.',
            ),
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
        for (final w in params)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: w.name,
                          style: monoStyle(size: 12, color: c.text),
                        ),
                        TextSpan(
                          text: '  ${w.type ?? 'dynamic'}',
                          style: monoStyle(size: 11, color: c.textDim),
                        ),
                        if (w.isRequired)
                          TextSpan(
                            text: tr('  obrigatório'),
                            style: TextStyle(fontSize: 11, color: c.textMuted),
                          ),
                      ],
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (w.isRequired && w.isNamed)
                  TextButton(
                    onPressed: () =>
                        ref.read(editorProvider.notifier).makeParamOptional(className, w.name),
                    child: Text(tr('Tornar opcional')),
                  ),
                IconButton(
                  tooltip: tr('Remover parâmetro'),
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      ref.read(editorProvider.notifier).removeClassParam(className, w.name),
                  icon: const Icon(TablerIcons.x),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => showAddParamDialog(context, ref, className),
            child: Text(tr('+ Adicionar parâmetro')),
          ),
        ),
      ],
    );
  }
}

/// Asks for a parameter's name/type and adds it to [className].
Future<void> showAddParamDialog(BuildContext context, WidgetRef ref, String className) =>
    showDialog<void>(
      context: context,
      builder: (_) =>
          _AddParamDialog(className: className, ctrl: ref.read(editorProvider.notifier)),
    );

class _AddParamDialog extends StatefulWidget {
  const _AddParamDialog({required this.className, required this.ctrl});
  final String className;
  final EditorController ctrl;

  @override
  State<_AddParamDialog> createState() => _AddParamDialogState();
}

class _AddParamDialogState extends State<_AddParamDialog> {
  final _name = TextEditingController();
  final _custom = TextEditingController();
  String _type = 'String';
  bool _required = false;
  String? _error;

  /// Row classes of the project's database tables (`ClientesRow`).
  late final List<String> _rowClasses = [
    for (final t in widget.ctrl.supabaseTables.value)
      if (widget.ctrl.isFlutterFlowProject || t.className != null)
        t.className ?? flutterFlowTableClass(t.name),
  ];

  @override
  void dispose() {
    _name.dispose();
    _custom.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final type = _type == '' ? _custom.text.trim() : _type;
    if (name.isEmpty || type.isEmpty) {
      setState(() => _error = tr('Informe o nome e o tipo.'));
      return;
    }
    widget.ctrl.lastMessage = null;
    if (widget.ctrl.addClassParam(widget.className, name, type, required: _required)) {
      Navigator.pop(context);
    } else {
      setState(() => _error = widget.ctrl.lastMessage ?? tr('Não foi possível adicionar.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return AlertDialog(
      title: Text(trf('Novo parâmetro de {0}', [widget.className])),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              style: monoStyle(size: 13, color: c.text),
              decoration: InputDecoration(labelText: tr('Nome'), hintText: 'ex.: idProduto'),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _type,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Tipo')),
              items: [
                for (final t in paramTypes) DropdownMenuItem(value: t, child: Text(t)),
                // The app's data types and enums, and lists of them.
                for (final x in widget.ctrl.dataTypeNames) ...[
                  DropdownMenuItem(value: x, child: Text(x)),
                  DropdownMenuItem(value: 'List<$x>', child: Text('List<$x>')),
                ],
                // A database row (FlutterFlow's "Supabase Row") or a list of
                // them: one screen sends what it queried to the next.
                for (final cls in _rowClasses) ...[
                  DropdownMenuItem(value: cls, child: Text(trf('Linha do Supabase › {0}', [cls]))),
                  DropdownMenuItem(
                    value: 'List<$cls>',
                    child: Text(trf('Lista de linhas › {0}', [cls])),
                  ),
                ],
                DropdownMenuItem(value: '', child: Text(tr('Outro…'))),
              ],
              onChanged: (t) => setState(() => _type = t!),
            ),
            if (_type.endsWith('Row') || _type.endsWith('Row>'))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  tr(
                    'Ao navegar para esta tela, envie a linha (ex.: o item da lista, a linha '
                    'clicada da tabela ou o resultado de uma consulta). Aqui, leia os campos com '
                    '"Parâmetros do widget".',
                  ),
                  style: TextStyle(fontSize: 12, color: c.textMuted),
                ),
              ),
            if (_type == '') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _custom,
                style: monoStyle(size: 13, color: c.text),
                decoration: InputDecoration(
                  labelText: tr('Tipo (Dart)'),
                  hintText: 'ex.: ProdutosRow',
                ),
              ),
            ],
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _required,
              onChanged: (b) => setState(() => _required = b ?? false),
              title: Text(tr('Obrigatório')),
              subtitle: Text(
                _required
                    ? tr('Toda navegação/abertura precisa enviar um valor.')
                    : tr('Opcional: vale null quando não for enviado.'),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
            ),
            if (_error != null) Text(_error!, style: const TextStyle(color: Loom.error)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
        FilledButton(onPressed: _submit, child: Text(S.create)),
      ],
    );
  }
}
