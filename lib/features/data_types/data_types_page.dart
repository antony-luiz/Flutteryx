import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/edits/data_types.dart';
import '../editor/editor_controller.dart';

/// Tipos de dados: the structs (a record with named fields, like "Cliente")
/// and enums (a fixed list of names, like "Status") of the app. They become
/// types for state variables, parameters and other data types.
class DataTypesPage extends ConsumerStatefulWidget {
  const DataTypesPage({super.key});

  @override
  ConsumerState<DataTypesPage> createState() => _DataTypesPageState();
}

/// A type or enum by name, or a new one (null name), chosen in the Dados menu.
class DataTypeChoice {
  DataTypeChoice(this.name, {required this.isEnum});
  final String? name;
  final bool isEnum;
}

/// The type or enum open in Tipos de dados (null: none, the intro shows).
final dataTypeChoice = ValueNotifier<DataTypeChoice?>(null);

class _Draft {
  _Draft.struct(DataStruct? s)
    : isEnum = false,
      original = s?.name,
      name = TextEditingController(text: s?.name ?? ''),
      values = TextEditingController(),
      fields = [for (final f in s?.fields ?? const <DataField>[]) _FieldDraft(f)];
  _Draft.enumOf(DataEnum? e)
    : isEnum = true,
      original = e?.name,
      name = TextEditingController(text: e?.name ?? ''),
      values = TextEditingController(text: (e?.values ?? const []).join('\n')),
      fields = [];

  final bool isEnum;

  /// Name it has in the project (null: not created yet).
  final String? original;
  final TextEditingController name;

  /// Enum values, one per line.
  final TextEditingController values;
  final List<_FieldDraft> fields;

  void dispose() {
    name.dispose();
    values.dispose();
    for (final f in fields) {
      f.name.dispose();
    }
  }
}

class _FieldDraft {
  _FieldDraft(DataField? f)
    : name = TextEditingController(text: f?.name ?? ''),
      type = f?.type ?? 'String',
      isList = f?.isList ?? false;
  final TextEditingController name;
  String type;
  bool isList;
}

class _DataTypesPageState extends ConsumerState<DataTypesPage> {
  late final _ctrl = ref.read(editorProvider.notifier);
  _Draft? _draft;
  String? _error;

  @override
  void initState() {
    super.initState();
    dataTypeChoice.addListener(_onChoice);
    _onChoice();
  }

  @override
  void dispose() {
    dataTypeChoice.removeListener(_onChoice);
    _draft?.dispose();
    super.dispose();
  }

  /// Opens what the Dados menu chose.
  void _onChoice() {
    final ch = dataTypeChoice.value;
    if (ch == null) {
      _draft?.dispose();
      setState(() {
        _draft = null;
        _error = null;
      });
      return;
    }
    if (ch.isEnum) {
      final e = _ctrl.dataEnums.where((e) => e.name == ch.name).firstOrNull;
      if (ch.name != null && e == null) return _clear();
      _open(_Draft.enumOf(e));
    } else {
      final st = _ctrl.dataStructs.where((s) => s.name == ch.name).firstOrNull;
      if (ch.name != null && st == null) return _clear();
      _open(_Draft.struct(st));
    }
  }

