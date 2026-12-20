@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/api/api_codec.dart';
import 'package:flutterloom/core/edits/api_query.dart';
import 'package:flutterloom/core/edits/text_combine.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// API call queries on the page and on widgets; "Combinar texto".
void main() {
  test('combine text: FlutterFlow string read in pieces and written back', () {
    const ff = r"'https://devicedoc.com.br/cliente?id=${telatodaOrdensDeServioRow?.idPrincipal}'";
    final parts = combinedTextOf(ff)!;
    expect(parts.length, 2);
    expect(parts.first.text, 'https://devicedoc.com.br/cliente?id=');
    expect(parts.last.code, 'telatodaOrdensDeServioRow?.idPrincipal');
    expect(combinedTextCode(parts), ff);
    // Quotes and dollar signs in the fixed text stay text.
    final code = combinedTextCode(const [
      TextPart.text(r"d'água $5 "),
      TextPart.value('widget.nome'),
    ]);
    expect(code, r"'d\'água \$5 ${widget.nome}'");
    expect(combinedTextOf(code)!.first.text, r"d'água $5 ");
    expect(combinedTextOf("'só texto'"), isNull);
    expect(combinedTextOf('widget.nome'), isNull);
  });

  test('API query: code and back, named like FlutterFlow', () {
    const q = ApiQuery(call: 'OsClienteCall', args: 'id: widget!.id', responseVar: 'x');
    final code = apiQueryCode(q, 'Scaffold()', whileLoading: 'const SizedBox()');
    final src =
        'class A extends StatelessWidget {\n  Widget build(BuildContext context) => $code;\n}\n';
    final root = parseDartFile('a.dart', src).classes.first.root!;
    expect(isDataQuery(root), isTrue);
    final back = apiQueryOf(root)!;
    expect((back.call, back.args, back.responseVar), ('OsClienteCall', 'id: widget!.id', 'x'));
    expect(apiResponseName('cliente', 'OsClienteCall'), 'clienteOsClienteResponse');
  });

  test('editor: API query on the page and a widget, offered inside, deleted clean', () async {
    final project = copyFixture('nav_app');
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
          url: 'https://example.com/os?id=[id]',
          variables: [ApiVariable('id')],
          paths: [ApiJsonPath('modeloMarca', r'$[0].modelo_marca')],
        ),
      ),
      isNull,
    );
    ctrl.openClass('HomePage');
    final path = p.normalize(p.join(project.path, 'lib/pages/home_page.dart'));
    String home() => c.read(editorProvider).buffers[path]!;
    LoomNode find(String type) =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == type);

    // The page.
    ctrl.setApiQuery(null, const ApiQuery(call: 'OsClienteCall', args: "id: '1'", responseVar: ''));
    expect(
      home(),
      contains("FutureBuilder<ApiCallResponse>(\n      future: OsClienteCall.call(id: '1')"),
    );
    expect(home(), contains('final homePageOsClienteResponse = snapshot.data!;'));
    expect(home(), contains('api_calls.dart'));
    expect(isDataQuery(c.read(editorProvider).current!.root!), isTrue);
    expect(ctrl.apiQueryAt(null)!.responseVar, 'homePageOsClienteResponse');
    expect(ctrl.pageQuery, isNull);
    // A database query on the page replaces it (never nested).
    ctrl.setApiQuery(null, null);
    expect(home(), isNot(contains('FutureBuilder')));

    // A widget: named after it; its fields offered inside.
    ctrl.setApiQuery(
      find('Container').id,
      const ApiQuery(call: 'OsClienteCall', args: "id: '2'", responseVar: ''),
    );
    expect(home(), contains('final containerOsClienteResponse = snapshot.data!;'));
    expect(c.read(editorProvider).selectedId, find('Container').id);
    expect(ctrl.apiQueryAt(find('Container').id)!.args, "id: '2'");
    ctrl.select(find('Icon').id);
    expect(
      ctrl.flowVariables().map((v) => v.code),
      contains('OsClienteCall.modeloMarca(containerOsClienteResponse.jsonBody)'),
    );
    // Deleting the widget takes the call and its import along.
    ctrl.select(find('Container').id);
    ctrl.removeSelected();
    expect(home(), isNot(contains('OsClienteCall')));
    expect(home(), isNot(contains('api_calls.dart')));
    expect(home(), isNot(contains('app_loading_indicator')));
    expect(await ctrl.save(), isTrue);
    await ctrl.closeProject();
    c.dispose();
    final r = await Process.run(
      'flutter',
      ['analyze', '--no-pub', 'lib/pages/home_page.dart'],
      workingDirectory: project.path,
      runInShell: true,
    );
    expect('${r.stdout}', contains('No issues found'), reason: '${r.stdout}\n${r.stderr}');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
