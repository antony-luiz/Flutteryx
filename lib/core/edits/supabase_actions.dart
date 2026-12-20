import 'package:analyzer/dart/ast/ast.dart';

import '../codec/dart_writer.dart';
import 'actions_codec.dart';

import '../../app/i18n.dart';

/// Supabase query action (FlutterFlow "Backend Call › Supabase").
///
/// [ActionStep] fields used: `title` = operation, `page` = FlutterFlow table
/// class (`DepositoTable`, null for plain supabase_flutter), `field` = table
/// name, `filters`, `options` = data (column → Dart value), `text` = order
/// column, `replace` = ascending, `value` = where the rows go.
enum SupaOp {
  select('Consultar linhas'),
  insert('Inserir linha'),
  update('Atualizar linhas'),
  delete('Excluir linhas');

  const SupaOp(this._label);
  final String _label;
  String get label => tr(_label);

  static SupaOp of(String name) =>
      SupaOp.values.where((o) => o.name == name).firstOrNull ?? SupaOp.select;
}

/// Comparison of a filter (`eq` → `eqOrNull` in FlutterFlow tables).
enum FilterOp {
  eq('igual a'),
  neq('diferente de'),
  gt('maior que'),
  gte('maior ou igual a'),
  lt('menor que'),
  lte('menor ou igual a'),
  ilike('contém (texto, sem maiúsculas)');

  const FilterOp(this._label);
  final String _label;
  String get label => tr(_label);

  static FilterOp? parse(String method) {
    final m = method.endsWith('OrNull') ? method.substring(0, method.length - 6) : method;
    return FilterOp.values.where((o) => o.name == m).firstOrNull;
  }
}

class QueryFilter {
  const QueryFilter(this.column, this.op, this.value);
  final String column;
  final FilterOp op;

  /// Dart expression.
  final String value;

  QueryFilter copyWith({String? column, FilterOp? op, String? value}) =>
      QueryFilter(column ?? this.column, op ?? this.op, value ?? this.value);
}

String _filtersDart(List<QueryFilter> filters, {required bool ff}) => [
  for (final f in filters)
    if (f.column.isNotEmpty)
      '.${ff && f.op != FilterOp.ilike ? '${f.op.name}OrNull' : f.op.name}'
          '(${DartWriter.string(f.column)}, ${f.value.trim().isEmpty ? 'null' : f.value.trim()})',
].join();

String _mapDart(Map<String, String> data) =>
    '{${data.entries.map((e) => '${DartWriter.string(e.key)}: ${e.value.trim().isEmpty ? 'null' : e.value.trim()}').join(', ')}}';

/// Dart statements for a supabase [ActionStep].
String supabaseDart(ActionStep s) {
  final op = SupaOp.of(s.title);
  final ff = s.page != null && s.page!.isNotEmpty;
  if (!ff && s.field.isEmpty) return '';
  final order = s.text.isEmpty
      ? ''
      : '.order(${DartWriter.string(s.text)}${s.replace ? ', ascending: true' : ''})';
  final target = s.value.trim();
  String assign(String call) => target.isEmpty ? '$call;' : '$target = $call;';
  if (ff) {
    final t = '${s.page}()';
    final f = _filtersDart(s.filters, ff: true);
    return switch (op) {
      SupaOp.select => assign('await $t.queryRows(queryFn: (q) => q$f$order)'),
      SupaOp.insert => assign('await $t.insert(${_mapDart(s.options)})'),
      SupaOp.update => assign(
        'await $t.update(data: ${_mapDart(s.options)}, matchingRows: (rows) => rows$f)',
      ),
      SupaOp.delete => assign('await $t.delete(matchingRows: (rows) => rows$f)'),
    };
  }
  final base = 'Supabase.instance.client.from(${DartWriter.string(s.field)})';
  final f = _filtersDart(s.filters, ff: false);
  return switch (op) {
    SupaOp.select => assign('await $base.select()$f$order'),
    SupaOp.insert => assign('await $base.insert(${_mapDart(s.options)})'),
    SupaOp.update => assign('await $base.update(${_mapDart(s.options)})$f'),
    SupaOp.delete => assign('await $base.delete()$f'),
  };
}

