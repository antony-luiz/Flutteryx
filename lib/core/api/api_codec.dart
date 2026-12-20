import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../../app/i18n.dart';
import '../edits/rename.dart';

/// HTTP methods of an API call (FlutterFlow's `ApiCallType`).
const apiMethods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD'];

/// Body formats (FlutterFlow's `BodyType`).
const apiBodyTypes = ['JSON', 'TEXT', 'X_WWW_FORM_URL_ENCODED', 'NONE'];

/// Types of call variables and of the JSON fields read from a response.
const apiVariableTypes = ['String', 'int', 'double', 'bool'];
const apiPathTypes = ['String', 'int', 'double', 'bool', 'List', 'dynamic'];

/// Where API calls live: FlutterFlow's file, or Flutteryx's own.
const flutterFlowApiFile = 'lib/backend/api_requests/api_calls.dart';
const flutteryxApiFile = 'lib/api/api_calls.dart';
const flutteryxApiManagerFile = 'lib/api/api_manager.dart';

class ApiVariable {
  const ApiVariable(this.name, {this.type = 'String', this.defaultValue = ''});
  final String name;
  final String type;

  /// Default as Dart source (`''`, `0`); empty = no default.
  final String defaultValue;
}

/// A value read from the response (`static String? nome(dynamic response)`).
class ApiJsonPath {
  const ApiJsonPath(this.name, this.path, {this.type = 'String'});
  final String name;

  /// JSONPath (`$.data[0].nome`, `$[:].id`).
  final String path;
  final String type;
}

/// One API call. URL, header and parameter values use `[variable]`, the
/// body uses `<variable>` (FlutterFlow's notation); the code uses `${…}`.
class ApiCallDef {
  const ApiCallDef({
    required this.name,
    this.method = 'GET',
    this.url = '',
    this.headers = const [],
    this.params = const [],
    this.body = '',
    this.bodyType = 'JSON',
    this.variables = const [],
    this.paths = const [],
    this.file,
    this.offset,
    this.end,
  });

  /// `apiBUSCAnome` (callName).
  final String name;
  final String method;
  final String url;
  final List<(String, String)> headers;
  final List<(String, String)> params;
  final String body;
  final String bodyType;
  final List<ApiVariable> variables;
  final List<ApiJsonPath> paths;

  /// Where it was read from (to rewrite it in place).
  final String? file;
  final int? offset;
  final int? end;

  /// `apiBUSCAnome` → `ApiBUSCAnomeCall`.
  String get className => apiClassName(name);

  bool get hasBody => method != 'GET' && method != 'HEAD' && bodyType != 'NONE';

  ApiCallDef copyWith({
    String? name,
    String? method,
    String? url,
    List<(String, String)>? headers,
    List<(String, String)>? params,
    String? body,
    String? bodyType,
    List<ApiVariable>? variables,
    List<ApiJsonPath>? paths,
  }) => ApiCallDef(
    name: name ?? this.name,
    method: method ?? this.method,
    url: url ?? this.url,
    headers: headers ?? this.headers,
    params: params ?? this.params,
    body: body ?? this.body,
    bodyType: bodyType ?? this.bodyType,
    variables: variables ?? this.variables,
    paths: paths ?? this.paths,
    file: file,
    offset: offset,
    end: end,
  );
}

/// `api BUSCA nome` → `ApiBUSCAnomeCall` (first letter up, rest kept).
String apiClassName(String name) {
  final id = asciiFold(name).replaceAll(RegExp('[^A-Za-z0-9_]'), '');
  if (id.isEmpty) return 'ApiCall';
  final c = safeIdentifier(id[0].toUpperCase() + id.substring(1), type: true);
  return '${c}Call';
}

