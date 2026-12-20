import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../../app/i18n.dart';

/// Where a project keeps its Supabase URL and anon key.
enum SupabaseConfigKind {
  /// `lib/backend/supabase/supabase.dart` (FlutterFlow; managed there).
  flutterFlow,

  /// `lib/supabase_config.dart` (created by Flutteryx).
  flutteryx,

  /// `Supabase.initialize(url: '...', anonKey: '...')` somewhere in lib.
  inline,
}

class SupabaseConfig {
  const SupabaseConfig({
    required this.url,
    required this.anonKey,
    required this.file,
    required this.kind,
  });
  final String url;
  final String anonKey;
  final String file;
  final SupabaseConfigKind kind;

  /// `kdbg…me.supabase.co`.
  String get host => Uri.tryParse(url)?.host ?? url;

  /// Key with the middle hidden, for display.
  String get maskedKey => anonKey.length <= 12
      ? '••••'
      : '${anonKey.substring(0, 6)}••••${anonKey.substring(anonKey.length - 4)}';
}

String? _stringConst(String source, String name) {
  final m = RegExp('\\b${RegExp.escape(name)}\\s*=\\s*\\r?\\n?\\s*([\'"])([^\'"]+)\\1')
      .firstMatch(source);
  return m?.group(2);
}

/// Finds the Supabase settings in [buffers] (path → source).
SupabaseConfig? findSupabaseConfig(Map<String, String> buffers) {
  SupabaseConfig? inline;
  for (final e in buffers.entries) {
    final n = e.key.replaceAll('\\', '/');
    final src = e.value;
    if (n.endsWith('/lib/backend/supabase/supabase.dart')) {
      final url = _stringConst(src, '_kSupabaseUrl');
      final key = _stringConst(src, '_kSupabaseAnonKey');
      if (url != null && key != null) {
        return SupabaseConfig(
          url: url,
          anonKey: key,
          file: e.key,
          kind: SupabaseConfigKind.flutterFlow,
        );
      }
    }
    if (n.endsWith('/lib/supabase_config.dart')) {
      final url = _stringConst(src, 'supabaseUrl');
      final key = _stringConst(src, 'supabaseAnonKey');
      if (url != null && key != null) {
        return SupabaseConfig(
          url: url,
          anonKey: key,
          file: e.key,
          kind: SupabaseConfigKind.flutteryx,
        );
      }
    }
    if (inline == null && src.contains('Supabase.initialize(')) {
      final url = RegExp(r'''url:\s*['"]([^'"]+)['"]''').firstMatch(src)?.group(1);
      final key = RegExp(r'''anonKey:\s*['"]([^'"]+)['"]''').firstMatch(src)?.group(1);
      if (url != null && key != null) {
        inline = SupabaseConfig(
          url: url,
          anonKey: key,
          file: e.key,
          kind: SupabaseConfigKind.inline,
        );
      }
    }
  }
  return inline;
}

/// One column of a table.
class SupaColumn {
  const SupaColumn({
    required this.name,
    required this.pgType,
    required this.dartType,
    this.dartName,
    this.isPrimaryKey = false,
    this.isRequired = false,
  });

  /// Database name (`id_compra`).
  final String name;

  /// FlutterFlow row getter (`idCompra`), when generated.
  final String? dartName;
  final String pgType;
  final String dartType;
  final bool isPrimaryKey;
  final bool isRequired;
}

class SupaTable {
  const SupaTable({required this.name, required this.columns, this.className});

  /// Database name (`ordens_de_servio`).
  final String name;

  /// FlutterFlow table class (`OrdensDeServioTable`), when generated.
  final String? className;
  final List<SupaColumn> columns;
}

/// `ordens_de_servio` → `OrdensDeServioTable` (FlutterFlow's naming).
/// Non-ASCII letters are dropped, as FlutterFlow does
/// (`ordens de serviço` → `OrdensDeServioTable`).
String flutterFlowTableClass(String table) {
  final parts = table
      .split(RegExp(r'[_\s-]+'))
      .map((p) => p.replaceAll(RegExp('[^A-Za-z0-9]'), ''))
      .where((p) => p.isNotEmpty);
  return '${parts.map((p) => p[0].toUpperCase() + p.substring(1)).join()}Table';
}

