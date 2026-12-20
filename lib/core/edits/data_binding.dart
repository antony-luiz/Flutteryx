/// Texts and lists bound to data (App State, page state, database rows), as
/// FlutterFlow's "Set from Variable" and "Generate Dynamic Children".
///
/// Pure Dart: no Flutter import (flutteryx-check builds with it).
library;

String _quote(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$').replaceAll('\n', r'\n')}'";

String _unquote(String s) => s
    .substring(1, s.length - 1)
    .replaceAll(r'\n', '\n')
    .replaceAll(r"\'", "'")
    .replaceAll(r'\$', r'$')
    .replaceAll(r'\\', r'\');

/// Text shown for [value] (Dart of type [type]); [fallback] when it's null
/// or empty (FlutterFlow's "Default Variable Value").
///
/// FlutterFlow projects use `valueOrDefault<String>(x, 'padrão')` as there.
String textBindingCode(String value, String type, String? fallback, {required bool ff}) {
  final v = value.trim();
  final t = type.trim().replaceAll(' ', '');
  final nullable = t.endsWith('?') || t.isEmpty || t == 'dynamic' || t == 'var';
  final isString = t == 'String' || t == 'String?';
  final hasDefault = fallback != null && fallback.isNotEmpty;
  if (ff) {
    final str = isString ? v : (nullable ? '$v?.toString()' : '$v.toString()');
    return 'valueOrDefault<String>($str, ${_quote(fallback ?? '')})';
  }
  if (isString && !nullable) {
    return hasDefault ? '$v.isEmpty ? ${_quote(fallback)} : $v' : v;
  }
  if (isString) return '$v ?? ${_quote(fallback ?? '')}';
  if (nullable) return '$v?.toString() ?? ${_quote(fallback ?? '')}';
  return '$v.toString()';
}

/// [code] without spaces, line breaks and trailing commas, to compare code
/// however it was formatted (`row ?.nome,` reads as `row?.nome`).
String flatCode(String code) =>
    code.replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp(r',(?=[)\]}])'), '');

/// The variable and field a text reads (`row?.nome`, `row?['nome']`,
/// inside `valueOrDefault<String>(…)` or not), or null.
({String variable, String field})? fieldReadBy(String src) {
  final value = flatCode(readTextBinding(src)?.value ?? src)
      .replaceFirst(RegExp(r'\??\.toString\(\)$'), '');
  final m = RegExp(r'''^(\w+)[?!]?(?:\.(\w+)|\[['"](\w+)['"]\])[?!]?$''').firstMatch(value);
  return m == null ? null : (variable: m[1]!, field: m[2] ?? m[3]!);
}

/// The value and default text of a [textBindingCode] result, or null when
/// [src] isn't one.
({String value, String fallback})? readTextBinding(String src) {
  final s = src.trim();
  final str = r"""('(?:[^'\\]|\\.)*')""";
  RegExpMatch? m(String re) => RegExp('^$re\$', dotAll: true).firstMatch(s);
  String strip(String v) => v.replaceFirst(RegExp(r'\??\.toString\(\)$'), '');
  if (m(
        // FlutterFlow may break `valueOrDefault<\n  String>(` over lines.
        r'valueOrDefault\s*<\s*String\s*>\s*\(\s*(.+),\s*'
        '$str'
        r',?\s*\)',
      )
      case final r?) {
    return (value: strip(r[1]!.trim()), fallback: _unquote(r[2]!));
  }
  if (m(
        r'(.+?)\.isEmpty\s*\?\s*'
        '$str'
        r'\s*:\s*(.+)',
      )
      case final r? when r[1]!.trim() == r[3]!.trim()) {
    return (value: r[1]!.trim(), fallback: _unquote(r[2]!));
  }
  if (m(
        r'(.+?)\s*\?\?\s*'
        '$str',
      )
      case final r?) {
    return (value: strip(r[1]!.trim()), fallback: _unquote(r[2]!));
  }
  return null;
}

/// Where a ListView's children come from.
sealed class ListSource {
  const ListSource();
}

/// A list variable (`FFAppState().itens`, `_model.linhas`).
final class ListFromValue extends ListSource {
  const ListFromValue(this.code, {this.nullable = false});
  final String code;
  final bool nullable;
}

/// Rows of a Supabase table, read when the widget appears.
final class ListFromTable extends ListSource {
  const ListFromTable(this.table, {this.ffClass, this.realtime = false, this.streamVar});
  final String table;

  /// FlutterFlow table class (`ClientesTable`) in FlutterFlow projects.
  final String? ffClass;

  /// "Tempo real": a `StreamBuilder` that follows the table (Supabase
  /// realtime) instead of reading it once.
  final bool realtime;

  /// State field that keeps the realtime stream (`listTarefasRowsStream`),
  /// so a rebuild does not open it again.
  final String? streamVar;

  ListFromTable withRealtime(bool on, {String? streamVar}) =>
      ListFromTable(table, ffClass: ffClass, realtime: on, streamVar: streamVar);

  /// Element type of the rows.
  String get rowType =>
      ffClass != null ? ffClass!.replaceFirst(RegExp(r'Table$'), 'Row') : 'Map<String, dynamic>';

  /// The realtime `stream:`, kept in [streamVar].
  String get stream {
    final s = streamVar ?? 'rowsStream';
    final ff = ffClass;
    return ff != null
        ? "$s ??= SupaFlow.client.from($ff().tableName).stream(primaryKey: ['id'])"
              '.map((list) => list.map((item) => $rowType(item)).toList())'
        : "$s ??= Supabase.instance.client.from(${_quote(table)}).stream(primaryKey: ['id'])";
  }
}

/// Name of the current item inside the item builder.
const listItemName = 'item';

/// A `ListView.builder` whose items come from [source]. [args] are its
/// other arguments (`padding: …, shrinkWrap: true`), [child] the item
/// widget, [item] / [index] the names it reads them by (FlutterFlow writes
/// `contasItem` / `contasIndex`). A table wraps the list in a `FutureBuilder`
/// that shows a spinner while the rows load.
String boundListViewCode({
  required ListSource source,
  required String args,
  required String child,
  String item = listItemName,
  String index = 'index',
  String loading = 'const CircularProgressIndicator()',
}) {
  final rest = args.trim().isEmpty ? '' : '${args.trim()}${args.trim().endsWith(',') ? '' : ','} ';
  String list(String items) =>
      'ListView.builder(${rest}itemCount: $items.length, '
      'itemBuilder: (context, $index) {\n'
      'final $item = $items[$index];\n'
      'return ${child.trim()};\n'
      '},)';
  switch (source) {
    case ListFromValue(:final code, :final nullable):
      return list(nullable ? '($code ?? const [])' : code);
    case ListFromTable():
      return futureRowsCode(source, list('rows'), loading: loading);
  }
}

/// [child] built from the rows of [source], read when it appears: a
/// `FutureBuilder` with a spinner while they load and `rows` inside.
String futureRowsCode(
  ListFromTable source,
  String child, {
  String loading = 'const CircularProgressIndicator()',
}) {
  final ffClass = source.ffClass;
  if (source.realtime) {
    return 'StreamBuilder<List<${source.rowType}>>(stream: ${source.stream}, '
        'builder: (context, snapshot) {\n'
        'if (!snapshot.hasData) {\n'
        'return ${centered(loading)};\n'
        '}\n'
        'final rows = snapshot.data!;\n'
        'return ${child.trim()};\n'
        '},)';
  }
  final (type, future) = ffClass != null
      ? (
          'List<${ffClass.replaceFirst(RegExp(r'Table$'), 'Row')}>',
          '$ffClass().queryRows(queryFn: (q) => q)',
        )
      : (
          'List<Map<String, dynamic>>',
          'Supabase.instance.client.from(${_quote(source.table)}).select()',
        );
  return 'FutureBuilder<$type>(future: $future, builder: (context, snapshot) {\n'
      'if (!snapshot.hasData) {\n'
      'return ${centered(loading)};\n'
      '}\n'
      'final rows = snapshot.data!;\n'
      'return ${child.trim()};\n'
      '},)';
}

/// [loading] (an indicator's code) centered, `const` kept in front.
String centered(String loading) => loading.startsWith('const ')
    ? 'const Center(child: ${loading.substring(6)})'
    : 'Center(child: $loading)';

/// The table read by a `FutureBuilder`'s `future:` source, if any.
ListFromTable? tableOfFuture(String futureSource) {
  final f = futureSource.trim();
  // Realtime: `xStream ??= ….stream(primaryKey: […])…`.
  final live = RegExp(r'\.stream\(\s*primaryKey').hasMatch(f);
  final field = live ? (RegExp(r'^(\w+)\s*\?\?=').firstMatch(f)?[1]) : null;
  final sb = RegExp(r"""\.from\(\s*['"]([^'"]+)['"]\s*\)""").firstMatch(f);
  if (sb != null) return ListFromTable(sb[1]!, realtime: live, streamVar: field);
  final ff = RegExp(r'^(\w+Table)\(\)\.query(?:Rows|SingleRow)\(').firstMatch(f);
  if (ff != null) return ListFromTable('', ffClass: ff[1]);
  // FlutterFlow's realtime: `SupaFlow.client.from(XTable().tableName).stream(…)`.
  final rt = RegExp(r'\.from\(\s*(\w+Table)\(\)\.tableName\s*\)').firstMatch(f);
  if (rt != null) return ListFromTable('', ffClass: rt[1], realtime: live, streamVar: field);
  return null;
}

/// The list an item builder reads and the names of its item and index:
/// `(context, index) { final item = X[index]; …` or FlutterFlow's
/// `(context, contasIndex) { final contasItem = contas[contasIndex]; …`.
({String list, String item, String index})? listItemOf(String builderSource) {
  final m = RegExp(
    r'\(\s*\w+\s*,\s*(\w+)\s*,?\s*\)\s*\{\s*final\s+(\w+)\s*=\s*([^;]+?)\[\s*\1\s*\]\s*;',
  ).firstMatch(builderSource);
  return m == null ? null : (list: m[3]!.trim(), item: m[2]!, index: m[1]!);
}

/// The list read by an item builder, if any.
String? itemListOf(String builderSource) => listItemOf(builderSource)?.list;

/// How a field [column] of the current [item] is read: `item.nome` for a
/// FlutterFlow row or struct (its getter [dartName]), `item['nome']` for a
/// map.
String itemFieldCode(String column, {String? dartName, String item = listItemName}) =>
    dartName != null ? '$item.$dartName' : "$item[${_quote(column)}]";

/// Element type of a list type (`List<ClienteStruct>?` → `ClienteStruct`).
String? listElementType(String type) =>
    RegExp(r'^List<\s*(\w+)\s*>\??$').firstMatch(type.replaceAll(' ', ''))?[1];

/// Fields of a data class (FlutterFlow struct): its `Type get name =>`
/// getters, as (name, type).
List<(String, String)> structFields(String classSource) => [
  for (final m in RegExp(
    r'^\s+([\w<>?, ]+?)\s+get\s+(\w+)\s*=>',
    multiLine: true,
  ).allMatches(classSource))
    if (m[2] != 'hashCode' && !m[2]!.startsWith('_')) (m[2]!, m[1]!.trim()),
];
