// The "Banco local" action block: a row added, read, changed or removed in
// the app's local database (`LocalDb` of lib/local_db/local_db.dart).
//
// step.title: insert | list | get | update | delete | clear
// step.field: the table; step.options: column → value (insert, update);
// step.extra: the row id (get, update, delete); step.value: where the
// result goes (the new id, the rows or the row).

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../../app/i18n.dart';
import 'actions_codec.dart';

/// The operations, with their label.
final localDbOps = {
  'insert': tr('Adicionar linha'),
  'list': tr('Ler todas as linhas'),
  'get': tr('Ler uma linha'),
  'update': tr('Alterar linha'),
  'delete': tr('Excluir linha'),
  'clear': tr('Apagar a tabela inteira'),
};

String _map(Map<String, String> values) =>
    '{${values.entries.where((e) => e.value.trim().isNotEmpty).map((e) => "'${e.key}': ${e.value.trim()}").join(', ')}}';

/// The statement of a "Banco local" step ('' while it isn't filled in).
String localDbDart(ActionStep s) {
  if (s.field.isEmpty) return '';
  final t = "'${s.field}'";
  final target = s.value.trim().isEmpty ? '' : '${s.value.trim()} = ';
  final id = s.extra.trim();
  switch (s.title) {
    case 'insert':
      return '${target}await LocalDb.insert($t, ${_map(s.options)});';
    case 'list':
      return '${target}await LocalDb.list($t);';
    case 'get':
      return id.isEmpty ? '' : '${target}await LocalDb.get($t, $id);';
    case 'update':
      return id.isEmpty ? '' : 'await LocalDb.update($t, $id, ${_map(s.options)});';
    case 'delete':
      return id.isEmpty ? '' : 'await LocalDb.delete($t, $id);';
    case 'clear':
      return 'await LocalDb.clear($t);';
    default:
      return '';
  }
}

/// The step written as [source], or null when it isn't a LocalDb call.
ActionStep? recogniseLocalDb(String source) {
  final src = source.trim();
  if (!src.contains('LocalDb.')) return null;
  final m = RegExp(
    r'^(?:((?:_model\.)?\w+) = )?await LocalDb\.(insert|list|get|update|delete|clear)\((.*)\);$',
    dotAll: true,
  ).firstMatch(src);
  if (m == null) return null;
  final unit = parseString(content: 'f() => g(${m[3]});', throwIfDiagnostics: false).unit;
  final fn = unit.declarations.whereType<FunctionDeclaration>().firstOrNull;
  final body = fn?.functionExpression.body;
  if (body is! ExpressionFunctionBody || body.expression is! MethodInvocation) return null;
  final args = [
    for (final a in (body.expression as MethodInvocation).argumentList.arguments)
      a.argumentExpression,
  ];
  if (args.isEmpty || args.first is! SimpleStringLiteral) return null;
  final table = (args.first as SimpleStringLiteral).value;
  Map<String, String> values(Expression? e) {
    if (e is! SetOrMapLiteral) return const {};
    return {
      for (final el in e.elements)
        if (el is MapLiteralEntry && el.key is SimpleStringLiteral)
          (el.key as SimpleStringLiteral).value: el.value.toSource(),
    };
  }

  final op = m[2]!;
  final rest = args.skip(1).toList();
  return switch (op) {
    'insert' => ActionStep(
      StepKind.localDb,
      title: op,
      field: table,
      options: values(rest.firstOrNull),
      value: m[1] ?? '',
    ),
    'update' => ActionStep(
      StepKind.localDb,
      title: op,
      field: table,
      extra: rest.firstOrNull?.toSource() ?? '',
      options: values(rest.length > 1 ? rest[1] : null),
    ),
    'get' || 'delete' => ActionStep(
      StepKind.localDb,
      title: op,
      field: table,
      extra: rest.firstOrNull?.toSource() ?? '',
      value: m[1] ?? '',
    ),
    _ => ActionStep(StepKind.localDb, title: op, field: table, value: m[1] ?? ''),
  };
}

/// What the step says in the flow ("Banco local: adicionar linha em tarefas").
String localDbLabel(ActionStep s) =>
    trf('Banco local: {0} ({1})', [localDbOps[s.title] ?? s.title, s.field]);

/// The Dart type of the step's result.
String localDbOutputType(ActionStep s) => switch (s.title) {
  'insert' => 'int?',
  'list' => 'List<Map<String, dynamic>>?',
  'get' => 'Map<String, dynamic>?',
  _ => 'dynamic',
};
