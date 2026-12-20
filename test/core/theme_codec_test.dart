import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/theme/theme_codec.dart';

const _ff = '''
import 'package:flutter/material.dart';

abstract class FlutterFlowTheme {
  late Color primary;
  late Color alternate;
  late Color borda;
}

class LightModeTheme extends FlutterFlowTheme {
  late Color primary = const Color(0xFF121212);
  late Color alternate = const Color(0xFFC8D7E4);
  late Color borda = const Color(0xFF2C2C2C);
}

class DarkModeTheme extends FlutterFlowTheme {
  late Color primary = const Color(0xFF000000);
  late Color alternate = const Color(0xFF111111);
  late Color borda = const Color(0xFF222222);
}
''';

void main() {
  test('FlutterFlow theme: read, set, add, remove', () {
    final t = FlutterFlowThemeFile.parse(_ff)!;
    expect(t.modes.keys, ['Tema claro', 'Tema escuro']);
    expect(t.modes['Tema claro']!.map((c) => c.name), ['primary', 'alternate', 'borda']);
    expect(t.modes['Tema claro']![1].value, 0xFFC8D7E4);

    final out = t.setColor('Tema claro', 'alternate', 0xFF22D3EE);
    expect(out, contains('late Color alternate = const Color(0xFF22D3EE);'));
    expect(out, contains('late Color alternate = const Color(0xFF111111);'));

    final added = FlutterFlowThemeFile.parse(out)!.addColor('destaque', 0xFFF472B6);
    expect(added, contains('late Color destaque;'));
    expect('late Color destaque = const Color(0xFFF472B6);'.allMatches(added), hasLength(2));
    expect(parseDartFile('t.dart', added).hasErrors, isFalse);
    expect(() => FlutterFlowThemeFile.parse(added)!.addColor('primary', 0), throwsArgumentError);

    final removed = FlutterFlowThemeFile.parse(added)!.removeColor('destaque');
    expect(removed, isNot(contains('destaque')));
    expect(parseDartFile('t.dart', removed).hasErrors, isFalse);
  });

  test('AppColors file: add, set, remove', () {
    final f = AppColorsFile.parse(AppColorsFile.template)!;
    expect(f.colors, isEmpty);
    final a = f.addColor('marca', 0xFF22D3EE);
    final g = AppColorsFile.parse(a)!;
    expect(g.colors.single.value, 0xFF22D3EE);
    final b = g.setColor('marca', 0xFF000000);
    expect(b, contains('static const Color marca = Color(0xFF000000);'));
    expect(AppColorsFile.parse(b)!.removeColor('marca'), AppColorsFile.template);
  });

  test('seed color span inside a theme expression', () {
    const theme = 'ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple))';
    final s = seedColorSpan(theme, 100)!;
    expect(theme.substring(s.offset - 100, s.end - 100), 'Colors.deepPurple');
    const t2 = 'ThemeData(colorSchemeSeed: Color(0xFF112233), useMaterial3: true)';
    final s2 = seedColorSpan(t2, 0)!;
    expect(t2.substring(s2.offset, s2.end), 'Color(0xFF112233)');
  });
}
