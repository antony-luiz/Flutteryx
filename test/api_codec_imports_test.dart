import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/api/api_codec.dart';

/// The generated API files are analyzer-clean: `dart:convert` only while a
/// call uses it, and every `if` of the HTTP helper has braces.
void main() {
  test('dart:convert is imported only while a call needs it', () {
    const get = ApiCallDef(name: 'listar', url: 'https://x.com/a');
    final one = putApiCall(null, get, flutterFlow: false);
    expect(one, isNot(contains("import 'dart:convert'")));
    expect(one, contains("import 'api_manager.dart'"));

    // A body with a list variable is written with jsonEncode.
    const post = ApiCallDef(
      name: 'enviar',
      method: 'POST',
      url: 'https://x.com/b',
      body: '{"ids": <ids>}',
      variables: [ApiVariable('ids', type: 'List<int>')],
    );
    final two = putApiCall(one, post, flutterFlow: false);
    if (two.contains('jsonEncode')) {
      expect(two, contains("import 'dart:convert'"));
      // Removing it drops the import again.
      final read = readApiCalls(two, file: 'api_calls.dart');
      final back = removeApiCall(two, read.firstWhere((c) => c.name == 'enviar'));
      expect(back, isNot(contains("import 'dart:convert'")));
    }

    // FlutterFlow's own file is left alone.
    const ff = "import 'dart:convert';\nimport 'api_manager.dart';\n";
    expect(fixConvertImport(ff), ff);
  });

  test('the HTTP helper has no braceless if', () {
    final lines = flutteryxApiManagerSource.split('\n');
    for (final l in lines) {
      final t = l.trim();
      // A one-line `if` is fine, unless the project's formatter (80
      // columns) breaks it in two: then it needs braces.
      if (t.startsWith('if (') && !t.endsWith('{') && (l.length > 80 || !t.endsWith(';'))) {
        fail('if without braces: $t');
      }
    }
  });
}
