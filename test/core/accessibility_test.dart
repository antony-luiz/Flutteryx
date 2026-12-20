import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/accessibility.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

const page = '''
import 'package:flutter/material.dart';

class TelaPage extends StatelessWidget {
  const TelaPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('pequeno', style: TextStyle(fontSize: 9)),
          Text('normal', style: TextStyle(fontSize: 14)),
          Container(
            color: const Color(0xFFFFFFFF),
            child: Text('apagado', style: TextStyle(color: Color(0xFFDDDDDD))),
          ),
          Container(
            color: const Color(0xFFFFFFFF),
            child: Text('forte', style: TextStyle(color: Color(0xFF111111))),
          ),
          IconButton(onPressed: () {}, icon: Icon(Icons.delete)),
          IconButton(onPressed: () {}, icon: Icon(Icons.add), tooltip: 'Adicionar'),
          GestureDetector(
            onTap: () {},
            child: Container(width: 24, height: 24, child: Icon(Icons.close)),
          ),
          GestureDetector(
            onTap: () {},
            child: Container(width: 48, height: 48, child: Icon(Icons.close)),
          ),
          Container(width: 520, height: 10),
          Container(width: 320, height: 10),
        ],
      ),
    );
  }
}
''';

/// Accessibility and responsiveness hints: only what the code really says.
void main() {
  test('contrast ratio follows WCAG', () {
    expect(contrastRatio(0xFF000000, 0xFFFFFFFF), closeTo(21, 0.01));
    expect(contrastRatio(0xFFFFFFFF, 0xFFFFFFFF), closeTo(1, 0.01));
    expect(contrastRatio(0xFF777777, 0xFFFFFFFF), closeTo(4.48, 0.05));
  });

  test('each kind of hint is found once, on the right widget', () {
    final cls = parseDartFile('lib/tela_page.dart', page).classes.single;
    final issues = accessibilityIssues(cls.root!);
    final found = [for (final i in issues) '${i.node.type}: ${i.message}'];
    expect(found, hasLength(5), reason: found.join('\n'));
    expect(found[0], startsWith('Text: texto com 9 px'));
    expect(found[1], startsWith('Text: pouco contraste'));
    expect(found[2], startsWith('IconButton: botão só com ícone sem `tooltip`'));
    expect(found[3], startsWith('Container: área de toque de 24x24'));
    expect(found[4], startsWith('Container: largura fixa de 520'));
  });

  test('a screen laid out for a computer is not told about phone widths', () {
    final desktop = page.replaceFirst(
      'Container(width: 320, height: 10)',
      'Container(width: 1200)',
    );
    final cls = parseDartFile('lib/tela_page.dart', desktop).classes.single;
    final found = accessibilityIssues(cls.root!).map((i) => i.message);
    expect(found.where((m) => m.contains('largura fixa')), isEmpty);
    expect(found, hasLength(4));
  });

  test('the checker lists them as notes, without failing', () {
    final report = checkSources({'lib/tela_page.dart': page});
    final notes = report.issues.where((i) => i.level == CheckLevel.info).toList();
    expect(notes.where((i) => i.message.contains('contraste')), hasLength(1));
    expect(notes.first.line, greaterThan(1));
    expect(report.exitCode, 0);
  });
}
