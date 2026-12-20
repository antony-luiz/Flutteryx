import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// A page that opens another one with values from a JSON list (like
/// DeviceDoc's cadastrocliente → criarordem).
const _listPage = r"""
import 'package:flutter/material.dart';

dynamic getJsonField(dynamic json, String path) => null;

class ClientesPage extends StatelessWidget {
  const ClientesPage({super.key, this.ordem, this.loja});
  final int? ordem;
  final String? loja;

  @override
  Widget build(BuildContext context) {
    final lista = <dynamic>[];
    return Scaffold(
      body: ListView.builder(
        itemCount: lista.length,
        itemBuilder: (context, listaItemIndex) {
          final listaItem = lista[listaItemIndex];
          return TextButton(
            onPressed: () {},
            child: Text(getJsonField(listaItem, r'''$.nome_cliente''').toString() +
                getJsonField(listaItem, r'''$.endereço_completo''').toString()),
          );
        },
      ),
    );
  }
}
""";

void main() {
  test('values offered to another page: typed parameters and the JSON item fields', () async {
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'lib/pages/clientes_page.dart')).writeAsStringSync(_listPage);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('ClientesPage');
    final button = c
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'TextButton');
    ctrl.select(button.id);
    final vars = ctrl.flowVariables();
    // This page's parameters, with their types (for the other page's ones).
    final ordem = vars.firstWhere((v) => v.code == 'widget.ordem');
    expect((ordem.group, ordem.type), (VarGroup.param, 'int?'));
    // The list item's JSON fields, once each, under the item.
    final fields = vars.where((v) => v.group == VarGroup.item && v.sub == 'listaItem').toList();
    expect(fields.map((v) => v.name), ['nome_cliente', 'endereço_completo']);
    expect(fields.first.code, "getJsonField(listaItem, r'''\$.nome_cliente''')");
    await ctrl.closeProject();
    c.dispose();
  });
}
