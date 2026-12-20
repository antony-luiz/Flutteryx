@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:path/path.dart' as p;

import 'fixture_utils.dart';

typedef Op = EditResult Function(EditContext ctx);

/// Applies [op] to a temp copy of the fixture file and runs `flutter
/// analyze` on the copy; fails on any error.
Future<void> applyAndAnalyze(String app, String rel, Op op) async {
  final dir = copyFixture(app);
  try {
    final file = File(p.join(dir.path, rel));
    final src = file.readAsStringSync();
    final ctx = EditContext(
      source: src,
      file: parseDartFile(file.path, src, projectWidgets: {'StatCard'}),
    );
    file.writeAsStringSync(op(ctx).source);
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-fatal-infos', '--no-fatal-warnings', '--no-pub'],
      workingDirectory: dir.path,
      runInShell: true,
    );
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
  } finally {
    // The analysis server may still hold handles for a moment on Windows.
    for (var i = 0; i < 10; i++) {
      try {
        dir.deleteSync(recursive: true);
        break;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }
}

Future<void> all(Map<(String, String), Op> ops) =>
    Future.wait([for (final e in ops.entries) applyAndAnalyze(e.key.$1, e.key.$2, e.value)]);

const counter = ('counter_app', 'lib/main.dart');
const home = ('nav_app', 'lib/pages/home_page.dart');
const messy = ('messy_app', 'lib/dashboard_page.dart');

void main() {
  const timeout = Timeout(Duration(minutes: 4));

  test(
    'setProp',
    () => all({
      counter: (c) =>
          WidgetOps.setProp(c, 'MyHomePage/body/child/children.0', 'style.fontSize', '20'),
      home: (c) => WidgetOps.setProp(
        c,
        'HomePage/body/child/children.2',
        'borderRadius',
        'BorderRadius.circular(4)',
      ),
      messy: (c) => WidgetOps.setProp(
        c,
        'DashboardPage/body/child/children.6/child/children.0',
        '#0',
        '_items.first',
      ),
    }),
    timeout: timeout,
  );

  test(
    'insert',
    () => all({
      counter: (c) => WidgetOps.insert(
        c,
        'MyHomePage/body/child',
        'children',
        'Container(width: 10, height: 10, color: Colors.red)',
      ),
      home: (c) => WidgetOps.insert(c, 'HomePage/body/child/children.1', 'child', "Text('x')"),
      messy: (c) => WidgetOps.insert(
        c,
        'DashboardPage/body/child/children.6/child',
        'children',
        "ElevatedButton(onPressed: () {}, child: Text('Ok'))",
      ),
    }),
    timeout: timeout,
  );

  test(
    'remove',
    () => all({
      counter: (c) => WidgetOps.remove(c, 'MyHomePage/floatingActionButton'),
      home: (c) => WidgetOps.remove(c, 'HomePage/body/child/children.5'),
      messy: (c) => WidgetOps.remove(c, 'DashboardPage/body/child/children.2/then'),
    }),
    timeout: timeout,
  );

  test(
    'move',
    () => all({
      counter: (c) => WidgetOps.move(
        c,
        'MyHomePage/body/child/children.1',
        'MyHomePage/body/child',
        'children',
        0,
      ),
      home: (c) => WidgetOps.move(
        c,
        'HomePage/body/child/children.2/child/child',
        'HomePage/body/child',
        'children',
        0,
      ),
      messy: (c) => WidgetOps.move(
        c,
        'DashboardPage/body/child/children.7',
        'DashboardPage/body/child/children.6/child',
        'children',
        1,
      ),
    }),
    timeout: timeout,
  );

  test(
    'wrap',
    () => all({
      counter: (c) => WidgetOps.wrap(c, 'MyHomePage/body/child', 'Padding'),
      home: (c) => WidgetOps.wrap(c, 'HomePage/body/child/children.0', 'GestureDetector'),
      messy: (c) => WidgetOps.wrap(c, 'DashboardPage/body/child/children.6', 'Row'),
    }),
    timeout: timeout,
  );

  test(
    'unwrap',
    () => all({
      counter: (c) => WidgetOps.unwrap(c, 'MyHomePage/body'),
      home: (c) => WidgetOps.unwrap(c, 'HomePage/body/child/children.2/child'),
      messy: (c) => WidgetOps.unwrap(c, 'DashboardPage/body/child/children.6'),
    }),
    timeout: timeout,
  );

  test(
    'duplicate',
    () => all({
      counter: (c) => WidgetOps.duplicate(c, 'MyHomePage/body/child/children.1'),
      home: (c) => WidgetOps.duplicate(c, 'HomePage/body/child/children.4'),
      messy: (c) => WidgetOps.duplicate(c, 'DashboardPage/body/child/children.3'),
    }),
    timeout: timeout,
  );

  test(
    'actions and shortcuts',
    () => all({
      home: (c) {
        final r = ActionOps.setAction(
          c,
          'HomePage/body/child/children.2',
          ActionTrigger.tap,
          const [
            ActionStep(StepKind.navigate, page: 'DetailsPage'),
            ActionStep(StepKind.dialog, title: 'a', text: 'b'),
          ],
        );
        final c2 = EditContext(source: r.source, file: parseDartFile(c.file.path, r.source));
        return ShortcutOps.setShortcut(
          c2,
          'HomePage',
          const KeyCombo('keyS', control: true),
          buildClosure(const [ActionStep(StepKind.snackbar, text: 'Salvo')]),
        );
      },
      messy: (c) => ShortcutOps.setShortcut(
        c,
        'DashboardPage',
        const KeyCombo('f5'),
        buildClosure(const [ActionStep(StepKind.print, text: 'F5')]),
      ),
      counter: (c) => ActionOps.setAction(
        c,
        'MyHomePage/body/child/children.0',
        ActionTrigger.doubleTap,
        const [ActionStep(StepKind.back)],
      ),
    }),
    timeout: timeout,
  );
}
