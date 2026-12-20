import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

import 'edit_ops_test.dart' show ctxOf, home, details, counter, messy, reparse;

void main() {
  group('parseSteps', () {
    test('recognises navigation, back, snackbar, dialog, url, print', () {
      final fn = parseExpression('''() {
        Navigator.push(context, MaterialPageRoute(builder: (_) => const DetailsPage()));
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Salvo!')));
        showDialog(context: context, builder: (context) => AlertDialog(title: Text('Oi'), content: Text('Msg')));
        launchUrl(Uri.parse('https://flutter.dev'));
        debugPrint('log');
        setState(() {});
      }''') as ExprFunction;
      final steps = parseSteps(fn);
      expect(steps.map((s) => s.kind), [
        StepKind.navigate,
        StepKind.back,
        StepKind.snackbar,
        StepKind.dialog,
        StepKind.openUrl,
        StepKind.print,
        StepKind.rebuild,
      ]);
      expect(steps[0].page, 'DetailsPage');
      expect(steps[2].text, 'Salvo!');
      expect(steps[3].title, 'Oi');
      expect(steps[3].text, 'Msg');
      expect(steps[4].text, 'https://flutter.dev');
      expect(steps.last.toDart(), 'setState(() {});');
    });

    test('arrow bodies and Navigator.of', () {
      final fn = parseExpression('() => Navigator.of(context).pop()') as ExprFunction;
      expect(parseSteps(fn).single.kind, StepKind.back);
    });

    test('generated code parses back to the same steps', () {
      const steps = [
        ActionStep(StepKind.navigate, page: 'SettingsPage', replace: true),
        ActionStep(StepKind.snackbar, text: "it's ok"),
        ActionStep(StepKind.dialog, title: 'T', text: 'M'),
        ActionStep(StepKind.print, text: 'x'),
        ActionStep(StepKind.custom, code: 'final a = 1'),
      ];
      final closure = buildClosure(steps);
      final back = parseSteps(parseExpression(closure) as ExprFunction);
      expect(back.map((s) => s.kind), steps.map((s) => s.kind));
      expect(back[0].replace, isTrue);
      expect(back[1].text, "it's ok");
      expect(back.last.code, 'final a = 1;');
    });
  });

  group('ActionOps', () {
    test('existing button actions are read', () {
      final ctx = ctxOf(home);
      final owner = gestureOwner(ctx.node('HomePage/body/child/children.4'))!;
      final a = actionsOf(owner);
      expect(parseSteps(a[ActionTrigger.tap]!).single.page, 'DetailsPage');
    });

    test('setting a tap on a Container wraps it with an InkWell without effects', () {
      final ctx = ctxOf(home);
      final r = ActionOps.setAction(
        ctx,
        'HomePage/body/child/children.2',
        ActionTrigger.tap,
        const [ActionStep(StepKind.navigate, page: 'DetailsPage')],
      );
      final p = reparse(r.source);
      final wrapper = p.findNode('HomePage/body/child/children.2')!;
      expect(wrapper.type, 'InkWell');
      expect(r.source, contains('splashColor: Colors.transparent'));
      expect(r.source, contains('highlightColor: Colors.transparent'));
      expect(r.selectId, 'HomePage/body/child/children.2/child');
      final container = p.findNode(r.selectId!)!;
      expect(container.type, 'Container');
      expect(
        parseSteps(actionsOf(gestureOwner(container)!)[ActionTrigger.tap]!).single.page,
        'DetailsPage',
      );
      // removing the last action unwraps again
      final back = ActionOps.removeAction(
        EditContext(source: r.source, file: p),
        r.selectId!,
        ActionTrigger.tap,
      );
      expect(back.source, ctx.source);
    });

    test('button action replaces onPressed and keeps const valid', () {
      final r = ActionOps.setAction(
        ctxOf(details),
        'DetailsPage/floatingActionButton',
        ActionTrigger.tap,
        const [ActionStep(StepKind.print, text: 'fab')],
      );
      expect(r.source, contains("debugPrint('fab');"));
      reparse(r.source);
    });

    test('open URL adds the import', () {
      final r = ActionOps.setAction(
        ctxOf(counter),
        'MyHomePage/floatingActionButton',
        ActionTrigger.tap,
        const [ActionStep(StepKind.openUrl, text: 'https://a.b')],
      );
      expect(r.source, contains("import 'package:url_launcher/url_launcher.dart';"));
    });

    test('unformatted file gets an indented closure', () {
      final r = ActionOps.setAction(
        ctxOf(messy),
        'DashboardPage/body/child/children.7',
        ActionTrigger.longPress,
        const [ActionStep(StepKind.back)],
      );
      reparse(r.source);
      expect(r.source, contains('onLongPress: () {'));
    });
  });

  group('shortcuts', () {
    const ctrlS = KeyCombo('keyS', control: true);

    test('adds CallbackShortcuts + Focus around the page and the import', () {
      final ctx = ctxOf(home);
      final r = ShortcutOps.setShortcut(
        ctx,
        'HomePage',
        ctrlS,
        buildClosure(const [ActionStep(StepKind.snackbar, text: 'Salvo')]),
      );
      expect(r.source, contains("import 'package:flutter/services.dart';"));
      final p = reparse(r.source);
      final root = p.findNode('HomePage')!;
      expect(root.type, 'CallbackShortcuts');
      expect(p.findNode('HomePage/child')!.type, 'Focus');
      expect(p.findNode('HomePage/child/child')!.type, 'Scaffold');
      final (bindings, _) = readBindings(r.source, root);
      expect(bindings.single.combo, ctrlS);
      expect(bindings.single.combo!.label, 'Ctrl+S');
      expect(bindings.single.steps.single.text, 'Salvo');

      // second shortcut goes into the same map; same combo replaces
      final ctx2 = EditContext(source: r.source, file: p);
      final r2 = ShortcutOps.setShortcut(
        ctx2,
        'HomePage',
        const KeyCombo('escape'),
        buildClosure(const [ActionStep(StepKind.back)]),
      );
      final p2 = reparse(r2.source);
      expect(readBindings(r2.source, p2.findNode('HomePage')!).$1, hasLength(2));
      final r3 = ShortcutOps.setShortcut(
        EditContext(source: r2.source, file: p2),
        'HomePage',
        ctrlS,
        buildClosure(const [ActionStep(StepKind.print, text: 'x')]),
      );
      final p3 = reparse(r3.source);
      final b3 = readBindings(r3.source, p3.findNode('HomePage')!).$1;
      expect(b3, hasLength(2));
      expect(b3.first.steps.single.kind, StepKind.print);

      // removing all shortcuts restores the Scaffold root
      var s = r3.source;
      for (final c in [ctrlS, const KeyCombo('escape')]) {
        final pp = reparse(s);
        s = ShortcutOps.removeShortcut(EditContext(source: s, file: pp), 'HomePage', c).source;
      }
      expect(reparse(s).findNode('HomePage')!.type, 'Scaffold');
    });
  });

  test('click-only InkWell/GestureDetector wrappers are hidden in the tree', () {
    final f = parseDartFile('/x/lib/p.dart', '''
import 'package:flutter/material.dart';
class P extends StatelessWidget {
  const P({super.key});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      InkWell(
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        onTap: () {},
        child: Text('a'),
      ),
      InkWell(borderRadius: BorderRadius.circular(8), onTap: () {}, child: Text('b')),
      GestureDetector(onTap: () {}, child: Text('c')),
    ]);
  }
}
''');
    final kids = f.classNamed('P')!.root!.children.toList();
    expect(kids.map(isGestureWrapper), [true, false, true]);
    expect(gestureOwner(kids.first.children.single), same(kids.first));
  });

  test('editing the action of an old InkWell wrapper makes its effects transparent', () {
    const src = '''
import 'package:flutter/material.dart';
class P extends StatelessWidget {
  const P({super.key});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      InkWell(onTap: () {}, child: Text('a')),
      InkWell(splashColor: Colors.red, onTap: () {}, child: Text('b')),
    ]);
  }
}
''';
    final f = parseDartFile('/x/lib/p.dart', src);
    final kids = f.classNamed('P')!.root!.children.toList();
    final ctx = EditContext(source: src, file: f);
    final a = ActionOps.setAction(ctx, kids[0].children.single.id, ActionTrigger.tap, const [
      ActionStep(StepKind.print, text: 'x'),
    ]);
    expect(a.source, contains('InkWell($noSplashArgs, onTap:'));
    expect(a.source, contains('InkWell(splashColor: Colors.red'));
    final b = ActionOps.setAction(ctx, kids[1].children.single.id, ActionTrigger.tap, const [
      ActionStep(StepKind.print, text: 'x'),
    ]);
    expect(b.source, isNot(contains('Colors.transparent')));
  });

  test('bottom sheets fill the width in Flutteryx apps (Material 3 caps them at 640)', () {
    const own = ActionStep(
      StepKind.bottomSheet,
      page: 'Teste',
      options: {'isScrollControlled': 'true', 'backgroundColor': 'Color(0x49FFFFFF)'},
    );
    expect(own.toDart(), contains('constraints: const BoxConstraints()'));
    expect(
      const ActionStep(StepKind.bottomSheet, page: 'Teste').toDart(),
      contains('constraints: const BoxConstraints()'),
    );
    // FlutterFlow sheets are written back as they were.
    expect(own.copyWith(named: true).toDart(), isNot(contains('constraints')));
  });
}
