import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

void main() {
  test("FlutterFlow's elevation Material is hidden; other Materials are not", () {
    final f = parseDartFile('/x/lib/p.dart', '''
import 'package:flutter/material.dart';
class P extends StatelessWidget {
  const P({super.key});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Material(
        color: Colors.transparent,
        elevation: 30.0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(32.0),
        ),
        child: Container(width: 10),
      ),
      Material(color: Colors.white, elevation: 2, child: Text('a')),
      Material(color: Colors.transparent, child: Text('b')),
    ]);
  }
}
''');
    final kids = f.classNamed('P')!.root!.children.toList();
    expect(hiddenWrapperKind(kids[0]), WrapperKind.elevation);
    expect(visibleNode(kids[0]).type, 'Container');
    expect(wrapperOf(kids[0].children.single, WrapperKind.elevation), same(kids[0]));
    expect(hiddenWrapperKind(kids[1]), isNull);
    expect(hiddenWrapperKind(kids[2]), isNull);
  });

  test("FlutterFlow's Align (a widget's alignment) is hidden", () {
    final f = parseDartFile('/x/lib/p.dart', '''
import 'package:flutter/material.dart';
class P extends StatelessWidget {
  const P({super.key});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Align(alignment: AlignmentDirectional(0.0, -1.0), child: Text('a')),
      Align(alignment: Alignment.center, widthFactor: 2, child: Text('b')),
    ]);
  }
}
''');
    final kids = f.classNamed('P')!.root!.children.toList();
    expect(hiddenWrapperKind(kids[0]), WrapperKind.align);
    expect(hiddenWrapperKind(kids[1]), isNull);
    expect(prettyAlignment('AlignmentDirectional(0.0, -1.0)'), 'topCenter');
    expect(prettyAlignment('Alignment.bottomRight'), 'bottomRight');
  });

  test("FlutterFlow's wrapWithModel around a component is hidden", () {
    final f = parseDartFile('/x/lib/p.dart', '''
import 'package:flutter/material.dart';
class P extends StatelessWidget {
  const P({super.key});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      if (_model.tela == 1)
        wrapWithModel(
          model: _model.ordensTELA1Model,
          updateCallback: () => safeSetState(() {}),
          child: OrdensTELA1Widget(x: 1),
        ),
    ]);
  }
}
''');
    final cond = f.classNamed('P')!.root!.children.single;
    final wrap = cond.slot('then')!.children.single;
    expect(hiddenWrapperKind(wrap), WrapperKind.componentModel);
    expect(visibleNode(cond).type, 'OrdensTELA1Widget');
    expect(wrapperOf(visibleNode(cond), WrapperKind.condition), same(cond));
  });
}
