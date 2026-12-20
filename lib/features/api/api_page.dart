import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/api/api_codec.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../editor/widgets.dart';

/// Set by the command palette's "Adicionar: Chamada de API" (the tab
/// handles it when shown).
final apiAddRequest = ValueNotifier<bool>(false);

/// API: the project's API calls (FlutterFlow's api_calls.dart, or
/// Flutteryx's lib/api), edited and tested like FlutterFlow's API Calls.
class ApiPage extends ConsumerStatefulWidget {
  const ApiPage({super.key});

  @override
  ConsumerState<ApiPage> createState() => _ApiPageState();
}

class _ApiPageState extends ConsumerState<ApiPage> {
  String _q = '';

  @override
  void initState() {
    super.initState();
    apiAddRequest.addListener(_onAddRequest);
    // Asked before the tab existed (palette opens the tab, then asks).
    WidgetsBinding.instance.addPostFrameCallback((_) => _onAddRequest());
  }

  @override
  void dispose() {
    apiAddRequest.removeListener(_onAddRequest);
    super.dispose();
  }

  void _onAddRequest() {
    if (!mounted || !apiAddRequest.value) return;
    apiAddRequest.value = false;
    _add();
  }

  /// Class of the call being edited, or null for a new (unsaved) one.
  String? _selected;
  ApiCallDef? _draft;
  bool _dirty = false;
  String? _error;

  EditorController get _ctrl => ref.read(editorProvider.notifier);

  void _open(ApiCallDef c) => setState(() {
    _selected = c.className;
    _draft = c;
    _dirty = false;
    _error = null;
  });

  Future<void> _add() async {
    final supa = _ctrl.supabaseConfig != null;
    String? kind = 'blank';
    if (supa) {
      kind = await showMenu<String>(
        popUpAnimationStyle: LoomMotion.popupStyle,
        context: context,
        position: const RelativeRect.fromLTRB(320, 150, 0, 0),
        items: [
          PopupMenuItem(value: 'blank', height: 34, child: Text(tr('Chamada em branco'))),
          PopupMenuItem(
            value: 'supabase',
            height: 34,
            child: Text(tr('Tabela do Supabase (REST)')),
          ),
        ],
      );
    }
    if (kind == null || !mounted) return;
    if (kind == 'supabase') {
      final tables = _ctrl.supabaseTables.value.map((t) => t.name).toList();
      final table = await showTextInput(
        context,
        tr('Tabela do Supabase'),
        hint: tables.isEmpty ? tr('ex.: clientes') : tables.take(4).join(', '),
        action: tr('Criar'),
      );
      if (table == null || table.trim().isEmpty) return;
      final t = _ctrl.supabaseApiTemplate(table.trim());
      if (t != null) {
        setState(() {
          _selected = null;
          _draft = t;
          _dirty = true;
          _error = null;
        });
      }
      return;
    }
    final name = await showTextInput(
      context,
      tr('Nova chamada de API'),
      hint: tr('ex.: buscarClientes'),
      action: tr('Criar'),
    );
    final n = apiCallName(name ?? '');
    if (n.isEmpty) return;
    setState(() {
      _selected = null;
      _draft = ApiCallDef(name: n, url: 'https://');
      _dirty = true;
      _error = null;
    });
  }

