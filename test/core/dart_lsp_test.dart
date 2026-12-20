@Tags(['cli'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/flutter_cli/flutter_sdk.dart';
import 'package:flutterloom/core/lsp/dart_lsp.dart';
import 'package:path/path.dart' as p;

import 'fixture_utils.dart';

/// The real `dart language-server` on a copy of a fixture: errors while
/// typing, completion, hover, definition, references and organize imports.
void main() {
  late DartLsp lsp;
  late String root;
  late String file;

  setUpAll(() async {
    final sdk = await locateFlutterSdk();
    expect(sdk, isNotNull, reason: 'needs a Flutter SDK');
    root = copyFixture('counter_app').path;
    final pub = await Process.run(
      p.join(sdk!.root, 'bin', 'flutter.bat'),
      ['pub', 'get', '--offline'],
      workingDirectory: root,
      runInShell: true,
    );
    expect(pub.exitCode, 0, reason: '${pub.stdout}${pub.stderr}');
    file = p.join(root, 'lib', 'main.dart');
    lsp = (await DartLsp.start(sdk.dartSdk, root))!;
  });

  tearDownAll(() => lsp.dispose());

  Future<List<LspDiagnostic>> waitDiagnostics(bool Function(List<LspDiagnostic>) ok) async {
    for (var i = 0; i < 120; i++) {
      final d = lsp.diagnosticsOf(file);
      if (ok(d)) return d;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return lsp.diagnosticsOf(file);
  }

  test('errors while typing, then fixed', () async {
    final src = File(file).readAsStringSync();
    lsp.open(file, '$src\nvoid broken() { int x = "a"; }\n');
    final bad = await waitDiagnostics((d) => d.any((x) => x.isError));
    expect(bad.where((x) => x.isError), isNotEmpty);
    lsp.change(file, src);
    final good = await waitDiagnostics((d) => !d.any((x) => x.isError));
    expect(good.where((x) => x.isError), isEmpty);
  });

  test('completion, hover, definition and references', () async {
    final src = File(file).readAsStringSync();
    lsp.change(file, src);
    final at = src.indexOf('runApp(');
    expect(at, greaterThan(0));
    final pos = posOf(src, at + 3);
    final items = await lsp.completion(file, pos);
    expect(items.map((i) => i.label), contains(startsWith('runApp')));
    expect(await lsp.hover(file, pos), contains('runApp'));
    final def = await lsp.definition(file, pos);
    expect(def, isNotEmpty);
    expect(def.first.path, endsWith('binding.dart'));
    final cls = RegExp(r'class (\w+)').firstMatch(src)!;
    final refs = await lsp.references(file, posOf(src, cls.start + 7));
    expect(refs, isNotEmpty);
  });

  test('organize imports through a workspace edit', () async {
    final src = File(file).readAsStringSync();
    final messy = "import 'dart:math';\n$src";
    lsp.change(file, messy);
    await waitDiagnostics((d) => d.any((x) => x.code == 'unused_import'));
    final edits = <LspWorkspaceEdit>[];
    lsp.onApplyEdit = (e) async {
      edits.add(e);
      return true;
    };
    final actions = await lsp.codeActions(
      file,
      const LspRange(LspPos(0, 0), LspPos(0, 0)),
      only: ['source.organizeImports'],
    );
    expect(actions, isNotEmpty);
    await lsp.run(actions.first);
    for (var i = 0; i < 40 && edits.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(edits, isNotEmpty);
    final out = applyTextEdits(messy, edits.first.values.first);
    expect(out, isNot(contains("import 'dart:math';")));
  });
}
