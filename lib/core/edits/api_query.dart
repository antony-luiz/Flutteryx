/// An API call read when a page or widget appears (FlutterFlow's "Backend
/// Query › API Call"): a `FutureBuilder<ApiCallResponse>` around it that
/// shows the loading indicator, then the page/widget with the response in a
/// variable (`final clienteOsClienteResponse = snapshot.data!;`).
library;

import '../model/loom_node.dart';
import 'api_response.dart';

class ApiQuery {
  const ApiQuery({required this.call, this.args = '', required this.responseVar});

  /// `OsClienteCall`.
  final String call;

  /// The call's arguments as Dart (`id: widget!.id`).
  final String args;

  /// `clienteOsClienteResponse`.
  final String responseVar;

  ApiQuery copyWith({String? call, String? args, String? responseVar}) => ApiQuery(
    call: call ?? this.call,
    args: args ?? this.args,
    responseVar: responseVar ?? this.responseVar,
  );
}

/// The API query of the `FutureBuilder` [n], or null when it isn't one.
ApiQuery? apiQueryOf(LoomNode n) {
  final r = apiResponseOf(n);
  final future = n.props['future']?.source.trim();
  if (r == null || future == null) return null;
  final m = RegExp(r'^\w+Call\s*\.\s*call\s*\(([\s\S]*)\)$').firstMatch(future);
  if (m == null) return null;
  final args = m[1]!.trim().replaceFirst(RegExp(r',\s*$'), '');
  return ApiQuery(call: r.call, args: args, responseVar: r.response);
}

/// [child] under the API query [q]; [whileLoading] shows meanwhile (the
/// page: a Scaffold with the indicator; a widget: the indicator centered).
String apiQueryCode(ApiQuery q, String child, {required String whileLoading}) =>
    'FutureBuilder<ApiCallResponse>(future: ${q.call}.call(${q.args}), '
    'builder: (context, snapshot) {\n'
    '// Customize what your widget looks like when it\'s loading.\n'
    'if (!snapshot.hasData) {\n'
    'return $whileLoading;\n'
    '}\n'
    'final ${q.responseVar} = snapshot.data!;\n'
    'return ${child.trim()};\n'
    '},)';

/// The response's name, as FlutterFlow writes it: [prefix] (the page or
/// widget name) + the call without `Call` + `Response`
/// (`cliente` + `OsClienteCall` → `clienteOsClienteResponse`).
String apiResponseName(String prefix, String call) =>
    '$prefix${call.replaceFirst(RegExp(r'Call$'), '')}Response';