/// Filters of `q.eqOrNull('a', x).order('b')` (FlutterFlow) or of a
/// supabase_flutter chain. Null when something else is in the chain.
({List<QueryFilter> filters, String order, bool ascending})? _chain(
  Expression e,
  bool Function(Expression base) isBase,
) {
  final filters = <QueryFilter>[];
  var order = '';
  var ascending = false;
  var cur = e;
  while (!isBase(cur)) {
    if (cur is! MethodInvocation || cur.target == null) return null;
    final name = cur.methodName.name;
    final args = cur.argumentList.arguments;
    final col = args.firstOrNull?.argumentExpression;
    if (name == 'order' && col is SimpleStringLiteral) {
      order = col.value;
      for (final a in args.skip(1)) {
        if (a is NamedArgument && a.name.lexeme == 'ascending') {
          ascending = a.argumentExpression.toSource() == 'true';
        }
      }
    } else {
      final op = FilterOp.parse(name);
      if (op == null || args.length != 2 || col is! SimpleStringLiteral) return null;
      filters.insert(0, QueryFilter(col.value, op, args[1].argumentExpression.toSource()));
    }
    cur = cur.target!;
  }
  return (filters: filters, order: order, ascending: ascending);
}

/// A realtime query: `<client>.from(table).stream(primaryKey: ['id'])`
/// with one filter, an order and a limit (the limit is read by the caller).
/// [table] is the quoted name or FlutterFlow's `XTable().tableName`.
({
  String table,
  String? ffClass,
  String primaryKey,
  List<QueryFilter> filters,
  String order,
  bool ascending,
})?
recogniseRealtime(Expression e) {
  MethodInvocation? stream;
  final c = _chain(e, (b) {
    if (b is MethodInvocation && b.methodName.name == 'stream') {
      stream = b;
      return true;
    }
    return false;
  });
  final s = stream;
  final from = s?.target;
  if (c == null || s == null || from is! MethodInvocation || from.methodName.name != 'from') {
    return null;
  }
  final client = from.target?.toSource();
  if (client != 'Supabase.instance.client' && client != 'SupaFlow.client') return null;
  final pk = _named(s.argumentList, 'primaryKey');
  final key = pk is ListLiteral ? pk.elements.singleOrNull : null;
  if (key is! SimpleStringLiteral) return null;
  final t = from.argumentList.arguments.singleOrNull?.argumentExpression;
  String table;
  String? ffClass;
  if (t is SimpleStringLiteral) {
    table = t.value;
  } else {
    final m = RegExp(r'^(\w+Table)\(\)\.tableName$').firstMatch(t?.toSource() ?? '');
    if (m == null) return null;
    table = '';
    ffClass = m[1];
  }
  return (
    table: table,
    ffClass: ffClass,
    primaryKey: key.value,
    filters: c.filters,
    order: c.order,
    ascending: c.ascending,
  );
}

/// The filters a realtime query can have: one, compared (no `ilike`).
List<QueryFilter> realtimeFilters(List<QueryFilter> filters) => [
  ...filters.where((f) => f.column.isNotEmpty && f.op != FilterOp.ilike).take(1),
];

/// `.eq('col', x)` of a realtime query (plain names: no `OrNull`).
String realtimeFiltersDart(List<QueryFilter> filters) =>
    _filtersDart(realtimeFilters(filters), ff: false);

/// `(q) => q…` / `(rows) => rows…` → its chain.
({List<QueryFilter> filters, String order, bool ascending})? _fnChain(Expression? fn) {
  if (fn is! FunctionExpression) return null;
  final p = fn.parameters?.parameters.singleOrNull?.name?.lexeme;
  final body = fn.body;
  if (p == null || body is! ExpressionFunctionBody) return null;
  return _chain(body.expression, (b) => b is SimpleIdentifier && b.name == p);
}

