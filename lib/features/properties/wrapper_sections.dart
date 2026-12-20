import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/codec/dart_writer.dart';
import '../../core/codec/expr_eval.dart';
import '../../core/edits/data_binding.dart';
import '../../core/edits/data_table_codec.dart';
import '../../core/edits/form_codec.dart';
import '../../core/edits/responsive.dart';
import '../../core/edits/text_field_format.dart';
import '../../core/edits/text_field_init.dart';
import '../../core/edits/wrappers.dart';
import '../../core/model/loom_expr.dart';
import '../../core/model/loom_node.dart';
import '../../core/schema/widget_schema.dart';
import '../../core/supabase/supabase_codec.dart';
import '../actions/flow_editor.dart' show ConditionBuilder, ValuePickerField;
import '../editor/editor_controller.dart';
import '../editor/widgets.dart';
import 'color_picker.dart';
import 'data_binding_ui.dart';
import 'properties_panel.dart' show AlignmentEditor, EdgeInsetsEditor;

import '../../app/i18n.dart';

/// Settings that live in hidden wrappers around [node] (FlutterFlow shows
/// them on the widget): visibility condition, opacity, expansion, padding.
List<Widget> wrapperSections(BuildContext context, WidgetRef ref, LoomNode node) {
  final ctrl = ref.read(editorProvider.notifier);
  final outer = outerNode(node);
  final parent = outer.parent;
  final inFlex =
      parent != null &&
      const {'Row', 'Column', 'Flex'}.contains(parent.baseType) &&
      outer.parentSlot == 'children';
  // Widgets with their own `padding` (Container…) keep it in Layout.
  final ownPadding = specFor(node.type)?.prop('padding') != null;
  final kinds = widgetKindsOf(node.type);
  return [
    // One widget, several looks (Divisor horizontal / vertical…).
    if (kinds != null)
      Section(
        key: ValueKey('kind:${node.id}:${node.type}'),
        title: tr('Tipo'),
        tab: InspectorTab.style,
        children: [
          Segmented<String>(
            expand: true,
            value: node.type,
            onChanged: (t) => ctrl.swapWidgetType(node.id, t),
            items: [for (final (t, label) in kinds) Segment(t, Text(tr(label)))],
          ),
        ],
      ),
    // FlutterFlow's "Generate Dynamic Children".
    if (node.type == 'ListView.builder')
      Section(
        key: ValueKey('list-data:${node.id}'),
        title: tr('Dados da lista'),
        tab: InspectorTab.data,
        children: [ListDataSection(node: node)],
      ),
    // Where the calendar keeps the picked day (read anywhere on the page).
    if (node.type == 'AppCalendar')
      Section(
        key: ValueKey('cal-state:${node.id}'),
        title: tr('Data selecionada'),
        tab: InspectorTab.data,
        children: [_CalendarState(node: node, ctrl: ctrl)],
      ),
    // What the text field accepts and where its text is kept.
    if (node.type == 'TextField' || node.type == 'TextFormField')
      Section(
        key: ValueKey('text-field:${node.id}'),
        title: tr('Campo de texto'),
        tab: InspectorTab.data,
        children: [_TextFieldSection(node: node, ctrl: ctrl)],
      ),
    // FlutterFlow's border of a text field: normal, focused, error.
    if (node.type == 'TextField' || node.type == 'TextFormField')
      Section(
        key: ValueKey('field-border:${node.id}'),
        title: tr('Borda do campo'),
        tab: InspectorTab.style,
        children: [_FieldBorderSection(node: node, ctrl: ctrl)],
      ),
    // What a form field accepts (checked by "Validar formulário").
    if (node.type == 'TextFormField')
      Section(
        key: ValueKey('validation:${node.id}:${node.props['validator']?.source}'),
        title: tr('Validação'),
        tab: InspectorTab.data,
        children: [_Validation(node: node, ctrl: ctrl)],
      ),
    // FlutterFlow's "Scrollable" of a Row/Column.
    if (node.baseType == 'Row' || node.baseType == 'Column')
      Section(
        key: ValueKey('scroll:${node.id}'),
        title: tr('Rolagem'),
        tab: InspectorTab.layout,
        children: [_Scroll(node: node, ctrl: ctrl)],
      ),
    // The table of Adicionar: where its rows come from and its columns.
    if (node.type == 'AppDataTable') ...[
      Section(
        key: ValueKey('table-data:${node.id}'),
        title: tr('Dados da tabela'),
        tab: InspectorTab.data,
        children: [ListDataSection(node: node, table: true)],
      ),
      Section(
        key: ValueKey('table-cols:${node.id}'),
        title: tr('Colunas da tabela'),
        tab: InspectorTab.data,
        children: [_AppTableColumns(node: node, ctrl: ctrl)],
      ),
    ],
    Section(
      key: ValueKey('vis:${node.id}'),
      title: tr('Visibilidade'),
      tab: InspectorTab.layout,
      children: [_Visibility(node: node, ctrl: ctrl)],
    ),
    if (inFlex)
      Section(
        key: ValueKey('flex:${node.id}'),
        title: tr('Expansão'),
        tab: InspectorTab.layout,
        children: [_Flex(node: node, ctrl: ctrl)],
      ),
    Section(
      key: ValueKey('align:${node.id}'),
      title: tr('Alinhamento no pai'),
      tab: InspectorTab.layout,
      children: [_Align(node: node, ctrl: ctrl)],
    ),
    // The native table: its columns (title + row field).
    if (node.type == 'PaginatedDataTable')
      Section(
        key: ValueKey('table:${node.id}'),
        title: tr('Colunas da tabela'),
        tab: InspectorTab.data,
        children: [_TableColumns(node: node, ctrl: ctrl)],
      ),
    // FlutterFlow's "Blur": rounded corners from a hidden ClipRRect.
    if (node.type == 'BackdropFilter')
      Section(
        key: ValueKey('blur:${node.id}'),
        title: tr('Arredondamento'),
        tab: InspectorTab.style,
        children: [_BlurRadius(node: node, ctrl: ctrl)],
      ),
    // FlutterFlow's "Elevation": a shadow from a hidden Material.
    if (node.baseType == 'Container' || wrapperOf(node, WrapperKind.elevation) != null)
      Section(
        key: ValueKey('elev:${node.id}'),
        title: tr('Elevação (sombra)'),
        tab: InspectorTab.style,
        children: [_Elevation(node: node, ctrl: ctrl)],
      ),
    if (!ownPadding)
      Section(
        key: ValueKey('pad:${node.id}'),
        title: tr('Padding'),
        tab: InspectorTab.layout,
        children: [_WrapperPadding(node: node, ctrl: ctrl)],
      ),
    Section(
      key: ValueKey('more:${node.id}'),
      title: tr('Mais opções'),
      tab: InspectorTab.advanced,
      children: [_MoreOptions(node: node, ctrl: ctrl)],
    ),
  ];
}

