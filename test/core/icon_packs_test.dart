import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/theme/icon_packs.dart';
import 'package:path/path.dart' as p;

void main() {
  test('IconData constants with literal, const and subclass families', () {
    const lib = '''
class MyFlutterApp {
  MyFlutterApp._();
  static const _kFontFam = 'MyFlutterApp';
  static const String? _kFontPkg = null;
  static const IconData home = IconData(0xe800, fontFamily: _kFontFam, fontPackage: _kFontPkg);
  static const IconData star = IconData(0xe801, fontFamily: "Other");
  static const String notAnIcon = 'x';
}
class PhIconData extends IconData {
  const PhIconData(super.codePoint, this.style) : super(fontFamily: 'Phosphor\$style', fontPackage: 'ph');
  final String style;
}
class LuIconData extends IconData {
  const LuIconData(int codePoint) : super(codePoint, fontFamily: 'Lucide');
}
class PhosphorBold {
  static const IconData house = PhIconData(0xe2c2, 'Bold');
  static const IconData acorn = LuIconData(0xe001);
}
class NoIcons { static const x = 1; }
''';
    final classes = parseIconClasses({'a.dart': lib}, package: 'pkg');
    expect(classes.map((c) => c.name), ['MyFlutterApp', 'PhosphorBold']);
    final app = classes.first.icons;
    expect(app['home'], const PackGlyph(0xe800, fontFamily: 'MyFlutterApp', fontPackage: 'pkg'));
    expect(app['star']!.fontFamily, 'Other');
    final ph = classes.last.icons;
    expect(ph['house'], const PackGlyph(0xe2c2, fontFamily: 'PhosphorBold', fontPackage: 'ph'));
    expect(ph['acorn'], const PackGlyph(0xe001, fontFamily: 'Lucide', fontPackage: 'pkg'));
  });

  test('flutter_tabler_icons from the pub cache reads as a pack', () {
    final cache = p.join(
      Platform.environment['LOCALAPPDATA'] ?? '',
      'Pub',
      'Cache',
      'hosted',
      'pub.dev',
    );
    final dir = Directory(cache).existsSync()
        ? Directory(cache)
              .listSync()
              .whereType<Directory>()
              .where((d) => p.basename(d.path).startsWith('flutter_tabler_icons-'))
              .firstOrNull
        : null;
    if (dir == null) return; // no cache on this machine
    final pack = readPackageIconPack('flutter_tabler_icons', dir.path)!;
    expect(pack.import, 'package:flutter_tabler_icons/flutter_tabler_icons.dart');
    expect(pack.classes.single.name, 'TablerIcons');
    expect(pack.count, greaterThan(4000));
    expect(pack.fonts.single.family, 'packages/flutter_tabler_icons/tabler-icons');
    expect(File(pack.fonts.single.files.single).existsSync(), isTrue);
    expect(readPackageIconPack('font_awesome_flutter', dir.path), isNull);
  });

  test('FlutterIcon / Fontello and IcoMoon configs', () {
    final fontello = parseIconFontConfig(
      '{"name":"MyIcons","glyphs":[{"css":"home-outline","code":59392},'
      '{"css":"off","code":59393,"selected":false}]}',
    )!;
    expect(fontello.name, 'MyIcons');
    expect(fontello.glyphs, {'home-outline': 59392});
    final icomoon = parseIconFontConfig(
      '{"icons":[{"properties":{"name":"cart, shop","code":59648}}],'
      '"preferences":{"fontPref":{"metadata":{"fontFamily":"icomoon"}}}}',
    )!;
    expect(icomoon.name, 'icomoon');
    expect(icomoon.glyphs, {'cart': 59648});
    expect(parseIconFontConfig('[1]'), isNull);
    expect(parseIconFontConfig('nope'), isNull);
  });

  test('generated class reads back with the same glyphs', () {
    expect(iconConstName('arrow-left 2'), 'arrowLeft2');
    expect(iconConstName('3d'), 'i3d');
    expect(iconConstName('class'), 'classIcon');
    expect(iconConstName('HomeOutline'), 'homeOutline');
    expect(iconClassName('minha fonte'), 'MinhaFonteIcons');
    expect(iconClassName('AppIcons'), 'AppIcons');
    final src = iconFontClassSource('MyIcons', "Brand's", {
      'home': 0xe800,
      'Home': 0xe801,
      'class': 0xe802,
    });
    final c = parseIconClasses({'f.dart': src}).single;
    expect(c.name, 'MyIcons');
    expect(c.icons.keys, unorderedEquals(['home', 'home2', 'classIcon']));
    expect(c.icons['home'], const PackGlyph(0xe801, fontFamily: "Brand's"));
  });

  test('canvas registry and labels', () {
    registerIconPacks([
      IconPack(
        kind: IconPackKind.font,
        id: 'MyIcons',
        import: 'package:app/theme/icons/my_icons.dart',
        classes: [
          IconClass('MyIcons', {'home': const PackGlyph(0xe800, fontFamily: 'MyIcons')}),
        ],
      ),
    ]);
    expect(projectIconClasses['MyIcons']!['home']!.codePoint, 0xe800);
    expect(projectIconName(const PackGlyph(0xe800, fontFamily: 'MyIcons')), 'MyIcons.home');
    registerIconPacks(const []);
    expect(projectIconClasses, isEmpty);
  });

  test('flutteryx-check: icon font family missing from pubspec', () {
    const noFonts = 'name: app';
    final cls = iconFontClassSource('BrandIcons', 'BrandIcons', {'logo': 0xe800});
    const pubspec = """
name: app
flutter:
  fonts:
    - family: BrandIcons
      fonts:
        - asset: assets/fonts/brandicons/brand.ttf
""";
    expect(checkIconFonts({'lib/theme/icons/brand_icons.dart': cls}, pubspec), isEmpty);
    final missing = checkIconFonts({'lib/theme/icons/brand_icons.dart': cls}, noFonts);
    expect(missing.single.message, contains('BrandIcons'));
    // Only icon class files are looked at.
    expect(checkIconFonts({'lib/pages/home_page.dart': cls}, noFonts), isEmpty);
    // FlutterFlow's own class (`_kFontFam`), with a package constant left out.
    const ff = """
class FFIcons {
  static const String _kFontFam = 'MyFlutterApp';
  static const String? _kFontPkg = null;
  static const IconData khome = IconData(0xe800, fontFamily: _kFontFam, fontPackage: _kFontPkg);
}
""";
    final r = checkIconFonts({'lib/flutter_flow/custom_icons.dart': ff}, noFonts);
    expect(r.single.message, contains('MyFlutterApp'));
  });

  test('imports of packs a file no longer uses', () {
    const lucide = IconPack(
      kind: IconPackKind.package,
      id: 'lucide_icons_flutter',
      import: 'package:lucide_icons_flutter/lucide_icons.dart',
      classes: [IconClass('LucideIcons', {})],
    );
    const unicons = IconPack(
      kind: IconPackKind.package,
      id: 'unicons',
      import: 'package:unicons/unicons.dart',
      classes: [IconClass('UniconsLine', {})],
    );
    const head =
        "import 'package:flutter/material.dart';\n"
        "import 'package:lucide_icons_flutter/lucide_icons.dart';\n"
        "import 'package:unicons/unicons.dart';\n";
    const used = '${head}final a = Icon(LucideIcons.house);\n';
    const gone = '${head}final a = Icon(Icons.home);\n';
    // Every unused pack import goes.
    expect(
      dropUnusedIconImports(gone, [lucide, unicons]),
      "import 'package:flutter/material.dart';\nfinal a = Icon(Icons.home);\n",
    );
    // After an edit: only the one the edit stopped using.
    final edited = dropUnusedIconImports(gone, [lucide, unicons], before: used);
    expect(edited, isNot(contains('lucide_icons.dart')));
    expect(edited, contains('unicons.dart'));
    expect(dropUnusedIconImports(used, [lucide, unicons], before: used), used);
  });
}