const _pgOf = {
  'int': 'int8',
  'double': 'float8',
  'String': 'text',
  'bool': 'bool',
  'DateTime': 'timestamptz',
  'dynamic': 'jsonb',
};

/// Tables FlutterFlow generated in `lib/backend/supabase/database/tables/`
/// (works offline).
List<SupaTable> tablesFromFlutterFlow(Map<String, String> buffers) {
  final out = <SupaTable>[];
  for (final e in buffers.entries) {
    final n = e.key.replaceAll('\\', '/');
    if (!n.contains('/lib/backend/supabase/database/tables/')) continue;
    final unit = parseString(content: e.value, throwIfDiagnostics: false).unit;
    String? tableName, className;
    final cols = <SupaColumn>[];
    for (final d in unit.declarations) {
      if (d is! ClassDeclaration) continue;
      final cls = d.namePart.typeName.lexeme;
      for (final m in d.body.members) {
        if (m is! MethodDeclaration || !m.isGetter) continue;
        final body = m.body;
        final expr = body is ExpressionFunctionBody ? body.expression : null;
        if (m.name.lexeme == 'tableName' && expr is SimpleStringLiteral) {
          tableName = expr.value;
          className = cls;
          continue;
        }
        // `String? get nome => getField<String>('nome');` (also `!`, lists)
        var call = expr;
        if (call is PostfixExpression) call = call.operand;
        if (call is! MethodInvocation) continue;
        final fn = call.methodName.name;
        if (fn != 'getField' && fn != 'getListField') continue;
        final arg = call.argumentList.arguments.firstOrNull;
        if (arg is! SimpleStringLiteral) continue;
        final t = call.typeArguments?.arguments.firstOrNull?.toSource() ?? 'dynamic';
        final list = fn == 'getListField';
        cols.add(
          SupaColumn(
            name: arg.value,
            dartName: m.name.lexeme,
            dartType: list ? 'List<$t>' : t,
            pgType: list ? '${_pgOf[t] ?? 'jsonb'}[]' : (_pgOf[t] ?? 'jsonb'),
            isPrimaryKey: arg.value == 'id',
            isRequired: expr is PostfixExpression,
          ),
        );
      }
    }
    if (tableName != null) {
      out.add(SupaTable(name: tableName, className: className, columns: cols));
    }
  }
  out.sort((a, b) => a.name.compareTo(b.name));
  return out;
}

String _dartFor(String pg) => switch (pg) {
  'smallint' || 'integer' || 'bigint' || 'int2' || 'int4' || 'int8' => 'int',
  'real' || 'double precision' || 'numeric' || 'float4' || 'float8' => 'double',
  'boolean' || 'bool' => 'bool',
  _ when pg.startsWith('timestamp') || pg == 'date' => 'DateTime',
  'json' || 'jsonb' => 'dynamic',
  _ when pg.endsWith('[]') => 'List<${_dartFor(pg.substring(0, pg.length - 2))}>',
  _ => 'String',
};

/// Parses the OpenAPI document PostgREST serves at `/rest/v1/`.
List<SupaTable> tablesFromOpenApi(String json, {Set<String> generated = const {}}) {
  final doc = jsonDecode(json);
  final defs = doc is Map ? doc['definitions'] : null;
  if (defs is! Map) return const [];
  final out = <SupaTable>[];
  defs.forEach((name, def) {
    if (def is! Map) return;
    final props = def['properties'];
    final required = {...?(def['required'] as List?)?.cast<String>()};
    final cols = <SupaColumn>[];
    if (props is Map) {
      props.forEach((col, p) {
        if (p is! Map) return;
        final fmt = '${p['format'] ?? p['type'] ?? ''}';
        final pg = fmt.replaceAll('"', '');
        cols.add(
          SupaColumn(
            name: '$col',
            pgType: pg,
            dartType: _dartFor(pg),
            isPrimaryKey: '${p['description'] ?? ''}'.contains('<pk/>'),
            isRequired: required.contains(col),
          ),
        );
      });
    }
    final cls = flutterFlowTableClass('$name');
    out.add(
      SupaTable(name: '$name', columns: cols, className: generated.contains(cls) ? cls : null),
    );
  });
  out.sort((a, b) => a.name.compareTo(b.name));
  return out;
}

