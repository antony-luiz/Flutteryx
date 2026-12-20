/// A database query run when the page opens (FlutterFlow's page "Backend
/// Query"): a `FutureBuilder` around the whole page that shows the loading
/// indicator until the rows arrive, then the page with them in a variable.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import 'actions_codec.dart';
import 'data_binding.dart' show centered;
import '../codec/dart_writer.dart';

class PageQuery {
  const PageQuery({
    required this.table,
    this.ffClass,
    this.filters = const [],
    this.order = '',
    this.ascending = true,
    this.limit,
    required this.rowsVar,
    this.rowVar,
    this.realtime = false,
    this.primaryKey = 'id',
    this.pageSize,
  });

  /// "Tempo real": the rows follow the table (Supabase realtime), in a
  /// `StreamBuilder` kept in the page's [streamVar].
  final bool realtime;

  /// Column that identifies a row (realtime needs it).
  final String primaryKey;

  /// "Carregar mais ao rolar": rows read [pageSize] at a time; near the end
  /// of the list the page's [limitVar] grows by [pageSize].
  final int? pageSize;

  /// Page field with the realtime stream (`tarefasRowsStream`).
  String get streamVar => '${rowsVar}Stream';

  /// Page field with how many rows are read now (`tarefasRowsLimit`).
  String get limitVar => '${rowsVar}Limit';

  /// Database table (plain apps).
  final String table;

  /// FlutterFlow table class (`PlanosTable`).
  final String? ffClass;
  final List<QueryFilter> filters;
  final String order;
  final bool ascending;
  final int? limit;

  /// The rows inside the page (`planosRows` / FlutterFlow's `planosRowList`).
  final String rowsVar;

  /// One row only (FlutterFlow's "Single Row"): the first row, or null when
  /// nothing matched, in this variable (`ordensRow`).
  final String? rowVar;

  bool get single => rowVar != null;

  PageQuery withNames(String rows, String? row) => PageQuery(
    table: table,
    ffClass: ffClass,
    filters: filters,
    order: order,
    ascending: ascending,
    limit: limit,
    rowsVar: rows,
    rowVar: row,
    realtime: realtime,
    primaryKey: primaryKey,
    pageSize: pageSize,
  );

  /// Element type of the rows.
  String get rowType =>
      ffClass != null ? ffClass!.replaceFirst(RegExp(r'Table$'), 'Row') : 'Map<String, dynamic>';

  ActionStep get _step => ActionStep(
    StepKind.supabase,
    title: SupaOp.select.name,
    page: ffClass,
    field: table,
    filters: filters,
    text: order,
    replace: ascending,
  );

  /// The `stream:` expression (realtime), cached in [streamVar].
  String get stream {
    final ff = ffClass != null;
    final from = ff ? '$ffClass().tableName' : DartWriter.string(table);
    final client = ff ? 'SupaFlow.client' : 'Supabase.instance.client';
    final order = this.order.isEmpty
        ? ''
        : '.order(${DartWriter.string(this.order)}${ascending ? ', ascending: true' : ''})';
    final lim = single ? '.limit(1)' : (_limitExpr == null ? '' : '.limit($_limitExpr)');
    final map = ff ? '.map((list) => list.map((item) => $rowType(item)).toList())' : '';
    return '$streamVar ??= $client.from($from)'
        '.stream(primaryKey: [${DartWriter.string(primaryKey)}])'
        '${realtimeFiltersDart(filters)}$order$lim$map';
  }

  /// The limit written in the query (a number, or the growing field).
  String? get _limitExpr => pageSize != null ? limitVar : limit?.toString();

  /// The `future:` expression.
  String get future {
    final call = supabaseDart(_step).trim().replaceFirst(RegExp(r'^await\s+'), '');
    final expr = call.endsWith(';') ? call.substring(0, call.length - 1) : call;
    if (single) {
      // FlutterFlow reads one row with querySingleRow; plain apps limit to 1.
      if (ffClass != null) return expr.replaceFirst('.queryRows(', '.querySingleRow(');
      return '$expr.limit(1)';
    }
    final lim = _limitExpr;
    if (lim == null) return expr;
    // FlutterFlow tables take `limit:`; supabase_flutter chains `.limit()`.
    if (ffClass != null) return '${expr.substring(0, expr.length - 1)}, limit: $lim)';
    return '$expr.limit($lim)';
  }
}

/// The page [child] (its whole build) under the query [q]: [loading] shows
/// on a page of [background] while it runs.
String pageQueryCode(PageQuery q, String child, {required String loading, String? background}) {
  final bg = background == null ? '' : 'backgroundColor: $background, ';
  return _queryCode(q, child, 'Scaffold(${bg}body: ${centered(loading)})');
}

/// [child] (one widget) under the query [q], as FlutterFlow writes a
/// widget's "Backend Query": [loading] centered while it runs, then the
/// widget with the rows (and the single row) in variables.
String widgetQueryCode(PageQuery q, String child, {required String loading}) =>
    _queryCode(q, child, centered(loading));