/// A valid call name (`buscar clientes` → `buscarClientes`).
String apiCallName(String raw) {
  final parts = asciiFold(raw).split(RegExp('[^A-Za-z0-9]+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '';
  return safeIdentifier(
    parts.first[0].toLowerCase() +
        parts.first.substring(1) +
        parts.skip(1).map((p) => p[0].toUpperCase() + p.substring(1)).join(),
  );
}

// ------------------------------------------------------------------ parse

/// Inner text of a string literal as written (`'a${b}'` → `a${b}`).
String _inner(String lit) {
  var s = lit.trim();
  if (s.startsWith('r')) s = s.substring(1);
  for (final q in const ["'''", '"""', "'", '"']) {
    if (s.startsWith(q) && s.endsWith(q) && s.length >= 2 * q.length) {
      return s.substring(q.length, s.length - q.length);
    }
  }
  return s;
}

/// Code text → display text: `${x}` / `$x` → `[x]`.
String _codeToTemplate(String code) => code
    .replaceAllMapped(RegExp(r'\$\{(\w+)\}'), (m) => '[${m.group(1)}]')
    .replaceAllMapped(RegExp(r'\$(\w+)'), (m) => '[${m.group(1)}]')
    .replaceAll(r"\'", "'")
    .replaceAll(r'\\', r'\');

/// Body code → display: FlutterFlow's escaped strings become `"<x>"`.
String _bodyToTemplate(String code) => code
    .replaceAllMapped(
      RegExp(r'''\$\{(\w+) == null \? 'null' : '"\$\{escapeStringForJson\(\w+\)\}"'\}'''),
      (m) => '"<${m.group(1)}>"',
    )
    .replaceAllMapped(RegExp(r'\$\{jsonEncode\((\w+)\)\}'), (m) => '"<${m.group(1)}>"')
    .replaceAllMapped(RegExp(r'\$\{(\w+)\}'), (m) => '<${m.group(1)}>')
    .replaceAllMapped(RegExp(r'\$(\w+)'), (m) => '<${m.group(1)}>');

Map<String, Expression> _named(ArgumentList args) => {
  for (final a in args.arguments)
    if (a is NamedArgument) a.name.lexeme: a.argumentExpression,
};

List<(String, String)> _mapEntries(Expression? e) {
  if (e is! SetOrMapLiteral) return const [];
  return [
    for (final el in e.elements)
      if (el is MapLiteralEntry)
        (_inner(el.key.toSource()), _codeToTemplate(_inner(el.value.toSource()))),
  ];
}

/// API calls declared in [source] (FlutterFlow's or Flutteryx's file).
List<ApiCallDef> readApiCalls(String source, {String? file}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final out = <ApiCallDef>[];
  for (final d in unit.declarations) {
    if (d is! ClassDeclaration) continue;
    MethodDeclaration? call;
    final paths = <ApiJsonPath>[];
    for (final m in d.body.members) {
      if (m is! MethodDeclaration || !m.isStatic) continue;
      if (m.name.lexeme == 'call') {
        call = m;
        continue;
      }
      // static String? nome(dynamic response) => castToType<String>(getJsonField(response, r'''$.x''',));
      final src = m.body.toSource();
      final path = RegExp(r"getJsonField\(\s*response,\s*r?'''([^']*)'''").firstMatch(src);
      if (path == null) continue;
      final ret = m.returnType?.toSource().replaceAll('?', '') ?? 'dynamic';
      final type = ret.startsWith('List') ? 'List' : (apiPathTypes.contains(ret) ? ret : 'dynamic');
      paths.add(ApiJsonPath(m.name.lexeme, path.group(1)!, type: type));
    }
    if (call == null) continue;
    final body = call.body;
    MethodInvocation? make;
    String? bodyCode;
    body.accept(
      _Finder((n) {
        if (n is MethodInvocation && n.methodName.name == 'makeApiCall') make ??= n;
        if (n is VariableDeclaration && n.name.lexeme == 'ffApiRequestBody') {
          bodyCode = _inner(n.initializer?.toSource() ?? '');
        }
      }),
    );
    final mk = make;
    if (mk == null) continue;
    final args = _named(mk.argumentList);
    final callName = args['callName'];
    final type = args['callType']?.toSource().split('.').last ?? 'GET';
    final bodyType = args['bodyType']?.toSource().split('.').last ?? 'JSON';
    final vars = <ApiVariable>[
      for (final pr in call.parameters?.parameters ?? const <FormalParameter>[])
        if (pr.name != null)
          ApiVariable(
            pr.name!.lexeme,
            type: _paramType(pr),
            defaultValue: pr.defaultClause?.value.toSource() ?? '',
          ),
    ];
    out.add(
      ApiCallDef(
        name: callName == null ? d.namePart.typeName.lexeme : _inner(callName.toSource()),
        method: apiMethods.contains(type) ? type : 'GET',
        url: _codeToTemplate(_inner(args['apiUrl']?.toSource() ?? "''")),
        headers: _mapEntries(args['headers']),
        params: _mapEntries(args['params']),
        body: bodyCode == null
            ? ''
            : _bodyToTemplate(bodyCode!.replaceFirst(RegExp(r'^\r?\n'), '')),
        bodyType: apiBodyTypes.contains(bodyType) ? bodyType : 'JSON',
        variables: vars,
        paths: paths,
        file: file,
        offset: d.offset,
        end: d.end,
      ),
    );
  }
  return out;
}

String _paramType(FormalParameter p) {
  final base = (p.type?.toSource() ?? 'String').replaceAll('?', '');
  return apiVariableTypes.contains(base) ? base : 'String';
}

class _Finder extends RecursiveAstVisitor<void> {
  _Finder(this.found);
  final void Function(AstNode n) found;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    found(node);
    super.visitMethodInvocation(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    found(node);
    super.visitVariableDeclaration(node);
  }
}

// ------------------------------------------------------------------ write

String _esc(String s) => s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$');

/// Display text → Dart string content: `[x]` → `${x}` for known variables.
String _templateToCode(String text, Set<String> vars) {
  final escaped = _esc(text);
  return escaped.replaceAllMapped(RegExp(r'\[(\w+)\]'), (m) {
    final v = m.group(1)!;
    return vars.contains(v) ? '\${$v}' : m.group(0)!;
  });
}

/// Body display → Dart (inside `'''…'''`): `"<x>"` of a String variable is
/// escaped JSON (null-safe), `<x>` is the raw value.
String _bodyToCode(String text, Map<String, String> varTypes, {required bool flutterFlow}) {
  var out = text.replaceAll(r'\', r'\\').replaceAll(r'$', r'\$').replaceAll("'''", r"\'\'\'");
  out = out.replaceAllMapped(RegExp(r'"<(\w+)>"'), (m) {
    final v = m.group(1)!;
    if (!varTypes.containsKey(v)) return m.group(0)!;
    if (varTypes[v] != 'String') return '\${$v}';
    return flutterFlow
        ? "\${$v == null ? 'null' : '\"\${escapeStringForJson($v)}\"'}"
        : '\${jsonEncode($v)}';
  });
  return out.replaceAllMapped(RegExp(r'<(\w+)>'), (m) {
    final v = m.group(1)!;
    return varTypes.containsKey(v) ? '\${$v}' : m.group(0)!;
  });
}

String _pathGetter(ApiJsonPath p) {
  final path = "r'''${p.path.replaceAll("'''", '')}'''";
  return switch (p.type) {
    'List' =>
      '  static List? ${p.name}(dynamic response) => getJsonField(\n'
          '        response,\n'
          '        $path,\n'
          '        true,\n'
          '      ) as List?;',
    'dynamic' =>
      '  static dynamic ${p.name}(dynamic response) => getJsonField(\n'
          '        response,\n'
          '        $path,\n'
          '      );',
    _ =>
      '  static ${p.type}? ${p.name}(dynamic response) => castToType<${p.type}>(getJsonField(\n'
          '        response,\n'
          '        $path,\n'
          '      ));',
  };
}

/// The class of [c], in FlutterFlow's layout (`XCall.call(...)` returning
/// an `ApiCallResponse`, plus one getter per JSON field).
String apiCallSource(ApiCallDef c, {required bool flutterFlow}) {
  final names = {for (final v in c.variables) v.name};
  final types = {for (final v in c.variables) v.name: v.type};
  final b = StringBuffer()
    ..writeln('class ${c.className} {')
    ..writeln('  static Future<ApiCallResponse> call(${c.variables.isEmpty ? '' : '{'}');
  for (final v in c.variables) {
    final def = v.defaultValue.trim().isEmpty ? '' : ' = ${v.defaultValue.trim()}';
    b.writeln('    ${v.type}? ${v.name}$def,');
  }
  b.writeln('  ${c.variables.isEmpty ? '' : '}'}) async {');
  if (c.hasBody) {
    b
      ..writeln("    final ffApiRequestBody = '''")
      ..writeln("${_bodyToCode(c.body, types, flutterFlow: flutterFlow)}''';");
  }
  String map(List<(String, String)> entries) => entries.isEmpty
      ? '{}'
      : '{\n${[for (final (k, v) in entries) "        '${_esc(k)}': '${_templateToCode(v, names)}',"].join('\n')}\n      }';
  b
    ..writeln('    return ApiManager.instance.makeApiCall(')
    ..writeln("      callName: '${_esc(c.name)}',")
    ..writeln("      apiUrl: '${_templateToCode(c.url.trim(), names)}',")
    ..writeln('      callType: ApiCallType.${c.method},')
    ..writeln('      headers: ${map(c.headers)},')
    ..writeln('      params: ${map(c.params)},');
  if (c.hasBody) {
    b
      ..writeln('      body: ffApiRequestBody,')
      ..writeln('      bodyType: BodyType.${c.bodyType},');
  }
  if (flutterFlow) {
    b
      ..writeln('      returnBody: true,')
      ..writeln('      encodeBodyUtf8: false,')
      ..writeln('      decodeUtf8: false,')
      ..writeln('      cache: false,')
      ..writeln('      isStreamingApi: false,')
      ..writeln('      alwaysAllowBody: false,');
  }
  b
    ..writeln('    );')
    ..writeln('  }');
  for (final p in c.paths) {
    b
      ..writeln()
      ..writeln(_pathGetter(p));
  }
  b.writeln('}');
  return b.toString();
}

/// [source] of the calls file with [c] added or (when read from it)
/// replaced. A Flutteryx file is created with its imports.
String putApiCall(String? source, ApiCallDef c, {required bool flutterFlow}) {
  final code = apiCallSource(c, flutterFlow: flutterFlow);
  if (source == null || source.trim().isEmpty) {
    return fixConvertImport(
      '// ignore_for_file: unnecessary_brace_in_string_interps\n'
      "import 'dart:convert';\n\n"
      "import 'api_manager.dart';\n\n"
      "export 'api_manager.dart' show ApiCallResponse;\n\n"
      '$_flutteryxCallsHeader\n\n'
      '$code',
    );
  }
  if (c.offset != null && c.end != null && c.end! <= source.length) {
    return fixConvertImport(source.replaceRange(c.offset!, c.end!, code.trimRight()));
  }
  return fixConvertImport('${source.trimRight()}\n\n$code');
}

const _flutteryxCallsHeader =
    '// API calls (Flutteryx › API). Each class is rewritten when the call is\n'
    '// saved in the API tab.';

/// A Flutteryx calls file imports `dart:convert` only while a call uses it
/// (a body with `jsonEncode`): an unused import is an analyzer warning.
/// FlutterFlow's own calls file is left as it is.
String fixConvertImport(String source) {
  if (!source.contains('API calls (Flutteryx › API)')) return source;
  final importLine = RegExp(r"^import 'dart:convert';\r?\n(\r?\n)?", multiLine: true);
  final rest = source.replaceAll(importLine, '');
  final used = RegExp(r'\b(jsonEncode|jsonDecode|json\.|utf8|base64|latin1)\b').hasMatch(rest);
  final has = importLine.hasMatch(source);
  if (used == has) return source;
  if (!used) return rest;
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final at = source.indexOf('import ');
  return at < 0
      ? "import 'dart:convert';$eol$eol$source"
      : source.replaceRange(at, at, "import 'dart:convert';$eol$eol");
}

/// [source] without the call [c].
String removeApiCall(String source, ApiCallDef c) {
  if (c.offset == null || c.end == null) return source;
  var end = c.end!;
  while (end < source.length && (source[end] == '\n' || source[end] == '\r')) {
    end++;
  }
  return fixConvertImport(source.replaceRange(c.offset!, end, ''));
}

/// `lib/api/api_manager.dart` of Flutteryx projects: the same API as
/// FlutterFlow's ApiManager (so calls look the same), on package:http.
const flutteryxApiManagerSource = r'''
// HTTP helper of the API calls (generated by Flutteryx; do not edit).
// ignore_for_file: constant_identifier_names
import 'dart:convert';

import 'package:http/http.dart' as http;

enum ApiCallType { GET, POST, PUT, PATCH, DELETE, HEAD }

enum BodyType { JSON, TEXT, X_WWW_FORM_URL_ENCODED, NONE }

/// Result of an API call: `jsonBody` (decoded JSON or null), the status
/// code (-1 when the request failed) and the raw text.
class ApiCallResponse {
  const ApiCallResponse(
    this.jsonBody,
    this.headers,
    this.statusCode, {
    this.bodyText = '',
    this.exception,
  });

  final dynamic jsonBody;
  final Map<String, String> headers;
  final int statusCode;
  final String bodyText;
  final Object? exception;

  bool get succeeded => statusCode >= 200 && statusCode < 300;
  String? getHeader(String name) => headers[name.toLowerCase()];
}

class ApiManager {
  ApiManager._();
  static final instance = ApiManager._();

  Future<ApiCallResponse> makeApiCall({
    required String callName,
    required String apiUrl,
    required ApiCallType callType,
    Map<String, dynamic> headers = const {},
    Map<String, dynamic> params = const {},
    String? body,
    BodyType bodyType = BodyType.JSON,
  }) async {
    try {
      var uri = Uri.parse(Uri.encodeFull(Uri.decodeFull(apiUrl)));
      if (params.isNotEmpty) {
        uri = uri.replace(
          queryParameters: {
            ...uri.queryParameters,
            for (final e in params.entries) e.key: '${e.value}',
          },
        );
      }
      final request = http.Request(callType.name, uri)
        ..headers.addAll({for (final e in headers.entries) e.key: '${e.value}'});
      if (body != null && bodyType != BodyType.NONE) {
        request.headers.putIfAbsent(
          'Content-Type',
          () => switch (bodyType) {
            BodyType.JSON => 'application/json',
            BodyType.X_WWW_FORM_URL_ENCODED => 'application/x-www-form-urlencoded',
            _ => 'text/plain',
          },
        );
        request.body = body;
      }
      final res = await http.Response.fromStream(await request.send());
      final text = utf8.decode(res.bodyBytes, allowMalformed: true);
      dynamic json;
      try {
        json = jsonDecode(text);
      } catch (_) {}
      return ApiCallResponse(json, res.headers, res.statusCode, bodyText: text);
    } catch (e) {
      return ApiCallResponse(null, const {}, -1, exception: e);
    }
  }
}

/// Value at a JSONPath (`$.a.b[0].c`, `$[:].id`); lists of matches when
/// the path has `[:]` / `[*]`, or when [isForList].
dynamic getJsonField(dynamic response, String path, [bool isForList = false]) {
  var values = <dynamic>[response];
  var many = false;
  final tokens = RegExp(r"\.(\w+)|\['([^']+)'\]|\[(\d+)\]|\[(?::|\*)\]").allMatches(path);
  for (final t in tokens) {
    final next = <dynamic>[];
    for (final v in values) {
      if (t.group(1) != null || t.group(2) != null) {
        final key = t.group(1) ?? t.group(2)!;
        if (v is Map && v.containsKey(key)) {
          next.add(v[key]);
        }
      } else if (t.group(3) != null) {
        final i = int.parse(t.group(3)!);
        if (v is List && i < v.length) {
          next.add(v[i]);
        }
      } else if (v is List) {
        many = true;
        next.addAll(v);
      }
    }
    values = next;
  }
  if (many || isForList) {
    if (!many && values.length == 1 && values.first is List) {
      return values.first;
    }
    return values;
  }
  return values.isEmpty ? null : values.first;
}

T? castToType<T>(dynamic value) {
  if (value == null) return null;
  if (T == double && value is num) {
    return value.toDouble() as T;
  }
  if (T == int && value is num) {
    return value.toInt() as T;
  }
  if (T == String && value is! String) {
    return value.toString() as T;
  }
  return value is T ? value : null;
}

String escapeStringForJson(String input) {
  final s = jsonEncode(input);
  return s.substring(1, s.length - 1);
}
''';

// ------------------------------------------------------------------- test

/// Result of "Testar chamada".
class ApiTestResult {
  const ApiTestResult({
    required this.status,
    required this.millis,
    this.body = '',
    this.json,
    this.headers = const {},
    this.error,
  });
  final int status;
  final int millis;
  final String body;
  final Object? json;
  final Map<String, String> headers;
  final String? error;
}

/// `[x]` → test value (URL, headers, params).
String _fill(String text, Map<String, String> values) =>
    text.replaceAllMapped(RegExp(r'\[(\w+)\]'), (m) => values[m.group(1)] ?? m.group(0)!);

/// Body for the test: `"<x>"` → JSON string, `<x>` → raw value.
String fillBody(String body, Map<String, String> values, Map<String, String> types) => body
    .replaceAllMapped(RegExp(r'"<(\w+)>"'), (m) {
      final v = m.group(1)!;
      if (!values.containsKey(v)) return m.group(0)!;
      return types[v] == 'String' ? jsonEncode(values[v]) : values[v]!;
    })
    .replaceAllMapped(RegExp(r'<(\w+)>'), (m) => values[m.group(1)] ?? m.group(0)!);

/// Runs [c] with [values] for its variables (from Flutteryx itself).
Future<ApiTestResult> testApiCall(ApiCallDef c, Map<String, String> values) async {
  final sw = Stopwatch()..start();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    var uri = Uri.parse(Uri.encodeFull(Uri.decodeFull(_fill(c.url.trim(), values))));
    if (c.params.isNotEmpty) {
      uri = uri.replace(
        queryParameters: {
          ...uri.queryParameters,
          for (final (k, v) in c.params) k: _fill(v, values),
        },
      );
    }
    final req = await client.openUrl(c.method, uri);
    for (final (k, v) in c.headers) {
      req.headers.set(k, _fill(v, values));
    }
    if (c.hasBody) {
      final types = {for (final v in c.variables) v.name: v.type};
      final body = fillBody(c.body, values, types);
      req.headers.contentType ??= switch (c.bodyType) {
        'JSON' => ContentType.json,
        'X_WWW_FORM_URL_ENCODED' => ContentType('application', 'x-www-form-urlencoded'),
        _ => ContentType.text,
      };
      req.add(utf8.encode(body));
    }
    final res = await req.close().timeout(const Duration(seconds: 30));
    final text = await res.transform(utf8.decoder).join();
    Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {}
    final headers = <String, String>{};
    res.headers.forEach((k, v) => headers[k] = v.join(', '));
    return ApiTestResult(
      status: res.statusCode,
      millis: sw.elapsedMilliseconds,
      body: text,
      json: json,
      headers: headers,
    );
  } on SocketException catch (e) {
    return ApiTestResult(
      status: -1,
      millis: sw.elapsedMilliseconds,
      error: '${tr('Sem conexão')}: ${e.message}',
    );
  } on FormatException {
    return ApiTestResult(status: -1, millis: sw.elapsedMilliseconds, error: tr('URL inválida.'));
  } catch (e) {
    return ApiTestResult(status: -1, millis: sw.elapsedMilliseconds, error: '$e');
  } finally {
    client.close(force: true);
  }
}

/// JSON fields of a response offered as paths (`$.nome`, `$[:].id`…).
List<(String path, String type)> suggestJsonPaths(Object? json, {int limit = 60}) {
  final out = <(String, String)>[];
  String typeOf(Object? v) => switch (v) {
    String() => 'String',
    int() => 'int',
    double() => 'double',
    bool() => 'bool',
    List() => 'List',
    _ => 'dynamic',
  };
  void walk(Object? v, String path, int depth) {
    if (out.length >= limit || depth > 4) return;
    if (v is Map) {
      for (final e in v.entries) {
        final key = '${e.key}';
        final p = RegExp(r'^\w+$').hasMatch(key) ? '$path.$key' : "$path['$key']";
        out.add((p, typeOf(e.value)));
        if (e.value is Map || e.value is List) walk(e.value, p, depth + 1);
      }
    } else if (v is List && v.isNotEmpty) {
      // `[:]` = every item (FlutterFlow's list notation).
      walk(v.first, '$path[:]', depth + 1);
    }
  }

  walk(json, r'$', 0);
  return out;
}

/// `$.data[:].nome_cliente` → `nomeCliente`.
String pathGetterName(String path) {
  final last = RegExp(r"(\w+)'?\]?$").firstMatch(path)?.group(1) ?? 'valor';
  final parts = last.split('_').where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'valor';
  return safeIdentifier(
    parts.first[0].toLowerCase() +
        parts.first.substring(1) +
        parts.skip(1).map((p) => p[0].toUpperCase() + p.substring(1)).join(),
  );
}
