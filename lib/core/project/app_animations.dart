import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../../app/i18n.dart';
import '../edits/widget_ops.dart' show ensureImport;

/// App-wide animations (Configurações do app › Animações): the transition
/// when navigating to another page and the animation of a component opened
/// in a bottom sheet.
///
/// FlutterFlow projects keep the page transition where FlutterFlow does,
/// `TransitionInfo.appDefault()` in nav.dart. Other projects get a
/// `PageTransitionsBuilder` hooked into MaterialApp's `ThemeData`. Both use
/// [animationsFile] for the bottom sheet (`loomSheetAnimation`,
/// `LoomSheetIn`).

/// Page transitions: id → label. `platform` is Flutter's own (not in
/// FlutterFlow, whose default is no transition).
final pageTransitions = {
  'platform': tr('Padrão do Flutter'),
  'none': tr('Nenhuma'),
  'fade': 'Fade',
  'slideLeft': tr('Deslizar da direita'),
  'slideUp': tr('Deslizar de baixo'),
  'scale': 'Zoom',
};

/// Component (bottom sheet) animations: id → label.
final sheetAnimations = {
  'slide': tr('Deslizar de baixo'),
  'fade': 'Fade',
  'scale': 'Zoom',
  'none': tr('Nenhuma'),
};

const _ffTypes = {
  'fade': 'fade',
  'slideLeft': 'rightToLeft',
  'slideUp': 'bottomToTop',
  'scale': 'scale',
};

/// Project-relative path of the generated helper.
const animationsFile = 'lib/flutteryx_animations.dart';

class AppAnimations {
  const AppAnimations({
    this.page = 'platform',
    this.pageMs = 300,
    this.sheet = 'slide',
    this.sheetMs = 250,
  });

  final String page;
  final int pageMs;
  final String sheet;
  final int sheetMs;

  AppAnimations copyWith({String? page, int? pageMs, String? sheet, int? sheetMs}) => AppAnimations(
    page: page ?? this.page,
    pageMs: pageMs ?? this.pageMs,
    sheet: sheet ?? this.sheet,
    sheetMs: sheetMs ?? this.sheetMs,
  );

  /// Reads the settings from the generated helper and, for FlutterFlow,
  /// nav.dart (which wins for the page transition).
  static AppAnimations read({String? helper, String? ffNav}) {
    var a = const AppAnimations();
    String? str(String name) =>
        helper == null ? null : RegExp("const $name = '(\\w+)';").firstMatch(helper)?.group(1);
    int? ms(String name) => helper == null
        ? null
        : int.tryParse(
            RegExp('const $name = Duration\\(milliseconds: (\\d+)\\)')
                    .firstMatch(helper)
                    ?.group(1) ??
                '',
          );
    a = a.copyWith(
      page: str('loomPageAnimation'),
      pageMs: ms('loomPageDuration'),
      sheet: str('loomSheetAnimationType'),
      sheetMs: ms('loomSheetDuration'),
    );
    if (ffNav != null) {
      final m = _ffDefault.firstMatch(ffNav);
      if (m != null) {
        final args = m.group(1)!;
        if (!RegExp(r'hasTransition:\s*true').hasMatch(args)) {
          // FlutterFlow's default: the platform's MaterialPage transition.
          a = a.copyWith(page: 'platform');
        } else {
          final t = RegExp(r'PageTransitionType\.(\w+)').firstMatch(args)?.group(1) ?? 'fade';
          final id = _ffTypes.entries.where((e) => e.value == t).firstOrNull?.key ?? 'fade';
          final d = int.tryParse(RegExp(r'milliseconds:\s*(\d+)').firstMatch(args)?.group(1) ?? '');
          a = d == 0 ? a.copyWith(page: 'none') : a.copyWith(page: id, pageMs: d ?? 300);
        }
      }
    }
    return a;
  }

  static final _ffDefault = RegExp(
    r'static TransitionInfo appDefault\(\)\s*=>\s*(?:const\s+)?TransitionInfo\(([^;]*)\);',
  );

  /// nav.dart with `TransitionInfo.appDefault()` set to [page]/[pageMs].
  String writeFfNav(String nav) => nav.replaceFirstMapped(_ffDefault, (_) {
    final args = switch (page) {
      'platform' => 'hasTransition: false',
      // FlutterFlow's "no animation": a 0 ms transition.
      'none' =>
        'hasTransition: true, transitionType: PageTransitionType.fade, '
            'duration: Duration(milliseconds: 0)',
      _ =>
        'hasTransition: true, transitionType: PageTransitionType.${_ffTypes[page] ?? 'fade'}, '
            'duration: Duration(milliseconds: $pageMs)',
    };
    return 'static TransitionInfo appDefault() => TransitionInfo($args);';
  });

  static bool hasFfDefault(String nav) => _ffDefault.hasMatch(nav);

