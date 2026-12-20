import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/edits/data_binding.dart';
import '../../core/edits/date_format.dart';
import '../../core/edits/flow_vars.dart';
import '../../core/model/loom_node.dart';
import '../../core/supabase/supabase_codec.dart';
import '../actions/date_format_dialog.dart';
import '../actions/flow_editor.dart' show showConditionalValueDialog, showExpressionDialog;
import '../actions/search_picker.dart';
import '../editor/editor_controller.dart';

/// The variable a text shows, as a chip (`App State › nome`), or null when
/// [source] isn't a binding.
({FlowVar v, String fallback, String? format})? textBindingOf(String source, List<FlowVar> vars) {
  if (readDateFormat(source) case final d?) {
    final v = vars.where((v) => v.code == d.date).firstOrNull;
    return v == null ? null : (v: v, fallback: d.fallback ?? '', format: d.format);
  }
  final b = readTextBinding(source);
  // Code split over lines (`row\n    ?.nome`) reads as written in one.
  final value = flatCode(b?.value ?? source);
  final v = vars.where((v) => flatCode(v.code) == value).firstOrNull;
  return v == null ? null : (v: v, fallback: b?.fallback ?? '', format: null);
}

/// [source] is a text written as it is (`'Olá'`), not a variable,
/// condition or expression.
bool _isFixedText(String source) =>
    RegExp(r"""^\s*('([^'\\]|\\.)*'|"([^"\\]|\\.)*")?\s*$""").hasMatch(source);

/// Sets a bound text; a formatted date in a plain project also brings
/// package intl.
Future<void> _setBinding(WidgetRef ref, String code, ValueChanged<String> onSet) async {
  onSet(code);
  if (readDateFormat(code) != null) await ref.read(editorProvider.notifier).ensureIntl();
}

/// Button that binds a text to a variable (FlutterFlow's "Set from
/// Variable"), with a default text for when it's empty.
class TextBindButton extends ConsumerWidget {
  const TextBindButton({super.key, required this.source, required this.onSet});

  /// Current Dart of the text.
  final String source;
  final ValueChanged<String> onSet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(editorProvider.notifier);
    // Lit while the text comes from a variable, a condition or an expression.
    final bound = textBindingOf(source, ctrl.flowVariables()) != null || !_isFixedText(source);
    return IconButton(
      tooltip: tr(
        'Usar variável ou valor condicional (estado do app, banco de dados, item da lista…)',
      ),
      visualDensity: VisualDensity.compact,
      icon: Icon(
        TablerIcons.braces,
        size: 16,
        color: bound ? LoomColors.of(context).accent : LoomColors.of(context).textMuted,
      ),
      onPressed: () async {
        final r = await showTextBindingDialog(context, ref, source);
        if (r != null) await _setBinding(ref, r, onSet);
      },
    );
  }
}

