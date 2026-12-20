import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutterloom/core/codec/dart_writer.dart';
import 'package:flutterloom/core/codec/expr_eval.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

Object? ev(String code, {ThemeData? theme, Map<String, Object?> vars = const {}}) =>
    evalExpr(parseExpression(code), EvalEnv(theme: theme, vars: vars));

void main() {
  group('writer', () {
    test('strings are escaped', () {
      expect(DartWriter.string("it's \$5\n"), r"'it\'s \$5\n'");
    });
    test('numbers drop .0', () {
      expect(DartWriter.number(16.0), '16');
      expect(DartWriter.number(0.5), '0.5');
      expect(DartWriter.number(double.infinity), 'double.infinity');
    });
    test('colors prefer Colors.*', () {
      expect(DartWriter.color(Colors.red), 'Colors.red');
      expect(DartWriter.color(const Color(0xFF22D3EE)), 'Color(0xFF22D3EE)');
    });
    test('edge insets pick the shortest form', () {
      expect(DartWriter.edgeInsets(const EdgeInsets.all(8)), 'EdgeInsets.all(8)');
      expect(
        DartWriter.edgeInsets(const EdgeInsets.symmetric(horizontal: 4)),
        'EdgeInsets.symmetric(horizontal: 4)',
      );
      expect(
        DartWriter.edgeInsets(const EdgeInsets.only(top: 2, left: 1)),
        'EdgeInsets.only(left: 1, top: 2)',
      );
      expect(DartWriter.edgeInsets(EdgeInsets.zero), 'EdgeInsets.zero');
    });
    test('border radius and alignment', () {
      expect(
        DartWriter.borderRadius(BorderRadius.circular(12)),
        'BorderRadius.all(Radius.circular(12))',
      );
      expect(DartWriter.alignment(Alignment.bottomRight), 'Alignment.bottomRight');
      expect(DartWriter.alignment(const Alignment(0.5, -1)), 'Alignment(0.5, -1)');
    });
  });

  group('evaluator', () {
    test('literals, arithmetic and refs', () {
      expect(ev("'a'"), 'a');
      expect(ev('16 * 2'), 32);
      expect(ev('-4'), -4);
      expect(ev('Colors.red'), Colors.red);
      expect(ev('Colors.teal.shade100'), Colors.teal.shade100);
      expect(ev('Colors.blue[200]'), Colors.blue[200]);
      expect(ev('Icons.home'), Icons.home);
      expect(ev('MainAxisAlignment.center'), MainAxisAlignment.center);
      expect(ev('FontWeight.w700'), FontWeight.w700);
      expect(ev('double.infinity'), double.infinity);
    });
    test('constructors', () {
      expect(ev('Color(0xFF112233)'), const Color(0xFF112233));
      expect(
        ev('EdgeInsets.symmetric(horizontal: 16, vertical: 8)'),
        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      );
      expect(ev('BorderRadius.circular(12)'), BorderRadius.circular(12));
      expect(
        ev('const BorderRadius.all(Radius.circular(4))'),
        const BorderRadius.all(Radius.circular(4)),
      );
      final style = ev('TextStyle(fontSize: 22, fontWeight: FontWeight.bold)') as TextStyle;
      expect(style.fontSize, 22);
      expect(style.fontWeight, FontWeight.bold);
      final deco = ev(
        'BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(8))',
      ) as BoxDecoration;
      expect(deco.color, Colors.red);
      expect(ev('Colors.red.withOpacity(0.5)'), Colors.red.withValues(alpha: 0.5));
    });
    test('theme access', () {
      final theme = ThemeData(colorSchemeSeed: Colors.teal);
      expect(ev('Theme.of(context).colorScheme.primary', theme: theme), theme.colorScheme.primary);
      final localized = ThemeData.localize(theme, theme.typography.englishLike);
      expect(
        ev('Theme.of(context).textTheme.titleLarge', theme: theme),
        localized.textTheme.titleLarge,
      );
      expect(
        (ev('Theme.of(context).textTheme.titleLarge', theme: theme) as TextStyle).fontSize,
        22,
      );
      expect(
        ev('theme.colorScheme.primaryContainer', theme: theme, vars: {'theme': theme}),
        theme.colorScheme.primaryContainer,
      );
    });
    test('variables and interpolation', () {
      expect(ev('title', vars: {'title': 'Oi'}), 'Oi');
      expect(ev('widget.title', vars: {'title': 'Oi'}), 'Oi');
      expect(ev(r"'Olá $name'", vars: {'name': 'Ana'}), 'Olá Ana');
      expect(ev('foo'), same(unknown));
    });
  });
  group('icons', () {
    test('Font Awesome and IconData(code) resolve', () {
      expect(ev('FontAwesomeIcons.house'), isA<FaIconData>());
      expect(ev('Icons.home'), Icons.home);
      expect(ev("IconData(0xe318, fontFamily: 'MaterialIcons')"), isA<IconData>());
    });
  });
}
