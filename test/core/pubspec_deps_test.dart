import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/pubspec_deps.dart';

const _pubspec = '''name: demo
environment:
  sdk: ^3.5.0

dependencies:
  flutter:
    sdk: flutter
  # icons
  font_awesome_flutter: ^10.7.0
  my_pkg:
    git:
      url: https://example.com/my_pkg.git
  local_pkg:
    path: ../local_pkg

dev_dependencies:
  flutter_test:
    sdk: flutter

flutter:
  uses-material-design: true
''';

void main() {
  test('reads every kind of entry', () {
    final deps = readDeps(_pubspec);
    expect(deps.map((d) => d.name), [
      'flutter',
      'font_awesome_flutter',
      'my_pkg',
      'local_pkg',
      'flutter_test',
    ]);
    final fa = deps[1];
    expect(fa.source, DepSource.hosted);
    expect(fa.version, '^10.7.0');
    expect(deps[2].source, DepSource.git);
    expect(deps[3].source, DepSource.path);
    expect(deps.last.section, DepSection.dev);
  });

  test('set, add and remove keep the rest of the file', () {
    var s = setDep(_pubspec, DepSection.dependencies, 'font_awesome_flutter', '^11.0.0');
    expect(s, contains('# icons'));
    expect(s, contains('font_awesome_flutter: ^11.0.0'));
    s = setDep(s, DepSection.dependencies, 'http', '^1.2.0');
    s = setDep(s, DepSection.overrides, 'intl', '0.19.0');
    expect(readDeps(s).where((d) => d.section == DepSection.overrides).single.name, 'intl');
    expect(s, contains('uses-material-design: true'));
    s = removeDep(s, DepSection.dependencies, 'http');
    s = removeDep(s, DepSection.overrides, 'intl');
    expect(s, isNot(contains('http: ')));
    expect(s, isNot(contains('dependency_overrides')));
  });

  test('CRLF files stay CRLF', () {
    final crlf = _pubspec.replaceAll('\n', '\r\n');
    final s = setDep(crlf, DepSection.dependencies, 'http', '^1.2.0');
    expect(s.replaceAll('\r\n', '').contains('\n'), isFalse);
  });

  test('validation', () {
    expect(isValidPackageName('url_launcher'), isTrue);
    expect(isValidPackageName('Url-Launcher'), isFalse);
    expect(isValidConstraint('^1.2.3'), isTrue);
    expect(isValidConstraint('>=1.0.0 <2.0.0'), isTrue);
    expect(isValidConstraint('any'), isTrue);
    expect(isValidConstraint('abc'), isFalse);
  });
}
