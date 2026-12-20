import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_outputs.dart';

/// Renaming an action output keeps one field: the old one, unused, goes.
void main() {
  const model = '''
class AreaModel extends FlutterFlowModel<AreaWidget> {
  ///  State fields for stateful widgets in this page.

  // Stores action output result for [Custom Action - coletarLogVirus] action in AppButton widget.
  String? logcoletar;

  // Stores action output result for [Custom Action - coletarLogVirus] action in AppButton widget.
  String? logcoletar2;
  List<String> diag = [];
}
''';

  test('the renamed-away output field is removed, the used one stays', () {
    final out = dropUnusedOutputFields(model, (n) => n == 'logcoletar2');
    expect(out, isNot(contains('String? logcoletar;')));
    expect(out, contains('String? logcoletar2;'));
    // Fields that are not outputs are never touched.
    expect(out, contains('List<String> diag = [];'));
    expect('[Custom Action'.allMatches(out), hasLength(1));
  });

  test('nothing unused: unchanged', () {
    expect(dropUnusedOutputFields(model, (_) => true), model);
  });

  test("a plain Flutter page: outputs in the page's State", () {
    const page = '''
class APage extends StatefulWidget {
  const APage({super.key});
  @override
  State<APage> createState() => _APageState();
}

class _APageState extends State<APage> {
  // Stores action output result for [Custom Action - ler] action.
  String? velho;

  // Stores action output result for [Custom Action - ler] action.
  String? novo;

  Future<void> go() async {
    novo = await ler();
  }
}
''';
    final out = dropUnusedOutputFields(
      page,
      (n) => RegExp('\\b$n\\b').allMatches(page).length > 1,
      stateOf: 'APage',
    );
    expect(out, isNot(contains('velho')));
    expect(out, contains('String? novo;'));
  });
}
