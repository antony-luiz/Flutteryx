import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

import 'fixture_utils.dart';

void main() {
  group('counter fixture', () {
    final parsed = parseFixture('counter_app', 'lib/main.dart');

    test('detects classes and pages', () {
      expect(parsed.classes.map((c) => c.name), ['MyApp', 'MyHomePage']);
      expect(parsed.classNamed('MyHomePage')!.isPage, isTrue);
      expect(parsed.classNamed('MyHomePage')!.isStateful, isTrue);
      expect(parsed.classNamed('MyHomePage')!.stateClassName, '_MyHomePageState');
      expect(parsed.classNamed('MyApp')!.isPage, isFalse);
      expect(parsed.hasErrors, isFalse);
    });

    test('builds the widget tree with slots and props', () {
      final root = parsed.classNamed('MyHomePage')!.root!;
      expect(root.type, 'Scaffold');
      expect(
        root.slots.map((s) => s.name),
        containsAll(['appBar', 'body', 'floatingActionButton']),
      );
      final column = root.find('MyHomePage/body/child')!;
      expect(column.type, 'Column');
      expect(column.slot('children')!.children, hasLength(2));
      final text = column.slot('children')!.children.first;
      expect(text.type, 'Text');
      expect(text.parent, same(column));
      expect(text.indexInParent, 0);
      final data = text.props['#0']!.value;
      expect(data, isA<ExprLiteral>());
      expect((data as ExprLiteral).value, 'You have pushed the button this many times:');
      expect(text.props['#0']!.valueSpan.of(parsed.source), startsWith("'You have"));
    });

    test('non-literal values become expressions', () {
      final root = parsed.classNamed('MyHomePage')!.root!;
      final bg = root.find('MyHomePage/appBar')!.props['backgroundColor']!.value;
      expect(bg, isA<ExprProperty>());
      expect(bg.source, 'Theme.of(context).colorScheme.inversePrimary');
    });

    test('callbacks are functions', () {
      final fab = parsed.findNode('MyHomePage/floatingActionButton')!;
      expect(fab.props['onPressed']!.value, isA<ExprRef>());
      expect(fab.hasActions, isFalse);
    });
  });

  group('nav fixture', () {
    test('stateless page with nested decoration and actions', () {
      final parsed = parseFixture('nav_app', 'lib/pages/home_page.dart');
      final home = parsed.classNamed('HomePage')!;
      expect(home.isPage, isTrue);
      final container = parsed.findNode('HomePage/body/child/children.2')!;
      expect(container.type, 'Container');
      final deco = container.props['decoration']!.value as ExprCall;
      expect(deco.type, 'BoxDecoration');
      expect(deco.named.keys, containsAll(['color', 'borderRadius']));
      expect(deco.argSpans['color']!.of(parsed.source), 'color: Colors.teal.shade100');
      final button = parsed.findNode('HomePage/body/child/children.4')!;
      expect(button.hasActions, isTrue);
      final fn = button.props['onPressed']!.value as ExprFunction;
      expect(fn.isBlock, isTrue);
      expect(fn.bodySource, contains('Navigator.push'));
    });

    test('const list slot is detected', () {
      final parsed = parseFixture('nav_app', 'lib/pages/details_page.dart');
      final list = parsed.findNode('DetailsPage/body')!;
      expect(list.type, 'ListView');
      expect(list.slot('children')!.isConstList, isTrue);
      expect(list.slot('children')!.children, hasLength(2));
    });
  });

  group('messy fixture', () {
    final parsed = parseFixture(
      'messy_app',
      'lib/dashboard_page.dart',
      projectWidgets: {'StatCard'},
    );
    final column = parsed.findNode('DashboardPage/body/child')!;
    final items = column.slot('children')!.children;

    test('helpers, conditionals, loops and custom widgets', () {
      expect(items.map((n) => n.kind), [
        LoomNodeKind.helperCall,
        LoomNodeKind.helperCall,
        LoomNodeKind.conditional,
        LoomNodeKind.loop,
        LoomNodeKind.loop,
        LoomNodeKind.conditional,
        LoomNodeKind.widget,
        LoomNodeKind.widget,
      ]);
      final header = items[0];
      expect(header.slot('helper')!.children.single.type, 'Container');
      final stats = items[1].slot('helper')!.children.single;
      final card = stats.find('${stats.id}/child/children.0/child')!;
      expect(card.kind, LoomNodeKind.customWidget);
      expect(card.type, 'StatCard');
      expect(items[2].label, '_loading');
      expect(items[2].slot('else')!.children.single.type, 'SizedBox');
      expect(items[3].label, 'final item in _items');
      expect(items[4].slot('body')!.children.single.type, 'Chip');
      expect(items[5].type, '?:');
    });

    test('spans match the source exactly', () {
      for (final n in column.descendants) {
        expect(n.span.of(parsed.source), n.source);
      }
    });

    test('custom widget params are collected', () {
      final f = parseFixture('messy_app', 'lib/widgets/stat_card.dart');
      final c = f.classNamed('StatCard')!;
      expect(c.params.map((p) => p.name), ['title', 'value', 'color']);
      expect(c.params.last.defaultSource, 'Colors.indigo');
      expect(c.root!.type, 'Card');
    });
  });

  test('syntax errors are reported, not thrown', () {
    final f = parseDartFile(
      'x.dart',
      'class A extends StatelessWidget { Widget build(c) { return Text(; } }',
    );
    expect(f.hasErrors, isTrue);
    expect(f.syntaxErrors.first.line, 1);
  });

  test('parseExpression and validateStatements', () {
    expect(parseExpression('EdgeInsets.all(8)'), isA<ExprCall>());
    expect(parseExpression('Colors.red.shade100'), isA<ExprRef>());
    expect(parseExpression('foo('), isNull);
    expect(validateStatements("debugPrint('a');"), isNull);
    expect(validateStatements('if ('), isNotNull);
  });
}
