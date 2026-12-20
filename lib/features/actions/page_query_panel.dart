import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/edits/actions_codec.dart';
import '../../core/edits/api_query.dart';
import '../../core/edits/page_query.dart';
import '../../core/supabase/supabase_codec.dart';
import '../editor/editor_controller.dart';
import 'flow_editor.dart' show ApiArgsEditor, ValuePickerField;

/// "Consulta ao banco" (FlutterFlow's "Backend Query"): the rows the page
/// ([nodeId] null) or the widget [nodeId] reads before showing (the
/// loading indicator stays until they arrive). Texts, conditions and
/// actions inside read them.
class PageQueryPanel extends ConsumerWidget {
  const PageQueryPanel({super.key, this.nodeId});
  final String? nodeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(editorProvider.select((s) => (s.revision, s.currentClass)));
    final ctrl = ref.read(editorProvider.notifier);
    final c = LoomColors.of(context);
    final id = nodeId;
    if (id == null && !(ref.read(editorProvider).current?.isPage ?? false)) {
      return const SizedBox.shrink();
    }
    final q = id == null ? ctrl.pageQuery : ctrl.widgetQuery(id);
    void set(PageQuery? r) => id == null ? ctrl.setPageQuery(r) : ctrl.setWidgetQuery(id, r);
    Future<void> edit() async {
      final r = await showDialog<PageQuery>(
        context: context,
        builder: (_) => _PageQueryDialog(ctrl: ctrl, initial: q, page: id == null),
      );
      if (r != null) set(r);
    }

    // FlutterFlow's API backend query, read and edited the same way.
    final api = ctrl.apiQueryAt(id);
    Future<void> editApi() async {
      final r = await showDialog<ApiQuery>(
        context: context,
        builder: (_) => _ApiQueryDialog(ctrl: ctrl, initial: api),
      );
      if (r != null) ctrl.setApiQuery(id, r);
    }

    if (api != null) {
      return _QueryCard(
        icon: TablerIcons.cloud_download,
        title: trf('Chamada de API: {0}', [apiCallLabel(api.call)]),
        detail: [if (api.args.isNotEmpty) api.args, api.responseVar].join(' · '),
        onEdit: editApi,
        onRemove: () => ctrl.setApiQuery(id, null),
      );
    }
    if (q == null) {
      final calls = ctrl.apiCalls;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AddLink(
              id == null ? tr('Chamar uma API ao abrir') : tr('Chamar uma API neste widget'),
              onPressed: calls.isEmpty ? null : editApi,
            ),
            if (calls.isEmpty)
              Text(
                tr('Crie uma chamada em Configurações do app › Chamadas de API.'),
                style: TextStyle(fontSize: 11, color: c.textMuted),
              ),
            AddLink(
              id == null
                  ? tr('Consultar banco de dados ao abrir')
                  : tr('Consultar banco de dados neste widget'),
              onPressed: ctrl.supabaseTables.value.isEmpty ? null : edit,
            ),
            if (ctrl.supabaseTables.value.isEmpty)
              Text(
                tr('Conecte o banco de dados em Configurações do app › Banco de dados.'),
                style: TextStyle(fontSize: 11, color: c.textMuted),
              ),
          ],
        ),
      );
    }
    final table = q.ffClass ?? q.table;
    return _QueryCard(
      icon: TablerIcons.database,
      title: trf('Consulta: {0}', [table]),
      detail: [
        if (q.filters.isNotEmpty) trf('{0} filtro(s)', [q.filters.length]),
        if (q.order.isNotEmpty) trf('ordem: {0}', [q.order]),
        if (q.single) tr('linha única'),
        if (q.limit != null) trf('até {0}', [q.limit]),
        if (q.realtime) tr('tempo real'),
        if (q.pageSize != null) trf('carrega {0} por vez', [q.pageSize]),
        q.rowVar ?? q.rowsVar,
      ].join(' · '),
      onEdit: edit,
      onRemove: () => set(null),
    );
  }
}

/// A query in place: what it reads, edit and remove.
class _QueryCard extends StatelessWidget {
  const _QueryCard({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onEdit,
    required this.onRemove,
  });
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: c.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: monoStyle(size: 11, color: c.textMuted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Editar'),
            iconSize: 16,
            onPressed: onEdit,
            icon: const Icon(TablerIcons.pencil),
          ),
          IconButton(
            tooltip: tr('Remover consulta'),
            iconSize: 16,
            onPressed: onRemove,
            icon: const Icon(TablerIcons.trash),
          ),
        ],
      ),
    );
  }
}

/// Picks the API call a page or widget reads before showing, and its
/// variables (each a value of the screen).
class _ApiQueryDialog extends StatefulWidget {
  const _ApiQueryDialog({required this.ctrl, this.initial});
  final EditorController ctrl;
  final ApiQuery? initial;

  @override
  State<_ApiQueryDialog> createState() => _ApiQueryDialogState();
}

