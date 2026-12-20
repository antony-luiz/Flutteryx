import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/app_state/app_state_codec.dart';
import '../../core/codec/dart_writer.dart';
import '../../core/codec/expr_eval.dart';
import '../../core/model/loom_expr.dart';
import '../../core/parser/dart_parser.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../editor/widgets.dart';

import '../../app/i18n.dart';
import '../../app/icons.dart';

/// App State (`FFAppState` from FlutterFlow or Flutteryx's `AppState`):
/// variables, types, persistence and default values, edited directly in
/// `lib/app_state.dart`.
class AppStatePage extends ConsumerStatefulWidget {
  const AppStatePage({super.key});

  @override
  ConsumerState<AppStatePage> createState() => _AppStatePageState();
}

class _AppStatePageState extends ConsumerState<AppStatePage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    final ctrl = ref.read(editorProvider.notifier);
    final file = ctrl.appState;
    final path = ctrl.appStatePath;
    return Container(
      color: c.bg,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 16),
            child: file == null
                ? _empty(context)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionPageHeader(
                        icon: LoomIcons.data,
                        title: tr('Variáveis do app'),
                        subtitle: trf(
                          'Variáveis globais do app ({0}). Use em qualquer página com {1}().nome. As alterações vão direto para lib/app_state.dart; salve com Ctrl+S.',
                          [file.className, file.className],
                        ),
                        actions: [
                          if (path != null)
                            TextButton.icon(
                              onPressed: () => ctrl.openCodeFile(path),
                              icon: const Icon(TablerIcons.code, size: 15),
                              label: Text(tr('Ver código')),
                            ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              decoration: InputDecoration(
                                hintText: tr('Buscar variável…'),
                                prefixIcon: Icon(TablerIcons.search, size: 16),
                              ),
                              onChanged: (v) => setState(() => _q = v.toLowerCase()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          FilledButton.icon(
                            onPressed: () => _addDialog(context, file),
                            icon: const Icon(TablerIcons.plus, size: 16),
                            label: Text(tr('Adicionar variável')),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _header(c),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final v in file.vars)
                              if (_q.isEmpty || v.name.toLowerCase().contains(_q))
                                _VarRow(key: ValueKey(v.name), v: v),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionPageHeader(
        icon: LoomIcons.data,
        title: tr('Variáveis do app'),
        subtitle: tr(
          'As variáveis do estado do app são globais, vistas por todas as páginas (usuário logado, '
          'carrinho, tema escolhido…). O Flutteryx cria lib/app_state.dart com a classe '
          'AppState, sem pacotes extras, e liga o app no main.dart.',
        ),
      ),
      FilledButton.icon(
        onPressed: () => ref.read(editorProvider.notifier).enableAppState(),
        icon: const Icon(TablerIcons.plus, size: 16),
        label: Text(tr('Ativar estado do app')),
      ),
    ],
  );

  Widget _header(LoomColors c) {
    TextStyle st() => TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.textMuted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(flex: 3, child: Text(tr('Nome'), style: st())),
          Expanded(flex: 2, child: Text(tr('Tipo'), style: st())),
          SizedBox(width: 90, child: Text(tr('Persistida'), style: st())),
          Expanded(flex: 5, child: Text(tr('Valor padrão'), style: st())),
          const SizedBox(width: 40),
        ],
      ),
    );
  }

  Future<void> _addDialog(BuildContext context, AppStateFile file) async {
    final r = await showDialog<(String, String, String, bool)>(
      context: context,
      builder: (_) => _AddVarDialog(
        storage: file.storageName,
        canPersist: ref.read(editorProvider.notifier).appStateCanPersist,
        // The project's data types (FlutterFlow's "Data Types"), one or a list.
        types: [
          ...appStateTypes,
          for (final cls in ref.read(editorProvider.notifier).dataStructClasses)
            ...appStateStructTypes(cls),
        ],
      ),
    );
    if (r == null) return;
    ref.read(editorProvider.notifier).appStateAdd(r.$1, r.$2, r.$3, persisted: r.$4);
  }
}

class _VarRow extends ConsumerStatefulWidget {
  const _VarRow({super.key, required this.v});
  final AppStateVar v;

  @override
  ConsumerState<_VarRow> createState() => _VarRowState();
}

