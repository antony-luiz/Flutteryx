import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/app_animations.dart';

void main() {
  const nav = '''
class TransitionInfo {
  const TransitionInfo({required this.hasTransition});
  final bool hasTransition;

  static TransitionInfo appDefault() => TransitionInfo(hasTransition: false);
}
''';

  test('FlutterFlow: TransitionInfo.appDefault() read and written', () {
    expect(AppAnimations.hasFfDefault(nav), isTrue);
    expect(AppAnimations.read(ffNav: nav).page, 'platform');

    final fade = const AppAnimations(page: 'slideUp', pageMs: 450).writeFfNav(nav);
    expect(
      fade,
      contains(
        'TransitionInfo(hasTransition: true, transitionType: PageTransitionType.bottomToTop, '
        'duration: Duration(milliseconds: 450));',
      ),
    );
    final a = AppAnimations.read(ffNav: fade);
    expect((a.page, a.pageMs), ('slideUp', 450));

    final none = const AppAnimations(page: 'none').writeFfNav(fade);
    expect(AppAnimations.read(ffNav: none).page, 'none');
    expect(const AppAnimations().writeFfNav(none), nav);
  });

  test('helper round-trips its settings', () {
    const a = AppAnimations(page: 'scale', pageMs: 350, sheet: 'scale', sheetMs: 180);
    final b = AppAnimations.read(helper: a.helperSource());
    expect((b.page, b.pageMs, b.sheet, b.sheetMs), ('scale', 350, 'scale', 180));
  });

  test('hookPageTransitions: ThemeData, other themes and no theme', () {
    const main = '''
import 'package:flutter/material.dart';

Widget app() => MaterialApp(
  theme: ThemeData(useMaterial3: true),
  darkTheme: AppTheme.dark,
  home: const Text('x'),
);
''';
    final out = hookPageTransitions(main)!;
    expect(
      out,
      contains('ThemeData(pageTransitionsTheme: loomPageTransitions, useMaterial3: true)'),
    );
    expect(out, contains('(AppTheme.dark).copyWith(pageTransitionsTheme: loomPageTransitions)'));
    expect(out, contains("import 'flutteryx_animations.dart';"));
    expect(hookPageTransitions(out), out);

    final bare = hookPageTransitions("Widget app() => MaterialApp(home: const Text('x'));")!;
    expect(
      bare,
      contains('MaterialApp(theme: ThemeData(pageTransitionsTheme: loomPageTransitions), '),
    );
    expect(hookPageTransitions('void main() {}'), isNull);
  });

  test('animateBottomSheets wraps the content once', () {
    const src = '''
void f(context) {
  showModalBottomSheet(context: context, builder: (context) {
    return const Text('a');
  });
}
''';
    final (out, n) = animateBottomSheets(src);
    expect(n, 1);
    expect(out, contains('showModalBottomSheet(sheetAnimationStyle: loomSheetAnimation, '));
    expect(out, contains("return LoomSheetIn(child: const Text('a'));"));
    expect(animateBottomSheets(out).$2, 0);
  });
}