class SupabaseSchemaException implements Exception {
  const SupabaseSchemaException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// `lib/supabase_config.dart` Flutteryx writes for non-FlutterFlow projects.
String supabaseConfigSource(String url, String anonKey) =>
    '''/// Supabase project settings (Flutteryx › Supabase).
///
/// The anon key is public by design (it only allows what your Row Level
/// Security policies allow); never put the service_role key in the app.
const supabaseUrl = '${url.replaceAll("'", '')}';
const supabaseAnonKey = '${anonKey.replaceAll("'", '')}';
''';

/// Makes `main()` initialize Supabase before `runApp`. Returns null when
/// there is no `void main()` to change.
String? wireSupabaseInMain(String main) {
  if (main.contains('Supabase.initialize(')) return main;
  final unit = parseString(content: main, throwIfDiagnostics: false).unit;
  FunctionDeclaration? fn;
  for (final d in unit.declarations) {
    if (d is FunctionDeclaration && d.name.lexeme == 'main') fn = d;
  }
  final body = fn?.functionExpression.body;
  if (fn == null || body is! BlockFunctionBody) return null;
  final eol = main.contains('\r\n') ? '\r\n' : '\n';
  var out = main;
  final init =
      '$eol  WidgetsFlutterBinding.ensureInitialized();'
      '$eol  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);';
  // Insert after `{`, make the function async and return a Future.
  final open = body.block.leftBracket.end;
  final already = main.substring(body.offset, body.end).contains('ensureInitialized');
  out = out.replaceRange(
    open,
    open,
    already ? '$eol  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);' : init,
  );
  if (!body.isAsynchronous) {
    out = out.replaceRange(body.block.offset, body.block.offset, 'async ');
  }
  final ret = fn.returnType;
  if (ret != null && ret.toSource() == 'void') {
    out = out.replaceRange(ret.offset, ret.end, 'Future<void>');
  } else if (ret == null) {
    out = out.replaceRange(fn.name.offset, fn.name.offset, 'Future<void> ');
  }
  for (final imp in ['package:supabase_flutter/supabase_flutter.dart', 'supabase_config.dart']) {
    if (out.contains("'$imp'")) continue;
    final last = RegExp(r'^import [^\n]*;\r?\n', multiLine: true).allMatches(out).lastOrNull;
    final at = last?.end ?? 0;
    out = "${out.substring(0, at)}import '$imp';$eol${out.substring(at)}";
  }
  return out;
}

/// `abcd…` from `https://abcd….supabase.co`.
String? projectRef(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.endsWith('.supabase.co') ? host.split('.').first : null;
}

/// Lists columns of the `public` schema (with primary keys).
const schemaSql = '''
select c.table_name, c.column_name, c.udt_name, c.is_nullable,
  exists (
    select 1 from information_schema.table_constraints tc
    join information_schema.key_column_usage k
      on tc.constraint_name = k.constraint_name and tc.table_schema = k.table_schema
    where tc.constraint_type = 'PRIMARY KEY' and tc.table_schema = 'public'
      and tc.table_name = c.table_name and k.column_name = c.column_name
  ) as is_pk
from information_schema.columns c
where c.table_schema = 'public'
order by c.table_name, c.ordinal_position;
''';

/// Rows of [schemaSql] (as returned by the Management API) → tables.
List<SupaTable> tablesFromSqlRows(String json, {Set<String> generated = const {}}) {
  final rows = jsonDecode(json);
  if (rows is! List) return const [];
  final byTable = <String, List<SupaColumn>>{};
  for (final r in rows) {
    if (r is! Map) continue;
    var udt = '${r['udt_name']}';
    final isArray = udt.startsWith('_');
    if (isArray) udt = udt.substring(1);
    final pg = isArray ? '$udt[]' : udt;
    (byTable['${r['table_name']}'] ??= []).add(
      SupaColumn(
        name: '${r['column_name']}',
        pgType: pg,
        dartType: _dartFor(pg),
        isPrimaryKey: r['is_pk'] == true,
        isRequired: r['is_nullable'] == 'NO',
      ),
    );
  }
  final out = [
    for (final e in byTable.entries)
      SupaTable(
        name: e.key,
        columns: e.value,
        className: generated.contains(flutterFlowTableClass(e.key))
            ? flutterFlowTableClass(e.key)
            : null,
      ),
  ]..sort((a, b) => a.name.compareTo(b.name));
  return out;
}

/// A project of the user's Supabase account.
class SupaProject {
  const SupaProject({required this.ref, required this.name, this.region = '', this.status = ''});
  final String ref;
  final String name;
  final String region;
  final String status;