/// A bound text shown in the panel: `App State › nome` and its default.
class TextBindingChip extends ConsumerWidget {
  const TextBindingChip({super.key, required this.source, required this.onSet});
  final String source;
  final ValueChanged<String> onSet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final b = textBindingOf(source, ref.read(editorProvider.notifier).flowVariables())!;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () async {
        final r = await showTextBindingDialog(context, ref, source);
        if (r != null) await _setBinding(ref, r, onSet);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: [
            Icon(TablerIcons.braces, size: 15, color: c.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${b.v.label}${b.format == null ? '' : ' · ${b.format}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.accent),
                  ),
                  if (b.fallback.isNotEmpty)
                    Text(
                      trf('Padrão: {0}', [b.fallback]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: c.textMuted),
                    ),
                ],
              ),
            ),
            Icon(TablerIcons.pencil, size: 14, color: c.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Picks the variable a text shows and its default text. Returns the new
/// Dart for the text, or null when cancelled.
Future<String?> showTextBindingDialog(BuildContext context, WidgetRef ref, String source) {
  final ctrl = ref.read(editorProvider.notifier);
  final vars = ctrl.flowVariables().where((v) => v.group != VarGroup.function).toList();
  final current = textBindingOf(source, vars);
  return showDialog<String>(
    context: context,
    builder: (_) => _TextBindingDialog(
      vars: vars,
      initial: current?.v,
      fallback: current?.fallback ?? '',
      ff: ctrl.isFlutterFlowProject,
      source: source,
    ),
  );
}

class _TextBindingDialog extends StatefulWidget {
  const _TextBindingDialog({
    required this.vars,
    required this.initial,
    required this.fallback,
    required this.ff,
    this.source = '',
  });
  final List<FlowVar> vars;

  /// The text's current Dart (a conditional is reopened as it is).
  final String source;
  final FlowVar? initial;
  final String fallback;
  final bool ff;

  @override
  State<_TextBindingDialog> createState() => _TextBindingDialogState();
}

class _TextBindingDialogState extends State<_TextBindingDialog> {
  late FlowVar? _var = widget.initial;
  late final _fallback = TextEditingController(text: widget.fallback);

  @override
  void dispose() {
    _fallback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return AlertDialog(
      title: Text(tr('Definir texto')),
      content: SizedBox(
        width: 440,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: widget.vars.isEmpty
                  ? Center(
                      child: Text(
                        tr(
                          'Nenhuma variável: crie no estado do app, no estado da página ou ligue a lista a dados.',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.textMuted),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final g in VarGroup.values)
                          if (widget.vars.any((v) => v.group == g)) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
                              child: SectionLabel(g.label),
                            ),
                            // A query's table once, its values indented below.
                            for (final sub in {
                              for (final v in widget.vars)
                                if (v.group == g) v.sub,
                            }) ...[
                              if (sub.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 2),
                                  child: Row(
                                    children: [
                                      Icon(TablerIcons.table, size: 14, color: c.textMuted),
                                      const SizedBox(width: 6),
                                      Text(sub, style: monoStyle(size: 12, color: c.textSecondary)),
                                    ],
                                  ),
                                ),
                              for (final v in widget.vars.where(
                                (v) => v.group == g && v.sub == sub,
                              ))
                                ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.only(
                                    left: sub.isEmpty ? 16 : 32,
                                    right: 16,
                                  ),
                                  selected: v.code == _var?.code,
                                  leading: const ListDot(active: false),
                                  minLeadingWidth: 8,
                                  title: Text(v.name),
                                  trailing: v.type.isEmpty
                                      ? null
                                      : Text(v.type, style: monoStyle(color: c.textMuted)),
                                  onTap: () => setState(() => _var = v),
                                ),
                            ],
                          ],
                      ],
                    ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _fallback,
              decoration: InputDecoration(
                labelText: tr('Texto padrão'),
                helperText: tr('Aparece quando o valor estiver vazio.'),
              ),
            ),
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.end,
      actions: [
        // "Se … então … senão …": one text or another by a condition.
        TextButton.icon(
          key: const ValueKey('text-bind-conditional'),
          icon: const Icon(TablerIcons.arrows_split_2, size: 16),
          label: Text(tr('Valor condicional…')),
          onPressed: () async {
            final r = await showConditionalValueDialog(
              context,
              code: widget.source,
              type: 'String',
            );
            if (r != null && context.mounted) Navigator.pop(context, r);
          },
        ),
        // Any Dart that gives the text (`'Olá ' + nome`).
        TextButton.icon(
          key: const ValueKey('text-bind-expression'),
          icon: const Icon(TablerIcons.code, size: 16),
          label: Text(tr('Expressão…')),
          onPressed: () async {
            final r = await showExpressionDialog(
              context,
              _isFixedText(widget.source) ? '' : widget.source,
            );
            if (r != null && context.mounted) Navigator.pop(context, r);
          },
        ),
        if (widget.initial != null || !_isFixedText(widget.source))
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              "'${_fallback.text.isEmpty ? tr('Texto') : _fallback.text.replaceAll("'", r"\'")}'",
            ),
            child: Text(tr('Usar texto fixo')),
          ),
        OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
        FilledButton(
          onPressed: _var == null
              ? null
              : () async {
                  final v = _var!;
                  // A date: pick how it's written (dd/MM/yyyy…).
                  if (RegExp(r'^DateTime\??$').hasMatch(v.type)) {
                    final r = await showDateFormatDialog(
                      context,
                      date: v.code,
                      dateLabel: v.name,
                      nullable: v.type.endsWith('?'),
                      ff: widget.ff,
                    );
                    if (r == null || !context.mounted) return;
                    return Navigator.pop(
                      context,
                      r == v.code
                          ? textBindingCode(v.code, v.type, _fallback.text, ff: widget.ff)
                          : r,
                    );
                  }
                  Navigator.pop(
                    context,
                    textBindingCode(v.code, v.type, _fallback.text, ff: widget.ff),
                  );
                },
          child: Text(tr('OK')),
        ),
      ],
    );
  }
}

/// FlutterFlow's "Generate Dynamic Children": a ListView.builder makes one
/// item per element of a list variable or per row of a table.
class ListDataSection extends ConsumerWidget {
  const ListDataSection({super.key, required this.node, this.table = false});
  final LoomNode node;

