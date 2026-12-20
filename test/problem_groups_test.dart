import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/console/console_model.dart';
import 'package:flutterloom/features/console/problem_groups.dart';

void main() {
  Problem w(String file, String code) => Problem(
    file: file,
    line: 1,
    column: 1,
    message: code,
    severity: 'warning',
    source: 'analyzer',
    code: code,
  );

  test('generated-code warnings are hidden only in FlutterFlow projects', () {
    const root = r'C:\proj';
    bool gen(Problem x, {bool ff = true}) => isGeneratedWarning(x, flutterFlow: ff, root: root);

    expect(gen(w(r'C:\proj\lib\home\home_widget.dart', 'unused_import')), isTrue);
    expect(gen(w(r'C:\proj\lib\home\home_widget.dart', 'unnecessary_non_null_assertion')), isTrue);
    expect(gen(w(r'C:\proj\lib\home\home_widget.dart', 'dead_code')), isTrue);
    // The user's own code keeps its warnings (but not the boilerplate imports).
    expect(gen(w(r'C:\proj\lib\custom_code\actions\a.dart', 'unused_element')), isFalse);
    expect(gen(w(r'C:\proj\lib\custom_code\actions\a.dart', 'unused_import')), isTrue);
    // Unknown kinds stay visible; projects not from FlutterFlow hide nothing.
    expect(gen(w(r'C:\proj\lib\home\home_widget.dart', 'deprecated_member_use')), isFalse);
    expect(gen(w(r'C:\proj\lib\main.dart', 'unused_import'), ff: false), isFalse);
  });

  test('warnings grouped by kind, biggest group first', () {
    final groups = groupWarnings([
      w('a.dart', 'unused_import'),
      w('b.dart', 'duplicate_import'),
      w('c.dart', 'unused_element'),
      w('d.dart', 'something_new'),
      w('e.dart', 'unused_import'),
    ]);
    expect(groups.first.items, hasLength(3)); // imports
    expect(groups.map((g) => g.items.length).toList(), [3, 1, 1]);
  });
}