  /// The generated helper's source. [widgetAnimations]: also the widget
  /// animations (`animationsMap`, `.animateOnPageLoad(...)`), which need the
  /// flutter_animate package.
  String helperSource({bool widgetAnimations = false}) {
    final pageDur = page == 'none' ? 0 : pageMs;
    // Fade/zoom: the sheet appears at once and its content animates.
    final sheetRoute = sheet == 'slide' ? sheetMs : 0;
    return '''
// Gerado pelo Flutteryx (Configurações do app › Animações). Edite por lá.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
${widgetAnimations ? "import 'package:flutter/scheduler.dart';\nimport 'package:flutter_animate/flutter_animate.dart';\n" : ''}
/// Page transition: platform, none, fade, slideLeft, slideUp, scale.
const loomPageAnimation = '$page';
const loomPageDuration = Duration(milliseconds: $pageDur);

/// Component in a bottom sheet: slide, fade, scale, none.
const loomSheetAnimationType = '$sheet';
const loomSheetDuration = Duration(milliseconds: $sheetMs);

/// `showModalBottomSheet(sheetAnimationStyle: loomSheetAnimation, ...)`.
const loomSheetAnimation = AnimationStyle(
  duration: Duration(milliseconds: $sheetRoute),
  reverseDuration: Duration(milliseconds: $sheetRoute),
);

/// Content of a bottom sheet, animated as [loomSheetAnimationType] says.
class LoomSheetIn extends StatelessWidget {
  const LoomSheetIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final type = loomSheetAnimationType;
    if (type != 'fade' && type != 'scale') return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: loomSheetDuration,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: type == 'scale' ? Transform.scale(scale: 0.9 + 0.1 * t, child: child) : child,
      ),
    );
  }
}

/// Page transitions for every platform (ThemeData.pageTransitionsTheme).
const loomPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: LoomPageTransitionsBuilder(),
    TargetPlatform.iOS: LoomPageTransitionsBuilder(),
    TargetPlatform.macOS: LoomPageTransitionsBuilder(),
    TargetPlatform.windows: LoomPageTransitionsBuilder(),
    TargetPlatform.linux: LoomPageTransitionsBuilder(),
    TargetPlatform.fuchsia: LoomPageTransitionsBuilder(),
  },
);

class LoomPageTransitionsBuilder extends PageTransitionsBuilder {
  const LoomPageTransitionsBuilder();

  @override
  Duration get transitionDuration => loomPageAnimation == 'platform'
      ? const Duration(milliseconds: 300)
      : loomPageDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final a = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    switch (loomPageAnimation) {
      case 'none':
        return child;
      case 'fade':
        return FadeTransition(opacity: a, child: child);
      case 'slideLeft':
        return SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(a),
          child: child,
        );
      case 'slideUp':
        return SlideTransition(
          position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(a),
          child: child,
        );
      case 'scale':
        return FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(a), child: child),
        );
    }
    final platform = Theme.of(context).platform;
    final PageTransitionsBuilder builder =
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS
        ? const CupertinoPageTransitionsBuilder()
        : const ZoomPageTransitionsBuilder();
    return builder.buildTransitions(route, context, animation, secondaryAnimation, child);
  }
}
${widgetAnimations ? _widgetAnimationsSource : ''}''';
  }
}

/// Widget animations (Propriedades › Animações): each page keeps
/// `final animationsMap = <String, AnimationInfo>{...};` and wires a widget
/// with `.animateOnPageLoad(animationsMap['key']!)`.
const _widgetAnimationsSource = '''

/// When an animation of a widget runs.
enum AnimationTrigger { onPageLoad, onActionTrigger }

/// One animation of a widget: its effects (FadeEffect, MoveEffect…).
class AnimationInfo {
  AnimationInfo({
    required this.trigger,
    required this.effectsBuilder,
    this.loop = false,
    this.reverse = false,
  });

  final AnimationTrigger trigger;
  final List<Effect> Function() effectsBuilder;
  final bool loop;
  final bool reverse;

  List<Effect>? _effects;
  List<Effect> get effects => _effects ??= effectsBuilder();

  /// Plays an animation run by an action (the "Animar widget" block):
  /// `controller.forward(from: 0.0)`, `reverse()`, `repeat()`, `stop()`.
  late final AnimationController controller = AnimationController(
    vsync: const _LoomVsync(),
    duration: const Duration(milliseconds: 1),
  );
}

/// Ticks for the animations run by actions (they outlive the widget, which
/// may leave and come back on screen).
class _LoomVsync implements TickerProvider {
  const _LoomVsync();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

extension LoomAnimateWidget on Widget {
  /// Plays [animation] when the widget appears.
  Widget animateOnPageLoad(AnimationInfo animation) => Animate(
    effects: animation.effects,
    onPlay: (c) => animation.loop ? c.repeat(reverse: animation.reverse) : null,
    child: this,
  );

  /// Shows the widget as [animation] starts, then waits for an action to play it.
  Widget animateOnActionTrigger(AnimationInfo animation) =>
      Animate(controller: animation.controller, autoPlay: false, effects: animation.effects, child: this);
}
''';