/// Widgets offered once in Adicionar whose look switches in the panel:
/// the kinds of [type] (type, label), or null.
List<(String, String)>? widgetKindsOf(String type) {
  for (final group in widgetKindGroups) {
    if (group.any((k) => k.$1 == type)) return group;
  }
  return null;
}

const widgetKindGroups = <List<(String, String)>>[
  [('Divider', 'Horizontal'), ('VerticalDivider', 'Vertical')],
  [('CircularProgressIndicator', 'Circular'), ('LinearProgressIndicator', 'Barra')],
  [('Text', 'Normal'), ('SelectableText', 'Selecionável')],
  [('Checkbox', 'Só a caixa'), ('CheckboxListTile', 'Com texto ao lado')],
  [('Switch', 'Só a chave'), ('SwitchListTile', 'Com texto ao lado')],
];

/// Options any widget can have, kept in hidden wrappers: a tip on hover,
/// the mouse cursor, a fixed proportion, its place in a Stack; rounded
/// corners for an image, shrink-to-fit for a text.
class _MoreOptions extends StatelessWidget {
  const _MoreOptions({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  String _arg(WrapperKind kind, String name) {
    final w = wrapperOf(node, kind);
    return w?.props[name]?.source ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final image = node.type.startsWith('Image.');
    final text = node.baseType == 'Text';
    final outer = outerNode(node);
    final inStack =
        outer.parent?.type == 'Stack' || wrapperOf(node, WrapperKind.positioned) != null;
    final tip = _arg(WrapperKind.tooltip, 'message');
    final tipText = RegExp(r"^'(.*)'$").firstMatch(tip)?[1] ?? tip;
    final cursor = _arg(WrapperKind.cursor, 'cursor');
    const cursors = {
      '': 'Padrão',
      'SystemMouseCursors.click': 'Mãozinha (clicável)',
      'SystemMouseCursors.text': 'Texto',
      'SystemMouseCursors.move': 'Mover',
      'SystemMouseCursors.forbidden': 'Proibido',
    };
    double? num(String s) => double.tryParse(s.trim());
    String? fmt(double? v) => v == null ? null : DartWriter.number(v);
    const sides = {
      'top': 'Distância do topo',
      'left': 'Distância da esquerda',
      'right': 'Distância da direita',
      'bottom': 'Distância de baixo',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldRow(
          label: tr('Dica'),
          child: SyncedTextField(
            key: ValueKey('tip:${node.id}'),
            value: tipText,
            hint: tr('Texto ao passar o mouse'),
            onChanged: (t) => ctrl.setWrapperArgs(node.id, WrapperKind.tooltip, 'Tooltip', {
              'message': t.trim().isEmpty ? null : DartWriter.string(t),
            }),
          ),
        ),
        FieldRow(
          label: tr('Cursor'),
          child: DropdownButtonFormField<String>(
            key: ValueKey('cursor:${node.id}:$cursor'),
            initialValue: cursors.containsKey(cursor) ? cursor : '',
            isDense: true,
            isExpanded: true,
            items: [
              for (final e in cursors.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(tr(e.value), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => ctrl.setWrapperArgs(node.id, WrapperKind.cursor, 'MouseRegion', {
              'cursor': v == null || v.isEmpty ? null : v,
            }),
          ),
        ),
        if (!inStack)
          FieldRow(
            label: tr('Proporção'),
            child: NumberField(
              key: ValueKey('aspect:${node.id}'),
              value: num(_arg(WrapperKind.aspect, 'aspectRatio')),
              hint: tr('ex.: 1.78 (16:9)'),
              onChanged: (v) => ctrl.setWrapperArgs(node.id, WrapperKind.aspect, 'AspectRatio', {
                'aspectRatio': v == null || v <= 0 ? null : fmt(v.toDouble()),
              }),
            ),
          ),
        // Rotation in degrees (written in radians, as Flutter takes it).
        FieldRow(
          label: tr('Girar (graus)'),
          child: NumberField(
            key: ValueKey('rotate:${node.id}'),
            value: switch (num(_arg(WrapperKind.rotate, 'angle'))) {
              final r? => double.parse((r * 180 / math.pi).toStringAsFixed(1)),
              null => null,
            },
            hint: '0',
            onChanged: (v) => ctrl.setWrapperArgs(node.id, WrapperKind.rotate, 'Transform.rotate', {
              'angle': v == null || v == 0
                  ? null
                  : fmt(double.parse((v * math.pi / 180).toStringAsFixed(4))),
            }),
          ),
        ),
        FieldRow(
          label: tr('Ampliar / reduzir'),
          child: NumberField(
            key: ValueKey('scale:${node.id}'),
            value: num(_arg(WrapperKind.scale, 'scale')),
            hint: tr('1 = normal'),
            onChanged: (v) => ctrl.setWrapperArgs(node.id, WrapperKind.scale, 'Transform.scale', {
              'scale': v == null || v <= 0 || v == 1 ? null : fmt(v.toDouble()),
            }),
          ),
        ),
        FieldRow(
          label: tr('Zoom com os dedos'),
          child: Align(
            alignment: Alignment.centerLeft,
            child: LoomSwitch(
              value: wrapperOf(node, WrapperKind.zoom) != null,
              onChanged: (v) => v
                  ? ctrl.setWrapperArgs(node.id, WrapperKind.zoom, 'InteractiveViewer', const {
                      'minScale': '1',
                      'maxScale': '4',
                    })
                  : ctrl.removeWrapper(node.id, WrapperKind.zoom),
            ),
          ),
        ),
        if (image && wrapperOf(node, WrapperKind.circle) == null)
          FieldRow(
            label: tr('Cantos arredondados'),
            child: NumberField(
              key: ValueKey('img-radius:${node.id}'),
              value: num(
                RegExp(r'circular\(([\d.]+)\)')
                        .firstMatch(_arg(WrapperKind.imageRadius, 'borderRadius'))?[1] ??
                    '',
              ),
              hint: '0',
              onChanged: (v) => ctrl.setWrapperArgs(node.id, WrapperKind.imageRadius, 'ClipRRect', {
                'borderRadius': v == null || v <= 0
                    ? null
                    : 'BorderRadius.circular(${fmt(v.toDouble())})',
              }),
            ),
          ),
        if (text)
          FieldRow(
            label: tr('Encolher para caber'),
            child: Align(
              alignment: Alignment.centerLeft,
              child: LoomSwitch(
                value: wrapperOf(node, WrapperKind.textFit) != null,
                onChanged: (v) => v
                    ? ctrl.setWrapperArgs(node.id, WrapperKind.textFit, 'FittedBox', const {})
                    : ctrl.removeWrapper(node.id, WrapperKind.textFit),
              ),
            ),
          ),
        if (inStack)
          for (final side in sides.entries)
            FieldRow(
              label: tr(side.value),
              child: NumberField(
                key: ValueKey('pos:${node.id}:${side.key}'),
                value: num(_arg(WrapperKind.positioned, side.key)),
                hint: tr('vazio = solto'),
                onChanged: (v) {
                  final now = {
                    for (final x in sides.keys) x: fmt(num(_arg(WrapperKind.positioned, x))),
                  };
                  now[side.key] = v == null ? null : fmt(v.toDouble());
                  ctrl.setWrapperArgs(node.id, WrapperKind.positioned, 'Positioned', now);
                },
              ),
            ),
      ],
    );
  }
}

class _Visibility extends StatelessWidget {
  const _Visibility({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final cond = wrapperOf(node, WrapperKind.condition);
    // The responsive part (sizes) apart from the ordinary condition.
    final parts = splitResponsive(ctrl.wrapperConditionOf(node.id));
    final resp = parts.responsive;
    final hasCondition = cond != null && parts.rest.isNotEmpty;
    final condText = parts.rest;
    final op = wrapperOf(node, WrapperKind.opacity);
    Widget size(IconData icon, String tip, bool on, Responsive next) => Tooltip(
      message: on ? trf('Visível: {0}', [tip]) : trf('Oculto: {0}', [tip]),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => ctrl.setResponsive(node.id, next),
        child: Container(
          width: 34,
          height: 30,
          margin: const EdgeInsets.only(left: 4),
          decoration: BoxDecoration(
            color: on ? c.surface2 : null,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: on ? c.borderStrong : c.border),
          ),
          child: Icon(icon, size: 17, color: on ? c.text : c.textDim),
        ),
      ),
    );
    final opValue = (num.tryParse(op?.props['opacity']?.source ?? '') ?? 1).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(tr('Condicional'), style: TextStyle(color: c.text2)),
            ),
            LoomSwitch(
              value: hasCondition,
              onChanged: (on) => ctrl.setVisibleCondition(node.id, on ? 'true' : null),
            ),
          ],
        ),
        if (cond != null && hasCondition) ...[
          ConditionBuilder(
            identity: '${cond.id}:cond',
            value: condText,
            onChanged: (v) => ctrl.setVisibleCondition(node.id, v),
          ),
          const SizedBox(height: 4),
          Text(
            tr('O widget só aparece quando a condição é verdadeira.'),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
          const SizedBox(height: 8),
        ],
        // FlutterFlow's "Responsive": the screen sizes it shows on.
        Row(
          children: [
            Expanded(
              child: Text(tr('Responsiva'), style: TextStyle(color: c.text2)),
            ),
            size(
              TablerIcons.device_mobile,
              tr('celular'),
              resp.phone,
              resp.copyWith(phone: !resp.phone),
            ),
            size(
              TablerIcons.device_ipad,
              tr('tablet'),
              resp.tablet,
              resp.copyWith(tablet: !resp.tablet),
            ),
            size(
              TablerIcons.device_tablet,
              tr('tablet deitado'),
              resp.tabletLandscape,
              resp.copyWith(tabletLandscape: !resp.tabletLandscape),
            ),
            size(
              TablerIcons.device_desktop,
              tr('computador'),
              resp.desktop,
              resp.copyWith(desktop: !resp.desktop),
            ),
          ],
        ),
        if (!resp.all)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tr('Desmarcado: o widget fica oculto nesse tamanho de tela.'),
              style: TextStyle(fontSize: 11.5, color: c.textMuted),
            ),
          ),
        const SizedBox(height: 8),
        FieldRow(
          label: tr('Opacidade'),
          labelWidth: 80,
          child: Row(
            children: [
              Expanded(
                child: Slider(
                  value: opValue.clamp(0, 1),
                  divisions: 20,
                  onChanged: (v) => ctrl.setWrapperOpacity(node.id, v),
                ),
              ),
              SizedBox(
                width: 58,
                child: NumberField(
                  value: opValue,
                  onChanged: (n) {
                    if (n != null) ctrl.setWrapperOpacity(node.id, n.toDouble());
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TableColumns extends StatelessWidget {
  const _TableColumns({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final cols = tableColumns(node);
    void set(List<TableColumn> next) => ctrl.setTableColumns(node.id, next);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Título de cada coluna e o campo da linha que ela mostra (ex.: nome).'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < cols.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: SyncedTextField(
                    key: ValueKey('${node.id}:t$i'),
                    value: cols[i].title,
                    hint: tr('Título'),
                    onChanged: (t) => set([...cols]..[i] = (title: t, field: cols[i].field)),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SyncedTextField(
                    key: ValueKey('${node.id}:f$i'),
                    value: cols[i].field,
                    hint: tr('campo'),
                    monospace: true,
                    onChanged: (f) => set([...cols]..[i] = (title: cols[i].title, field: f.trim())),
                  ),
                ),
                IconButton(
                  tooltip: tr('Remover coluna'),
                  icon: const Icon(TablerIcons.x, size: 14),
                  onPressed: cols.length <= 1 ? null : () => set([...cols]..removeAt(i)),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => set([...cols, (title: tr('Coluna'), field: 'campo')]),
            child: Text('+ ${tr('Adicionar coluna')}'),
          ),
        ),
      ],
    );
  }
}

/// Columns of an AppDataTable: title and the row field each one shows
/// (a column of the database table when the rows come from one).
class _AppTableColumns extends StatelessWidget {
  const _AppTableColumns({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  static List<String> _strings(LoomExpr? e) => [
    if (e is ExprList)
      for (final x in e.elements)
        if (x is ExprLiteral && x.value is String) x.value! as String else x.source,
  ];

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final titles = _strings(node.props['columns']?.value);
    final fields = _strings(node.props['fields']?.value);
    final n = titles.length > fields.length ? titles.length : fields.length;
    String at(List<String> l, int i) => i < l.length ? l[i] : '';
    final ts = [for (var i = 0; i < n; i++) at(titles, i)];
    final fs = [for (var i = 0; i < n; i++) at(fields, i)];
    void set(List<String> t, List<String> f) => ctrl.setAppTableColumns(node.id, t, f);
    // Columns of the database table the rows come from.
    final source = ctrl.boundTableSource(node.id);
    final dbColumns = source is ListFromTable
        ? [
            for (final t in ctrl.supabaseTables.value)
              if (t.name == source.table ||
                  (source.ffClass != null &&
                      (t.className ?? flutterFlowTableClass(t.name)) == source.ffClass))
                for (final col in t.columns) col.name,
          ]
        : const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Título de cada coluna e o campo da linha que ela mostra (ex.: nome).'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < n; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: SyncedTextField(
                    key: ValueKey('${node.id}:at$i'),
                    value: ts[i],
                    hint: tr('Título'),
                    onChanged: (t) => set([...ts]..[i] = t, fs),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: dbColumns.isNotEmpty
                      ? DropdownButtonFormField<String>(
                          key: ValueKey('${node.id}:af$i:${fs[i]}'),
                          initialValue: dbColumns.contains(fs[i]) ? fs[i] : null,
                          isExpanded: true,
                          isDense: true,
                          hint: Text(fs[i].isEmpty ? tr('campo') : fs[i]),
                          items: [
                            for (final col in dbColumns)
                              DropdownMenuItem(
                                value: col,
                                child: Text(
                                  col,
                                  style: monoStyle(),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (f) => set(ts, [...fs]..[i] = f ?? fs[i]),
                        )
                      : SyncedTextField(
                          key: ValueKey('${node.id}:af$i'),
                          value: fs[i],
                          hint: tr('campo'),
                          monospace: true,
                          onChanged: (f) => set(ts, [...fs]..[i] = f.trim()),
                        ),
                ),
                IconButton(
                  tooltip: tr('Remover coluna'),
                  icon: const Icon(TablerIcons.x, size: 14),
                  onPressed: n <= 1 ? null : () => set([...ts]..removeAt(i), [...fs]..removeAt(i)),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () {
              final next = dbColumns.where((col) => !fs.contains(col)).firstOrNull;
              set([...ts, next ?? tr('Coluna')], [...fs, next ?? 'campo']);
            },
            child: Text('+ ${tr('Adicionar coluna')}'),
          ),
        ),
      ],
    );
  }
}

/// Scrolling of a Row/Column (a hidden SingleChildScrollView).
class _Scroll extends StatelessWidget {
  const _Scroll({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final on = wrapperOf(node, WrapperKind.scroll) != null;
    final row = node.baseType == 'Row';
    // Expanded/Flexible children can't share an endless scroll space.
    final flexKids = node.children.any(
      (k) => hiddenWrapperKind(k) == WrapperKind.flex || k.type == 'Spacer',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                row ? tr('Rolar na horizontal') : tr('Rolar na vertical'),
                style: TextStyle(color: c.text2),
              ),
            ),
            LoomSwitch(value: on, onChanged: (v) => ctrl.setWrapperScroll(node.id, v)),
          ],
        ),
        Text(
          on && flexKids
              ? tr(
                  'Atenção: filhos com Expandir/Flexível ou Spacer não funcionam dentro de uma rolagem.',
                )
              : tr('Quando o conteúdo não cabe, ele rola em vez de cortar.'),
          style: TextStyle(fontSize: 11.5, color: on && flexKids ? Loom.warning : c.textMuted),
        ),
      ],
    );
  }
}