class _VarRowState extends ConsumerState<_VarRow> {
  Timer? _debounce;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _set(String src, {bool now = false}) {
    _debounce?.cancel();
    void run() => ref.read(editorProvider.notifier).appStateSetDefault(widget.v.name, src);
    if (now) {
      run();
    } else {
      _debounce = Timer(const Duration(milliseconds: 400), run);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final v = widget.v;
    // A list editor grows downwards: keep name/type on its first line.
    final list = _listElementType(v.type) != null;
    Widget top(Widget w) => list ? Padding(padding: const EdgeInsets.only(top: 9), child: w) : w;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        crossAxisAlignment: list ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: top(SelectableText(v.name, style: const TextStyle(fontWeight: FontWeight.w600))),
          ),
          Expanded(
            flex: 2,
            child: top(Text(v.type, style: const TextStyle(fontWeight: FontWeight.w600))),
          ),
          SizedBox(
            width: 90,
            child: top(
              Text(
                v.persisted ? tr('sim') : tr('não'),
                style: TextStyle(color: v.persisted ? Loom.success : c.textMuted),
              ),
            ),
          ),
          Expanded(flex: 5, child: _valueEditor(context)),
          SizedBox(
            width: 40,
            child: IconButton(
              tooltip: tr('Remover variável'),
              icon: Icon(TablerIcons.trash, size: 17, color: LoomColors.of(context).textDim),
              onPressed: () => _remove(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _valueEditor(BuildContext context) {
    final v = widget.v;
    final expr = v.defaultSource.isEmpty ? null : parseExpression(v.defaultSource);
    final value = evalExpr(expr, const EvalEnv());
    switch (v.type) {
      case 'String':
        if (expr is ExprLiteral && value is String) {
          return SyncedTextField(value: value, onChanged: (t) => _set(DartWriter.string(t)));
        }
      case 'bool':
        return Align(
          alignment: Alignment.centerLeft,
          child: Checkbox(
            value: value == true,
            onChanged: (b) => _set(b == true ? 'true' : 'false', now: true),
          ),
        );
      case 'int':
      case 'double':
        if (value is num) {
          return NumberField(
            value: value,
            integer: v.type == 'int',
            onChanged: (n) {
              if (n == null) return;
              _set(v.type == 'int' ? '${n.toInt()}' : n.toDouble().toString());
            },
          );
        }
    }
    // Lists of plain values: one field per item, like FlutterFlow.
    final elem = _listElementType(v.type);
    if (elem != null &&
        (v.defaultSource.isEmpty ||
            (expr is ExprList && expr.elements.every((e) => e is ExprLiteral)))) {
      final items = expr is ExprList
          ? [for (final e in expr.elements) (e as ExprLiteral).value]
          : <Object?>[];
      return _ListValueEditor(
        name: v.name,
        type: v.type,
        elementType: elem,
        items: items,
        onChanged: (list, {now = false}) => _set(_listSource(elem, list), now: now),
      );
    }
    // Dates, colors, structs and computed lists: edited as Dart code.
    return SyncedTextField(
      value: v.defaultSource,
      monospace: true,
      maxLines: v.isList ? 4 : 1,
      errorText: _error,
      onChanged: (t) {
        if (parseExpression(t) == null) {
          setState(() => _error = S.invalidCode);
          return;
        }
        if (_error != null) setState(() => _error = null);
        _set(t.trim());
      },
    );
  }

  Future<void> _remove(BuildContext context) async {
    final ctrl = ref.read(editorProvider.notifier);
    final usages = ctrl.appStateUsagesOf(widget.v.name);
    final total = usages.values.fold(0, (a, b) => a + b);
    final body = usages.isEmpty
        ? tr('A variável não é usada em nenhum arquivo.')
        : trf('Ela é usada {0} vez(es) em: {1}{2}.\nEsses usos vão deixar de compilar.', [
            total,
            usages.keys.take(6).join(', '),
            usages.length > 6 ? '…' : '',
          ]);
    if (await confirm(context, trf('Remover {0}?', [widget.v.name]), body)) {
      ctrl.appStateRemove(widget.v.name);
    }
  }
}

/// `List<String>` → `String`; null for lists of anything but plain values.
String? _listElementType(String type) {
  final m = RegExp(r'^List<(String|int|double|bool)>$').firstMatch(type);
  return m?.group(1);
}

String _itemSource(String elem, Object? value) => switch (elem) {
  'String' => DartWriter.string('${value ?? ''}'),
  'bool' => value == true ? 'true' : 'false',
  'int' => '${(value as num?)?.toInt() ?? 0}',
  _ => ((value as num?) ?? 0).toDouble().toString(),
};

/// FlutterFlow's layout: one item per line.
String _listSource(String elem, List<Object?> items) {
  if (items.isEmpty) return '[]';
  if (items.length == 1) return '[${_itemSource(elem, items.single)}]';
  return '[\n${[for (final i in items) '    ${_itemSource(elem, i)}'].join(',\n')}\n  ]';
}

class _ListValueEditor extends StatefulWidget {
  const _ListValueEditor({
    required this.name,
    required this.type,
    required this.elementType,
    required this.items,
    required this.onChanged,
  });
  final String name;
  final String type;
  final String elementType;
  final List<Object?> items;
  final void Function(List<Object?> items, {bool now}) onChanged;

  @override
  State<_ListValueEditor> createState() => _ListValueEditorState();
}

class _ListValueEditorState extends State<_ListValueEditor> {
  static final _open = <String>{};
  late List<Object?> _items = [...widget.items];

  String get _id => widget.name;
  bool get _expanded => _open.contains(_id);

  @override
  void didUpdateWidget(_ListValueEditor old) {
    super.didUpdateWidget(old);
    // Undo/redo or a code edit changed the list under us.
    if (!listEquals(widget.items, _items)) _items = [...widget.items];
  }

  void _emit({bool now = false}) => widget.onChanged([..._items], now: now);

  Object? get _blank => switch (widget.elementType) {
    'String' => '',
    'bool' => false,
    'int' => 0,
    _ => 0.0,
  };

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _expanded ? _open.remove(_id) : _open.add(_id)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Icon(TablerIcons.list, size: 15, color: c.textMuted),
                const SizedBox(width: 8),
                Text(widget.type, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                Text(
                  '${_items.length} ${_items.length == 1 ? 'item' : 'itens'}',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
                const Spacer(),
                Icon(
                  _expanded ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                  size: 18,
                  color: c.textMuted,
                ),
              ],
            ),
          ),
        ),
        if (_expanded) ...[
          for (var i = 0; i < _items.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      trf('Item {0}', [i + 1]),
                      style: TextStyle(color: c.textMuted, fontSize: 11),
                    ),
                  ),
                  Expanded(child: _itemField(i)),
                  IconButton(
                    tooltip: tr('Remover item'),
                    icon: Icon(TablerIcons.trash, size: 16, color: c.textDim),
                    onPressed: () {
                      setState(() => _items.removeAt(i));
                      _emit(now: true);
                    },
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  setState(() => _items.add(_blank));
                  _emit(now: true);
                },
                icon: const Icon(TablerIcons.plus, size: 15),
                label: Text(tr('Adicionar item')),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _itemField(int i) {
    final value = _items[i];
    switch (widget.elementType) {
      case 'bool':
        return Align(
          alignment: Alignment.centerLeft,
          child: Checkbox(
            value: value == true,
            onChanged: (b) {
              setState(() => _items[i] = b == true);
              _emit(now: true);
            },
          ),
        );
      case 'int':
      case 'double':
        return NumberField(
          value: (value as num?) ?? 0,
          integer: widget.elementType == 'int',
          onChanged: (n) {
            if (n == null) return;
            _items[i] = n;
            _emit();
          },
        );
      default:
        return SyncedTextField(
          value: '${value ?? ''}',
          onChanged: (t) {
            _items[i] = t;
            _emit();
          },
        );
    }
  }
}

class _AddVarDialog extends StatefulWidget {
  const _AddVarDialog({required this.storage, required this.canPersist, required this.types});
  final String? storage;
  final List<String> types;

  /// Whether a type can be persisted (the Flutteryx AppState gets
  /// shared_preferences on the first persisted variable).
  final bool Function(String type) canPersist;

  @override
  State<_AddVarDialog> createState() => _AddVarDialogState();
}

class _AddVarDialogState extends State<_AddVarDialog> {
  final _name = TextEditingController();
  // Text variables are typed without quotes; the code gets them.
  final _value = TextEditingController();
  String _type = 'String';
  bool _persisted = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9]*$').hasMatch(name)) {
      setState(() => _error = tr('Nome inválido: use letras e números, começando por letra.'));
      return;
    }
    final value = _type == 'String' ? DartWriter.string(_value.text) : _value.text.trim();
    if (parseExpression(value) == null) {
      setState(() => _error = trf('Valor padrão: {0}.', [S.invalidCode]));
      return;
    }
    Navigator.pop(context, (name, _type, value, _persisted));
  }

  @override
  Widget build(BuildContext context) {
    final canPersist = widget.canPersist(_type);
    return AlertDialog(
      title: Text(tr('Nova variável do estado do app')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('Nome'), hintText: 'ex.: usuarioLogado'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: InputDecoration(labelText: tr('Tipo')),
              items: [for (final t in widget.types) DropdownMenuItem(value: t, child: Text(t))],
              onChanged: (t) => setState(() {
                _type = t!;
                _value.text = _type == 'String' ? '' : defaultFor(_type);
                if (!widget.canPersist(_type)) _persisted = false;
              }),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _value,
              style: _type == 'String'
                  ? null
                  : const TextStyle(fontFamily: loomMono, fontFamilyFallback: loomMonoFallback),
              decoration: InputDecoration(
                labelText: _type == 'String'
                    ? tr('Valor padrão (texto)')
                    : tr('Valor padrão (Dart)'),
                hintText: _type == 'String' ? tr('ex.: Olá') : null,
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _persisted,
              onChanged: canPersist ? (b) => setState(() => _persisted = b ?? false) : null,
              title: Text(
                canPersist
                    ? trf('Persistir no dispositivo ({0})', [
                        widget.storage ?? 'shared_preferences',
                      ])
                    : tr('Persistir (não disponível para este tipo)'),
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
