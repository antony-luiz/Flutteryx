import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/condition_codec.dart';

void main() {
  test('single clauses', () {
    var m = parseCondition('FFAppState().statosCONEXAO == 3')!;
    expect(m.clauses.single.left, 'FFAppState().statosCONEXAO');
    expect(m.clauses.single.op, CondOp.eq);
    expect(m.clauses.single.right, '3');
    expect(m.toDart(), 'FFAppState().statosCONEXAO == 3');

    m = parseCondition('!functions.dataJaPassou(FFAppState().dataVALIDADE)')!;
    expect(m.clauses.single.negate, isTrue);
    expect(m.clauses.single.op, CondOp.isTrue);
    expect(m.toDart(), '!functions.dataJaPassou(FFAppState().dataVALIDADE)');

    m = parseCondition('_model.nome != null')!;
    expect(m.clauses.single.op, CondOp.isSet);
    expect(m.toDart(), '_model.nome != null');

    m = parseCondition('!(a > b)')!;
    expect(m.clauses.single.negate, isTrue);
    expect(m.toDart(), '!(a > b)');
  });

  test('multiple clauses', () {
    final m = parseCondition('a == 1 && b && !c')!;
    expect(m.any, isFalse);
    expect(m.clauses.length, 3);
    expect(m.toDart(), 'a == 1 && b && !c');
    m.any = true;
    expect(m.toDart(), 'a == 1 || b || !c');
  });

  test('is set and not empty (FlutterFlow)', () {
    const ff = '!(_model.usuarios != null && (_model.usuarios)!.isNotEmpty)';
    var m = parseCondition(ff)!;
    expect(m.clauses.single.op, CondOp.isSetNotEmpty);
    expect(m.clauses.single.left, '_model.usuarios');
    expect(m.clauses.single.negate, isTrue);
    expect(m.toDart(), ff);

    m = parseCondition('x != null && (x)!.isNotEmpty && FFAppState().ok')!;
    expect(m.clauses.map((c) => c.op), [CondOp.isSetNotEmpty, CondOp.isTrue]);
    expect(m.toDart(), '(x != null && (x)!.isNotEmpty) && FFAppState().ok');
    expect(parseCondition('x != null && y!.isNotEmpty')!.clauses.length, 2);
  });

  test('not representable', () {
    expect(parseCondition('a && (b || c)'), isNull);
    expect(parseCondition('a &&'), isNull);
  });

  test('empty and pretty', () {
    expect(parseCondition('')!.clauses.single.op, CondOp.isTrue);
    expect(ConditionModel([CondClause()]).toDart(), 'true');
    expect(prettyExpr('FFAppState().x == _model.y && widget!.z'), 'x == y && z');
    expect(prettyExpr('!functions.dataJaPassou(a)'), '!dataJaPassou(a)');
  });
}
