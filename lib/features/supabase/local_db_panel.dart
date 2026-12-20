import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/database/local_db.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';

/// Banco de dados › Local (offline): tables kept in the device (Hive or
/// SQLite), edited here and used by the "Banco local" action block.
class LocalDbPanel extends ConsumerStatefulWidget {
  const LocalDbPanel({super.key});

  @override
  ConsumerState<LocalDbPanel> createState() => _LocalDbPanelState();
}

class _DraftTable {
  _DraftTable(String name, List<LocalDbField> fields)
    : name = TextEditingController(text: name),
      fields = [for (final f in fields) _DraftField(f.name, f.type)];
  final TextEditingController name;
  final List<_DraftField> fields;
}

class _DraftField {
  _DraftField(String name, this.type) : name = TextEditingController(text: name);
  final TextEditingController name;
  String type;
}

class _LocalDbPanelState extends ConsumerState<LocalDbPanel> {
  LocalDbEngine _engine = LocalDbEngine.hive;
  final _tables = <_DraftTable>[];
  bool _busy = false;
  String? _error;

  EditorController get _ctrl => ref.read(editorProvider.notifier);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _disposeDrafts();
    super.dispose();
  }

  void _disposeDrafts() {
    for (final t in _tables) {
      t.name.dispose();
      for (final f in t.fields) {
        f.name.dispose();
      }
    }
  }

  void _load() {
    final s = _ctrl.localDbSchema;
    _engine = s?.engine ?? LocalDbEngine.hive;
    _disposeDrafts();
    _tables
      ..clear()
      ..addAll([
        for (final t in s?.tables ?? const <LocalDbTable>[]) _DraftTable(t.name, t.fields),
      ]);
  }

  LocalDbSchema get _draft => LocalDbSchema(_engine, [
    for (final t in _tables)
      if (localDbName(t.name.text).isNotEmpty)
        LocalDbTable(localDbName(t.name.text), [
          for (final f in t.fields)
            if (localDbName(f.name.text).isNotEmpty) LocalDbField(localDbName(f.name.text), f.type),
        ]),
  ]);

  Future<void> _apply() async {
    final draft = _draft;
    final names = draft.tables.map((t) => t.name).toList();
    if (names.isEmpty) {
      setState(() => _error = tr('Crie pelo menos uma tabela com um nome.'));
      return;
    }
    if (names.toSet().length != names.length) {
      setState(() => _error = tr('Duas tabelas com o mesmo nome.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await _ctrl.applyLocalDb(draft);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = tr('Não achei a função main() em lib/main.dart.');
      _load();
    });
  }

  Future<void> _remove() async {
    final ok = await confirm(
      context,
      tr('Remover o banco local?'),
      tr(
        'O arquivo lib/local_db/local_db.dart e a abertura em main() saem do projeto. Os blocos '
        '"Banco local" das ações deixam de funcionar. Os dados já gravados nos aparelhos não '
        'são apagados.',
      ),
    );
    if (!ok) return;
    await _ctrl.removeLocalDb();
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    final current = _ctrl.localDbSchema;
    final web = _ctrl.hasPlatform('web');

    Widget card(Widget child) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: child,
    );
    Widget note(String t, {Color? color}) =>
        Text(t, style: TextStyle(fontSize: 12, color: color ?? c.textMuted));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel(tr('Tipo de banco')),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Segmented<LocalDbEngine>(
                  value: _engine,
                  onChanged: (e) => setState(() => _engine = e),
                  items: [for (final e in LocalDbEngine.values) Segment(e, Text(e.label))],
                ),
              ),
              const SizedBox(height: 8),
              note(switch (_engine) {
                LocalDbEngine.hive => tr(
                  'Hive: simples e rápido. Funciona em todas as plataformas, inclusive na web.',
                ),
                LocalDbEngine.sqlite => tr(
                  'SQLite: o banco SQL clássico. Android, iOS, Windows, macOS e Linux; não roda '
                  'na web.',
                ),
              }),
              if (_engine == LocalDbEngine.sqlite && web)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: note(
                    tr('O app tem a plataforma Web: lá o SQLite não funciona. Prefira o Hive.'),
                    color: Loom.warning,
                  ),
                ),
              if (current != null && current.engine != _engine)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: note(
                    tr(
                      'Trocar o tipo não leva os dados já gravados nos aparelhos para o novo banco.',
                    ),
                    color: Loom.warning,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final (i, t) in _tables.indexed) ...[
          card(_tableEditor(context, i, t)),
          const SizedBox(height: 12),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(
              () => _tables.add(
                _DraftTable(
                  _tables.isEmpty ? 'tarefas' : '',
                  _tables.isEmpty
                      ? const [LocalDbField('titulo', 'String'), LocalDbField('feita', 'bool')]
                      : const [LocalDbField('nome', 'String')],
                ),
              ),
            ),
            icon: const Icon(TablerIcons.plus, size: 16),
            label: Text(tr('Adicionar tabela')),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            FilledButton(
              onPressed: _busy ? null : _apply,
              child: Text(current == null ? tr('Criar banco local') : tr('Salvar e aplicar')),
            ),
            const SizedBox(width: 8),
            if (current != null)
              OutlinedButton(
                onPressed: _busy ? null : _remove,
                child: Text(tr('Remover banco local')),
              ),
            if (_busy) ...[
              const SizedBox(width: 12),
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ],
        ),
        if (_error != null) ...[const SizedBox(height: 8), note(_error!, color: Loom.error)],
        const SizedBox(height: 12),
        note(
          tr(
            'Gera lib/local_db/local_db.dart, abre o banco em main() e instala os pacotes. Nas '
            'ações, use o bloco "Banco local (offline)" para adicionar, ler, alterar e excluir '
            'linhas; a lista lida vai para uma Lista da tela.',
          ),
        ),
      ],
    );
  }

  Widget _tableEditor(BuildContext context, int index, _DraftTable t) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(TablerIcons.table, size: 16, color: c.textSecondary),
            const SizedBox(width: 8),
            SizedBox(
              width: 260,
              child: TextField(
                controller: t.name,
                style: monoStyle(size: 13),
                decoration: InputDecoration(isDense: true, hintText: tr('nome da tabela')),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: tr('Excluir tabela'),
              icon: const Icon(TablerIcons.trash, size: 18),
              onPressed: () => setState(() => _tables.removeAt(index)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const SizedBox(width: 24),
            Text('id', style: monoStyle(size: 12.5, color: c.textMuted)),
            const SizedBox(width: 12),
            Text(tr('número criado sozinho'), style: TextStyle(fontSize: 12, color: c.textMuted)),
          ],
        ),
        for (final (j, f) in t.fields.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 24),
            child: Row(
              children: [
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: f.name,
                    style: monoStyle(size: 12.5),
                    decoration: InputDecoration(isDense: true, hintText: tr('coluna')),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    initialValue: f.type,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(isDense: true),
                    items: [
                      for (final e in localDbTypes.entries)
                        DropdownMenuItem(value: e.key, child: Text(tr(e.value))),
                    ],
                    onChanged: (v) => setState(() => f.type = v ?? f.type),
                  ),
                ),
                IconButton(
                  tooltip: tr('Excluir coluna'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(TablerIcons.x, size: 16),
                  onPressed: () => setState(() => t.fields.removeAt(j)),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(left: 18, top: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => t.fields.add(_DraftField('', 'String'))),
              child: Text(tr('+ Adicionar coluna')),
            ),
          ),
        ),
      ],
    );
  }
}