  void _save() {
    final d = _draft;
    if (d == null) return;
    final e = _ctrl.saveApiCall(d);
    setState(() {
      _error = e;
      if (e == null) {
        _dirty = false;
        _selected = d.className;
        _draft = _ctrl.apiCalls.where((c) => c.className == d.className).firstOrNull ?? d;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    final calls = _ctrl.apiCalls;
    final q = _q.trim().toLowerCase();
    final shown = calls
        .where(
          (x) => q.isEmpty || x.name.toLowerCase().contains(q) || x.url.toLowerCase().contains(q),
        )
        .toList();
    // Keep the draft in sync with the file when it isn't being edited.
    if (!_dirty && _selected != null) {
      _draft = calls.where((x) => x.className == _selected).firstOrNull;
      if (_draft == null) _selected = null;
    }
    final draft = _draft;
    return Container(
      color: c.bg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 300,
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(right: BorderSide(color: c.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                  child: Row(
                    children: [
                      Text(
                        tr('Chamadas de API'),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: _add,
                        icon: const Icon(TablerIcons.plus, size: 16),
                        label: Text(tr('Adicionar')),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: SearchField(
                    hint: tr('Buscar API'),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    children: [
                      if (calls.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            tr('Nenhuma chamada ainda. Use "Adicionar" para conectar uma API.'),
                            style: TextStyle(color: c.textMuted, fontSize: 12.5),
                          ),
                        ),
                      for (final x in shown)
                        Material(
                          color: x.className == _selected ? c.selected : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(7),
                            onTap: () async {
                              if (_dirty &&
                                  !await confirm(
                                    context,
                                    tr('Descartar alterações?'),
                                    tr('A chamada aberta tem alterações não salvas.'),
                                  )) {
                                return;
                              }
                              _open(x);
                            },
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          x.name,
                                          style: const TextStyle(fontWeight: FontWeight.w600),
                                        ),
                                        Text(
                                          Uri.tryParse(x.url.split('?').first)?.host ?? x.url,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: monoStyle(size: 10.5, color: c.textDim),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _MethodBadge(x.method),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _ctrl.apiCallsPath == null
                        ? ''
                        : (_ctrl.apiCallsPath!.replaceAll('\\', '/').endsWith(flutterFlowApiFile)
                              ? flutterFlowApiFile
                              : flutteryxApiFile),
                    style: monoStyle(size: 10.5, color: c.textDim),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: draft == null
                ? Center(
                    child: Text(
                      tr('Escolha uma chamada à esquerda ou adicione uma nova.'),
                      style: TextStyle(color: c.textMuted),
                    ),
                  )
                : _ApiEditor(
                    key: ValueKey('${_selected ?? 'new'}:${draft.offset}'),
                    call: draft,
                    dirty: _dirty,
                    error: _error,
                    onChanged: (d) => setState(() {
                      _draft = d;
                      _dirty = true;
                    }),
                    onSave: _save,
                    onDiscard: () => setState(() {
                      _dirty = false;
                      _error = null;
                      if (_selected == null) _draft = null;
                    }),
                    onDelete: _selected == null
                        ? null
                        : () async {
                            if (await confirm(
                              context,
                              trf('Remover a API {0}?', [draft.name]),
                              tr('Os blocos que usam esta chamada deixam de compilar.'),
                            )) {
                              _ctrl.deleteApiCall(draft);
                              setState(() {
                                _selected = null;
                                _draft = null;
                              });
                            }
                          },
                  ),
          ),
        ],
      ),
    );
  }
}

class _MethodBadge extends StatelessWidget {
  const _MethodBadge(this.method);
  final String method;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: c.borderStrong),
      ),
      child: Text(method, style: monoStyle(size: 10.5, color: c.text2)),
    );
  }
}

enum _Tab { definition, test }

class _ApiEditor extends ConsumerStatefulWidget {
  const _ApiEditor({
    super.key,
    required this.call,
    required this.dirty,
    required this.onChanged,
    required this.onSave,
    required this.onDiscard,
    this.onDelete,
    this.error,
  });
  final ApiCallDef call;
  final bool dirty;
  final String? error;
  final ValueChanged<ApiCallDef> onChanged;
  final VoidCallback onSave;
  final VoidCallback onDiscard;
  final VoidCallback? onDelete;

  @override
  ConsumerState<_ApiEditor> createState() => _ApiEditorState();
}

class _ApiEditorState extends ConsumerState<_ApiEditor> {
  var _tab = _Tab.definition;
  final _testValues = <String, String>{};
  ApiTestResult? _result;
  bool _testing = false;

  ApiCallDef get c => widget.call;
  void _set(ApiCallDef d) => widget.onChanged(d);

  String _defaultTestValue(ApiVariable v) {
    final d = v.defaultValue.trim();
    if (d.length >= 2 && (d.startsWith("'") || d.startsWith('"'))) {
      return d.substring(1, d.length - 1);
    }
    return d;
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    final values = {
      for (final v in c.variables) v.name: _testValues[v.name] ?? _defaultTestValue(v),
    };
    final r = await testApiCall(c, values);
    if (mounted) {
      setState(() {
        _result = r;
        _testing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lc = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(24, 14, 16, 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: lc.border)),
          ),
          child: Row(
            children: [
              Text(c.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              Text(c.className, style: monoStyle(size: 11.5, color: lc.textMuted)),
              const SizedBox(width: 16),
              Segmented<_Tab>(
                height: 28,
                value: _tab,
                onChanged: (t) => setState(() => _tab = t),
                items: [
                  Segment(_Tab.definition, Text(tr('Definição'))),
                  Segment(_Tab.test, Text(tr('Resposta e teste'))),
                ],
              ),
              const Spacer(),
              if (widget.onDelete != null)
                IconButton(
                  tooltip: tr('Remover'),
                  icon: const Icon(TablerIcons.trash, size: 18),
                  onPressed: widget.onDelete,
                ),
              if (widget.dirty) ...[
                TextButton(onPressed: widget.onDiscard, child: Text(tr('Descartar'))),
                const SizedBox(width: 6),
              ],
              FilledButton(
                onPressed: widget.dirty ? widget.onSave : null,
                child: Text(tr('Salvar')),
              ),
            ],
          ),
        ),
        if (widget.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
            child: Text(widget.error!, style: const TextStyle(color: Loom.error)),
          ),
        Expanded(
          child: TabFade(
            tabKey: _tab,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              children: _tab == _Tab.definition ? _definition(lc) : _testTab(lc),
            ),
          ),
        ),
      ],
    );
  }

  Widget _label(String t) =>
      Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: SectionLabel(t));

