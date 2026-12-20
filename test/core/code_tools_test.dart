import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/analyzer_pt.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/core/code/text_checks.dart';
import 'package:flutterloom/core/code/text_completion.dart';
import 'package:flutterloom/core/code/multi_cursor.dart';
import 'package:flutterloom/core/code/project_search.dart';
import 'package:flutterloom/core/debug/vm_debugger.dart';
import 'package:flutterloom/core/flutter_cli/flutter_process.dart';
import 'package:flutterloom/core/lsp/dart_lsp.dart';
import 'package:flutterloom/core/terminal/conpty.dart';
import 'package:flutterloom/features/code/code_editor.dart' show LspDocMap, codeLanguageOf;
import 'package:flutterloom/features/debug/debug_controller.dart' show devToolsPageUrl;
import 'package:path/path.dart' as p;

/// The code editor's helpers: several cursors, project search, positions
/// for the analysis server, the debugger's addresses and the terminal's
/// command line.
void main() {
  group('several cursors', () {
    test('diff finds the one change', () {
      expect(diffText('abc', 'abc'), isNull);
      final d = diffText('foo bar', 'foX bar')!;
      expect((d.start, d.removed, d.inserted), (2, 1, 'X'));
    });

    test('typing repeats at each cursor', () {
      const t = 'a\nb\nc';
      // Cursors after "a", "b" and "c"; "!" typed at the primary (after a).
      final r = replicateEdit(t, (1, 1), diffText(t, 'a!\nb\nc')!, [(3, 3), (5, 5)])!;
      expect(r.text, 'a!\nb!\nc!');
      expect(r.primary, 2);
      expect(r.extras, [(5, 5), (8, 8)]);
    });

    test('backspace and replacing selections', () {
      const t = 'foo bar foo';
      final back = replicateEdit(t, (3, 3), diffText(t, 'fo bar foo')!, [(11, 11)])!;
      expect(back.text, 'fo bar fo');
      final sel = replicateEdit(t, (8, 11), diffText(t, 'foo bar X')!, [(0, 3)])!;
      expect(sel.text, 'X bar X');
    });

    test('a change elsewhere is not repeated', () {
      const t = 'abc\ndef';
      expect(replicateEdit(t, (7, 7), diffText(t, 'Xabc\ndef')!, [(3, 3)]), isNull);
    });

    test('next occurrence and word', () {
      const t = 'x foo y foo z foo';
      expect(nextOccurrence(t, 'foo', 5, [(2, 5)]), (8, 11));
      expect(nextOccurrence(t, 'foo', 17, [(14, 17)]), (2, 5));
      expect(nextOccurrence(t, 'foo', 0, [(2, 5), (8, 11), (14, 17)]), isNull);
      expect(wordAt('a fooBar_1 b', 5), (2, 10));
    });
  });

  group('project search', () {
    final files = {'a.dart': 'final count = 1;\nprint(count);\n', 'b.yaml': 'name: Count\n'};

    test('finds with options', () {
      expect(searchFiles(files, const SearchQuery('count')).length, 3);
      expect(searchFiles(files, const SearchQuery('count', caseSensitive: true)).length, 2);
      final hit = searchFiles(files, const SearchQuery('print')).single;
      expect((hit.path, hit.line, hit.column, hit.lineText), ('a.dart', 2, 1, 'print(count);'));
      expect(searchFiles(files, const SearchQuery('co', wholeWord: true)), isEmpty);
      expect(searchFiles(files, const SearchQuery(r'c\w+t', regex: true)).length, 3);
      expect(searchFiles(files, const SearchQuery('(', regex: true)), isEmpty);
    });

    test('replaces, with groups for expressions', () {
      expect(replaceAllIn('a.b a.c', const SearchQuery('a.'), 'x.'), 'x.b x.c');
      expect(
        replaceAllIn('foo(1) foo(2)', const SearchQuery(r'foo\((\d)\)', regex: true), r'bar($1)'),
        'bar(1) bar(2)',
      );
    });

    test('reads the project with unsaved buffers, skipping build', () {
      final root = Directory.systemTemp.createTempSync('loom_search_').path;
      File(p.join(root, 'lib', 'main.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('disk');
      File(p.join(root, 'build', 'x.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('built');
      File(p.join(root, 'logo.png')).writeAsBytesSync([1, 2, 3]);
      final out = projectTextFiles(root, {p.join(root, 'lib', 'main.dart'): 'buffer'});
      expect(out.values, ['buffer']);
    });
  });

  group('analysis server positions', () {
    test('offsets and edits', () {
      const t = 'ab\ncde\nf';
      expect(offsetOf(t, const LspPos(1, 2)), 5);
      expect(offsetOf(t, const LspPos(1, 99)), 6);
      expect(posOf(t, 5), const LspPos(1, 2));
      final out = applyTextEdits(t, const [
        LspTextEdit(LspRange(LspPos(0, 0), LspPos(0, 0)), 'X'),
        LspTextEdit(LspRange(LspPos(1, 0), LspPos(1, 3)), 'Y'),
      ]);
      expect(out, 'Xab\nY\nf');
    });

    test('workspace edits by file', () {
      final uri = uriOfPath(p.join(Directory.systemTemp.path, 'x.dart'));
      final e = parseWorkspaceEdit({
        'documentChanges': [
          {
            'textDocument': {'uri': uri, 'version': 1},
            'edits': [
              {
                'range': {
                  'start': {'line': 0, 'character': 0},
                  'end': {'line': 0, 'character': 1},
                },
                'newText': 'z',
              },
            ],
          },
        ],
      });
      expect(p.equals(e.keys.single, p.join(Directory.systemTemp.path, 'x.dart')), isTrue);
      expect(e.values.single.single.newText, 'z');
    });

    test('a widget snippet maps to its file', () {
      const prefix = 'class A {\n  Widget b() => ';
      const m = LspDocMap(path: 'a.dart', prefix: prefix, suffix: ';\n}\n', indent: '  ');
      const snippet = 'Text(\n  "x",\n)';
      expect(m.full(snippet), '$prefix${'Text(\n    "x",\n  )'};\n}\n');
      expect(m.toDoc(const LspPos(0, 2)), const LspPos(1, 18));
      expect(m.toDoc(const LspPos(1, 2)), const LspPos(2, 4));
      expect(m.fromDoc(const LspPos(2, 4), snippet), const LspPos(1, 2));
      expect(m.fromDoc(const LspPos(0, 0), snippet), isNull);
    });

    test('languages by file', () {
      expect(codeLanguageOf('a.dart').$1, 'dart');
      expect(codeLanguageOf('pubspec.yaml').$3, '#');
      expect(codeLanguageOf('AndroidManifest.xml').$1, 'xml');
      expect(codeLanguageOf('notes.txt').$1, 'plaintext');
    });
  });

  group('debugger and terminal', () {
    test('VM Service and DevTools addresses', () {
      expect(wsUriOf('http://127.0.0.1:5000/abc=/'), 'ws://127.0.0.1:5000/abc=/ws');
      expect(wsUriOf('http://127.0.0.1:5000/abc=/ws'), 'ws://127.0.0.1:5000/abc=/ws');
      expect(
        vmServiceUrlOf(
          'A Dart VM Service on Windows is available at: http://127.0.0.1:61234/Xy-z=/',
        ),
        'http://127.0.0.1:61234/Xy-z=/',
      );
      expect(vmServiceUrlOf('Syncing files to device Windows...'), isNull);
      const dt =
          'The Flutter DevTools debugger and profiler on Windows is available at: '
          'http://127.0.0.1:9101?uri=http://127.0.0.1:61234/Xy-z=/';
      expect(devToolsUrlOf(dt), 'http://127.0.0.1:9101?uri=http://127.0.0.1:61234/Xy-z=/');
      expect(
        devToolsPageUrl('http://127.0.0.1:9101?uri=http://a/', 'inspector'),
        'http://127.0.0.1:9101/inspector?uri=http://a/',
      );
    });

    test('command line quoting', () {
      expect(quoteWindowsArg('-NoLogo'), '-NoLogo');
      expect(quoteWindowsArg(r'C:\a b\c'), r'"C:\a b\c"');
      expect(quoteWindowsArg('say "hi"'), r'"say \"hi\""');
      expect(quoteWindowsArg(r'C:\dir\'), r'C:\dir\');
      expect(quoteWindowsArg(r'C:\my dir\'), r'"C:\my dir\\"');
    });
  });

  group('analyzer messages in Portuguese', () {
    tearDown(() => appLanguage = AppLanguage.pt);

    test('known messages and fixes are translated, the rest stays', () {
      appLanguage = AppLanguage.pt;
      expect(
        trAnalyzer(
          "Variables must be declared using the keywords 'const', 'final', 'var' or a type name.",
        ),
        "Variáveis precisam ser declaradas com 'const', 'final', 'var' ou o nome de um tipo.",
      );
      expect(trAnalyzer("Undefined name 'contador'."), "Nome 'contador' não definido.");
      expect(
        trAnalyzer("The method 'foo' isn't defined for the type 'Bar'."),
        "O método 'foo' não existe no tipo 'Bar'.",
      );
      expect(trAnalyzer("Expected to find ';'."), "Era esperado ';'.");
      expect(trAnalyzer("Import library 'package:x/y.dart'"), "Importar 'package:x/y.dart'");
      expect(
        trAnalyzer("Add 'const' modifier everywhere in file"),
        "Adicionar 'const' em todo o arquivo",
      );
      expect(trAnalyzer('Some rare message.'), 'Some rare message.');
    });

    test('English app keeps English', () {
      appLanguage = AppLanguage.en;
      expect(trAnalyzer("Undefined name 'x'."), "Undefined name 'x'.");
    });
  });

  group('checks while typing (not Dart)', () {
    setUp(() => appLanguage = AppLanguage.pt);

    test('YAML and JSON syntax', () {
      final y = checkFileText('a.yaml', 'a: 1\n  b: 2\n');
      expect(y, isNotEmpty);
      expect(y.first.message, startsWith('YAML inválido'));
      expect(checkFileText('a.yaml', 'a: 1\nb: [1, 2]\n'), isEmpty);
      final j = checkFileText('a.json', '{"a": 1,, "b": 2}');
      expect(j.single.line, 0);
      expect(j.single.column, 8);
      expect(checkFileText('a.json', '{"a": [1, 2]}'), isEmpty);
    });

    test('pubspec: versions, names and assets', () {
      final root = Directory.systemTemp.createTempSync('loom_pubspec_').path;
      Directory(p.join(root, 'assets', 'images')).createSync(recursive: true);
      const text =
          'name: meu_app\n'
          'dependencies:\n'
          '  http: ^1.2.0\n'
          '  Bad-Name: any\n'
          '  intl: "1.2.x.y"\n'
          'flutter:\n'
          '  assets:\n'
          '    - assets/images/\n'
          '    - assets/missing.png\n';
      final issues = checkFileText(p.join(root, 'pubspec.yaml'), text, root: root);
      final lines = {for (final i in issues) i.line};
      expect(lines, {3, 4, 8});
      expect(issues.firstWhere((i) => i.line == 8).error, isFalse);
    });

    test('XML / HTML tags and brackets', () {
      final x = checkFileText('AndroidManifest.xml', '<manifest>\n  <application>\n</manifest>\n');
      expect(x.single.message, contains('<application>'));
      expect(checkFileText('a.xml', '<a b="1"><c/></a>'), isEmpty);
      expect(checkFileText('a.xml', '<a b="1></a>'), isNotEmpty);
      const html =
          '<!DOCTYPE html>\n<html><head><meta charset="UTF-8"><link rel="x">'
          '<script>if (a < b) {}</script></head><body><p>x</body></html>';
      expect(checkFileText('index.html', html), isEmpty);
      final g = checkFileText('build.gradle', 'android {\n  defaultConfig {\n}\n');
      expect(g.single.line, 0);
      expect(checkFileText('build.gradle', 'a { b("}") // }\n}'), isEmpty);
    });
  });

  group('checks of the other configuration files', () {
    setUp(() => appLanguage = AppLanguage.pt);

    test('gradle.properties: key=value and repeated keys', () {
      const ok = 'org.gradle.jvmargs=-Xmx8G\r\n# comment\r\nandroid.useAndroidX=true\r\n';
      expect(checkFileText('gradle.properties', ok), isEmpty);
      final bad = checkFileText('gradle.properties', 'a=1\nsem igual\na=2\n');
      expect([for (final i in bad) (i.line, i.error)], [(1, true), (2, false)]);
      expect(checkFileText('local.properties', 'a=x \\\n  continua\n'), isEmpty);
    });

    test('xcconfig, Podfile, CMake, ProGuard and .rc', () {
      expect(checkFileText('Debug.xcconfig', '#include "Generated.xcconfig"\nA = 1\n'), isEmpty);
      expect(checkFileText('Debug.xcconfig', 'nada aqui\n'), isNotEmpty);
      // A "don't" in a # comment is not an open quote.
      expect(checkFileText('Podfile', "# don't touch\ntarget 'Runner' do\nend\n"), isEmpty);
      expect(checkFileText('CMakeLists.txt', 'project(app LANGUAGES CXX\n'), isNotEmpty);
      expect(checkFileText('CMakeLists.txt', '# a (\nproject(app)\n'), isEmpty);
      expect(checkFileText('proguard-rules.pro', '-keep class a.** { *; }\n'), isEmpty);
      expect(checkFileText('Runner.rc', 'BEGIN { "a" \n'), isNotEmpty);
    });
  });

  group('suggestions (not Dart)', () {
    test('pubspec keys by place and words of the file', () {
      const text = 'name: app\nflutter:\n  us\ndependencies:\n  flutter:\n    sd\n';
      List<String> at(int line, String input) => [
        for (final s in textSuggestions('pubspec.yaml', text, line, input)) s.label,
      ];
      expect(at(2, 'us'), contains('uses-material-design'));
      expect(at(5, 'sd'), contains('sdk'));
      expect(at(0, 'dep'), contains('dependencies'));
      expect(
        [for (final s in textSuggestions('AndroidManifest.xml', '', 0, 'android:exp')) s.label],
        ['android:exported'],
      );
      expect([
        for (final s in textSuggestions('notes.txt', 'alpha beta alphabet', 0, 'alp')) s.label,
      ], containsAll(['alpha', 'alphabet']));
      expect(isCompletionChar('AndroidManifest.xml', ':'.codeUnitAt(0)), isTrue);
      expect(isCompletionChar('a.txt', ':'.codeUnitAt(0)), isFalse);
    });
  });
}