class _ApiQueryDialogState extends State<_ApiQueryDialog> {
  late final _calls = widget.ctrl.apiCalls;
  late String? _call = widget.initial?.call ?? _calls.firstOrNull?.className;
  late String _args = widget.initial?.args ?? '';

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final def = _calls.where((a) => a.className == _call).firstOrNull;
    return AlertDialog(
      title: Text(tr('Chamada de API')),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Mostra o indicador de carregamento até a resposta chegar; depois os textos, '
                  'condições e ações dentro usam os campos dela em "Respostas de API".',
                ),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: def?.className,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('API')),
                items: [
                  for (final a in _calls)
                    DropdownMenuItem(
                      value: a.className,
                      child: Text('${a.method}  ${a.name}', style: monoStyle()),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _call = v;
                  _args = '';
                }),
              ),
              const SizedBox(height: 12),
              if (def != null && def.variables.isNotEmpty)
                ApiArgsEditor(
                  key: ValueKey('api-args:${def.className}'),
                  api: def,
                  code: _args,
                  onChanged: (t) => setState(() => _args = t),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
        FilledButton(
          onPressed: def == null
              ? null
              : () => Navigator.pop(
                  context,
                  ApiQuery(
                    call: def.className,
                    args: _args,
                    // Same call: keep its name (texts read it); else a new one.
                    responseVar: widget.initial?.call == def.className
                        ? widget.initial!.responseVar
                        : '',
                  ),
                ),
          child: Text(tr('Salvar')),
        ),
      ],
    );
  }
}

class _PageQueryDialog extends StatefulWidget {
  const _PageQueryDialog({required this.ctrl, this.initial, this.page = true});
  final EditorController ctrl;
  final PageQuery? initial;

  /// The page's query (else a widget's).
  final bool page;

  @override
  State<_PageQueryDialog> createState() => _PageQueryDialogState();
}

class _PageQueryDialogState extends State<_PageQueryDialog> {
  late final _tables = widget.ctrl.supabaseTables.value;
  late final bool _ff = widget.ctrl.isFlutterFlowProject;
  late SupaTable? _table = _initialTable();
  late List<QueryFilter> _filters = [...?widget.initial?.filters];
  late String _order = widget.initial?.order ?? '';
  late bool _asc = widget.initial?.ascending ?? true;
  late bool _single = widget.initial?.single ?? false;
  late final _limit = TextEditingController(text: widget.initial?.limit?.toString() ?? '');
  late bool _realtime = widget.initial?.realtime ?? false;
  late bool _paged = widget.initial?.pageSize != null;
  late final _pageSize = TextEditingController(text: (widget.initial?.pageSize ?? 20).toString());

  SupaTable? _initialTable() {
    final q = widget.initial;
    if (q == null) return _tables.firstOrNull;
    return _tables
            .where(
              (t) => q.ffClass != null
                  ? (t.className ?? flutterFlowTableClass(t.name)) == q.ffClass
                  : t.name == q.table,
            )
            .firstOrNull ??
        _tables.firstOrNull;
  }

  @override
  void dispose() {
    _limit.dispose();
    _pageSize.dispose();
    super.dispose();
  }

  PageQuery? get _result {
    final t = _table;
    if (t == null) return null;
    final ffClass = _ff ? t.className ?? flutterFlowTableClass(t.name) : null;
    // A widget's rows are named in setWidgetQuery (after the widget).
    final rows = widget.initial?.rowsVar ?? pageRowsName(t.name, ff: _ff);
    return PageQuery(
      table: t.name,
      ffClass: ffClass,
      filters: [
        for (final f in _filters)
          if (f.column.isNotEmpty) f,
      ],
      order: _order,
      ascending: _asc,
      limit: _single || _paged ? null : int.tryParse(_limit.text.trim()),
      realtime: _realtime,
      // The column that tells rows apart: `id` when the table has it.
      primaryKey: t.columns.any((x) => x.name == 'id')
          ? 'id'
          : (t.columns.firstOrNull?.name ?? 'id'),
      pageSize: _single || !_paged
          ? null
          : (int.tryParse(_pageSize.text.trim()) ?? 20).clamp(1, 1000),
      rowsVar: rows,
      rowVar: !_single
          ? null
          : widget.initial?.rowVar ??
                (rows.endsWith('List') ? rows.substring(0, rows.length - 4) : _rowOf(rows)),
    );
  }