Expression? _named(ArgumentList args, String name) {
  for (final a in args.arguments) {
    if (a is NamedArgument && a.name.lexeme == name) return a.argumentExpression;
  }
  return null;
}

Map<String, String>? _map(Expression? e) {
  if (e is! SetOrMapLiteral) return null;
  final out = <String, String>{};
  for (final el in e.elements) {
    if (el is! MapLiteralEntry || el.key is! SimpleStringLiteral) return null;
    out[(el.key as SimpleStringLiteral).value] = el.value.toSource();
  }
  return out;
}

/// Recognises a Supabase call (the awaited expression, without `await`).
ActionStep? recogniseSupabase(Expression e) {
  if (e is! MethodInvocation) return null;
  // FlutterFlow: DepositoTable().queryRows/insert/update/delete(...)
  final t = e.target;
  final tName = switch (t) {
    MethodInvocation(:final target, :final methodName, :final argumentList)
        when target == null && argumentList.arguments.isEmpty =>
      methodName.name,
    InstanceCreationExpression() when t.argumentList.arguments.isEmpty =>
      t.constructorName.type.name.lexeme,
    _ => null,
  };
  if (tName != null && tName.endsWith('Table')) {
    final args = e.argumentList;
    switch (e.methodName.name) {
      case 'queryRows':
        final c = _fnChain(_named(args, 'queryFn'));
        if (c == null || args.arguments.length != 1) return null;
        return ActionStep(
          StepKind.supabase,
          title: SupaOp.select.name,
          page: tName,
          filters: c.filters,
          text: c.order,
          replace: c.ascending,
        );
      case 'insert':
        final data = _map(args.arguments.singleOrNull?.argumentExpression);
        if (data == null) return null;
        return ActionStep(StepKind.supabase, title: SupaOp.insert.name, page: tName, options: data);
      case 'update':
        final data = _map(_named(args, 'data'));
        final c = _fnChain(_named(args, 'matchingRows'));
        if (data == null || c == null || args.arguments.length != 2) return null;
        return ActionStep(
          StepKind.supabase,
          title: SupaOp.update.name,
          page: tName,
          options: data,
          filters: c.filters,
        );
      case 'delete':
        final c = _fnChain(_named(args, 'matchingRows'));
        if (c == null || args.arguments.length != 1) return null;
        return ActionStep(
          StepKind.supabase,
          title: SupaOp.delete.name,
          page: tName,
          filters: c.filters,
        );
    }
    return null;
  }
  // supabase_flutter: Supabase.instance.client.from('t').select().eq(...)
  MethodInvocation? from;
  MethodInvocation? opCall;
  final c = _chain(e, (b) {
    if (b is MethodInvocation &&
        const {'select', 'insert', 'update', 'delete'}.contains(b.methodName.name) &&
        b.target is MethodInvocation &&
        (b.target! as MethodInvocation).methodName.name == 'from') {
      opCall = b;
      from = b.target! as MethodInvocation;
      return true;
    }
    return false;
  });
  final f = from, o = opCall;
  if (c == null || f == null || o == null) return null;
  final client = f.target?.toSource();
  if (client != 'Supabase.instance.client' && client != 'SupaFlow.client') return null;
  final table = f.argumentList.arguments.singleOrNull?.argumentExpression;
  if (table is! SimpleStringLiteral) return null;
  final op = SupaOp.of(o.methodName.name);
  Map<String, String> data = const {};
  if (op == SupaOp.insert || op == SupaOp.update) {
    final m = _map(o.argumentList.arguments.singleOrNull?.argumentExpression);
    if (m == null) return null;
    data = m;
  } else if (o.argumentList.arguments.isNotEmpty) {
    return null; // select('a, b') etc.
  }
  return ActionStep(
    StepKind.supabase,
    title: op.name,
    field: table.value,
    filters: c.filters,
    options: data,
    text: c.order,
    replace: c.ascending,
  );
}
