import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/code_formatter.dart';
import 'package:flutterloom/core/edits/page_load_codec.dart';

const _ff = '''import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

class HomeWidget extends StatefulWidget {
  const HomeWidget({super.key});

  @override
  State<HomeWidget> createState() => _HomeWidgetState();
}

class _HomeWidgetState extends State<HomeWidget> {
  @override
  void initState() {
    super.initState();

    // On page load action.
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 500));
      Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) => const Placeholder();
}
''';

const _plain = '''import 'package:flutter/material.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  Widget build(BuildContext context) => const Placeholder();
}
''';

String fmt(String s) => CodeFormatter().tryFormat(s)!;

void main() {
  test('reads, replaces and removes FlutterFlow on-load actions', () {
    final pl = PageLoad.parse(_ff, 'HomeWidget');
    expect(pl.isStateful, isTrue);
    expect(pl.callback!.bodySource, contains('Navigator.pop(context);'));
    final out = fmt(pl.set("(_) async {\n  debugPrint('oi');\n}"));
    expect(out, contains("debugPrint('oi');"));
    expect(out, isNot(contains('Navigator.pop')));
    final removed = fmt(PageLoad.parse(out, 'HomeWidget').remove());
    expect(removed, isNot(contains('addPostFrameCallback')));
    expect(removed, isNot(contains('On page load action')));
    expect(removed, contains('super.initState();'));
  });

  test('creates initState and the import when missing', () {
    final pl = PageLoad.parse(_plain, 'HomePage');
    expect(pl.callback, isNull);
    final out = fmt(pl.set("(_) async {\n  debugPrint('carregou');\n}"));
    expect(out, contains("import 'package:flutter/scheduler.dart';"));
    expect(out, contains('void initState() {\n    super.initState();'));
    expect(out, contains('SchedulerBinding.instance.addPostFrameCallback((_) async {'));
    expect(PageLoad.parse(out, 'HomePage').callback, isNotNull);
  });

  test('stateless widgets have no page load', () {
    const s = 'class A extends StatelessWidget { Widget build(c) => const Text("x"); }';
    expect(PageLoad.parse(s, 'A').isStateful, isFalse);
  });
}
