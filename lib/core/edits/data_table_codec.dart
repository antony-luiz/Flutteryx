import '../model/loom_expr.dart';
import '../model/loom_node.dart';

/// The native data table of Flutteryx: Flutter's `PaginatedDataTable` fed by
/// a small `ListTableSource` written into the app (no extra package).

/// Where the table source lives in the user's project.
const listTableSourceFile = 'lib/widgets/list_table_source.dart';

const listTableSourceSource = r'''
import 'package:flutter/material.dart';

/// Rows of a PaginatedDataTable from a list (written by Flutteryx): each
/// row is a Map (or an object with `[]` / `data`), each column one of
/// [fields].
class ListTableSource extends DataTableSource {
  ListTableSource({required this.rows, required this.fields, this.onTap});

  final List<Object?> rows;
  final List<String> fields;

  /// Called with the row that was clicked.
  final void Function(Object? row)? onTap;

  static Object? valueOf(Object? row, String field) {
    if (row is Map) return row[field];
    try {
      return (row as dynamic)[field];
    } catch (_) {}
    try {
      return (row as dynamic).data[field];
    } catch (_) {}
    return null;
  }

  @override
  DataRow? getRow(int index) {
    if (index >= rows.length) return null;
    final row = rows[index];
    return DataRow.byIndex(
      index: index,
      onSelectChanged: onTap == null ? null : (_) => onTap!(row),
      cells: [for (final f in fields) DataCell(Text('${valueOf(row, f) ?? ''}'))],
    );
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
''';

/// Code inserted by Adicionar › Tabela.
const paginatedTableTemplate =
    "PaginatedDataTable(header: Text('Tabela'), rowsPerPage: 5, columns: ["
    "DataColumn(label: Text('Nome')), DataColumn(label: Text('Valor'))], "
    'source: ListTableSource(rows: const ['
    "{'nome': 'Item 1', 'valor': '10'}, {'nome': 'Item 2', 'valor': '20'}, "
    "{'nome': 'Item 3', 'valor': '30'}], fields: const ['nome', 'valor']))";

/// A column: its title and the field of each row it shows.
typedef TableColumn = ({String title, String field});

String? _string(LoomExpr? e) => e is ExprLiteral && e.value is String ? e.value! as String : null;

/// Columns of a PaginatedDataTable node: titles from `DataColumn(label:
/// Text('x'))`, fields from `ListTableSource(fields: [...])`.
List<TableColumn> tableColumns(LoomNode n) {
  final cols = n.props['columns']?.value;
  final src = n.props['source']?.value;
  final fields = src is ExprCall ? src.named['fields'] : null;
  final titles = [
    if (cols is ExprList)
      for (final c in cols.elements)
        switch (c) {
          ExprCall(:final named) when named['label'] is ExprCall =>
            _string((named['label']! as ExprCall).positional.firstOrNull) ?? '',
          _ => '',
        },
  ];
  final names = [
    if (fields is ExprList)
      for (final f in fields.elements) _string(f) ?? '',
  ];
  return [
    for (var i = 0; i < titles.length || i < names.length; i++)
      (title: i < titles.length ? titles[i] : '', field: i < names.length ? names[i] : ''),
  ];
}

/// A Dart string literal (pure Dart: flutteryx-check runs without Flutter).
String _quote(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";

/// `columns:` of [cols].
String columnsCode(List<TableColumn> cols) =>
    '[${cols.map((c) => 'DataColumn(label: Text(${_quote(c.title)}))').join(', ')}]';

/// `fields:` of the source for [cols].
String fieldsCode(List<TableColumn> cols) =>
    'const [${cols.map((c) => _quote(c.field)).join(', ')}]';
