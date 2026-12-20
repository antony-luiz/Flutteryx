import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/codec/expr_eval.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/preview/interpreter.dart';
import 'package:flutterloom/core/preview/node_marker.dart';

/// The canvas draws animated and effect widgets as they end (no dashed
/// "Tipo?" box), and texts read the State's starting values.
void main() {
  Map<String, WidgetClassInfo> parse(String src) {
    final f = parseDartFile('lib/a.dart', src);
    // As the canvas does: the file's classes, enums and variables as data.
    ProjectData.use([f]);
    return {for (final c in f.classes) c.name: c};
  }

  Future<void> draw(WidgetTester t, Map<String, WidgetClassInfo> classes, String name) async {
    final cls = classes[name]!;
    final theme = ThemeData();
    final env = EvalEnv(
      theme: theme,
      vars: classConstants(cls, EvalEnv(theme: theme)),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Material(
          child: const Interpreter().build(
            cls.root!,
            PreviewScope(
              classes: classes,
              registry: MarkerRegistry(),
              theme: theme,
              // As the canvas does: the locals `build` sets before its return.
              env: env.child(runPrelude(cls.buildPrelude, env)),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('animated and effect widgets draw their content', (t) async {
    final classes = parse('''
import 'package:flutter/material.dart';

class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Transform.translate(offset: const Offset(0, 4), child: const Text('mover')),
        AnimatedScale(scale: 1.2, duration: const Duration(milliseconds: 200), child: const Text('escala')),
        AnimatedRotation(turns: 0.5, duration: const Duration(milliseconds: 200), child: const Text('gira')),
        AnimatedSlide(offset: Offset.zero, duration: const Duration(milliseconds: 200), child: const Text('desliza')),
        AnimatedCrossFade(
          firstChild: const Text('primeiro'),
          secondChild: const Text('segundo'),
          crossFadeState: CrossFadeState.showSecond,
          duration: const Duration(milliseconds: 200),
        ),
        ShaderMask(shaderCallback: (r) => const LinearGradient(colors: [Colors.red, Colors.blue]).createShader(r), child: const Text('brilho')),
        FadeTransition(opacity: _anim, child: const Text('aparece')),
        Offstage(offstage: true, child: const Text('escondido')),
        IntrinsicHeight(child: const Text('altura')),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 300),
          builder: (context, v, child) => Opacity(opacity: v, child: child),
          child: const Text('tween'),
        ),
      ],
    );
  }
}
''');
    await draw(t, classes, 'Home');
    for (final text in [
      'mover',
      'escala',
      'gira',
      'desliza',
      'segundo',
      'brilho',
      'aparece',
      'altura',
      'tween',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('primeiro'), findsNothing);
    expect(find.text('escondido'), findsNothing);
    // None of them falls back to the dashed "Tipo?" box.
    expect(find.textContaining('?'), findsNothing);
  });

  testWidgets('texts use the State starting values instead of …', (t) async {
    final classes = parse('''
import 'package:flutter/material.dart';

class Game extends StatefulWidget {
  const Game({super.key});
  @override
  State<Game> createState() => _GameState();
}

class _GameState extends State<Game> {
  int _level = 3;
  late String _world;
  final _ctrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _world = 'Floresta';
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [Text('Nível \$_level'), Text('Mundo \$_world · \$_score')]);
  }
}
''');
    final cls = classes['Game']!;
    expect(cls.stateValues, containsPair('_level', '3'));
    expect(cls.stateValues, containsPair('_world', "'Floresta'"));
    await draw(t, classes, 'Game');
    expect(find.text('Nível 3'), findsOneWidget);
    // A value with no starting value gets a made-up one by its name.
    expect(find.text('Mundo Floresta · 120'), findsOneWidget);
    // A controller is not data: it stays out of the variables.
    expect(classConstants(cls, const EvalEnv()), isNot(contains('_ctrl')));
  });

  testWidgets('if + ...[ ] items go into the Row; CustomPaint has no dashed box', (t) async {
    final classes = parse('''
import 'package:flutter/material.dart';

class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, this.icon});
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        if (icon != null) ...[
          const SizedBox(width: 10),
          Text('depois'),
        ],
        CustomPaint(size: const Size.square(14), painter: _Dot()),
      ],
    );
  }
}
''');
    await draw(t, classes, 'Pill');
    expect(find.text('depois'), findsOneWidget);
    expect(find.textContaining('</>'), findsNothing);
    expect(find.textContaining('?'), findsNothing);
  });

  test('made-up values follow the field name; code stays …', () {
    expect(genericSample('progress.level'), 1);
    expect(genericSample('progress.collection.length'), 3);
    expect(genericSample('widget.user.email'), 'email@exemplo.com');
    expect(genericSample('world.name'), isA<String>());
    expect(genericSample('progress.rapidBest'), 120);
    expect(genericSample('_streakDays'), 'Streak days');
    expect(genericSample('format(price)'), isNull);
    expect(genericSample('a + b'), isNull);
  });

  testWidgets('a text with data from a provider shows made-up values', (t) async {
    final classes = parse('''
import 'package:flutter/material.dart';

class Home extends StatelessWidget {
  const Home({super.key});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Text('Jogar · Nível \${progress.level}'),
      Text('\${progress.collection.length} na coleção'),
      Text('Total \${format(progress.total)}'),
    ]);
  }
}
''');
    await draw(t, classes, 'Home');
    expect(find.text('Jogar · Nível 1'), findsOneWidget);
    expect(find.text('3 na coleção'), findsOneWidget);
    expect(find.text('Total …'), findsOneWidget);
  });

  testWidgets('animations show finished and build locals are computed', (t) async {
    final classes = parse('''
import 'package:flutter/material.dart';

class FadeIn extends StatefulWidget {
  const FadeIn({super.key, required this.child});
  final Widget child;
  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 400))
    ..forward();
  late final Animation<double> _a = Tween<double>(begin: 0.5, end: 2).animate(_c);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_c.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, (1 - t) * 20), child: child),
        );
      },
      child: Column(children: [widget.child, Text('escala \${_a.value}')]),
    );
  }
}

class Press extends StatelessWidget {
  const Press({super.key, this.onTap});
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final label = enabled ? 'ativo' : 'desligado';
    return Opacity(opacity: enabled ? 1 : 0.35, child: Text(label));
  }
}

class Page extends StatelessWidget {
  const Page({super.key});
  @override
  Widget build(BuildContext context) {
    return FadeIn(child: Press(onTap: () {}));
  }
}
''');
    await draw(t, classes, 'Page');
    expect(find.text('ativo'), findsOneWidget);
    expect(find.text('escala 2'), findsOneWidget);
    for (final o in t.widgetList<Opacity>(find.byType(Opacity))) {
      expect(o.opacity, 1.0);
    }
    expect(find.textContaining('?'), findsNothing);
  });

  testWidgets('data builders show their loaded state with made-up data', (t) async {
    final classes = parse('''
import 'package:flutter/material.dart';

class Feed extends StatelessWidget {
  const Feed({super.key, required this.stream, required this.count});
  final Stream<User> stream;
  final ValueNotifier<int> count;
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      StreamBuilder<User>(
        stream: stream,
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Text('carregando');
          final user = snapshot.data!;
          return Text('Olá \${user.name}');
        },
      ),
      FutureBuilder<List<int>>(
        future: load(),
        builder: (context, snapshot) => Text('\${snapshot.data!.length} itens'),
      ),
      ValueListenableBuilder<int>(
        valueListenable: count,
        builder: (context, value, _) => Text('valor \$value'),
      ),
    ]);
  }
}
''');
    await draw(t, classes, 'Feed');
    expect(find.text('carregando'), findsNothing);
    expect(find.textContaining('Olá '), findsOneWidget);
    expect(find.text('Olá …'), findsNothing);
    expect(find.text('3 itens'), findsOneWidget);
    expect(find.textContaining('valor '), findsOneWidget);
    expect(find.text('valor …'), findsNothing);
  });

  testWidgets('code in build: records, for loops, locals set by if, map and switch', (t) async {
    final classes = parse('''
import 'package:flutter/material.dart';

class Steps extends StatelessWidget {
  const Steps({super.key, this.mode = 1});
  final int mode;
  @override
  Widget build(BuildContext context) {
    const steps = [(Icons.star, 'Primeiro', 'a'), (Icons.home, 'Segundo', 'b')];
    final tags = ['x', 'y'];
    Widget content;
    if (tags.length == 2) {
      content = Text('modo um');
    } else {
      content = Text('outro');
    }
    return Column(children: [
      for (var i = 0; i < steps.length; i++) ...[
        Text(steps[i].\$2),
        Text('passo \${i + 1}'),
      ],
      content,
      ...tags.map((t) => Text('tag \$t')),
      Text(switch (tags.length) { 2 => 'um', _ => 'outro' }),
      Text(tags.where((t) => t != 'x').join(',')),
    ]);
  }
}
''');
    await draw(t, classes, 'Steps');
    for (final s in ['Primeiro', 'Segundo', 'passo 1', 'passo 2', 'modo um', 'tag x', 'tag y']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(find.text('um'), findsOneWidget);
    expect(find.text('y'), findsOneWidget);
    expect(find.textContaining('</>'), findsNothing);
  });

  testWidgets("the project's classes, enums and variables are data", (t) async {
    final classes = parse('''
import 'package:flutter/material.dart';

enum Suit { hearts, spades }

class World {
  const World({required this.name, this.level = 1});
  final String name;
  final int level;
  String get title => '\$name · \$level';
}

class Progress {
  int level = 3;
  World world = const World(name: 'Floresta');
  final List<String> items = ['a', 'b'];
  Suit suit = Suit.spades;
  bool seen = false;
  int get next => level + 1;
}

final progress = Progress();

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _score = 7;
  int get _double => _score * 2;
  String _fmt(int x) => 'pts \$x';

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Text('Nível \${progress.level}'),
      Text(progress.world.title),
      Text('\${progress.items.length} itens'),
      Text(progress.suit.name),
      if (!progress.seen) Text('tutorial'),
      Text('próximo \${progress.next}'),
      Text(_fmt(_double)),
    ]);
  }
}
''');
    await draw(t, classes, 'Home');
    for (final s in [
      'Nível 3',
      'Floresta · 1',
      '2 itens',
      'spades',
      'tutorial',
      'próximo 4',
      'pts 14',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  testWidgets('helper methods get their arguments and local variables', (t) async {
    final classes = parse('''
import 'dart:math';
import 'package:flutter/material.dart';

class Home extends StatelessWidget {
  const Home({super.key});

  Widget _cards(String title, double t, {int count = 0}) {
    final a = t * 2 * pi;
    final cards = [('sete', -70.0), ('dez', 0.0), ('seis', 70.0)];
    return Column(children: [
      Text('\$title \$count'),
      for (var i = 0; i < cards.length; i++)
        Transform.translate(
          offset: Offset(cards[i].\$2, sin(a) * 8),
          child: Text(cards[i].\$1),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => _cards('Cartas', 0.0, count: 3);
}
''');
    await draw(t, classes, 'Home');
    for (final s in ['Cartas 3', 'sete', 'dez', 'seis']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    final moved = t
        .widgetList<Transform>(find.byType(Transform))
        .map((w) => w.transform.getTranslation().x)
        .toSet();
    expect(moved, containsAll([-70.0, 0.0, 70.0]));
  });
}