  /// A choice left from before (the type is gone): back to the intro.
  void _clear() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (dataTypeChoice.value != null) dataTypeChoice.value = null;
  });

  void _open(_Draft d) {
    _draft?.dispose();
    setState(() {
      _draft = d;
      _error = null;
    });
  }

  void _save() {
    final d = _draft;
    if (d == null) return;
    final name = typeNameOf(d.name.text);
    final String? error;
    if (d.isEnum) {
      final values = [
        for (final l in d.values.text.split(RegExp(r'[\n,]')))
          if (l.trim().isNotEmpty) fieldNameOf(l),
      ];
      error = _ctrl.saveDataEnum(DataEnum(name, values), oldName: d.original);
      if (error == null) dataTypeChoice.value = DataTypeChoice(name, isEnum: true);
    } else {
      final fields = [
        for (final f in d.fields)
          if (f.name.text.trim().isNotEmpty)
            DataField(fieldNameOf(f.name.text), f.type, isList: f.isList),
      ];
      error = _ctrl.saveDataStruct(DataStruct(name, fields), oldName: d.original);
      if (error == null) dataTypeChoice.value = DataTypeChoice(name, isEnum: false);
    }
    setState(() => _error = error);
  }

  void _delete() {
    final d = _draft;
    if (d == null) return;
    if (d.original != null) {
      d.isEnum ? _ctrl.deleteDataEnum(d.original!) : _ctrl.deleteDataStruct(d.original!);
    }
    dataTypeChoice.value = null;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(editorProvider.select((s) => s.revision));
    final d = _draft;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: d == null ? _intro() : _editor(context, d, _ctrl.dataStructs, _ctrl.dataEnums),
        ),
      ),
    );
  }

  /// Nothing chosen: what types and enums are, and how to create one.
  Widget _intro() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionPageHeader(
        icon: TablerIcons.braces,
        title: tr('Tipos de dados'),
        subtitle: tr(
          'Um tipo de dados junta vários campos num só valor (um Cliente com nome, '
          'telefone e data). Um enum é uma lista fixa de opções (Status: aberto, '
          'fechado). Depois de criados, eles aparecem como tipo nas variáveis de '
          'estado e nos parâmetros.',
        ),
      ),
      Row(
        children: [
          FilledButton.icon(
            onPressed: () => dataTypeChoice.value = DataTypeChoice(null, isEnum: false),
            icon: const Icon(TablerIcons.plus, size: 16),
            label: Text(tr('Adicionar tipo')),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => dataTypeChoice.value = DataTypeChoice(null, isEnum: true),
            icon: const Icon(TablerIcons.plus, size: 16),
            label: Text(tr('Adicionar enum')),
          ),
        ],
      ),
    ],
  );

  Widget _editor(BuildContext context, _Draft d, List<DataStruct> structs, List<DataEnum> enums) {
    final c = LoomColors.of(context);
    final ff = _ctrl.isFlutterFlowProject;
    // What a field can be: the basic types, and in plain projects the other
    // data types and enums too.
    final types = [
      ...scalarTypes,
      if (!ff) ...[
        for (final s in structs)
          if (s.name != d.original) s.name,
        for (final e in enums) e.name,
      ],
    ];
    final cls = d.isEnum || d.name.text.trim().isEmpty
        ? typeNameOf(d.name.text)
        : structClass(typeNameOf(d.name.text), flutterFlow: ff);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionPageHeader(
          icon: d.isEnum ? TablerIcons.list : TablerIcons.braces,
          title: d.isEnum
              ? (d.original == null ? tr('Novo enum') : tr('Enum'))
              : (d.original == null ? tr('Novo tipo de dados') : tr('Tipo de dados')),
          subtitle: d.isEnum
              ? tr('Uma lista fixa de opções (Status: aberto, fechado).')
              : tr('Vários campos juntos num só valor (um Cliente com nome e telefone).'),
        ),
        SectionLabel(tr('NOME')),
        const SizedBox(height: 6),
        TextField(
          controller: d.name,
          style: monoStyle(size: 13),
          decoration: InputDecoration(hintText: d.isEnum ? 'Status' : 'Cliente'),
          onChanged: (_) => setState(() {}),
        ),
        if (cls.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              trf('No código: {0}', [cls]),
              style: monoStyle(size: 11, color: c.textMuted),
            ),
          ),
        const SizedBox(height: 20),
        if (d.isEnum) ...[
          SectionLabel(tr('VALORES (UM POR LINHA)')),
          const SizedBox(height: 6),
          TextField(
            controller: d.values,
            style: monoStyle(size: 13),
            minLines: 4,
            maxLines: 12,
            decoration: const InputDecoration(hintText: 'aberto\nfechado'),
          ),
        ] else ...[
          SectionLabel(tr('CAMPOS')),
          const SizedBox(height: 6),
          for (final f in d.fields)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: f.name,
                      style: monoStyle(size: 13),
                      decoration: InputDecoration(hintText: tr('nome do campo')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('${identityHashCode(f)}:${f.type}'),
                      initialValue: types.contains(f.type) ? f.type : null,
                      isExpanded: true,
                      hint: Text(f.type),
                      items: [
                        for (final t in types)
                          DropdownMenuItem(
                            value: t,
                            child: Text(t, style: monoStyle(size: 12.5)),
                          ),
                      ],
                      onChanged: (t) => setState(() => f.type = t ?? f.type),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: tr('Vários valores (lista)'),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: f.isList,
                          onChanged: (v) => setState(() => f.isList = v ?? false),
                        ),
                        Text(tr('Lista'), style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Remover campo'),
                    icon: const Icon(TablerIcons.x, size: 16),
                    onPressed: () => setState(() {
                      d.fields.remove(f);
                      f.name.dispose();
                    }),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => d.fields.add(_FieldDraft(null))),
              child: Text(tr('+ Adicionar campo')),
            ),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, style: const TextStyle(color: Loom.error, fontSize: 12.5)),
          ),
        const SizedBox(height: 18),
        Row(
          children: [
            FilledButton(onPressed: _save, child: Text(tr('Salvar'))),
            const SizedBox(width: 10),
            if (d.original != null)
              OutlinedButton(onPressed: _delete, child: Text(tr('Apagar')))
            else
              OutlinedButton(
                onPressed: () {
                  d.dispose();
                  setState(() => _draft = null);
                },
                child: Text(tr('Cancelar')),
              ),
          ],
        ),
      ],
    );
  }
}
