import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/database/supabase_gen.dart';
import '../../core/supabase/supabase_codec.dart';
import '../../app/links.dart';
import '../editor/editor_controller.dart';
import '../editor/widgets.dart';

import '../../app/i18n.dart';

/// Banco de dados › Supabase: connection (automatic with an access token,
/// or URL + anon key), tables, and the code to use them in the app.
class SupabasePanel extends ConsumerStatefulWidget {
  const SupabasePanel({super.key});

  @override
  ConsumerState<SupabasePanel> createState() => _SupabasePanelState();
}

class _SupabasePanelState extends ConsumerState<SupabasePanel> {
  bool _manual = false;
  String? _table;
  String _q = '';
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<String?> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final e = await job();
    if (mounted) {
      setState(() {
        _busy = false;
        _error = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    final ctrl = ref.read(editorProvider.notifier);
    final cfg = ctrl.supabaseConfig;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr(
                  'Banco Postgres com login, arquivos e tempo real. As ações "Consulta Supabase" e o '
                  'código gerado das tabelas usam este esquema.',
                ),
                style: TextStyle(color: c.textMuted),
              ),
            ),
            if (_busy)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (cfg != null)
          _card(c, _connected(c, cfg))
        else ...[
          _card(c, _AutoConnect(busy: _busy, run: _run)),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _manual = !_manual),
              child: Text(
                _manual ? tr('Esconder conexão manual') : tr('Prefiro colar a URL e a anon key'),
              ),
            ),
          ),
          if (_manual) _card(c, _ConnectForm(onConnect: _connect)),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, style: const TextStyle(color: Loom.error)),
          ),
        const SizedBox(height: 20),
        if (cfg != null) _schema(c),
      ],
    );
  }

  Future<void> _connect(String url, String key) =>
      _run(() => ref.read(editorProvider.notifier).connectSupabase(url, key));

  Widget _card(LoomColors c, Widget child) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: c.surface,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: c.border),
    ),
    child: child,
  );

  Widget _connected(LoomColors c, SupabaseConfig cfg) {
    final ctrl = ref.read(editorProvider.notifier);
    final ff = cfg.kind == SupabaseConfigKind.flutterFlow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(TablerIcons.circle_check, color: Loom.success),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trf('Conectado a {0}', [cfg.host]),
                    style: const TextStyle(color: Loom.success, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    trf('Anon key {0} · {1}', [
                      cfg.maskedKey,
                      ff ? 'configurado pelo FlutterFlow' : 'lib/supabase_config.dart',
                    ]),
                    style: TextStyle(fontSize: 11.5, color: c.textMuted),
                  ),
                ],
              ),
            ),
            if (!ff)
              TextButton(
                onPressed: () async {
                  final r = await showDialog<(String, String)>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: Text(tr('Trocar projeto Supabase')),
                      content: SizedBox(
                        width: 460,
                        child: _ConnectForm(
                          initialUrl: cfg.url,
                          onConnect: (u, k) async => Navigator.pop(context, (u, k)),
                        ),
                      ),
                    ),
                  );
                  if (r != null) await _connect(r.$1, r.$2);
                },
                child: Text(tr('Trocar projeto')),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _updateSchema(ask: !ctrl.hasSupabaseToken),
              icon: const Icon(TablerIcons.refresh, size: 16),
              label: Text(tr('Atualizar esquema')),
            ),
            if (ctrl.hasSupabaseToken)
              TextButton(
                onPressed: () => setState(ctrl.forgetSupabaseToken),
                child: Text(tr('Esquecer token')),
              ),
            ValueListenableBuilder(
              valueListenable: ctrl.supabaseSchemaSource,
              builder: (context, src, _) =>
                  Text(src, style: TextStyle(color: c.textMuted, fontSize: 12)),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _updateSchema({required bool ask}) async {
    final ctrl = ref.read(editorProvider.notifier);
    String? token;
    if (ask) {
      token = await showDialog<String>(context: context, builder: (_) => const _TokenDialog());
      if (token == null) return;
    }
    await _run(() => ctrl.refreshSupabaseSchema(token: token));
  }

  Widget _schema(LoomColors c) {
    final ctrl = ref.read(editorProvider.notifier);
    return ValueListenableBuilder<List<SupaTable>>(
      valueListenable: ctrl.supabaseTables,
      builder: (context, tables, _) {
        if (tables.isEmpty) {
          return _card(
            c,
            Text(
              tr(
                'Nenhuma tabela carregada. Clique em "Atualizar esquema" e informe um token de acesso '
                'pessoal do Supabase para ler as tabelas.',
              ),
              style: TextStyle(color: c.textMuted),
            ),
          );
        }
        final q = _q.trim().toLowerCase();
        final shown = tables.where((t) => q.isEmpty || t.name.toLowerCase().contains(q)).toList();
        final sel = tables.where((t) => t.name == _table).firstOrNull ?? tables.first;
        final ff = ctrl.supabaseConfig?.kind == SupabaseConfigKind.flutterFlow;
        final usage = Row(
          children: [
            Expanded(
              child: Text(
                ff
                    ? tr(
                        'Usar no app: as tabelas já têm código gerado pelo FlutterFlow (lib/backend/supabase).',
                      )
                    : tr(
                        'Usar no app: "Gerar código" cria uma classe por tabela em lib/database/supabase, '
                        'com listar, buscar por id, inserir, atualizar, apagar e tempo real.',
                      ),
                style: TextStyle(color: c.textMuted, fontSize: 12.5),
              ),
            ),
            if (!ff) ...[
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: () => ctrl.generateSupabaseCode(tables),
                icon: const Icon(TablerIcons.code, size: 16),
                label: Text(trf('Gerar código de todas ({0})', [tables.length])),
              ),
            ],
          ],
        );
        final box = SizedBox(
          height: 520,
          child: _card(
            c,
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 260,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        tr('Tabelas'),
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                      const SizedBox(height: 8),
                      SearchField(
                        hint: tr('Pesquisar tabela'),
                        onChanged: (v) => setState(() => _q = v),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final t in shown)
                              InkWell(
                                onTap: () => setState(() => _table = t.name),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  decoration: BoxDecoration(
                                    color: t == sel ? c.surface2 : null,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(TablerIcons.table, size: 15, color: c.textMuted),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(t.name)),
                                      Text(
                                        '${t.columns.length}',
                                        style: TextStyle(fontSize: 11, color: c.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                VerticalDivider(color: c.border, width: 28),
                Expanded(child: _columns(c, sel, ff: ff)),
              ],
            ),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [usage, const SizedBox(height: 10), box],
        );
      },
    );
  }

  Widget _columns(LoomColors c, SupaTable t, {required bool ff}) {
    final ctrl = ref.read(editorProvider.notifier);
    final has = ctrl.hasSupabaseTableCode(t);
    TextStyle head() => TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(t.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(width: 10),
            if (t.className != null)
              Text(
                t.className!,
                style: TextStyle(
                  fontFamily: loomMono,
                  fontFamilyFallback: loomMonoFallback,
                  fontSize: 12,
                  color: c.textMuted,
                ),
              ),
            const Spacer(),
            IconButton(
              tooltip: tr('Copiar nome da tabela'),
              icon: const Icon(TablerIcons.copy, size: 15),
              onPressed: () => Clipboard.setData(ClipboardData(text: t.name)),
            ),
            if (!ff) ...[
              IconButton(
                tooltip: tr('Copiar exemplo de uso'),
                icon: const Icon(TablerIcons.code_dots, size: 16),
                onPressed: () => Clipboard.setData(ClipboardData(text: supabaseUsageExample(t))),
              ),
              const SizedBox(width: 4),
              OutlinedButton(
                onPressed: () => ctrl.generateSupabaseCode([t]),
                child: Text(has ? tr('Atualizar código') : tr('Gerar código')),
              ),
            ],
          ],
        ),
        if (!ff)
          Text(
            has
                ? trf('Código em {0}', [supabaseTableFile(t.name)])
                : tr('Sem código gerado ainda.'),
            style: monoStyle(size: 11, color: has ? Loom.success : c.textMuted),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(flex: 4, child: Text(tr('Coluna'), style: head())),
            Expanded(flex: 3, child: Text(tr('Tipo Dart'), style: head())),
            Expanded(flex: 3, child: Text(tr('Tipo PostgreSQL'), style: head())),
            SizedBox(width: 90, child: Text(tr('Obrigatória'), style: head())),
          ],
        ),
        Divider(color: c.border),
        Expanded(
          child: ListView(
            children: [
              for (final col in t.columns)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: Row(
                          children: [
                            if (col.isPrimaryKey)
                              Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Tooltip(
                                  message: tr('Chave primária'),
                                  child: Icon(TablerIcons.key, size: 14, color: Loom.violet),
                                ),
                              ),
                            Flexible(
                              child: Text(
                                col.name,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(flex: 3, child: Text(col.dartType)),
                      Expanded(
                        flex: 3,
                        child: Text(col.pgType, style: TextStyle(color: c.textMuted)),
                      ),
                      SizedBox(width: 90, child: Text(col.isRequired ? tr('sim') : tr('não'))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Automatic connection: an access token lists the account's projects and
/// one click writes the configuration, adds the package and reads tables.
class _AutoConnect extends ConsumerStatefulWidget {
  const _AutoConnect({required this.busy, required this.run});
  final bool busy;
  final Future<void> Function(Future<String?> Function() job) run;

  @override
  ConsumerState<_AutoConnect> createState() => _AutoConnectState();
}

class _AutoConnectState extends ConsumerState<_AutoConnect> {
  late final _token = TextEditingController(
    text: ref.read(editorProvider.notifier).supabaseAccountToken ?? '',
  );
  List<SupaProject>? _projects;

  @override
  void initState() {
    super.initState();
    // A token saved on this computer: list the projects.
    if (_token.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _list());
    }
  }

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _list() => widget.run(() async {
    final ctrl = ref.read(editorProvider.notifier);
    final (list, error) = await ctrl.supabaseProjects(_token.text);
    if (mounted) setState(() => _projects = error == null ? list : null);
    return error;
  });

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final projects = _projects;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Conectar ao Supabase'), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          tr(
            'Cole um token de acesso da sua conta do Supabase: o Flutteryx lista seus projetos e, '
            'ao escolher um, configura o app, instala o pacote e lê as tabelas.',
          ),
          style: TextStyle(color: c.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _token,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('Token de acesso (sbp_…)')),
                onSubmitted: (_) => _list(),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: () => openUrl(supabaseTokensUrl), child: Text(tr('Gerar token'))),
            const SizedBox(width: 4),
            OutlinedButton(
              onPressed: widget.busy ? null : _list,
              child: Text(tr('Ver meus projetos')),
            ),
          ],
        ),
        if (projects != null) ...[
          const SizedBox(height: 14),
          SectionLabel(tr('Seus projetos'), count: projects.length),
          const SizedBox(height: 6),
          if (projects.isEmpty)
            Text(
              tr('Nenhum projeto nesta conta. Crie um em supabase.com.'),
              style: TextStyle(color: c.textMuted),
            ),
          for (final pr in projects)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.border),
              ),
              child: Row(
                children: [
                  StatusDot(
                    color: pr.status.isEmpty || pr.status.startsWith('ACTIVE')
                        ? Loom.success
                        : Loom.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(pr.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          '${pr.ref}.supabase.co${pr.region.isEmpty ? '' : ' · ${pr.region}'}',
                          style: monoStyle(size: 11, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: widget.busy
                        ? null
                        : () => widget.run(() => ctrl.connectSupabaseProject(pr, _token.text)),
                    child: Text(tr('Conectar')),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() {
                ctrl.forgetSupabaseAccount();
                _token.clear();
                _projects = null;
              }),
              child: Text(tr('Esquecer token neste computador')),
            ),
          ),
        ],
      ],
    );
  }
}