String _queryCode(PageQuery q, String child, String whileLoading) {
  final rows = q.ffClass != null
      ? 'List<${q.rowType}> ${q.rowsVar} = snapshot.data!;'
      : 'final ${q.rowsVar} = snapshot.data!;';
  final row = q.rowVar == null
      ? ''
      : '\nfinal ${q.rowVar} = ${q.rowsVar}.isNotEmpty ? ${q.rowsVar}.first : null;\n';
  final builder = q.realtime
      ? 'StreamBuilder<List<${q.rowType}>>(stream: ${q.stream}, '
      : 'FutureBuilder<List<${q.rowType}>>(future: ${q.future}, ';
  return '${builder}builder: (context, snapshot) {\n'
      '// Customize what your widget looks like when it\'s loading.\n'
      'if (!snapshot.hasData) {\n'
      'return $whileLoading;\n'
      '}\n'
      '$rows\n'
      '$row'
      'return ${loadMoreCode(q, child.trim())};\n'
      '},)';
}

/// [child] that reads more rows of [q] near the end of its scrolling (when
/// [q] loads by pages), else [child] itself. A realtime query opens its
/// stream again with the new limit.
String loadMoreCode(PageQuery q, String child) {
  final size = q.pageSize;
  if (size == null) return child;
  final reset = q.realtime ? ' ${q.streamVar} = null;' : '';
  return 'NotificationListener<ScrollNotification>(\n'
      '// Load more rows near the end of the list.\n'
      'onNotification: (notification) {\n'
      'if (notification.metrics.extentAfter < 300 && '
      '${q.rowsVar}.length >= ${q.limitVar}) {\n'
      'setState(() { ${q.limitVar} += $size;$reset });\n'
      '}\n'
      'return false;\n'
      '},\n'
      'child: $child,)';
}

/// The page fields a query needs (`Stream<…>? xStream;`, `int xLimit = 20;`).
List<(String name, String declaration)> queryFields(PageQuery q) => [
  if (q.realtime) (q.streamVar, 'Stream<List<${q.rowType}>>? ${q.streamVar};'),
  if (q.pageSize != null) (q.limitVar, 'int ${q.limitVar} = ${q.pageSize};'),
];

/// Removes the fields of [queryFields] that nothing in [src] reads any more.
String dropUnusedQueryFields(String src) {
  var out = src;
  final decl = RegExp(
    r'^[ \t]*(?:// (?:Realtime|Loads) [^\n]*\n[ \t]*)?'
    r'(?:Stream<List<[\w<>, ]+>>\? (\w+Stream)|int (\w+Limit) = \d+);[ \t]*\r?\n',
    multiLine: true,
  );
  for (final m in decl.allMatches(src).toList().reversed) {
    final name = m[1] ?? m[2]!;
    final rest = out.replaceRange(m.start, m.end, '');
    if (!RegExp('\\b$name\\b').hasMatch(rest)) out = rest;
  }
  return out;
}

/// The query of a page-level `FutureBuilder` ([futureSource] its `future:`,
/// [builderSource] its `builder:`), or null when it isn't one.
PageQuery? pageQueryOf(String futureSource, String builderSource) {
  var f = futureSource.trim();
  // A realtime query: `xStream ??= <client>.from(…).stream(…)…`.
  if (f.contains('.stream(primaryKey:')) return _realtimeOf(f, builderSource);
  // FlutterFlow's single row reads like queryRows.
  final ffSingle = RegExp(r'^\w+Table\(\)\.querySingleRow\(').hasMatch(f);
  if (ffSingle) f = f.replaceFirst('.querySingleRow(', '.queryRows(');
  int? limit;
  String? limitVar;
  final lim =
      RegExp(r',\s*limit:\s*(\w+)\s*\)$').firstMatch(f) ??
      RegExp(r'\.limit\(\s*(\w+)\s*\)$').firstMatch(f);
  if (lim != null) {
    limit = int.tryParse(lim[1]!);
    if (limit == null) limitVar = lim[1];
    f = lim[0]!.startsWith(',') ? '${f.substring(0, lim.start)})' : f.substring(0, lim.start);
  }
  final unit = parseString(content: 'final x = $f;', throwIfDiagnostics: false).unit;
  final decl = unit.declarations.firstOrNull;
  if (decl is! TopLevelVariableDeclaration) return null;
  final init = decl.variables.variables.first.initializer;
  if (init == null) return null;
  final step = recogniseSupabase(init);
  if (step == null || SupaOp.of(step.title) != SupaOp.select) return null;
  final rows = RegExp(r'(?:final|List<[\w<>, ]+>)\s+(\w+)\s*=\s*snapshot\.data!')
      .firstMatch(builderSource)?[1];
  if (rows == null) return null;
  final row = RegExp(
    '\\bfinal\\s+(\\w+)\\s*=\\s*$rows\\.isNotEmpty\\s*\\?\\s*$rows\\.first\\s*:\\s*null\\s*;',
  ).firstMatch(builderSource)?[1];
  // A plain single row is the query limited to 1.
  if (row != null && !ffSingle && limit == 1) limit = null;
  final pageSize = limitVar == null ? null : _pageSizeOf(builderSource, limitVar);
  if (limitVar != null && pageSize == null) return null;
  return PageQuery(
    table: step.field,
    ffClass: step.page,
    filters: step.filters,
    order: step.text,
    ascending: step.replace,
    limit: limit,
    rowsVar: rows,
    rowVar: row,
    pageSize: pageSize,
  );
}

