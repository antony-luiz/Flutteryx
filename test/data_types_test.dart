import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/data_types.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

const cliente = DataStruct('Cliente', [
  DataField('nome', 'String'),
  DataField('idade', 'int'),
  DataField('saldo', 'double'),
  DataField('ativo', 'bool'),
  DataField('desde', 'DateTime'),
  DataField('tags', 'String', isList: true),
]);

/// Tipos de dados: structs and enums written as plain Dart (or as
/// FlutterFlow writes them), read back, used as types and deleted.
void main() {
  test('names typed by the user become valid Dart names', () {
    expect(typeNameOf('cliente resumo'), 'ClienteResumo');
    expect(typeNameOf('2 pedido-item'), 'PedidoItem');
    expect(fieldNameOf('Nome do cliente'), 'nomeDoCliente');
    expect(structFile('ClienteResumo', flutterFlow: true), endsWith('cliente_resumo_struct.dart'));
    expect(structFile('ClienteResumo', flutterFlow: false), 'lib/models/cliente_resumo.dart');
  });

  test('plain struct: valid Dart, read back with the same fields', () {
    final src = plainStructSource(cliente);
    expect(parseDartFile('lib/models/cliente.dart', src).hasErrors, isFalse);
    expect(src, contains('class Cliente {'));
    expect(src, contains('String? nome;'));
    expect(src, contains('List<String> tags;'));
    expect(src, contains("saldo: (map['saldo'] as num?)?.toDouble(),"));
    final back = readStruct(src)!;
    expect(back.name, 'Cliente');
    expect(back.fields, cliente.fields);
  });

  test('plain struct using another struct and an enum imports them', () {
    const pedido = DataStruct('Pedido', [
      DataField('cliente', 'Cliente'),
      DataField('status', 'Status'),
      DataField('itens', 'Cliente', isList: true),
    ]);
    final src = plainStructSource(pedido, structs: {'Cliente', 'Pedido'}, enums: {'Status'});
    expect(src, contains("import 'cliente.dart';"));
    expect(src, contains("import 'enums.dart';"));
    expect(src, contains('Cliente.fromMap('));
    expect(src, contains('Status.values.where((e) => e.name =='));
    expect(parseDartFile('lib/models/pedido.dart', src).hasErrors, isFalse);
    expect(readStruct(src)!.fields, pedido.fields);
  });

  test("FlutterFlow struct: FlutterFlow's own layout, read back", () {
    final src = ffStructSource(cliente);
    expect(parseDartFile('x_struct.dart', src).hasErrors, isFalse);
    expect(src, contains('class ClienteStruct extends BaseStruct {'));
    expect(src, contains("String get nome => _nome ?? '';"));
    expect(src, contains('void incrementIdade(int amount) => idade = idade + amount;'));
    expect(src, contains("idade: castToType<int>(data['idade']),"));
    expect(src, contains("tags: getDataList(data['tags']),"));
    expect(src, contains('ParamType.DateTime,'));
    expect(src, contains('ClienteStruct createClienteStruct({'));
    final back = readStruct(src)!;
    expect(back.name, 'Cliente');
    expect(back.fields, cliente.fields);
    expect(ffIndexSource(['Pedido', 'Cliente']), contains("export 'cliente_struct.dart';\nexport"));
  });

  test('enums: both formats, read back', () {
    const enums = [
      DataEnum('Status', ['aberto', 'fechado']),
      DataEnum('Cor', ['azul']),
    ];
    for (final src in [plainEnumsSource(enums), ffEnumsSource(enums)]) {
      expect(parseDartFile('enums.dart', src).hasErrors, isFalse);
      final back = readEnums(src);
      expect(back.map((e) => e.name), ['Status', 'Cor']);
      expect(back.first.values, ['aberto', 'fechado']);
    }
    expect(ffEnumsSource(enums), contains('return Status.values.deserialize(value) as T?;'));
  });

  group('in a project', () {
    late ProviderContainer c;
    late EditorController ctrl;
    late Directory project;

    setUp(() async {
      project = copyFixture('nav_app');
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(
            Directory.systemTemp.createTempSync('loom_dt_').path,
          ),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      ctrl = c.read(editorProvider.notifier);
      expect(await ctrl.openProject(project.path), isTrue);
      ctrl.openClass('HomePage');
    });

    tearDown(() async {
      await ctrl.closeProject();
      c.dispose();
    });

    String? file(String rel) {
      final s = c.read(editorProvider).buffers[p.normalize(p.join(project.path, rel))];
      return s == deletedFile ? null : s;
    }

    test('create, use as a type, rename and delete', () async {
      expect(ctrl.dataStructs, isEmpty);
      expect(ctrl.saveDataEnum(const DataEnum('Status', ['aberto', 'fechado'])), isNull);
      expect(ctrl.saveDataStruct(cliente), isNull);
      expect(
        ctrl.saveDataStruct(
          const DataStruct('Pedido', [
            DataField('cliente', 'Cliente'),
            DataField('status', 'Status'),
          ]),
        ),
        isNull,
      );
      expect(ctrl.dataStructs.map((s) => s.name), ['Cliente', 'Pedido']);
      expect(ctrl.dataEnums.single.values, ['aberto', 'fechado']);
      expect(ctrl.dataTypeNames, ['Cliente', 'Pedido', 'Status']);
      expect(file('lib/models/pedido.dart'), contains("import 'cliente.dart';"));
      expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
      // Not listed as pages or components.
      expect(c.read(editorProvider).components.map((x) => x.name), isNot(contains('Cliente')));

      // A page variable of that type imports it.
      expect(ctrl.addLocalStateVar('List<Pedido>', 'pedidos'), isNull);
      expect(ctrl.addLocalStateVar('Status', 'situacao'), isNull);
      final home = file('lib/pages/home_page.dart')!;
      expect(home, contains("import '../models/pedido.dart';"));
      expect(home, contains("import '../models/enums.dart';"));

      // Refusals say why.
      expect(ctrl.saveDataStruct(const DataStruct('Status', [])), contains('Já existe'));
      expect(ctrl.saveDataStruct(const DataStruct('cliente', [])), contains('maiúscula'));
      expect(
        ctrl.saveDataStruct(const DataStruct('X', [DataField('a', 'int'), DataField('a', 'int')])),
        contains('repetido'),
      );
      expect(ctrl.saveDataEnum(const DataEnum('Vazio', [])), isNotNull);

      // Rename: the old file goes.
      expect(
        ctrl.saveDataStruct(
          const DataStruct('Freguês', [DataField('nome', 'String')]),
          oldName: 'Cliente',
        ),
        isNotNull,
        reason: 'accents are not valid in a class name',
      );
      expect(
        ctrl.saveDataStruct(
          const DataStruct('Fregues', [DataField('nome', 'String')]),
          oldName: 'Cliente',
        ),
        isNull,
      );
      expect(file('lib/models/cliente.dart'), isNull);
      expect(file('lib/models/fregues.dart'), contains('class Fregues {'));

      ctrl.deleteDataStruct('Fregues');
      ctrl.deleteDataStruct('Pedido');
      ctrl.deleteDataEnum('Status');
      expect(ctrl.dataStructs, isEmpty);
      expect(ctrl.dataEnums, isEmpty);
      expect(file('lib/models/enums.dart'), isNull);
    });
  });
}