/// URL + anon key.
class _ConnectForm extends StatefulWidget {
  const _ConnectForm({required this.onConnect, this.initialUrl = ''});
  final Future<void> Function(String url, String key) onConnect;
  final String initialUrl;

  @override
  State<_ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<_ConnectForm> {
  late final _url = TextEditingController(text: widget.initialUrl);
  final _key = TextEditingController();
  bool _show = false;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Conectar ao Supabase'), style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          tr(
            'No painel do Supabase: Project Settings › API. Copie a Project URL e a chave "anon public". '
            'Nunca use a service_role aqui: ela vai dentro do app.',
          ),
          style: TextStyle(color: c.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _url,
          decoration: InputDecoration(
            labelText: tr('Project URL'),
            hintText: 'https://abcd.supabase.co',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _key,
          obscureText: !_show,
          decoration: InputDecoration(
            labelText: tr('Anon key (public)'),
            suffixIcon: IconButton(
              icon: Icon(_show ? TablerIcons.eye_off : TablerIcons.eye, size: 16),
              onPressed: () => setState(() => _show = !_show),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: () => widget.onConnect(_url.text, _key.text),
            icon: const Icon(TablerIcons.link, size: 16),
            label: Text(tr('Conectar')),
          ),
        ),
      ],
    );
  }
}

class _TokenDialog extends StatefulWidget {
  const _TokenDialog();

  @override
  State<_TokenDialog> createState() => _TokenDialogState();
}

class _TokenDialogState extends State<_TokenDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return AlertDialog(
      title: Text(tr('Token de acesso do Supabase')),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'Para ler as tabelas, o Supabase pede um token de acesso pessoal: em supabase.com, '
                'clique no seu avatar › Account preferences › Access Tokens › Generate new token.\n\n'
                'O token fica guardado só neste computador (não vai para o projeto) e é usado apenas '
                'para ler o esquema.',
              ),
              style: TextStyle(color: c.textMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _c,
              autofocus: true,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('Token (sbp_…)')),
              onSubmitted: (_) => Navigator.pop(context, _c.text),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
        FilledButton(
          onPressed: () => Navigator.pop(context, _c.text),
          child: Text(tr('Ler esquema')),
        ),
      ],
    );
  }
}