/// The page field that keeps the day picked in a calendar.
class _CalendarState extends StatelessWidget {
  const _CalendarState({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final field = ctrl.calendarStateOf(node.id);
    if (field == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Guarde o dia escolhido para usar em textos, condições e ações da tela toda.'),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => ctrl.wireCalendarState(node.id),
              child: Text(tr('+ Guardar data selecionada')),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(field, style: monoStyle(color: c.accent)),
        const SizedBox(height: 4),
        Text(
          tr('Disponível em "Estado dos widgets" em qualquer texto, condição ou ação desta tela.'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
      ],
    );
  }
}

class _BlurRadius extends StatelessWidget {
  const _BlurRadius({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final w = wrapperOf(node, WrapperKind.blurClip);
    final src = w?.props['borderRadius']?.source ?? '';
    final r = double.tryParse(RegExp(r'circular\(\s*([\d.]+)').firstMatch(src)?[1] ?? '') ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldRow(
          label: tr('Raio'),
          labelWidth: 80,
          child: NumberField(
            value: r,
            onChanged: (v) => ctrl.setBlurRadius(node.id, (v ?? 0).toDouble()),
          ),
        ),
        if (w == null)
          Text(
            tr('Sem arredondamento, o blur cobre toda a área do pai.'),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
      ],
    );
  }
}

class _Align extends StatelessWidget {
  const _Align({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final w = wrapperOf(node, WrapperKind.align);
    final src = w?.props['alignment'];
    // `Align()` without `alignment:` is centered.
    final value = w == null
        ? null
        : src == null
        ? Alignment.center
        : evalExpr(src.value, const EvalEnv());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            AlignmentEditor(
              value: value is Alignment ? value : null,
              onChanged: (a) => ctrl.setWrapperAlign(node.id, a),
            ),
            const SizedBox(width: 12),
            if (w != null)
              TextButton(
                onPressed: () => ctrl.setWrapperAlign(node.id, null),
                child: Text(tr('Nenhum')),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          tr('Onde o widget fica no espaço que o pai dá a ele.'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
      ],
    );
  }
}

class _Elevation extends StatelessWidget {
  const _Elevation({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final w = wrapperOf(node, WrapperKind.elevation);
    final value = (num.tryParse(w?.props['elevation']?.source ?? '') ?? 0).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldRow(
          label: tr('Elevação'),
          labelWidth: 80,
          child: Row(
            children: [
              Expanded(
                child: Slider(
                  value: value.clamp(0, 30),
                  max: 30,
                  divisions: 30,
                  onChanged: (v) => ctrl.setWrapperElevation(node.id, v.roundToDouble()),
                ),
              ),
              SizedBox(
                width: 58,
                child: NumberField(
                  value: value,
                  onChanged: (n) => ctrl.setWrapperElevation(node.id, (n ?? 0).toDouble()),
                ),
              ),
            ],
          ),
        ),
        Text(
          tr('Sombra que acompanha o arredondamento do widget (0 = sem sombra).'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
      ],
    );
  }
}

class _Flex extends StatelessWidget {
  const _Flex({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final w = wrapperOf(node, WrapperKind.flex);
    final flex = int.tryParse(w?.props['flex']?.source ?? '') ?? 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmented<String?>(
          items: [
            Segment(
              null,
              Text(tr('Nenhuma'), overflow: TextOverflow.ellipsis),
              tooltip: tr('Tamanho do próprio widget'),
            ),
            Segment(
              tr('Flexible'),
              Text(tr('Flexível'), overflow: TextOverflow.ellipsis),
              tooltip: tr('Flexible: ocupa até o espaço livre'),
            ),
            Segment(
              tr('Expanded'),
              Text(tr('Expandir'), overflow: TextOverflow.ellipsis),
              tooltip: tr('Expanded: ocupa todo o espaço livre'),
            ),
          ],
          value: w?.type,
          expand: true,
          onChanged: (t) => ctrl.setWrapperFlex(node.id, t, flex: flex),
        ),
        if (w != null) ...[
          const SizedBox(height: 8),
          FieldRow(
            label: tr('Flex'),
            labelWidth: 80,
            child: NumberField(
              value: flex,
              integer: true,
              onChanged: (n) {
                if (n != null && n >= 1) ctrl.setWrapperFlex(node.id, w.type, flex: n.toInt());
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _WrapperPadding extends StatelessWidget {
  const _WrapperPadding({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final w = wrapperOf(node, WrapperKind.padding);
    final v = w == null ? null : evalExpr(w.props['padding']?.value, const EvalEnv());
    final e = v is EdgeInsetsGeometry ? v.resolve(TextDirection.ltr) : EdgeInsets.zero;
    final expression = w != null && v is! EdgeInsetsGeometry;
    void set(EdgeInsets n) =>
        ctrl.setWrapperPadding(node.id, n == EdgeInsets.zero ? null : DartWriter.edgeInsets(n));
    if (expression) {
      return Text(
        trf('Padding definido por expressão: {0}', [w.props['padding']?.source]),
        style: monoStyle(size: 11.5, color: LoomColors.of(context).textMuted),
      );
    }
    // Same editor as Container's padding (Todos / H / V / 4 lados).
    return FieldRow(
      label: 'Padding',
      child: EdgeInsetsEditor(
        key: ValueKey('wpad:${node.id}'),
        value: e,
        onChanged: (n) => set(n ?? EdgeInsets.zero),
      ),
    );
  }
}

/// Settings of the page itself (top of the tree), like FlutterFlow's
/// "Page (Scaffold) Properties".
class PageSettings extends ConsumerWidget {
  const PageSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(editorProvider.select((s) => s.revision));
    final ctrl = ref.read(editorProvider.notifier);
    final c = LoomColors.of(context);
    void open(String section) {
      ctrl.setView(EditorView.appSettings);
      appSettingsSectionRequest.value = section;
    }

    Widget link(String label, VoidCallback onPressed) => Align(
      alignment: Alignment.centerLeft,
      child: TextButton(onPressed: onPressed, child: Text(label)),
    );
    // [off]: why the option can't be used here (greyed out, with [fix] to
    // turn its feature on); an option already on can still be turned off.
    Widget toggle(
      String label,
      String help,
      bool value,
      ValueChanged<bool>? onChanged, {
      String? off,
      (String, VoidCallback)? fix,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(color: off == null ? c.text : c.textDim)),
                    Text(
                      off ?? help,
                      style: TextStyle(fontSize: 11, color: off == null ? c.textMuted : c.textDim),
                    ),
                  ],
                ),
              ),
              LoomSwitch(value: value, onChanged: off == null || value ? onChanged : null),
            ],
          ),
          if (off != null && fix != null) link(fix.$1, fix.$2),
        ],
      ),
    );
    final android = ctrl.hasPlatform('android');
    final phone = android || ctrl.hasPlatform('ios');
    final keyboard = phone || ctrl.hasPlatform('web');
    final linksOff =
        !ctrl.isFlutterFlowProject && !ctrl.deepLinkConfig.enabled && ctrl.pageRouteEditable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        toggle(
          'Safe Area',
          tr('Mantém o conteúdo fora da barra de status e do entalhe.'),
          ctrl.pageSafeArea,
          ctrl.setPageSafeArea,
          off: phone ? null : tr('Só para Android e iOS.'),
        ),
        toggle(
          tr('Esconder teclado ao tocar'),
          tr('Tocar fora de um campo fecha o teclado.'),
          ctrl.pageHidesKeyboard,
          ctrl.setPageHidesKeyboard,
          off: keyboard ? null : tr('Só para Android, iOS e web.'),
        ),
        toggle(
          tr('Bloquear botão voltar do Android'),
          tr('O botão voltar do aparelho não sai desta página.'),
          ctrl.pageBlocksBackButton,
          ctrl.setPageBlocksBackButton,
          off: android ? null : tr('Só para Android.'),
        ),
        toggle(
          tr('Manter tamanho com o teclado'),
          tr('A página não encolhe quando o teclado abre.'),
          ctrl.pageKeepsSizeWithKeyboard,
          ctrl.setPageKeepsSizeWithKeyboard,
          off: keyboard ? null : tr('Só para Android, iOS e web.'),
        ),
        // One button for the options above that need a platform.
        if (!android) link(tr('Ativar plataforma'), () => open('platforms')),
        if (ctrl.pageRoute != null) ...[
          const SizedBox(height: 8),
          SectionLabel(tr('Rota')),
          const SizedBox(height: 6),
          _RouteField(
            key: ValueKey('route:${ctrl.pageRoute}:$linksOff'),
            route: ctrl.pageRoute!,
            enabled: ctrl.pageRouteEditable && !linksOff,
            onSet: ctrl.setPageRoute,
          ),
          const SizedBox(height: 4),
          Text(
            !ctrl.pageRouteEditable && !ctrl.isFlutterFlowProject
                ? tr('A página inicial do app abre em /.')
                : linksOff
                ? tr('Ligue os links diretos para usar.')
                : tr('O endereço que abre esta página (links e web).'),
            style: TextStyle(fontSize: 11, color: linksOff ? c.textDim : c.textMuted),
          ),
          if (linksOff) link(tr('Abrir links diretos'), () => open('deepLinks')),
          const SizedBox(height: 8),
          toggle(
            tr('Exige login'),
            tr('Quem não entrou na conta volta para a página de entrada.'),
            ctrl.pageRequiresLogin,
            ctrl.setPageRequiresLogin,
            off: !ctrl.authEnabled
                ? (ctrl.isFlutterFlowProject
                      ? tr('Ative a autenticação no FlutterFlow para usar.')
                      : tr('Ative o login do Supabase para usar.'))
                : ctrl.canRequireLogin
                ? null
                : tr('A página inicial já segue o login do app.'),
            fix: !ctrl.authEnabled && !ctrl.isFlutterFlowProject
                ? (tr('Ativar login'), () => open('supabase'))
                : null,
          ),
        ],
      ],
    );
  }
}

/// The page's route: `/` + the path, saved on Enter or when the field
/// loses focus; shows why a path can't be used.
class _RouteField extends StatefulWidget {
  const _RouteField({super.key, required this.route, required this.enabled, required this.onSet});
  final String route;
  final bool enabled;
  final Future<String?> Function(String) onSet;

  @override
  State<_RouteField> createState() => _RouteFieldState();
}

class _RouteFieldState extends State<_RouteField> {
  late final _text = TextEditingController(text: widget.route.replaceFirst(RegExp('^/'), ''));
  final _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  Future<void> _save() async {
    if ('/${_text.text.trim()}' == widget.route) {
      if (_error != null) setState(() => _error = null);
      return;
    }
    final error = await widget.onSet(_text.text);
    if (mounted) setState(() => _error = error);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return TextField(
      controller: _text,
      focusNode: _focus,
      enabled: widget.enabled,
      style: monoStyle(size: 12),
      decoration: InputDecoration(
        isDense: true,
        prefixText: '/ ',
        prefixStyle: monoStyle(size: 12, color: c.textMuted),
        errorText: _error,
        errorMaxLines: 2,
      ),
      onSubmitted: (_) => _save(),
    );
  }
}

/// A text field's widget state (what was typed, for actions and
/// conditions) and its format: numbers, phone, date, password…
class _TextFieldSection extends StatelessWidget {
  const _TextFieldSection({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final props = {for (final e in node.props.entries) e.key: e.value.value.source};
    final format = textFieldFormatOf(props);
    final mask = textFieldMaskOf(props);
    final field = ctrl.textFieldStateOf(node.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(tr('Estado do widget')),
        const SizedBox(height: 4),
        if (field == null) ...[
          Text(
            tr('Guarde o texto digitado para usar em ações, condições e textos da tela.'),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => ctrl.wireTextFieldState(node.id),
              child: Text(tr('+ Guardar texto digitado')),
            ),
          ),
        ] else ...[
          Text(field, style: monoStyle(color: c.accent)),
          const SizedBox(height: 4),
          Text(
            tr(
              'Em "Estado dos widgets" como "Texto digitado" em qualquer ação ou condição desta tela.',
            ),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
        ],
        // FlutterFlow's "Initial Value": the text the field starts with.
        const SizedBox(height: 14),
        SectionLabel(tr('Texto inicial')),
        const SizedBox(height: 4),
        _InitialText(
          key: ValueKey('initial:${node.id}:${ctrl.textFieldInitial(node.id)}'),
          node: node,
          ctrl: ctrl,
        ),
        const SizedBox(height: 4),
        Text(
          tr('Ex.: um parâmetro da página ou um dado do banco, para editar o que já existe.'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
        const SizedBox(height: 14),
        SectionLabel(tr('Formato')),
        const SizedBox(height: 6),
        DropdownButtonFormField<TextFieldFormat>(
          key: ValueKey('${node.id}:format:${format.name}'),
          initialValue: format,
          isExpanded: true,
          isDense: true,
          items: [
            for (final f in TextFieldFormat.values)
              DropdownMenuItem(
                value: f,
                child: Row(
                  children: [
                    Expanded(child: Text(f.label, overflow: TextOverflow.ellipsis)),
                    if (f.defaultMask != null)
                      Text(f.defaultMask!, style: monoStyle(size: 11, color: c.textMuted)),
                  ],
                ),
              ),
          ],
          onChanged: (f) async {
            if (f == null) return;
            String? m;
            if (f == TextFieldFormat.mask) {
              m = await _askMask(context, mask ?? '');
              if (m == null || m.trim().isEmpty) return;
            }
            ctrl.setTextFieldFormat(node.id, f, mask: m?.trim());
          },
        ),
        if (format == TextFieldFormat.mask && mask != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(mask, style: monoStyle(color: c.accent)),
              ),
              TextButton(
                onPressed: () async {
                  final m = await _askMask(context, mask);
                  if (m != null && m.trim().isNotEmpty) {
                    ctrl.setTextFieldFormat(node.id, TextFieldFormat.mask, mask: m.trim());
                  }
                },
                child: Text(tr('Editar')),
              ),
            ],
          ),
        ],
        const SizedBox(height: 4),
        Text(
          tr('Máscaras: # = número, A = letra, * = qualquer caractere. Sem pacote extra.'),
          style: TextStyle(fontSize: 11, color: c.textMuted),
        ),
      ],
    );
  }

  static Future<String?> _askMask(BuildContext context, String initial) {
    final t = TextEditingController(text: initial.isEmpty ? '###-###' : initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Máscara personalizada')),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: t,
                autofocus: true,
                style: monoStyle(),
                onSubmitted: (v) => Navigator.pop(context, v),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Ex.: (##) ####-#### · AAA-#### (placa) · ##/##'),
                style: TextStyle(fontSize: 12, color: LoomColors.of(context).textMuted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(context, t.text), child: Text(tr('Aplicar'))),
        ],
      ),
    );
  }
}

