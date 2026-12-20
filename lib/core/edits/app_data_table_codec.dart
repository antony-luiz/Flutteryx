// The table of Flutteryx apps: columns, rows from a list or a database
// table, colors, sizes and pages, all plain Flutter, written into the app as
// `lib/widgets/app_data_table.dart` (Flutter's PaginatedDataTable can't
// change its background, header or row colors).

const appDataTableFile = 'lib/widgets/app_data_table.dart';

/// Code inserted by Adicionar › Tabela.
const appDataTableTemplate =
    "AppDataTable(columns: const ['Nome', 'Valor'], fields: const ['nome', 'valor'], "
    "rows: const [{'nome': 'Item 1', 'valor': '10'}, {'nome': 'Item 2', 'valor': '20'}, "
    "{'nome': 'Item 3', 'valor': '30'}], rowsPerPage: 5, showPagination: true, "
    'showDividers: true, headerBold: true, scrollRows: true, rowsHeight: 300, '
    'onRowTap: (row) async {})';

const appDataTableSource = r'''
import 'package:flutter/material.dart';

/// A table of [rows] (written by Flutteryx; edit it in the Flutteryx panel).
/// Each row is a Map (or an object with `[]` / `data`); each column shows
/// one of [fields] under the title in [columns].
class AppDataTable extends StatefulWidget {
  const AppDataTable({
    super.key,
    required this.columns,
    required this.fields,
    required this.rows,
    this.rowsPerPage = 10,
    this.showPagination = true,
    this.backgroundColor,
    this.headerColor,
    this.headerTextColor,
    this.textColor,
    this.stripeColor,
    this.borderColor,
    this.dividerColor,
    this.hoverColor,
    this.borderRadius = 8,
    this.borderWidth = 1,
    this.headerHeight = 44,
    this.rowHeight = 44,
    this.columnSpacing = 16,
    this.horizontalPadding = 16,
    this.fontSize = 14,
    this.headerFontSize = 14,
    this.headerBold = true,
    this.showDividers = true,
    this.emptyText = 'Nenhum registro',
    this.scrollRows = false,
    this.rowsHeight = 300,
    this.onRowTap,
  });

  final List<String> columns;
  final List<String> fields;
  final List<Object?> rows;
  final int rowsPerPage;
  final bool showPagination;
  final Color? backgroundColor;
  final Color? headerColor;
  final Color? headerTextColor;
  final Color? textColor;

  /// Background of every other row (zebra).
  final Color? stripeColor;
  final Color? borderColor;
  final Color? dividerColor;
  final Color? hoverColor;
  final double borderRadius;
  final double borderWidth;
  final double headerHeight;
  final double rowHeight;
  final double columnSpacing;
  final double horizontalPadding;
  final double fontSize;
  final double headerFontSize;
  final bool headerBold;
  final bool showDividers;
  final String emptyText;

  /// Rows scroll inside the table under a fixed header, in at most
  /// [rowsHeight] pixels.
  final bool scrollRows;
  final double rowsHeight;

  /// Called with the row that was clicked.
  final Future<void> Function(Object? row)? onRowTap;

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
  State<AppDataTable> createState() => _AppDataTableState();
}

class _AppDataTableState extends State<AppDataTable> {
  int _page = 0;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final scheme = Theme.of(context).colorScheme;
    final text = w.textColor ?? scheme.onSurface;
    final border = w.borderColor ?? scheme.outlineVariant;
    final divider = w.dividerColor ?? scheme.outlineVariant.withValues(alpha: 0.6);
    final per = w.showPagination && w.rowsPerPage > 0 ? w.rowsPerPage : w.rows.length;
    final pages = per == 0 ? 1 : ((w.rows.length + per - 1) ~/ per).clamp(1, 1 << 30);
    final page = _page.clamp(0, pages - 1);
    final start = page * per;
    final visible = w.rows.skip(start).take(per == 0 ? w.rows.length : per).toList();

    Widget cells(List<String> values, TextStyle style) => Padding(
      padding: EdgeInsets.symmetric(horizontal: w.horizontalPadding),
      child: Row(
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) SizedBox(width: w.columnSpacing),
            Expanded(
              child: Text(values[i], style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ],
      ),
    );

    final header = Container(
      height: w.headerHeight,
      color: w.headerColor ?? scheme.surfaceContainerHighest,
      alignment: Alignment.centerLeft,
      child: cells(
        w.columns,
        TextStyle(
          color: w.headerTextColor ?? text,
          fontSize: w.headerFontSize,
          fontWeight: w.headerBold ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );

    final body = <Widget>[
      for (var i = 0; i < visible.length; i++)
        Material(
          color: i.isOdd && w.stripeColor != null ? w.stripeColor : Colors.transparent,
          child: InkWell(
            hoverColor: w.hoverColor,
            onTap: w.onRowTap == null ? null : () => w.onRowTap!(visible[i]),
            child: Container(
              height: w.rowHeight,
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                border: w.showDividers && i > 0 ? Border(top: BorderSide(color: divider)) : null,
              ),
              child: cells([
                for (final f in w.fields) '${AppDataTable.valueOf(visible[i], f) ?? ''}',
              ], TextStyle(color: text, fontSize: w.fontSize)),
            ),
          ),
        ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: w.backgroundColor ?? scheme.surface,
        borderRadius: BorderRadius.circular(w.borderRadius),
        border: w.borderWidth > 0 ? Border.all(color: border, width: w.borderWidth) : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (visible.isEmpty)
            SizedBox(
              height: w.rowHeight * 2,
              child: Center(
                child: Text(
                  w.emptyText,
                  style: TextStyle(color: text.withValues(alpha: 0.6), fontSize: w.fontSize),
                ),
              ),
            )
          else if (w.scrollRows)
            // The header stays; only the rows scroll.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: w.rowsHeight),
              child: Scrollbar(
                controller: _scroll,
                child: ListView(
                  controller: _scroll,
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: body,
                ),
              ),
            )
          else
            ...body,
          if (w.showPagination && w.rows.length > per)
            Container(
              height: 40,
              padding: EdgeInsets.symmetric(horizontal: w.horizontalPadding / 2),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: divider)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    '${start + 1}–${start + visible.length} / ${w.rows.length}',
                    style: TextStyle(color: text, fontSize: w.fontSize - 1),
                  ),
                  IconButton(
                    iconSize: 18,
                    color: text,
                    onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    iconSize: 18,
                    color: text,
                    onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
''';

/// A Dart string literal (pure Dart: flutteryx-check runs without Flutter).
String _quote(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";

/// `const ['a', 'b']`.
String stringListCode(List<String> items) => 'const [${items.map(_quote).join(', ')}]';

/// Sample rows written in the code for [fields] (one row, `'—'` values).
String stringMapListCode(List<String> fields) => fields.isEmpty
    ? 'const []'
    : 'const [{${fields.map((f) => "${_quote(f)}: ${_quote('—')}").join(', ')}}]';
