/// FlutterFlow's API backend query: a `FutureBuilder<ApiCallResponse>` that
/// calls `OsClienteCall.call(…)` and names the response
/// (`final clienteOsClienteResponse = snapshot.data!;`); texts and actions
/// inside read its fields with `OsClienteCall.modeloMarca(
/// clienteOsClienteResponse.jsonBody)`.
library;

import '../model/loom_node.dart';
import 'data_binding.dart' show flatCode, readTextBinding;

/// The API call class and response variable of the query [n], or null when
/// [n] isn't one.
({String call, String response})? apiResponseOf(LoomNode n) {
  if (!n.type.startsWith('FutureBuilder')) return null;
  final future = n.props['future']?.source.replaceAll(RegExp(r'\s+'), '') ?? '';
  final call = RegExp(r'^(\w+Call)\.call\(').firstMatch(future)?[1];
  if (call == null) return null;
  final response = RegExp(r'(?:final|ApiCallResponse)\s+(\w+)\s*=\s*snapshot\.data!\s*;')
      .firstMatch(n.source)?[1];
  return response == null ? null : (call: call, response: response);
}

/// The API field a text shows (`OsClienteCall.modeloMarca(x.jsonBody)`,
/// also inside `valueOrDefault<String>(…)`), or null.
({String call, String field, String response})? apiFieldRead(String src) {
  final value = flatCode(readTextBinding(src)?.value ?? src)
      .replaceFirst(RegExp(r'\??\.toString\(\)$'), '');
  final m = RegExp(r'^(\w+Call)\.(\w+)\((\w+)\.jsonBody\)$').firstMatch(value);
  return m == null ? null : (call: m[1]!, field: m[2]!, response: m[3]!);
}
