import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/app_state/app_state_codec.dart';
import 'package:flutterloom/core/edits/data_types.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// App State variables of a date (`DateTime?`) and of the project's data
/// types (one or a list), as FlutterFlow writes them; analyze clean.
void main() {
  test('the types offered', () {
    expect(appStateTypes, contains('DateTime?'));
    expect(appStateStructTypes('ClienteResumoStruct'), [
      'ClienteResumoStruct?',
      'List<ClienteResumoStruct>',
    ]);
  });

  test('a date, a data type and a list of it; analyze clean', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('ast').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    if (ctrl.appState == null) ctrl.enableAppState();
    ctrl.saveDataStruct(
      const DataStruct('ClienteResumo', [DataField('nome', 'String'), DataField('ativo', 'bool')]),
    );
    expect(ctrl.dataStructClasses, contains('ClienteResumo'));

    ctrl.appStateAdd('ultimaAtualizacao', 'DateTime?', 'null');
    ctrl.appStateAdd('clienteAtual', 'ClienteResumo?', 'null');
    ctrl.appStateAdd('clientes', 'List<ClienteResumo>', '[]');
    final src = c.read(editorProvider).buffers[ctrl.appStatePath]!;
    expect(src, contains('DateTime? _ultimaAtualizacao;'));
    expect(src, contains('ClienteResumo? _clienteAtual;'));
    expect(src, contains('List<ClienteResumo> _clientes = [];'));
    expect(src, contains('void addToClientes(ClienteResumo value)'));
    expect(src, contains("import 'models/cliente_resumo.dart';"));
    final names = ctrl.appState!.vars.map((v) => v.name);
    expect(names, containsAll(['ultimaAtualizacao', 'clienteAtual', 'clientes']));
    // Read as variables of the app (pickable in actions and fields).
    final vars = ctrl.flowVariables().map((v) => v.type);
    expect(vars, containsAll(['DateTime?', 'ClienteResumo?', 'List<ClienteResumo>']));

    expect(await ctrl.save(), isTrue);
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-pub', 'lib'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}\n${r.stderr}');
    await ctrl.closeProject();
    c.dispose();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