/// A form field's checks: required, minimum length and the message shown
/// when "Validar formulário" refuses it.
class _Validation extends StatefulWidget {
  const _Validation({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  State<_Validation> createState() => _ValidationState();
}

class _ValidationState extends State<_Validation> {
  late final FieldValidation _v = validationOf(widget.node.props['validator']?.source);
  late final _message = TextEditingController(text: _v.message);
  late final _min = TextEditingController(text: _v.minLength?.toString() ?? '');

  @override
  void dispose() {
    _message.dispose();
    _min.dispose();
    super.dispose();
  }

  void _save({bool? required}) => widget.ctrl.setFieldValidation(
    widget.node.id,
    FieldValidation(
      required: required ?? _v.required,
      message: _message.text.trim(),
      minLength: int.tryParse(_min.text.trim()),
    ),
  );

  bool get _sharedForm => widget.ctrl.fieldInSharedForm(widget.node.id);

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final ctrl = widget.ctrl;
    final hint = Text(
      _sharedForm
          ? tr('Faz parte de um formulário com outros campos.')
          : tr('Ligar coloca o campo num formulário para o bloco "Validar formulário" conferir.'),
      style: TextStyle(fontSize: 11, color: c.textMuted),
    );
    if (_v.ff != null) {
      // Rules kept in the model: only the form is a switch here.
      final own = ctrl.fieldInForm(widget.node.id);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_sharedForm)
            hint
          else
            Row(
              children: [
                Expanded(
                  child: Text(tr('Dentro de um formulário'), style: TextStyle(color: c.text)),
                ),
                LoomSwitch(value: own, onChanged: (v) => ctrl.setFieldInForm(widget.node.id, v)),
              ],
            ),
          const SizedBox(height: 8),
          Text(
            trf('Validação no model ({0}): edite as regras no código do model.', [_v.ff!]),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Obrigatório'), style: TextStyle(color: c.text)),
                  hint,
                ],
              ),
            ),
            LoomSwitch(
              value: _v.required,
              onChanged: (v) => _save(required: v),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _message,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: tr('Mensagem de erro'),
                  hintText: tr('Campo obrigatório'),
                ),
                onSubmitted: (_) => _save(),
                onTapOutside: (_) {
                  if (_message.text.trim() != _v.message) _save();
                },
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 90,
              child: TextField(
                controller: _min,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(isDense: true, labelText: tr('Mín. letras')),
                onSubmitted: (_) => _save(),
                onTapOutside: (_) {
                  if (_min.text.trim() != (_v.minLength?.toString() ?? '')) _save();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          tr('O bloco "Validar formulário" das ações confere isso e mostra a mensagem no campo.'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
      ],
    );
  }
}

