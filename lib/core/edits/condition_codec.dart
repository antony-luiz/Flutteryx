import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../../app/i18n.dart';

/// Comparison of a condition clause (FlutterFlow "Condition").
enum CondOp {
  isTrue('É verdadeiro', ''),
  eq('Igual a', '=='),
  ne('Diferente de', '!='),
  gt('Maior que', '>'),
  lt('Menor que', '<'),
  ge('Maior ou igual a', '>='),
  le('Menor ou igual a', '<='),
  isSet('Está definido (não nulo)', '!= null'),
  isNotSet('Não está definido (nulo)', '== null'),

  /// FlutterFlow "Is Set and Not Empty" (lists, texts).
  isSetNotEmpty('Está definido e não vazio', '');

  const CondOp(this._label, this.dart);
  final String _label;
  String get label => tr(_label);
  final String dart;

  bool get hasRight => this != isTrue && this != isSet && this != isNotSet && this != isSetNotEmpty;
}

/// `[!] left [op right]`.
class CondClause {
  CondClause({this.left = '', this.op = CondOp.isTrue, this.right = '', this.negate = false});
  String left;
  CondOp op;
  String right;

  /// FlutterFlow "Apply Opposite Statement".
  bool negate;

  String toDart() {
    final l = _wrap(left.trim().isEmpty ? 'true' : left.trim());
    final core = switch (op) {
      CondOp.isTrue => l,
      CondOp.isSet || CondOp.isNotSet => '$l ${op.dart}',
      CondOp.isSetNotEmpty => '$l != null && ($l)!.isNotEmpty',
      _ => '$l ${op.dart} ${_wrap(right.trim().isEmpty ? 'null' : right.trim())}',
    };
    if (!negate) return core;
    return op == CondOp.isTrue && _isSimple(l) ? '!$l' : '!($core)';
  }
}

/// Several clauses joined by `&&` (all) or `||` (any).
class ConditionModel {
  ConditionModel(this.clauses, {this.any = false});
  final List<CondClause> clauses;
  bool any;

  String toDart() {
    if (clauses.isEmpty) return '';
    if (clauses.length == 1) return clauses.single.toDart();
    final op = any ? ' || ' : ' && ';
    return clauses
        .map((c) {
          final d = c.toDart();
          // `a == b` binds tighter than && / ||; only nested logic needs parens.
          return d.contains('&&') || d.contains('||') ? '($d)' : d;
        })
        .join(op);
  }
}

bool _isSimple(String s) => RegExp(r'^[\w.!()\[\]]+$').hasMatch(s) && !s.contains(' ');

String _wrap(String s) => s.contains(' ?? ') || s.contains(' ? ') ? '($s)' : s;

/// Parses [src] into clauses, or null when it does not fit the visual
/// editor (mixed `&&`/`||`, nested logic...).
ConditionModel? parseCondition(String src) {
  final t = src.trim();
  if (t.isEmpty) return ConditionModel([CondClause()]);
  const pre = 'var __c = (';
  final wrapped = '$pre$t);';
  final r = parseString(content: wrapped, throwIfDiagnostics: false);
  if (r.errors.isNotEmpty) return null;
  final decl = r.unit.declarations.single as TopLevelVariableDeclaration;
  var e = decl.variables.variables.single.initializer!;
  e = _unparen(e);
  String text(AstNode n) => wrapped.substring(n.offset, n.end);

  // Flatten one kind of logic operator.
  String? logic;
  final parts = <Expression>[];
  void flatten(Expression x) {
    if (_setNotEmpty(x, text) != null) {
      parts.add(x);
    } else if (x is BinaryExpression && (x.operator.lexeme == '&&' || x.operator.lexeme == '||')) {
      if (logic != null && logic != x.operator.lexeme) {
        throw const FormatException('mixed');
      }
      logic = x.operator.lexeme;
      flatten(x.leftOperand);
      flatten(x.rightOperand);
    } else {
      parts.add(x);
    }
  }

  try {
    flatten(e);
  } on FormatException {
    return null;
  }

  final clauses = <CondClause>[];
  for (var p in parts) {
    var negate = false;
    p = _unparen(p);
    if (p is PrefixExpression && p.operator.lexeme == '!') {
      negate = true;
      p = _unparen(p.operand);
    }
    final setNotEmpty = _setNotEmpty(p, text);
    if (setNotEmpty != null) {
      clauses.add(CondClause(left: setNotEmpty, op: CondOp.isSetNotEmpty, negate: negate));
      continue;
    }
    if (p is BinaryExpression && (p.operator.lexeme == '&&' || p.operator.lexeme == '||')) {
      return null;
    }
    if (p is BinaryExpression) {
      final op = switch (p.operator.lexeme) {
        '==' => CondOp.eq,
        '!=' => CondOp.ne,
        '>' => CondOp.gt,
        '<' => CondOp.lt,
        '>=' => CondOp.ge,
        '<=' => CondOp.le,
        _ => null,
      };
      if (op != null) {
        final isNull = p.rightOperand is NullLiteral;
        clauses.add(
          CondClause(
            left: text(_unparen(p.leftOperand)),
            op: isNull && op == CondOp.eq
                ? CondOp.isNotSet
                : isNull && op == CondOp.ne
                ? CondOp.isSet
                : op,
            right: isNull ? '' : text(_unparen(p.rightOperand)),
            negate: negate,
          ),
        );
        continue;
      }
    }
    clauses.add(CondClause(left: text(p), negate: negate));
  }
  return ConditionModel(clauses, any: logic == '||');
}

/// `x != null && (x)!.isNotEmpty` (FlutterFlow "Is Set and Not Empty") → `x`.
String? _setNotEmpty(Expression e, String Function(AstNode) text) {
  if (e is! BinaryExpression || e.operator.lexeme != '&&') return null;
  final l = _unparen(e.leftOperand), r = _unparen(e.rightOperand);
  if (l is! BinaryExpression || l.operator.lexeme != '!=' || l.rightOperand is! NullLiteral) {
    return null;
  }
  if (r is! PropertyAccess || r.propertyName.name != 'isNotEmpty') return null;
  var target = _unparen(r.target!);
  if (target is PostfixExpression && target.operator.lexeme == '!') {
    target = _unparen(target.operand);
  }
  final x = text(_unparen(l.leftOperand));
  return text(target) == x ? x : null;
}

Expression _unparen(Expression e) {
  while (e is ParenthesizedExpression) {
    e = e.expression;
  }
  return e;
}

/// Readable version of an expression for block cards and chips:
/// `FFAppState().x` → `x`, `_model.x` → `x`, `widget!.x` → `x`,
/// `functions.f(a)` → `f(a)`.
String prettyExpr(String src) => src
    .replaceAll(RegExp(r'\b(FF)?AppState\(\)\s*\.\s*'), '')
    .replaceAll(RegExp(r'\b_model\s*\.\s*'), '')
    .replaceAll(RegExp(r'\bwidget!?\s*\.\s*'), '')
    .replaceAll(RegExp(r'\bfunctions\s*\.\s*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
