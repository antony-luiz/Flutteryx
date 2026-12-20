import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

/// A Container with elevation (FlutterFlow: `InkWell(child: Material(…,
/// child: Container()))`) still shows its click actions.
void main() {
  test('click outside the elevation Material belongs to the Container', () {
    const src = '''
class A extends StatelessWidget {
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        print('x');
      },
      child: Material(
        color: Colors.transparent,
        elevation: 2.0,
        child: Container(width: 100.0),
      ),
    );
  }
}
''';
    final root = parseDartFile('a.dart', src).classes.first.root!;
    final box = root.descendants.firstWhere((n) => n.type == 'Container');
    expect(hiddenWrapperKind(box.parent!), WrapperKind.elevation);
    final owner = gestureOwner(box);
    expect(owner?.type, 'InkWell');
    expect(actionsOf(owner!).keys, contains(ActionTrigger.tap));
  });
}
