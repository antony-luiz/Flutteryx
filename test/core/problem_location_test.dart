import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/features/console/console_panel.dart';

/// A problem inside a page's actions is found in the page, even when the
/// code is in its State (FlutterFlow pages): the Action Flow Editor opens.
void main() {
  test("a problem in a page's State belongs to the page", () {
    const src = '''
import 'package:flutter/material.dart';

class AreaWidget extends StatefulWidget {
  const AreaWidget({super.key});
  @override
  State<AreaWidget> createState() => _AreaWidgetState();
}

class _AreaWidgetState extends State<AreaWidget> {
  @override
  Widget build(BuildContext context) => Scaffold(
        body: TextButton(
          onPressed: () async {
            _model.diag = _model.diag + _model.logcoletar;
          },
          child: Text('x'),
        ),
      );
}

class Other {}
''';
    final classes = parseDartFile('area_widget.dart', src).classes;
    final at = src.indexOf('_model.diag = ');
    expect(classAtOffset(classes, src, at)?.name, 'AreaWidget');
    expect(classAtOffset(classes, src, src.indexOf('const AreaWidget'))?.name, 'AreaWidget');
    expect(classAtOffset(classes, src, src.indexOf('class Other')), isNull);
  });
}
