import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/stateful.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

const _src = '''
import 'package:flutter/material.dart';

/// A card.
class Teste extends StatelessWidget {
  const Teste({super.key, required this.title, this.count = 0});

  final String title;
  final int count;
  static const gap = 8.0;

  // Builds the label.
  String _label(String title) => title.toUpperCase();

  @override
  Widget build(BuildContext context) {
    final count2 = count + 1;
    return Column(
      children: [
        Text(title),
        Text(_label(title)),
        Text('\$count2', style: TextStyle(fontSize: gap)),
        Text('\$title has \$count, \${count + 1} next'),
        SizedBox(height: gap),
      ],
    );
  }
}
''';

void main() {
  test('StatelessWidget becomes StatefulWidget + State', () {
    final out = convertToStateful(_src, 'Teste')!;
    expect(out, contains('class Teste extends StatefulWidget {'));
    expect(out, contains('State<Teste> createState() => _TesteState();'));
    expect(out, contains('class _TesteState extends State<Teste> {'));
    // Fields read through `widget.` in the State; parameters shadow them.
    expect(out, contains('Text(widget.title)'));
    expect(out, contains('Text(_label(widget.title))'));
    expect(out, contains('final count2 = widget.count + 1;'));
    // `$x` in a string gains braces; `${x}` only the prefix.
    expect(out, contains(r"Text('${widget.title} has ${widget.count}, ${widget.count + 1} next')"));
    expect(out, contains("String _label(String title) => title.toUpperCase();"));
    // Fields, constructor and statics stay on the widget.
    expect(out, contains('const Teste({super.key, required this.title, this.count = 0});'));
    expect(out, contains('static const gap = 8.0;'));
    expect(out.indexOf('Widget build('), greaterThan(out.indexOf('class _TesteState')));
    // The label comment moves with its method.
    expect(out.indexOf('// Builds the label.'), greaterThan(out.indexOf('class _TesteState')));
    final parsed = parseDartFile('x.dart', out);
    expect(parsed.syntaxErrors, isEmpty, reason: out);
    expect(parsed.classes.map((c) => c.name), contains('Teste'));
    expect(parsed.classes.firstWhere((c) => c.name == 'Teste').isStateful, isTrue);
    expect(convertToStateful(out, 'Teste'), isNull, reason: 'already stateful');
  });
}