/// The look of a text field's border (FlutterFlow's enabled / focused /
/// error / focused error borders): kind, corners, width and the colors.
class _FieldBorderSection extends ConsumerWidget {
  const _FieldBorderSection({required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ff = ctrl.isFlutterFlowProject;
    final theme = Theme.of(context);
    final b =
        ctrl.textFieldBorder(node.id) ??
        FieldBorder(
          kind: 'none',
          color: ff ? 'FlutterFlowTheme.of(context).alternate' : 'Color(0xFFBDBDBD)',
          focused: ff ? 'FlutterFlowTheme.of(context).primary' : 'Color(0xFF2196F3)',
          error: ff ? 'FlutterFlowTheme.of(context).error' : 'Color(0xFFE53935)',
        );
    final has = ctrl.textFieldBorder(node.id) != null;
    void set(FieldBorder x) => ctrl.setTextFieldBorder(node.id, x);
    Widget color(String label, String? src, FieldBorder Function(String) apply) => FieldRow(
      label: label,
      child: ColorChip(
        color: _colorOf(src),
        label: src ?? '—',
        onTap: () async {
          final r = await pickColor(context, initial: _colorOf(src), projectTheme: theme);
          if (r != null) set(apply(r));
        },
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmented<String>(
          value: has ? b.kind : 'default',
          expand: true,
          items: [
            Segment('default', Text(tr('Padrão'))),
            Segment('outline', Text(tr('Borda'))),
            Segment('underline', Text(tr('Linha'))),
            Segment('none', Text(tr('Sem'))),
          ],
          onChanged: (k) =>
              k == 'default' ? ctrl.setTextFieldBorder(node.id, null) : set(b.copyWith(kind: k)),
        ),
        if (has && b.kind != 'none') ...[
          const SizedBox(height: 8),
          FieldRow(
            label: tr('Arredondamento'),
            child: NumberField(
              value: b.radius,
              onChanged: (n) => set(b.copyWith(radius: n?.toDouble() ?? 0)),
            ),
          ),
          FieldRow(
            label: tr('Espessura'),
            child: NumberField(
              value: b.width,
              onChanged: (n) => set(b.copyWith(width: n?.toDouble() ?? 1)),
            ),
          ),
          color(tr('Cor'), b.color, (x) => b.copyWith(color: x)),
          color(tr('Com foco'), b.focused, (x) => b.copyWith(focused: x)),
          color(tr('Com erro'), b.error, (x) => b.copyWith(error: x)),
          color(tr('Erro com foco'), b.focusedError ?? b.error, (x) => b.copyWith(focusedError: x)),
        ],
        const SizedBox(height: 6),
        Text(
          tr('"Com erro" aparece quando a validação do formulário recusa o campo.'),
          style: TextStyle(fontSize: 11.5, color: c.textMuted),
        ),
      ],
    );
  }

  /// A fixed color of [src] (`Color(0xFF…)`) for the chip, else null.
  static Color? _colorOf(String? src) {
    final m = RegExp(r'^(?:const\s+)?Color\(0x([0-9A-Fa-f]{8})\)$').firstMatch(src?.trim() ?? '');
    return m == null ? null : Color(int.parse(m[1]!, radix: 16));
  }
}

/// The text a field starts with: a value picked from the screen and, like
/// FlutterFlow, a default text for when that value is empty
/// (`valueOrDefault<String>(widget!.cliente, '-')`; plain: `x ?? '-'`).
class _InitialText extends StatefulWidget {
  const _InitialText({super.key, required this.node, required this.ctrl});
  final LoomNode node;
  final EditorController ctrl;