  /// The rows of an AppDataTable instead of a ListView's items.
  final bool table;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final ff = ctrl.isFlutterFlowProject;
    final lists = ctrl
        .flowVariables()
        .where((v) => v.group != VarGroup.item && RegExp(r'^List\b').hasMatch(v.type))
        .toList();
    final tables = ctrl.supabaseTables.value;
    String tableKey(SupaTable t) => 't:${t.name}';
    final cur = table ? ctrl.boundTableSource(node.id) : ctrl.boundListSource(node.id);
    void bind(ListSource? src) =>
        table ? ctrl.bindTable(node.id, src) : ctrl.bindListView(node.id, src);
    final value = switch (cur) {
      null => 'none',
      ListFromValue(:final code) => 'v:$code',
      ListFromTable(:final table, :final ffClass) =>
        tables
                .where(
                  (t) => ffClass != null
                      ? (t.className ?? flutterFlowTableClass(t.name)) == ffClass
                      : t.name == table,
                )
                .map(tableKey)
                .firstOrNull ??
            't:${table.isEmpty ? ffClass : table}',
    };
    final items = <String, String>{
      'none': table ? tr('Dados escritos no código') : tr('Quantidade fixa (sem dados)'),
      for (final v in lists) 'v:${v.code}': v.label,
      for (final t in tables) tableKey(t): trf('Tabela › {0}', [t.name]),
      if (cur is ListFromValue && !lists.any((v) => v.code == cur.code))
        value: trf('Lista › {0}', [cur.code]),
      if (cur is ListFromTable && !_hasTable(tables, value))
        value: trf('Tabela › {0}', [value.substring(2)]),
    };
    Future<void> pick() async {
      final groups = <VarGroup, List<FlowVar>>{};
      for (final v in lists) {
        (groups[v.group] ??= []).add(v);
      }
      final k = await showSearchPicker<String>(
        context,
        title: table ? tr('Dados da tabela') : tr('Origem dos itens'),
        hint: tr('Pesquisar tabela ou lista'),
        sections: [
          if (tables.isNotEmpty)
            (
              tr('Banco de dados'),
              [
                for (final t in tables)
                  PickItem(tableKey(t), t.name, icon: TablerIcons.table, trailing: 'table'),
              ],
            ),
          for (final g in groups.entries)
            (
              g.key.label,
              [
                for (final v in g.value)
                  PickItem('v:${v.code}', v.name, icon: TablerIcons.brackets, trailing: v.type),
              ],
            ),
          (tr('Outros'), [PickItem('none', items['none']!, icon: TablerIcons.code)]),
        ],
      );
      if (k == null || k == value) return;
      if (k == 'none') return bind(null);
      if (k.startsWith('v:')) {
        final v = lists.firstWhere((v) => 'v:${v.code}' == k);
        return bind(ListFromValue(v.code, nullable: v.type.endsWith('?')));
      }
      final t = tables.firstWhere((t) => tableKey(t) == k);
      bind(
        ListFromTable(t.name, ffClass: ff ? t.className ?? flutterFlowTableClass(t.name) : null),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Opens the centered picker (database tables, App State, page
        // state, action outputs…): only lists can feed rows.
        InkWell(
          key: ValueKey('list-data:${node.id}:$value'),
          onTap: pick,
          borderRadius: BorderRadius.circular(6),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: tr('Origem dos itens'),
              suffixIcon: const Icon(TablerIcons.selector, size: 18),
            ),
            child: Text(items[value] ?? value, overflow: TextOverflow.ellipsis),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          table
              ? (cur == null
                    ? tr('Escolha uma lista ou tabela do banco para preencher as linhas.')
                    : tr('Cada coluna mostra o campo da linha escolhido em "Colunas da tabela".'))
              : cur == null
              ? tr('Escolha uma lista ou tabela para gerar um item para cada registro.')
              : tr('Nos textos e ações dos itens, use "Item da lista" para ler o registro atual.'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
        // A table can be followed live (Supabase realtime).
        if (cur is ListFromTable)
          // Own Material: the panel's colored background would hide the tile's
          // ink (and Flutter asserts on it).
          Material(
            type: MaterialType.transparency,
            child: LoomSwitchTile(
              key: ValueKey('list-live:${node.id}:${cur.realtime}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: cur.realtime,
              onChanged: (v) => bind(cur.withRealtime(v, streamVar: v ? cur.streamVar : null)),
              title: Text(tr('Tempo real'), style: const TextStyle(fontSize: 13)),
              subtitle: Text(
                tr(
                  'A tela muda sozinha quando alguém insere, altera ou exclui linhas '
                  '(Supabase Realtime: ative o Realtime da tabela no painel do Supabase).',
                ),
                style: TextStyle(fontSize: 11.5, color: c.textMuted),
              ),
            ),
          ),
      ],
    );
  }

  static bool _hasTable(List<SupaTable> tables, String key) =>
      tables.any((t) => 't:${t.name}' == key);
}
