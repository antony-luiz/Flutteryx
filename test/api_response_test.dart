import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/api/api_codec.dart';
import 'package:flutterloom/core/edits/api_response.dart';
import 'package:flutterloom/core/edits/data_binding.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/properties/data_binding_ui.dart' show textBindingOf;
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// DeviceDoc's "cliente" page: an API query around the page, a text that
/// shows one of its fields.
const _page = r"""
import 'package:flutter/material.dart';

class ClientePage extends StatefulWidget {
  const ClientePage({super.key, this.id});
  final String? id;
  @override
  State<ClientePage> createState() => _ClientePageState();
}

class _ClientePageState extends State<ClientePage> {
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ApiCallResponse>(
      future: OsClienteCall.call(
        id: widget.id,
      ),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final clienteOsClienteResponse = snapshot.data!;
        return Scaffold(
          body: Column(
            children: [
              Text(
                valueOrDefault<String>(
                  OsClienteCall.modeloMarca(
                    clienteOsClienteResponse
                        .jsonBody,
                  ),
                  '-',
                ),
                maxLines: 1,
              ),
            ],
          ),
        );
      },
    );
  }
}
""";

void main() {
  test('API field read by a text, also split over lines', () {
    const text = '''valueOrDefault<String>(
      OsClienteCall.modeloMarca(
        clienteOsClienteResponse
            .jsonBody,
      ),
      '-',
    )''';
    expect(apiFieldRead(text), (
      call: 'OsClienteCall',
      field: 'modeloMarca',
      response: 'clienteOsClienteResponse',
    ));
    expect(apiFieldRead("'fixo'"), isNull);
    // FlutterFlow's `valueOrDefault<` and `String>(` on separate lines.
    const split = '''valueOrDefault<
  String>(
visualizarOScelOrdensDeServioRow?.dataEntrada,
'-',
)''';
    expect(readTextBinding(split), (
      value: 'visualizarOScelOrdensDeServioRow?.dataEntrada',
      fallback: '-',
    ));
    expect(fieldReadBy(split), (
      variable: 'visualizarOScelOrdensDeServioRow',
      field: 'dataEntrada',
    ));
    // The picker reads FlutterFlow's split lines as the same column.
    expect(
      flatCode('visualizarOScelOrdensDeServioRow\n    ?.obsTecnica'),
      'visualizarOScelOrdensDeServioRow?.obsTecnica',
    );
    final root = parseDartFile('c.dart', _page).classes.firstWhere((c) => c.root != null).root!;
    expect(apiResponseOf(root), (call: 'OsClienteCall', response: 'clienteOsClienteResponse'));
  });

  test('initial text with a default, as FlutterFlow writes it', () {
    final ff = textBindingCode('widget!.cliente', 'String?', '-', ff: true);
    expect(ff, "valueOrDefault<String>(widget!.cliente, '-')");
    expect(readTextBinding(ff)?.fallback, '-');
    expect(textBindingCode('widget.cliente', 'String?', '-', ff: false), "widget.cliente ?? '-'");
  });

  test('editor: the API response fields are offered and the text shows its field', () async {
    final project = copyFixture('nav_app');
    File(p.join(project.path, 'lib/pages/cliente_page.dart')).writeAsStringSync(_page);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    expect(
      ctrl.saveApiCall(
        const ApiCallDef(
          name: 'osCliente',
          url: 'https://example.com/os',
          paths: [ApiJsonPath('modeloMarca', r'$[0].modelo_marca')],
        ),
      ),
      isNull,
    );
    ctrl.openClass('ClientePage');
    final text = c
        .read(editorProvider)
        .current!
        .root!
        .descendants
        .firstWhere((n) => n.type == 'Text');
    ctrl.select(text.id);
    final vars = ctrl.flowVariables().where((v) => v.group == VarGroup.api).toList();
    expect(
      vars.map((v) => v.code),
      contains('OsClienteCall.modeloMarca(clienteOsClienteResponse.jsonBody)'),
    );
    expect(vars.map((v) => v.sub).toSet(), {'osCliente'});
    // The panel shows the text as bound to that field, with its default.
    final b = textBindingOf(text.props['#0']!.source, ctrl.flowVariables())!;
    expect((b.v.name, b.fallback), ('modeloMarca', '-'));
    await ctrl.closeProject();
    c.dispose();
  });
}
