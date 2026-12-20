import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/params.dart';

void main() {
  const page = '''
import 'package:flutter/material.dart';

class Detalhe extends StatelessWidget {
  const Detalhe({super.key});

  @override
  Widget build(BuildContext context) => const Text('x');
}
''';

  test('addParam adds an optional nullable parameter and its field', () {
    final out = addParam(page, 'Detalhe', name: 'id', type: 'String')!;
    expect(out, contains('const Detalhe({super.key, this.id});'));
    expect(out, contains('final String? id;'));
    expect(addParam(out, 'Detalhe', name: 'id', type: 'int'), isNull);

    final req = addParam(out, 'Detalhe', name: 'n', type: 'int', required: true)!;
    expect(req, contains('this.id, required this.n});'));
    expect(req, contains('final String? id;\n  final int n;'));
  });

  test('addParam handles multi-line FlutterFlow constructors and no constructor', () {
    const ff = '''
class AWidget extends StatefulWidget {
  const AWidget({
    super.key,
    required this.id,
  });

  final String? id;

  @override
  State<AWidget> createState() => _AWidgetState();
}
''';
    final out = addParam(ff, 'AWidget', name: 'nome', type: 'String')!;
    expect(out, contains('required this.id, this.nome,'));
    const bare = 'class B extends StatelessWidget {\n  Widget build(c) => const Text("");\n}\n';
    expect(addParam(bare, 'B', name: 'x', type: 'bool'), contains('const B({super.key, this.x});'));
  });

  test('removeParam drops the parameter, field and initializer', () {
    final added = addParam(page, 'Detalhe', name: 'id', type: 'String')!;
    expect(removeParam(added, 'Detalhe', 'id'), page);

    const ff = '''
class C extends StatelessWidget {
  const C({
    super.key,
    required this.id,
    bool? excluir,
  }) : this.excluir = excluir ?? false;

  final String? id;
  final bool excluir;
}
''';
    final out = removeParam(ff, 'C', 'excluir')!;
    expect(out, isNot(contains('excluir')));
    expect(out, contains('required this.id,'));
    expect(usesParam('Text(widget!.id)', 'id'), isTrue);
    expect(usesParam('Text(widget.idade)', 'id'), isFalse);
  });

  test('makeOptional: nullable drops required; others get a default', () {
    expect(makeOptional('C({required this.id})', 'id', 'String?', 'null'), 'C({this.id})');
    expect(makeOptional('C({required this.n})', 'n', 'int', '0'), 'C({this.n = 0})');
  });

  test('FlutterFlow route params and queryParameters', () {
    const nav = '''
final r = [
  FFRoute(
    name: AWidget.routeName,
    path: AWidget.routePath,
    builder: (context, params) => AWidget(),
  ),
];
''';
    final added = ffAddRouteParam(nav, 'AWidget', 'link', 'String?');
    expect(added, contains("AWidget(link: params.getParam('link', ParamType.String),)"));
    expect(ffRemoveRouteParam(added, 'AWidget', 'link'), contains('AWidget()'));
    expect(ffAddRouteParam(nav, 'AWidget', 'x', 'Foo'), nav);

    const extra =
        "context.mounted, queryParameters: {'link': serializeParam(_model.l, "
        'ParamType.String)}.withoutNulls, extra: <String, dynamic>{}';
    expect(ffQueryArgs(extra), 'link: _model.l');
    expect(
      ffSetQueryArgs(extra, [('link', "'a'"), ('n', '2')], {'link': 'String?', 'n': 'int?'}),
      "context.mounted, queryParameters: {'link': serializeParam('a', ParamType.String), "
      "'n': serializeParam(2, ParamType.int)}.withoutNulls, extra: <String, dynamic>{}",
    );
    expect(
      ffSetQueryArgs(extra, const [], const {}),
      'context.mounted, extra: <String, dynamic>{}',
    );
  });
}