/// [main] with `pageTransitionsTheme: loomPageTransitions` in its
/// MaterialApp's `theme` (and `darkTheme`), plus the helper's import. Null
/// when there is no MaterialApp.
String? hookPageTransitions(String main) {
  final unit = parseString(content: main, throwIfDiagnostics: false).unit;
  ArgumentList? app;
  unit.accept(_AppFinder((a) => app ??= a));
  if (app == null) return null;
  final edits = <(int, int, String)>[];
  var hasTheme = false;
  for (final a in app!.arguments) {
    if (a is! NamedArgument) continue;
    final name = a.name.lexeme;
    if (name != 'theme' && name != 'darkTheme') continue;
    hasTheme = true;
    final e = a.argumentExpression;
    if (e.toSource().contains('loomPageTransitions')) continue;
    final args = switch (e) {
      InstanceCreationExpression()
          when e.constructorName.type.name.lexeme == 'ThemeData' &&
              e.constructorName.name == null =>
        e.argumentList,
      MethodInvocation() when e.methodName.name == 'ThemeData' && e.target == null =>
        e.argumentList,
      _ => null,
    };
    if (args != null) {
      final old = args.arguments
          .whereType<NamedArgument>()
          .where((x) => x.name.lexeme == 'pageTransitionsTheme')
          .firstOrNull;
      if (old != null) {
        edits.add((
          old.argumentExpression.offset,
          old.argumentExpression.end,
          'loomPageTransitions',
        ));
      } else {
        final at = args.leftParenthesis.end;
        edits.add((at, at, 'pageTransitionsTheme: loomPageTransitions, '));
      }
    } else {
      // `theme: AppTheme.light` → `.copyWith(pageTransitionsTheme: …)`.
      edits.add((e.offset, e.offset, '('));
      edits.add((e.end, e.end, ').copyWith(pageTransitionsTheme: loomPageTransitions)'));
    }
  }
  if (!hasTheme) {
    final at = app!.leftParenthesis.end;
    edits.add((at, at, 'theme: ThemeData(pageTransitionsTheme: loomPageTransitions), '));
  }
  edits.sort((a, b) => b.$1.compareTo(a.$1));
  var out = main;
  for (final (s, e, t) in edits) {
    out = out.replaceRange(s, e, t);
  }
  return ensureImport(out, 'flutteryx_animations.dart');
}

class _AppFinder extends RecursiveAstVisitor<void> {
  _AppFinder(this.onFound);
  final void Function(ArgumentList) onFound;

  static const _apps = {'MaterialApp'};

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (_apps.contains(node.constructorName.type.name.lexeme)) onFound(node.argumentList);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final t = node.target;
    if ((t == null && _apps.contains(node.methodName.name)) ||
        (t is SimpleIdentifier && _apps.contains(t.name) && node.methodName.name == 'router')) {
      onFound(node.argumentList);
    }
    super.visitMethodInvocation(node);
  }
}

/// Every `showModalBottomSheet` in [source] made to use the app animation:
/// `sheetAnimationStyle: loomSheetAnimation` and its content in
/// `LoomSheetIn(child: …)`. Returns the new source and how many changed.
(String, int) animateBottomSheets(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final calls = <MethodInvocation>[];
  unit.accept(_SheetFinder(calls.add));
  final edits = <(int, int, String)>[];
  var n = 0;
  for (final call in calls) {
    final args = call.argumentList.arguments.whereType<NamedArgument>();
    if (args.any((a) => a.name.lexeme == 'sheetAnimationStyle')) continue;
    final builder = args.where((a) => a.name.lexeme == 'builder').firstOrNull?.argumentExpression;
    if (builder is! FunctionExpression) continue;
    final body = builder.body;
    final content = switch (body) {
      ExpressionFunctionBody() => body.expression,
      BlockFunctionBody(:final block) =>
        block.statements.whereType<ReturnStatement>().lastOrNull?.expression,
      _ => null,
    };
    if (content == null) continue;
    final at = call.argumentList.leftParenthesis.end;
    edits.add((at, at, 'sheetAnimationStyle: loomSheetAnimation, '));
    edits.add((content.offset, content.offset, 'LoomSheetIn(child: '));
    edits.add((content.end, content.end, ')'));
    n++;
  }
  edits.sort((a, b) => b.$1.compareTo(a.$1));
  var out = source;
  for (final (s, e, t) in edits) {
    out = out.replaceRange(s, e, t);
  }
  return (out, n);
}

class _SheetFinder extends RecursiveAstVisitor<void> {
  _SheetFinder(this.onFound);
  final void Function(MethodInvocation) onFound;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null && node.methodName.name == 'showModalBottomSheet') onFound(node);
    super.visitMethodInvocation(node);
  }
}