  static String _rowOf(String rows) =>
      rows.endsWith('Rows') ? '${rows.substring(0, rows.length - 4)}Row' : '${rows}Row';

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final cols = _table?.columns ?? const <SupaColumn>[];
    return AlertDialog(
      title: Text(widget.page ? tr('Consulta ao abrir a página') : tr('Consulta ao banco')),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.page
                    ? tr(
                        'A página mostra o indicador de carregamento até a consulta terminar; '
                        'depois as linhas ficam em "Consultas ao banco" para listas, tabelas, '
                        'textos e ações.',
                      )
                    : tr(
                        'O widget mostra o indicador de carregamento até a consulta terminar; '
                        'depois os textos, condições e ações dentro dele usam as linhas em '
                        '"Consultas ao banco".',
                      ),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<SupaTable>(
                initialValue: _table,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Tabela')),
                items: [
                  for (final t in _tables)
                    DropdownMenuItem(
                      value: t,
                      child: Text(t.name, style: monoStyle()),
                    ),
                ],
                onChanged: (t) => setState(() {
                  _table = t;
                  _filters = [];
                  _order = '';
                }),
              ),
              const SizedBox(height: 16),
              SectionLabel(tr('Filtros')),
              const SizedBox(height: 6),
              for (var i = 0; i < _filters.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          initialValue: cols.any((x) => x.name == _filters[i].column)
                              ? _filters[i].column
                              : null,
                          isExpanded: true,
                          isDense: true,
                          hint: Text(tr('coluna')),
                          items: [
                            for (final col in cols)
                              DropdownMenuItem(
                                value: col.name,
                                child: Text(col.name, style: monoStyle(size: 12)),
                              ),
                          ],
                          onChanged: (v) =>
                              setState(() => _filters[i] = _filters[i].copyWith(column: v ?? '')),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<FilterOp>(
                          initialValue: _filters[i].op,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            for (final op in FilterOp.values)
                              DropdownMenuItem(
                                value: op,
                                child: Text(op.label, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) =>
                              setState(() => _filters[i] = _filters[i].copyWith(op: v)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 4,
                        child: ValuePickerField(
                          value: _filters[i].value,
                          type:
                              cols
                                  .where((x) => x.name == _filters[i].column)
                                  .firstOrNull
                                  ?.dartType ??
                              'String',
                          onChanged: (v) =>
                              setState(() => _filters[i] = _filters[i].copyWith(value: v)),
                        ),
                      ),
                      IconButton(
                        iconSize: 16,
                        tooltip: tr('Remover filtro'),
                        onPressed: () => setState(() => _filters.removeAt(i)),
                        icon: const Icon(TablerIcons.x),
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: cols.isEmpty
                      ? null
                      : () => setState(
                          () => _filters.add(QueryFilter(cols.first.name, FilterOp.eq, '')),
                        ),
                  child: Text(tr('+ Adicionar filtro')),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _order,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: tr('Ordenar por')),
                      items: [
                        DropdownMenuItem(value: '', child: Text(tr('Sem ordem'))),
                        for (final col in cols)
                          DropdownMenuItem(
                            value: col.name,
                            child: Text(col.name, style: monoStyle(size: 12)),
                          ),
                      ],
                      onChanged: (v) => setState(() => _order = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (_order.isNotEmpty)
                    Expanded(
                      child: DropdownButtonFormField<bool>(
                        initialValue: _asc,
                        decoration: InputDecoration(labelText: tr('Direção')),
                        items: [
                          DropdownMenuItem(value: true, child: Text(tr('Crescente'))),
                          DropdownMenuItem(value: false, child: Text(tr('Decrescente'))),
                        ],
                        onChanged: (v) => setState(() => _asc = v ?? true),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              LoomSwitchTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _single,
                onChanged: (v) => setState(() => _single = v),
                title: Text(tr('Linha única'), style: const TextStyle(fontSize: 13)),
                subtitle: Text(
                  tr(
                    'Lê só a primeira linha e mostra cada coluna dela (ex.: os dados de um pedido).',
                  ),
                  style: TextStyle(fontSize: 11.5, color: c.textMuted),
                ),
              ),
              if (!_single) const SizedBox(height: 10),
              if (!_single && !_paged)
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: _limit,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('Limite de linhas'),
                      hintText: tr('sem limite'),
                    ),
                  ),
                ),
              if (!_single)
                LoomSwitchTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _paged,
                  onChanged: (v) => setState(() => _paged = v),
                  title: Text(tr('Carregar mais ao rolar'), style: const TextStyle(fontSize: 13)),
                  subtitle: Text(
                    tr(
                      'Lê as linhas aos poucos: quando a lista chega perto do fim, busca mais '
                      '(paginação infinita).',
                    ),
                    style: TextStyle(fontSize: 11.5, color: c.textMuted),
                  ),
                ),
              if (!_single && _paged)
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: _pageSize,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: tr('Linhas por vez')),
                  ),
                ),
              LoomSwitchTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _realtime,
                onChanged: (v) => setState(() => _realtime = v),
                title: Text(tr('Tempo real'), style: const TextStyle(fontSize: 13)),
                subtitle: Text(
                  tr(
                    'A tela muda sozinha quando alguém insere, altera ou exclui linhas '
                    '(Supabase Realtime: ative o Realtime da tabela no painel do Supabase).',
                  ),
                  style: TextStyle(fontSize: 11.5, color: c.textMuted),
                ),
              ),
              if (_realtime &&
                  (_filters.where((f) => f.column.isNotEmpty).length > 1 ||
                      _filters.any((f) => f.op == FilterOp.ilike)))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    tr(
                      'Em tempo real o Supabase aceita um filtro só, e sem "contém": fica o '
                      'primeiro filtro de comparação.',
                    ),
                    style: const TextStyle(fontSize: 11.5, color: Loom.warning),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
        FilledButton(
          onPressed: _table == null ? null : () => Navigator.pop(context, _result),
          child: Text(tr('Salvar')),
        ),
      ],
    );
  }
}