  @override
  State<_InitialText> createState() => _InitialTextState();
}

class _InitialTextState extends State<_InitialText> {
  late final String _code = widget.ctrl.textFieldInitial(widget.node.id) ?? '';
  late final _binding = readTextBinding(_code);
  late String _value = _binding?.value ?? _code;
  late final _fallback = TextEditingController(text: _binding?.fallback ?? '');

  @override
  void dispose() {
    _fallback.dispose();
    super.dispose();
  }

  /// A fixed text (`'Olá'`) needs no default.
  bool get _fixed => RegExp(r"""^(['"]).*\1$""").hasMatch(_value.trim());

  void _save() {
    final v = _value.trim();
    String? code;
    if (v.isEmpty) {
      code = null;
    } else if (_fixed) {
      code = v;
    } else {
      final ctrl = widget.ctrl;
      const flat = flatCode;
      final type =
          ctrl.flowVariables().where((x) => flat(x.code) == flat(v)).firstOrNull?.type ?? '';
      code = textBindingCode(v, type, _fallback.text, ff: ctrl.isFlutterFlowProject);
    }
    widget.ctrl.setTextFieldInitial(widget.node.id, code);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValuePickerField(
          value: _value,
          type: 'String',
          onChanged: (v) {
            _value = v;
            _save();
          },
        ),
        if (_value.trim().isNotEmpty && !_fixed) ...[
          const SizedBox(height: 6),
          TextField(
            controller: _fallback,
            decoration: InputDecoration(
              isDense: true,
              labelText: tr('Texto padrão'),
              helperText: tr('Aparece quando o valor estiver vazio.'),
            ),
            onSubmitted: (_) => _save(),
            onTapOutside: (_) {
              if (_fallback.text != (_binding?.fallback ?? '')) _save();
            },
          ),
        ],
      ],
    );
  }
}
