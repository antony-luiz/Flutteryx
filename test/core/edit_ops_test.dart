import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

import 'fixture_utils.dart';

const counter = ('counter_app', 'lib/main.dart');
const home = ('nav_app', 'lib/pages/home_page.dart');
const details = ('nav_app', 'lib/pages/details_page.dart');
const messy = ('messy_app', 'lib/dashboard_page.dart');

EditContext ctxOf((String, String) f, [String? source]) {
  final src = source ?? readFixture(f.$1, f.$2);
  return EditContext(
    source: src,
    file: parseDartFile(fixturePath(f.$1, f.$2), src, projectWidgets: {'StatCard'}),
  );
}

/// Parses [out] and checks it has no syntax errors.
ParsedFile reparse(String out) {
  final p = parseDartFile('x.dart', out, projectWidgets: {'StatCard'});
  expect(p.syntaxErrors.map((e) => '${e.line}: ${e.message}'), isEmpty, reason: out);
  return p;
}

/// Asserts [before] and [after] differ only inside [start, endFromStart)
/// of [before].
void expectOnlyChangedWithin(String before, String after, int start, int end) {
  var prefix = 0;
  while (prefix < before.length &&
      prefix < after.length &&
      before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < before.length - prefix &&
      suffix < after.length - prefix &&
      before.codeUnitAt(before.length - 1 - suffix) ==
          after.codeUnitAt(after.length - 1 - suffix)) {
    suffix++;
  }
  expect(prefix, greaterThanOrEqualTo(start), reason: 'changed before the edited range');
  expect(before.length - suffix, lessThanOrEqualTo(end), reason: 'changed after the edited range');
}

