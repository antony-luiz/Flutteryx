import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/theme/app_theme_migration.dart';
import 'package:flutterloom/core/theme/theme_codec.dart';

const _colors = '''
import 'package:flutter/material.dart';

class AppColors {
  AppColors._();
  static const Color primary = Color(0xFF4F46E5);
  static const Color background = Color(0xFFF5F6FA);
  static const Color star = Color(0xFFFBBF24);
}
''';

const _page = '''
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class Card1 extends StatelessWidget {
  const Card1({super.key, this.color = AppColors.star});
  final Color color;
  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(8),
      child: Text('a', style: TextStyle(color: AppColors.primary)),
    );
  }
}
''';

const _main = '''
import 'package:flutter/material.dart';
import 'theme/app_colors.dart';

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData(colorSchemeSeed: AppColors.primary, scaffoldBackgroundColor: AppColors.background),
  );
}
''';

void main() {
  test('AppColors uses move to the theme, const dropped where needed', () {
    final m = migrateAppColors(
      sources: {'/p/lib/pages/card1.dart': _page, '/p/lib/main.dart': _main},
      appColorsSource: _colors,
      themePath: '/p/lib/theme/app_theme.dart',
    );
    expect(m.converted, 3);
    expect(m.kept, 1); // the parameter default value stays
    final theme = FlutterFlowThemeFile.parse(m.files['/p/lib/theme/app_theme.dart']!)!;
    final light = {for (final c in theme.modes['Tema claro']!) c.name: c.value};
    expect(light['primary'], 0xFF4F46E5);
    expect(light['primaryBackground'], 0xFFF5F6FA);
    expect(light['star'], 0xFFFBBF24);
    final page = m.files['/p/lib/pages/card1.dart']!;
    expect(page, contains('return Padding('));
    expect(page, contains('TextStyle(color: AppTheme.of(context).primary)'));
    expect(page, contains("import '../theme/app_theme.dart';"));
    expect(page, contains("import '../theme/app_colors.dart';")); // still used
    final main = m.files['/p/lib/main.dart']!;
    expect(main, contains('colorSchemeSeed: LightModeTheme().primary'));
    expect(main, contains('scaffoldBackgroundColor: LightModeTheme().primaryBackground'));
    expect(main, isNot(contains('app_colors.dart')));
    for (final f in m.files.values) {
      expect(parseString(content: f, throwIfDiagnostics: false).errors, isEmpty, reason: f);
    }
  });
}
