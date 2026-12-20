import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/api/api_codec.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

/// Same layout as FlutterFlow's lib/backend/api_requests/api_calls.dart.
const _ffCalls = r"""
import 'api_manager.dart';

class BuscarCall {
  static Future<ApiCallResponse> call({
    String? search = '',
    String? token = '',
  }) async {
    return ApiManager.instance.makeApiCall(
      callName: 'buscar',
      apiUrl:
          'https://abc.supabase.co/rest/v1/clientes?nome=ilike.*${search}*&select=*',
      callType: ApiCallType.GET,
      headers: {
        'apikey': 'chave',
        'Authorization': 'Bearer ${token}',
      },
      params: {},
      returnBody: true,
      encodeBodyUtf8: false,
      decodeUtf8: false,
      cache: false,
      isStreamingApi: false,
      alwaysAllowBody: false,
    );
  }
}

class PagarCall {
  static Future<ApiCallResponse> call({
    double? valor,
    String? email = '',
  }) async {
    final ffApiRequestBody = '''
{
  "valor": ${valor},
  "email": ${email == null ? 'null' : '"${escapeStringForJson(email)}"'}
}''';
    return ApiManager.instance.makeApiCall(
      callName: 'pagar',
      apiUrl: 'https://api.pague.com/v1/payments',
      callType: ApiCallType.POST,
      headers: {},
      params: {},
      body: ffApiRequestBody,
      bodyType: BodyType.JSON,
      returnBody: true,
      encodeBodyUtf8: false,
      decodeUtf8: false,
      cache: false,
      isStreamingApi: false,
      alwaysAllowBody: false,
    );
  }

  static int? id(dynamic response) => castToType<int>(getJsonField(
        response,
        r'''$.id''',
      ));
}
""";

void main() {
  group('api', () {
    test('reads FlutterFlow calls with FlutterFlow notation', () {
      final calls = readApiCalls(_ffCalls);
      expect(calls.map((c) => c.name), ['buscar', 'pagar']);
      final b = calls.first;
      expect(b.className, 'BuscarCall');
      expect(b.url, 'https://abc.supabase.co/rest/v1/clientes?nome=ilike.*[search]*&select=*');
      expect(b.headers, [('apikey', 'chave'), ('Authorization', 'Bearer [token]')]);
      expect(b.variables.map((v) => '${v.name}:${v.type}=${v.defaultValue}'), [
        "search:String=''",
        "token:String=''",
      ]);
      final p = calls.last;
      expect(p.method, 'POST');
      expect(p.body, '{\n  "valor": <valor>,\n  "email": "<email>"\n}');
      expect(p.variables.first.type, 'double');
      expect(p.paths.single.name, 'id');
      expect(p.paths.single.type, 'int');
    });

    test('rewrites a call in place and keeps the others', () {
      final calls = readApiCalls(_ffCalls);
      final edited = calls.first.copyWith(
        headers: [...calls.first.headers, ('Prefer', 'count=exact')],
        paths: [const ApiJsonPath('nomes', r'$[:].nome', type: 'List')],
      );
      final out = putApiCall(_ffCalls, edited, flutterFlow: true);
      expect(parseDartFile('a.dart', out).syntaxErrors, isEmpty);
      final again = readApiCalls(out);
      expect(again.map((c) => c.name), ['buscar', 'pagar']);
      expect(again.first.headers.last, ('Prefer', 'count=exact'));
      expect(again.first.paths.single.type, 'List');
      expect(again.last.body, calls.last.body, reason: 'other call untouched');
      expect(out, contains("'Authorization': 'Bearer \${token}',"));
      final removed = removeApiCall(out, again.first);
      expect(readApiCalls(removed).map((c) => c.name), ['pagar']);
    });

    test('Flutteryx file: created with imports, bodies use jsonEncode', () {
      final src = putApiCall(
        null,
        const ApiCallDef(
          name: 'criar',
          method: 'POST',
          url: 'https://x.com/[id]',
          body: '{"nome": "<nome>", "n": <n>}',
          variables: [
            ApiVariable('id'),
            ApiVariable('nome'),
            ApiVariable('n', type: 'int'),
          ],
        ),
        flutterFlow: false,
      );
      expect(parseDartFile('c.dart', src).syntaxErrors, isEmpty);
      expect(src, contains("import 'api_manager.dart';"));
      expect(src, contains(r'"nome": ${jsonEncode(nome)}'));
      expect(src, contains(r"apiUrl: 'https://x.com/${id}'"));
      expect(src, isNot(contains('returnBody')));
      final back = readApiCalls(src).single;
      expect(back.body, '{"nome": "<nome>", "n": <n>}');
      expect(parseDartFile('m.dart', flutteryxApiManagerSource).syntaxErrors, isEmpty);
    });

    test('names, test bodies and suggested fields', () {
      expect(apiClassName('apiBUSCAnome'), 'ApiBUSCAnomeCall');
      expect(apiCallName('buscar clientes'), 'buscarClientes');
      expect(
        fillBody('{"a": "<a>", "n": <n>}', {'a': 'x "y"', 'n': '2'}, {'a': 'String', 'n': 'int'}),
        r'{"a": "x \"y\"", "n": 2}',
      );
      final s = suggestJsonPaths([
        {
          'id': 1,
          'nome_cliente': 'Ana',
          'tags': ['a'],
        },
      ]);
      expect(s, contains((r'$[:].nome_cliente', 'String')));
      expect(s, contains((r'$[:].tags', 'List')));
      expect(pathGetterName(r'$[:].nome_cliente'), 'nomeCliente');
    });

    test('API call block: read, written back, with the result variable', () {
      final flow = parseFlow(
        parseExpression('''() async {
        _model.resultado = await BuscarCall.call(search: x, token: t);
        await PagarCall.call(valor: 1.0);
      }''')!
            as ExprFunction,
      );
      final steps = [for (final n in flow.nodes) (n as FlowAction).step];
      expect(steps.map((s) => s.kind), [StepKind.apiCall, StepKind.apiCall]);
      expect(steps.first.field, 'BuscarCall');
      expect(steps.first.value, '_model.resultado');
      expect(
        steps.first.toDart(),
        '_model.resultado = await BuscarCall.call(search: x, token: t);',
      );
      expect(steps.last.toDart(), 'await PagarCall.call(valor: 1.0);');
      expect(steps.first.label, contains('buscar'));
      expect(buildFlowClosure(flow), contains('await PagarCall.call(valor: 1.0);'));
    });
  });
}
