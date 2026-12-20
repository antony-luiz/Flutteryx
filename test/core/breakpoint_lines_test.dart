import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/debug/breakpoint_lines.dart';

void main() {
  test('an action closure stops on its first statement', () {
    const src =
        'Widget build() {\n'
        '  return InkWell(\n'
        '    onTap: () async {\n'
        '\n'
        '      await go();\n'
        '    },\n'
        '  );\n'
        '}\n';
    final start = src.indexOf('() async');
    final end = src.indexOf('},') + 1;
    expect(actionLines(src, start, end), (first: 3, last: 6, stop: 5));
  });

  test('an empty or arrow closure stops on its own line', () {
    const src = 'a(\n  onTap: () {},\n  onLongPress: () => go(),\n)';
    final empty = src.indexOf('() {}');
    expect(actionLines(src, empty, empty + 5), (first: 2, last: 2, stop: 2));
    final arrow = src.indexOf('() => go()');
    expect(actionLines(src, arrow, arrow + 10), (first: 3, last: 3, stop: 3));
    expect(actionLines(src, 5, 5), isNull);
  });

  test('custom action functions by name', () {
    const src = "import 'x.dart';\n\nFuture<void> salvar(String a) async {\n  print(a);\n}\n";
    expect(functionLines(src), {'salvar': (first: 3, last: 5, stop: 4)});
  });
}