  List<Widget> _definition(LoomColors lc) => [
    Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        SizedBox(
          width: 260,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label(tr('Nome da chamada')),
              SyncedTextField(
                value: c.name,
                onChanged: (v) {
                  final n = apiCallName(v);
                  if (n.isNotEmpty) _set(c.copyWith(name: n));
                },
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 130,
          child: DropdownButtonFormField<String>(
            initialValue: c.method,
            items: [
              for (final m in apiMethods)
                DropdownMenuItem(
                  value: m,
                  child: Text(m, style: monoStyle(size: 12.5)),
                ),
            ],
            onChanged: (m) => _set(c.copyWith(method: m)),
          ),
        ),
      ],
    ),
    _label(tr('URL')),
    SyncedTextField(
      value: c.url,
      monospace: true,
      hint: 'https://api.exemplo.com/v1/clientes/[id]',
      onChanged: (v) => _set(c.copyWith(url: v)),
    ),
    Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        tr('Use [variável] na URL, nos headers e nos parâmetros, e <variável> no corpo.'),
        style: TextStyle(color: lc.textMuted, fontSize: 11.5),
      ),
    ),
    _label(tr('Variáveis')),
    for (final (i, v) in c.variables.indexed)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Expanded(
              child: SyncedTextField(
                key: ValueKey('var$i'),
                value: v.name,
                hint: tr('nome'),
                monospace: true,
                onChanged: (t) => _set(
                  c.copyWith(
                    variables: [...c.variables]
                      ..[i] = ApiVariable(
                        apiCallName(t),
                        type: v.type,
                        defaultValue: v.defaultValue,
                      ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 120,
              child: DropdownButtonFormField<String>(
                key: ValueKey('vt$i${v.type}'),
                initialValue: v.type,
                isDense: true,
                items: [
                  for (final t in apiVariableTypes)
                    DropdownMenuItem(
                      value: t,
                      child: Text(t, style: monoStyle(size: 12)),
                    ),
                ],
                onChanged: (t) => _set(
                  c.copyWith(
                    variables: [...c.variables]
                      ..[i] = ApiVariable(
                        v.name,
                        type: t ?? 'String',
                        defaultValue: t == 'String' ? "''" : '',
                      ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SyncedTextField(
                key: ValueKey('vd$i'),
                value: v.defaultValue,
                hint: tr('valor padrão (código)'),
                monospace: true,
                onChanged: (t) => _set(
                  c.copyWith(
                    variables: [...c.variables]
                      ..[i] = ApiVariable(v.name, type: v.type, defaultValue: t),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: tr('Remover'),
              icon: Icon(TablerIcons.x, size: 16, color: lc.textMuted),
              onPressed: () => _set(c.copyWith(variables: [...c.variables]..removeAt(i))),
            ),
          ],
        ),
      ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () => _set(
          c.copyWith(
            variables: [
              ...c.variables,
              ApiVariable('variavel${c.variables.length + 1}', defaultValue: "''"),
            ],
          ),
        ),
        child: Text('+ ${tr('Adicionar variável')}'),
      ),
    ),
    _label('Headers'),
    ..._pairs(
      lc,
      c.headers,
      'Authorization',
      'Bearer [token]',
      (l) => _set(c.copyWith(headers: l)),
      tr('Adicionar header'),
    ),
    _label(tr('Parâmetros de consulta')),
    ..._pairs(
      lc,
      c.params,
      'page',
      '[pagina]',
      (l) => _set(c.copyWith(params: l)),
      tr('Adicionar parâmetro'),
    ),
    if (c.method != 'GET' && c.method != 'HEAD') ...[
      _label(tr('Corpo')),
      SizedBox(
        width: 260,
        child: DropdownButtonFormField<String>(
          initialValue: c.bodyType,
          isDense: true,
          items: [
            for (final t in apiBodyTypes)
              DropdownMenuItem(
                value: t,
                child: Text(t, style: monoStyle(size: 12)),
              ),
          ],
          onChanged: (t) => _set(c.copyWith(bodyType: t)),
        ),
      ),
      if (c.bodyType != 'NONE') ...[
        const SizedBox(height: 8),
        SyncedTextField(
          value: c.body,
          monospace: true,
          maxLines: 12,
          hint: '{\n  "nome": "<nome>",\n  "valor": <valor>\n}',
          onChanged: (t) => _set(c.copyWith(body: t)),
        ),
      ],
    ],
  ];

  List<Widget> _pairs(
    LoomColors lc,
    List<(String, String)> list,
    String keyHint,
    String valueHint,
    ValueChanged<List<(String, String)>> onChanged,
    String addLabel,
  ) => [
    for (final (i, (k, v)) in list.indexed)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            SizedBox(
              width: 220,
              child: SyncedTextField(
                key: ValueKey('$keyHint-k$i'),
                value: k,
                hint: keyHint,
                monospace: true,
                onChanged: (t) => onChanged([...list]..[i] = (t, v)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SyncedTextField(
                key: ValueKey('$keyHint-v$i'),
                value: v,
                hint: valueHint,
                monospace: true,
                onChanged: (t) => onChanged([...list]..[i] = (k, t)),
              ),
            ),
            IconButton(
              tooltip: tr('Remover'),
              icon: Icon(TablerIcons.x, size: 16, color: lc.textMuted),
              onPressed: () => onChanged([...list]..removeAt(i)),
            ),
          ],
        ),
      ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () => onChanged([...list, ('', '')]),
        child: Text('+ $addLabel'),
      ),
    ),
  ];

  List<Widget> _testTab(LoomColors lc) {
    final r = _result;
    final known = {for (final p in c.paths) p.path};
    final suggestions = r?.json == null
        ? const <(String, String)>[]
        : suggestJsonPaths(r!.json).where((s) => !known.contains(s.$1)).toList();
    final ok = r != null && r.status >= 200 && r.status < 300;
    return [
      if (c.variables.isNotEmpty) ...[
        SectionLabel(tr('Valores de teste')),
        const SizedBox(height: 6),
        for (final v in c.variables)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 180,
                  child: Text('${v.name}  (${v.type})', style: monoStyle(size: 12)),
                ),
                Expanded(
                  child: SyncedTextField(
                    value: _testValues[v.name] ?? _defaultTestValue(v),
                    monospace: true,
                    onChanged: (t) => _testValues[v.name] = t,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
      ],
      Row(
        children: [
          FilledButton.icon(
            onPressed: _testing ? null : _test,
            icon: const Icon(TablerIcons.player_play, size: 16),
            label: Text(tr('Testar chamada')),
          ),
          const SizedBox(width: 12),
          if (_testing)
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          if (r != null && !_testing) ...[
            StatusDot(color: ok ? Loom.success : Loom.error),
            const SizedBox(width: 8),
            Text(
              r.error ?? trf('Status {0} · {1} ms', [r.status, r.millis]),
              style: TextStyle(color: ok ? Loom.success : Loom.error, fontWeight: FontWeight.w600),
            ),
          ],
          if (c.method != 'GET')
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                tr('Atenção: o teste envia a requisição de verdade.'),
                style: TextStyle(color: lc.textMuted, fontSize: 11.5),
              ),
            ),
        ],
      ),
      if (r != null && r.error == null) ...[
        const SizedBox(height: 14),
        Row(
          children: [
            SectionLabel(tr('Resposta')),
            const Spacer(),
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: r.body)),
              child: Text(tr('Copiar')),
            ),
          ],
        ),
        Container(
          constraints: const BoxConstraints(maxHeight: 320),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: lc.code,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: lc.border),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              r.json == null ? r.body : const JsonEncoder.withIndent('  ').convert(r.json),
              style: monoStyle(size: 12),
            ),
          ),
        ),
      ],
      const SizedBox(height: 18),
      SectionLabel(tr('Campos da resposta'), count: c.paths.length),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Text(
          tr(
            'Cada campo vira uma função para ler a resposta nas ações, ex.: '
            'XCall.nome(resposta.jsonBody).',
          ),
          style: TextStyle(color: lc.textMuted, fontSize: 11.5),
        ),
      ),
      for (final (i, p) in c.paths.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: 180,
                child: SyncedTextField(
                  key: ValueKey('pn$i'),
                  value: p.name,
                  monospace: true,
                  onChanged: (t) => _set(
                    c.copyWith(
                      paths: [...c.paths]..[i] = ApiJsonPath(apiCallName(t), p.path, type: p.type),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SyncedTextField(
                  key: ValueKey('pp$i'),
                  value: p.path,
                  monospace: true,
                  onChanged: (t) => _set(
                    c.copyWith(paths: [...c.paths]..[i] = ApiJsonPath(p.name, t, type: p.type)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 120,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('pt$i${p.type}'),
                  initialValue: p.type,
                  isDense: true,
                  items: [
                    for (final t in apiPathTypes)
                      DropdownMenuItem(
                        value: t,
                        child: Text(t, style: monoStyle(size: 12)),
                      ),
                  ],
                  onChanged: (t) => _set(
                    c.copyWith(
                      paths: [...c.paths]..[i] = ApiJsonPath(p.name, p.path, type: t ?? 'String'),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: tr('Remover'),
                icon: Icon(TablerIcons.x, size: 16, color: lc.textMuted),
                onPressed: () => _set(c.copyWith(paths: [...c.paths]..removeAt(i))),
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => _set(
            c.copyWith(paths: [...c.paths, ApiJsonPath('campo${c.paths.length + 1}', r'$.')]),
          ),
          child: Text('+ ${tr('Adicionar campo')}'),
        ),
      ),
      if (suggestions.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          tr('Sugestões da última resposta (clique para adicionar):'),
          style: TextStyle(color: lc.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (path, type) in suggestions)
              ActionChip(
                label: Text('$path  $type', style: monoStyle(size: 11.5)),
                onPressed: () => _set(
                  c.copyWith(
                    paths: [
                      ...c.paths,
                      ApiJsonPath(pathGetterName(path), path, type: type),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    ];
  }
}