  String get url => 'https://$ref.supabase.co';
}

/// Page where personal access tokens are created.
const supabaseTokensUrl = 'https://supabase.com/dashboard/account/tokens';

Future<String> _managementGet(String path, String token) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.getUrl(Uri.parse('https://api.supabase.com$path'));
    req.headers.set('Authorization', 'Bearer ${token.trim()}');
    final res = await req.close().timeout(const Duration(seconds: 30));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw SupabaseSchemaException(
        tr('Token recusado. Gere um em supabase.com › Account › Access Tokens.'),
      );
    }
    if (res.statusCode >= 300) {
      throw SupabaseSchemaException('O Supabase respondeu ${res.statusCode}.');
    }
    return body;
  } on SocketException {
    throw SupabaseSchemaException(tr('Sem conexão com o Supabase (verifique a internet).'));
  } on HandshakeException {
    throw SupabaseSchemaException(tr('Falha de conexão segura com o Supabase.'));
  } finally {
    client.close(force: true);
  }
}

/// Projects the access token can see.
Future<List<SupaProject>> listSupabaseProjects(String token) async =>
    parseSupabaseProjects(await _managementGet('/v1/projects', token));

List<SupaProject> parseSupabaseProjects(String json) {
  final list = jsonDecode(json);
  if (list is! List) return const [];
  return [
    for (final p in list)
      if (p is Map && (p['id'] ?? p['ref']) != null)
        SupaProject(
          ref: '${p['ref'] ?? p['id']}',
          name: '${p['name'] ?? p['id']}',
          region: '${p['region'] ?? ''}',
          status: '${p['status'] ?? ''}',
        ),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// The public key apps use (`anon`, or the newer `publishable` key).
Future<String> fetchSupabaseAnonKey(String ref, String token) async {
  final key = pickAnonKey(await _managementGet('/v1/projects/$ref/api-keys', token));
  if (key == null) throw SupabaseSchemaException(tr('O projeto não tem chave anon/publishable.'));
  return key;
}

String? pickAnonKey(String json) {
  final keys = jsonDecode(json);
  if (keys is! List) return null;
  String? of(bool Function(Map k) test) => keys
      .whereType<Map>()
      .where(test)
      .map((k) => k['api_key'])
      .whereType<String>()
      .where((k) => k.isNotEmpty)
      .firstOrNull;
  return of((k) => k['name'] == 'anon') ?? of((k) => k['type'] == 'publishable');
}

/// Reads the schema through the Supabase Management API with a personal
/// access token (Supabase › Account › Access Tokens).
Future<String> fetchSchemaWithToken(String ref, String token) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.postUrl(
      Uri.parse('https://api.supabase.com/v1/projects/$ref/database/query'),
    );
    req.headers
      ..set('Authorization', 'Bearer $token')
      ..contentType = ContentType.json;
    req.write(jsonEncode({'query': schemaSql}));
    final res = await req.close().timeout(const Duration(seconds: 30));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw SupabaseSchemaException(
        tr('Token recusado. Gere um em supabase.com › Account › Access Tokens.'),
      );
    }
    if (res.statusCode == 404) {
      throw SupabaseSchemaException(tr('Projeto não encontrado para este token.'));
    }
    if (res.statusCode >= 300) {
      throw SupabaseSchemaException('O Supabase respondeu ${res.statusCode}.');
    }
    return body;
  } on SocketException {
    throw SupabaseSchemaException(tr('Sem conexão com o Supabase (verifique a internet).'));
  } on HandshakeException {
    throw SupabaseSchemaException(tr('Falha de conexão segura com o Supabase.'));
  } finally {
    client.close(force: true);
  }
}