/// How many rows the "load more" of [builderSource] adds to [limitVar].
int? _pageSizeOf(String builderSource, String limitVar) =>
    int.tryParse(RegExp('\\b$limitVar\\s*\\+=\\s*(\\d+)').firstMatch(builderSource)?[1] ?? '');

PageQuery? _realtimeOf(String source, String builderSource) {
  var f = source.replaceFirst(RegExp(r'^\w+\s*\?\?=\s*'), '');
  // FlutterFlow rows: `.map((list) => list.map((item) => XRow(item)).toList())`.
  final map = RegExp(
    r'\.map\(\s*\(\s*list\s*\)\s*=>\s*list\.map\(\s*\(\s*item\s*\)\s*=>\s*\w+\(\s*item\s*\)\s*\)\.toList\(\)\s*,?\s*\)$',
  ).firstMatch(f);
  if (map != null) f = f.substring(0, map.start);
  int? limit;
  String? limitVar;
  final lim = RegExp(r'\.limit\(\s*(\w+)\s*\)$').firstMatch(f);
  if (lim != null) {
    limit = int.tryParse(lim[1]!);
    if (limit == null) limitVar = lim[1];
    f = f.substring(0, lim.start);
  }
  final unit = parseString(content: 'final x = $f;', throwIfDiagnostics: false).unit;
  final decl = unit.declarations.firstOrNull;
  if (decl is! TopLevelVariableDeclaration) return null;
  final init = decl.variables.variables.first.initializer;
  final r = init == null ? null : recogniseRealtime(init);
  if (r == null || (r.ffClass != null) != (map != null)) return null;
  final rows = RegExp(r'(?:final|List<[\w<>, ]+>)\s+(\w+)\s*=\s*snapshot\.data!')
      .firstMatch(builderSource)?[1];
  if (rows == null) return null;
  final row = RegExp(
    '\\bfinal\\s+(\\w+)\\s*=\\s*$rows\\.isNotEmpty\\s*\\?\\s*$rows\\.first\\s*:\\s*null\\s*;',
  ).firstMatch(builderSource)?[1];
  if (row != null && limit == 1) limit = null;
  final pageSize = limitVar == null ? null : _pageSizeOf(builderSource, limitVar);
  if (limitVar != null && pageSize == null) return null;
  return PageQuery(
    table: r.table,
    ffClass: r.ffClass,
    filters: r.filters,
    order: r.order,
    ascending: r.ascending,
    limit: limit,
    rowsVar: rows,
    rowVar: row,
    realtime: true,
    primaryKey: r.primaryKey,
    pageSize: pageSize,
  );
}

/// Names of the rows of a widget's query, as FlutterFlow writes them:
/// [prefix] (the widget's name, `container` when unnamed) + the row class
/// (`containerOrdensDeServioRowList` / `containerOrdensDeServioRow`); plain
/// apps: `containerOrdensRows` / `containerOrdensRow`.
(String rows, String row) queryVarNames(String prefix, PageQuery q) {
  if (q.ffClass != null) {
    final r = q.rowType;
    return ('$prefix${r}List', '$prefix$r');
  }
  final parts = q.table.split(RegExp(r'[^A-Za-z0-9]+')).where((s) => s.isNotEmpty);
  final pascal = parts.map((s) => s[0].toUpperCase() + s.substring(1).toLowerCase()).join();
  return ('$prefix${pascal}Rows', '$prefix${pascal}Row');
}

/// The widget name a query's rows were named after (`telatotal` from
/// `telatotalUsuariosLojasRowList`), or null.
String? queryNamePrefix(PageQuery q) {
  String? cut(String s) => s.isEmpty ? null : s;
  if (q.ffClass != null) {
    final suffix = '${q.rowType}List';
    if (!q.rowsVar.endsWith(suffix)) return null;
    return cut(q.rowsVar.substring(0, q.rowsVar.length - suffix.length));
  }
  final (rows, _) = queryVarNames('', q);
  if (!q.rowsVar.endsWith(rows)) return null;
  return cut(q.rowsVar.substring(0, q.rowsVar.length - rows.length));
}

/// The name FlutterFlow gives the rows of [table] (`planosRowList`), or
/// `planosRows` in plain apps.
String pageRowsName(String table, {required bool ff}) {
  final parts = table.split(RegExp(r'[^A-Za-z0-9]+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return ff ? 'rowList' : 'rows';
  final camel =
      parts.first.toLowerCase() +
      parts.skip(1).map((s) => s[0].toUpperCase() + s.substring(1).toLowerCase()).join();
  return ff ? '${camel}RowList' : '${camel}Rows';
}
