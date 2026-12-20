import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/database/local_db.dart';
import 'package:flutterloom/core/edits/action_outputs.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/extra_actions.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Banco de dados › Local (offline): the generated LocalDb (Hive or SQLite),
/// main() opening it, the "Banco local" action block, and removal leaving
/// the project clean.
void main() {
  const schema = LocalDbSchema(LocalDbEngine.hive, [
    LocalDbTable('tarefas', [
      LocalDbField('titulo', 'String'),
      LocalDbField('feita', 'bool'),
      LocalDbField('prazo', 'DateTime'),
    ]),
    LocalDbTable('notas', [LocalDbField('valor', 'double')]),
  ]);

  test('the schema is kept in the file and read back', () {
    for (final engine in LocalDbEngine.values) {
      final src = localDbSource(schema.copyWith(engine: engine, desktop: true));
      final back = LocalDbSchema.parse(src)!;
      expect(back.engine, engine);
      expect(back.tables.map((t) => t.name), ['tarefas', 'notas']);
      expect(back.tables.first.fields.map((f) => '${f.name}:${f.type}'), [
        'titulo:String',
        'feita:bool',
        'prazo:DateTime',
      ]);
      expect(src, contains('class LocalDb'));
      for (final call in ['insert(', 'list(', 'get(', 'update(', 'delete(', 'clear(']) {
        expect(src, contains('static Future'), reason: call);
        expect(src, contains(call), reason: call);
      }
    }
    expect(localDbSource(schema), contains('hive_ce_flutter'));
    final sql = localDbSource(schema.copyWith(engine: LocalDbEngine.sqlite, desktop: true));
    expect(sql, contains('sqfliteFfiInit()'));
    expect(sql, contains("'feita': 'INTEGER'"));
    expect(LocalDbEngine.sqlite.packages(desktop: true), contains('sqflite_common_ffi'));
    expect(localDbName('Itens do Pedido'), 'itens_do_pedido');
    expect(localDbName('ação'), 'acao');
    expect(localDbName('id'), 'id_');
    expect(localDbName('2024'), 't_2024');
  });

  test('the verifier sees a local database main() does not open', () {
    final db = localDbSource(schema);
    const plain = '''
import 'package:flutter/material.dart';
void main() {
  runApp(const MaterialApp());
}
''';
    final bad = checkSources({'lib/main.dart': plain, 'lib/local_db/local_db.dart': db});
    expect(bad.issues.any((i) => i.message.contains('LocalDb.init()')), isTrue);
    final good = checkSources({
      'lib/main.dart': wireLocalDbInMain(plain)!,
      'lib/local_db/local_db.dart': db,
    });
    expect(good.issues.any((i) => i.message.contains('LocalDb.init()')), isFalse);
  });

  test('main() opens the database before runApp', () {
    final out = wireLocalDbInMain("void main() {\n  runApp(const App());\n}\n")!;
    expect(out, contains('Future<void> main() async {'));
    expect(out, contains('WidgetsFlutterBinding.ensureInitialized();\n  await LocalDb.init();'));
    expect(wireLocalDbInMain(out), out);
    expect(unwireLocalDbInMain(out), isNot(contains('LocalDb')));
  });

  test('the "Banco local" block is written and read back', () {
    final steps = [
      const ActionStep(
        StepKind.localDb,
        title: 'insert',
        field: 'tarefas',
        options: {'titulo': "'Pão'", 'feita': 'false'},
        value: 'novoId',
      ),
      const ActionStep(StepKind.localDb, title: 'list', field: 'tarefas', value: 'linhas'),
      const ActionStep(StepKind.localDb, title: 'get', field: 'tarefas', extra: 'id', value: 'l'),
      const ActionStep(
        StepKind.localDb,
        title: 'update',
        field: 'tarefas',
        extra: 'widget.id',
        options: {'feita': 'true'},
      ),
      const ActionStep(StepKind.localDb, title: 'delete', field: 'tarefas', extra: '3'),
      const ActionStep(StepKind.localDb, title: 'clear', field: 'notas'),
    ];
    expect(
      steps.first.toDart(),
      "novoId = await LocalDb.insert('tarefas', {'titulo': 'Pão', 'feita': false});",
    );
    expect(steps[3].toDart(), "await LocalDb.update('tarefas', widget.id, {'feita': true});");
    for (final s in steps) {
      final back = recogniseExtra(s.toDart())!;
      expect(back.kind, StepKind.localDb);
      expect(back.toDart(), s.toDart(), reason: s.title);
    }
    expect(outputType(steps[0]), 'int?');
    expect(outputType(steps[1]), 'List<Map<String, dynamic>>?');
    expect(outputType(steps[2]), 'Map<String, dynamic>?');
    expect(outputKinds, contains(StepKind.localDb));
    // Not filled in yet: no code.
    expect(const ActionStep(StepKind.localDb, title: 'delete', field: 't').toDart(), '');
  });

  test('created, used in a flow and removed with the project clean', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('ldb').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(await ctrl.applyLocalDb(schema), isTrue);
    expect(ctrl.localDbSchema!.tables.map((t) => t.name), ['tarefas', 'notas']);
    final mainSrc = File(p.join(project.path, 'lib', 'main.dart')).readAsStringSync();
    expect(mainSrc, contains('await LocalDb.init();'));
    expect(mainSrc, contains("import 'local_db/local_db.dart';"));
    expect(File(p.join(project.path, localDbFile)).existsSync(), isTrue);

    await ctrl.removeLocalDb();
    expect(ctrl.localDbSchema, isNull);
    expect(File(p.join(project.path, localDbFile)).existsSync(), isFalse);
    final after = File(p.join(project.path, 'lib', 'main.dart')).readAsStringSync();
    expect(after, isNot(contains('LocalDb')));
    expect(after, isNot(contains('local_db.dart')));
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-pub', 'lib'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}${r.stderr}');
    await ctrl.closeProject();
    c.dispose();
  }, timeout: const Timeout(Duration(minutes: 3)));

  test(
    'the generated database compiles with its packages (internet)',
    () async {
      for (final engine in LocalDbEngine.values) {
        final project = copyFixture('nav_app');
        final s = schema.copyWith(engine: engine, desktop: engine == LocalDbEngine.sqlite);
        final add = await Process.run(
          'flutter',
          ['pub', 'add', ...engine.packages(desktop: s.desktop)],
          workingDirectory: project.path,
          runInShell: true,
        );
        expect(add.exitCode, 0, reason: '${add.stdout}${add.stderr}');
        File(p.join(project.path, localDbFile))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(localDbSource(s));
        final main = File(p.join(project.path, 'lib', 'main.dart'));
        main.writeAsStringSync(
          "import 'local_db/local_db.dart';\n${wireLocalDbInMain(main.readAsStringSync())!}",
        );
        final r = await Process.run(
          'flutter',
          ['analyze', 'lib'],
          workingDirectory: project.path,
          runInShell: true,
        );
        expect('${r.stdout}', contains('No issues found'), reason: '$engine\n${r.stdout}');
      }
    },
    tags: ['cli'],
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