void main() {
  group('setProp', () {
    test('replaces Text data in a formatted file', () {
      final ctx = ctxOf(counter);
      final r = WidgetOps.setProp(ctx, 'MyHomePage/body/child/children.0', '#0', "'Olá mundo'");
      final p = reparse(r.source);
      final t = p.findNode('MyHomePage/body/child/children.0')!;
      expect(t.props['#0']!.source, "'Olá mundo'");
      expect(r.source, isNot(contains('You have pushed')));
    });

    test('adds a new named argument before child', () {
      final ctx = ctxOf(home);
      final r = WidgetOps.setProp(ctx, 'HomePage/body', 'padding', 'EdgeInsets.all(24)');
      expect(r.source, contains('EdgeInsets.all(24)'));
      final r2 = WidgetOps.setProp(
        ctxOf(home),
        'HomePage/body/child/children.2/child',
        'widthFactor',
        '2',
      );
      final p = reparse(r2.source);
      final center = p.findNode('HomePage/body/child/children.2/child')!;
      expect(center.props['widthFactor']!.source, '2');
      // child stays last
      final site = CallSite.ofNode(center);
      expect(site.args.last.name, 'child');
    });

    test('removing a prop removes its comma', () {
      final r = WidgetOps.setProp(ctxOf(home), 'HomePage/appBar', 'centerTitle', null);
      final p = reparse(r.source);
      expect(p.findNode('HomePage/appBar')!.props.containsKey('centerTitle'), isFalse);
      expect(r.source, contains("AppBar(title: const Text('Início'))"));
    });

    test('nested TextStyle edit is surgical', () {
      final ctx = ctxOf(home);
      final r = WidgetOps.setProp(ctx, 'HomePage/body/child/children.0', 'style.fontSize', '30');
      expect(r.source, contains('fontSize: 30'));
      expect(r.source, contains('fontWeight: FontWeight.bold'));
      reparse(r.source);
    });

    test('creating a TextStyle where none exists', () {
      final r = WidgetOps.setProp(
        ctxOf(counter),
        'MyHomePage/body/child/children.0',
        'style.fontSize',
        '18',
      );
      expect(r.source, contains('style: TextStyle(fontSize: 18)'));
    });

    test('Theme text style becomes copyWith', () {
      final r = WidgetOps.setProp(
        ctxOf(counter),
        'MyHomePage/body/child/children.1',
        'style.color',
        'Colors.red',
      );
      expect(
        r.source.replaceAll(RegExp(r'\s+'), ''),
        contains('Theme.of(context).textTheme.headlineMedium?.copyWith(color:Colors.red)'),
      );
      reparse(r.source);
    });

    test('const is removed when a non-const value enters a const tree', () {
      final ctx = ctxOf(details);
      // ListView children are a const list; give a ListTile a callback.
      final r = WidgetOps.setProp(ctx, 'DetailsPage/body/children.0', 'onTap', '() {}');
      expect(r.source, isNot(contains('children: const [')));
      // The untouched sibling keeps const-ness by having const pushed down.
      expect(r.source, contains('const ListTile('));
      // Inner widgets of the edited tile become const individually.
      expect(r.source, contains('leading: const Icon(Icons.info)'));
      reparse(r.source);
    });

    test('const literal value gets const when in non-const context', () {
      final r = WidgetOps.setProp(
        ctxOf(home),
        'HomePage/body/child/children.2',
        'padding',
        'EdgeInsets.all(8)',
      );
      expect(r.source, contains('padding: const EdgeInsets.all(8)'));
    });

    test('Container decoration props move color into BoxDecoration', () {
      final ctx = ctxOf(messy);
      final id = 'DashboardPage/body/child/children.7';
      final r = WidgetOps.setProp(ctx, id, 'borderRadius', 'BorderRadius.all(Radius.circular(8))');
      final p = reparse(r.source);
      final c = p.findNode(id)!;
      expect(c.props.containsKey('color'), isFalse);
      expect(
        c.props['decoration']!.source,
        'const BoxDecoration(color: Colors.amber, borderRadius: BorderRadius.all(Radius.circular(8)))',
      );
    });

    test('button colors create and then edit styleFrom', () {
      final r = WidgetOps.setProp(
        ctxOf(home),
        'HomePage/body/child/children.4',
        'style.backgroundColor',
        'Colors.red',
      );
      expect(
        r.source.replaceAll(RegExp(r'\s+'), ''),
        contains('style:ElevatedButton.styleFrom(backgroundColor:Colors.red)'),
      );
      final p = reparse(r.source);
      final r2 = WidgetOps.setProp(
        EditContext(source: r.source, file: p),
        'HomePage/body/child/children.4',
        'style.foregroundColor',
        'Colors.white',
      );
      expect(
        r2.source.replaceAll(RegExp(r'\s+'), ''),
        contains('backgroundColor:Colors.red,foregroundColor:Colors.white'),
      );
    });

    test('Container decoration edits go inside existing BoxDecoration', () {
      final ctx = ctxOf(home);
      final r = WidgetOps.setProp(ctx, 'HomePage/body/child/children.2', 'color', 'Colors.red');
      expect(r.source, contains('color: Colors.red,'));
      expect(r.source, isNot(contains('Colors.teal.shade100')));
    });
  });

  group('structure', () {
    test('insert into a Column (append, multiline)', () {
      final ctx = ctxOf(counter);
      final r = WidgetOps.insert(
        ctx,
        'MyHomePage/body/child',
        'children',
        'Container(width: 10, height: 10)',
      );
      final p = reparse(r.source);
      expect(r.selectId, 'MyHomePage/body/child/children.2');
      expect(p.findNode(r.selectId!)!.type, 'Container');
    });

    test('insert at index 0 and into empty slot', () {
      final r = WidgetOps.insert(
        ctxOf(counter),
        'MyHomePage/body/child',
        'children',
        "Text('topo')",
        index: 0,
      );
      final p = reparse(r.source);
      expect(p.findNode('MyHomePage/body/child/children.0')!.props['#0']!.source, "'topo'");
      expect(r.source, contains("const Text('topo')"));

      final r2 = WidgetOps.insert(
        ctxOf(home),
        'HomePage/body/child/children.1',
        'child',
        "Text('dentro')",
      );
      final p2 = reparse(r2.source);
      expect(p2.findNode('HomePage/body/child/children.1/child')!.type, 'Text');
    });

    test('new widgets get const on their constant parts', () {
      final r = WidgetOps.insert(
        ctxOf(counter),
        'MyHomePage/body/child',
        'children',
        "ElevatedButton(onPressed: () {}, child: Text('Ok'))",
      );
      expect(r.source, contains("child: const Text('Ok')"));
      expect(r.source, isNot(contains('const ElevatedButton')));
      final r2 = WidgetOps.insert(
        ctxOf(counter),
        'MyHomePage/body/child',
        'children',
        "ListView.builder(itemCount: 3, itemBuilder: (context, index) => ListTile(title: Text('Item')))",
      );
      expect(r2.source, contains("const ListTile(title: Text('Item'))"));
    });

    test('insert into const list keeps it valid', () {
      final r = WidgetOps.insert(
        ctxOf(details),
        'DetailsPage/body',
        'children',
        "ListTile(title: Text('Novo'))",
      );
      reparse(r.source);
      expect(r.source, contains('children: const ['));
      expect(r.source, isNot(contains("const ListTile(title: Text('Novo'))")));
    });

    test('occupied single slot is rejected', () {
      expect(
        () => WidgetOps.insert(ctxOf(counter), 'MyHomePage/body', 'child', 'Text("x")'),
        throwsA(isA<EditException>()),
      );
    });

    test('remove from list and from single slot', () {
      final r = WidgetOps.remove(ctxOf(counter), 'MyHomePage/body/child/children.0');
      final p = reparse(r.source);
      expect(p.findNode('MyHomePage/body/child')!.slot('children')!.children, hasLength(1));
      final r2 = WidgetOps.remove(ctxOf(counter), 'MyHomePage/floatingActionButton');
      final p2 = reparse(r2.source);
      expect(p2.findNode('MyHomePage')!.slot('floatingActionButton'), isNull);
    });

    test('remove the last and only list items', () {
      final ctx = ctxOf(details);
      final r = WidgetOps.remove(ctx, 'DetailsPage/body/children.1');
      final p = reparse(r.source);
      expect(p.findNode('DetailsPage/body')!.slot('children')!.children, hasLength(1));
      final r2 = WidgetOps.remove(
        EditContext(source: r.source, file: p),
        'DetailsPage/body/children.0',
      );
      expect(r2.source, contains('children: const []'));
    });

    test('move between lists and reorder within a list', () {
      final r = WidgetOps.move(
        ctxOf(home),
        'HomePage/body/child/children.0',
        'HomePage/body/child',
        'children',
        3,
      );
      final p = reparse(r.source);
      expect(r.selectId, 'HomePage/body/child/children.2');
      expect(p.findNode(r.selectId!)!.type, 'Text');

      final r2 = WidgetOps.move(
        ctxOf(home),
        'HomePage/body/child/children.4/child',
        'HomePage/body/child',
        'children',
        0,
      );
      final p2 = reparse(r2.source);
      expect(p2.findNode('HomePage/body/child/children.0')!.props['#0']!.source, "'Ver detalhes'");
    });

    test('wrap and unwrap round-trip', () {
      final id = 'HomePage/body/child/children.2';
      final ctx = ctxOf(home);
      final w = WidgetOps.wrap(ctx, id, 'Padding');
      final p = reparse(w.source);
      expect(p.findNode(id)!.type, 'Padding');
      expect(p.findNode('$id/child')!.type, 'Container');
      final u = WidgetOps.unwrap(EditContext(source: w.source, file: p), id);
      expect(u.source, ctx.source);
    });

    test('wrap with Row puts the widget in children', () {
      final w = WidgetOps.wrap(ctxOf(counter), 'MyHomePage/body/child/children.0', 'Row');
      final p = reparse(w.source);
      expect(p.findNode('MyHomePage/body/child/children.0/children.0')!.type, 'Text');
    });

    test('list for/if elements cannot be wrapped or moved into a single slot', () {
      final ctx = ctxOf(messy);
      for (final id in [
        'DashboardPage/body/child/children.2',
        'DashboardPage/body/child/children.3',
      ]) {
        expect(() => WidgetOps.wrap(ctx, id, 'Padding'), throwsA(isA<EditException>()));
        expect(
          () => WidgetOps.move(ctx, id, 'DashboardPage/body/child/children.7', 'child', null),
          throwsA(isA<EditException>()),
        );
      }
      // Moving inside the list is fine.
      final r = WidgetOps.move(
        ctx,
        'DashboardPage/body/child/children.3',
        'DashboardPage/body/child',
        'children',
        0,
      );
      reparse(r.source);
      // A ternary is an expression: wrapping works.
      reparse(WidgetOps.wrap(ctx, 'DashboardPage/body/child/children.5', 'Center').source);
    });

    test('duplicate inside a list', () {
      final r = WidgetOps.duplicate(ctxOf(home), 'HomePage/body/child/children.4');
      final p = reparse(r.source);
      expect(r.selectId, 'HomePage/body/child/children.5');
      expect(p.findNode(r.selectId!)!.type, 'ElevatedButton');
      expect(
        () => WidgetOps.duplicate(ctxOf(home), 'HomePage/appBar'),
        throwsA(isA<EditException>()),
      );
    });

    test('replaceSource validates code', () {
      final r = WidgetOps.replaceSource(
        ctxOf(counter),
        'MyHomePage/body/child/children.0',
        "Text('a')",
      );
      reparse(r.source);
      expect(
        () => WidgetOps.replaceSource(ctxOf(counter), 'MyHomePage/body/child/children.0', 'Text(('),
        throwsA(isA<EditException>()),
      );
    });
  });

  group('byte identity on unformatted code', () {
    final ctx = ctxOf(messy);
    test('fixture is unformatted', () => expect(ctx.wasFormatted, isFalse));

    LoomNode n(String id) => ctx.node(id);

    test('setProp only touches the value', () {
      final target = n('DashboardPage/body/child/children.7');
      final r = WidgetOps.setProp(ctx, target.id, 'height', '120');
      final v = target.props['height']!.valueSpan;
      expectOnlyChangedWithin(ctx.source, r.source, v.offset, v.end);
    });

    test('positional text change', () {
      final t = n('DashboardPage/body/child/children.6/child/children.0');
      final r = WidgetOps.setProp(ctx, t.id, '#0', "'Novo'");
      final v = t.props['#0']!.valueSpan;
      expectOnlyChangedWithin(ctx.source, r.source, v.offset, v.end);
      reparse(r.source);
    });

    test('insert, remove, wrap, duplicate, move stay local', () {
      final column = n('DashboardPage/body/child');
      final list = column.slot('children')!.listSpan!;
      for (final out in [
        WidgetOps.insert(ctx, column.id, 'children', 'Divider()').source,
        WidgetOps.remove(ctx, '${column.id}/children.5').source,
        WidgetOps.duplicate(ctx, '${column.id}/children.7').source,
        WidgetOps.move(ctx, '${column.id}/children.7', column.id, 'children', 0).source,
      ]) {
        expectOnlyChangedWithin(ctx.source, out, list.offset, list.end);
        reparse(out);
      }
      final yellow = n('${column.id}/children.7');
      final w = WidgetOps.wrap(ctx, yellow.id, 'Center').source;
      expectOnlyChangedWithin(ctx.source, w, yellow.span.offset, yellow.span.end);
      reparse(w);
    });

    test('const removal is limited to the enclosing const expression', () {
      // Text inside `const Padding(... Column(children: [...]))`.
      final t = n('DashboardPage/body/child/children.6/child/children.0');
      final r = WidgetOps.setProp(ctx, t.id, '#0', "_items.first");
      final pad = n('DashboardPage/body/child/children.6');
      expectOnlyChangedWithin(ctx.source, r.source, pad.span.offset, pad.span.end);
      expect(r.source, contains('Padding(padding: const EdgeInsets.all(16)'));
      expect(r.source, contains("const SizedBox(height: 8)"));
      reparse(r.source);
    });

    test('CRLF line endings are preserved', () {
      final crlf = readFixture(messy.$1, messy.$2).replaceAll('\n', '\r\n');
      final c = ctxOf(messy, crlf);
      final out = WidgetOps.insert(
        c,
        'DashboardPage/body/child',
        'children',
        "Text('x')",
        index: 2,
      ).source;
      expect(out.replaceAll('\r\n', '').contains('\n'), isFalse);
      reparse(out);
    });
  });

  test('ensureImport', () {
    const src = "import 'package:flutter/material.dart';\n\nimport 'a.dart';\n\nvoid f() {}\n";
    final out = ensureImport(src, 'b.dart');
    expect(out, contains("import 'a.dart';\nimport 'b.dart';"));
    expect(ensureImport(out, 'b.dart'), out);
    final out2 = ensureImport(src, 'package:flutter/services.dart');
    expect(
      out2,
      startsWith(
        "import 'package:flutter/material.dart';\nimport 'package:flutter/services.dart';",
      ),
    );
  });
}
