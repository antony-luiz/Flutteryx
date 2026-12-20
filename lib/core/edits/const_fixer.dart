import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/syntactic_entity.dart';

import '../model/loom_expr.dart';
import '../model/loom_node.dart';
import '../parser/dart_parser.dart' show creationName;
import '../schema/widget_schema.dart';
import 'source_edit.dart';

/// Keeps `const` correct around edited [regions] of [source]:
///
/// * a non-const value inside a `const` expression removes the enclosing
///   `const` keywords and pushes `const` down onto siblings that stay
///   constant (so the rest of the tree keeps its const-ness);
/// * redundant `const` inside an existing const context is removed;
/// * new constant widgets/values outside const contexts get `const`.
String fixConst(String source, List<SourceSpan> regions) {
  if (regions.isEmpty) return source;
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final edits = <int, SourceEdit>{};
  void add(SourceEdit e) => edits[e.offset] = e;

  for (final region in regions) {
    if (region.length == 0) continue;
    final covering = _covering(unit, region.offset, region.end);
    if (covering == null) continue;
    final inside = _nodesInside(covering, region);
    if (inside.isEmpty) continue;
    final nonConst = inside.any(_definitelyNonConst);

    // Explicit const ancestors, outermost last.
    final ancestors = <AstNode>[];
    AstNode? n = covering;
    while (n != null) {
      if (n is FunctionExpression || n is FunctionBody) break;
      if (_constKeyword(n) != null && !_isInside(n, region)) ancestors.add(n);
      n = n.parent;
    }

    if (nonConst) {
      for (final a in ancestors) {
        final kw = _constKeyword(a)!;
        if (a is VariableDeclarationList) {
          add(SourceEdit(kw.offset, kw.length, 'final'));
        } else {
          add(SourceEdit(kw.offset, _kwLengthWithSpace(source, kw), ''));
        }
      }
      if (ancestors.isNotEmpty) _pushDown(ancestors.last, region, source, add);
      // No const context remains: constant parts of the new code get const.
      for (final x in inside) {
        _constifyDeep(x, source, add);
      }
    } else if (ancestors.isNotEmpty) {
      for (final x in inside) {
        _removeInnerConst(x, source, add);
      }
    } else {
      for (final x in inside) {
        _constifyDeep(x, source, add);
      }
    }
  }
  if (edits.isEmpty) return source;
  return applyEdits(source, edits.values.toList()).$1;
}

int _kwLengthWithSpace(String source, Token kw) {
  var e = kw.end;
  while (e < source.length && (source.codeUnitAt(e) == 0x20 || source.codeUnitAt(e) == 0x09)) {
    e++;
  }
  return e - kw.offset;
}

bool _isInside(AstNode n, SourceSpan r) => n.offset >= r.offset && n.end <= r.end;

/// Innermost node whose range contains [start, end).
AstNode? _covering(AstNode root, int start, int end) {
  if (root.offset > start || root.end < end) return null;
  AstNode current = root;
  outer:
  while (true) {
    for (final SyntacticEntity c in current.childEntities) {
      if (c is AstNode && c.offset <= start && c.end >= end) {
        current = c;
        continue outer;
      }
    }
    return current;
  }
}

/// Top-level expressions fully inside [r] (the covering node itself when
/// it exactly matches).
List<AstNode> _nodesInside(AstNode covering, SourceSpan r) {
  if (covering.offset >= r.offset && covering.end <= r.end) {
    return [_unwrapArg(covering)];
  }
  final out = <AstNode>[];
  void visit(AstNode n) {
    for (final c in n.childEntities) {
      if (c is! AstNode) continue;
      if (c.offset >= r.offset && c.end <= r.end) {
        out.add(_unwrapArg(c));
      } else if (c.offset < r.end && c.end > r.offset) {
        visit(c);
      }
    }
  }

  visit(covering);
  return out.whereType<Expression>().toList();
}

AstNode _unwrapArg(AstNode n) {
  if (n is NamedArgument) return n.argumentExpression;
  if (n is ArgumentList && n.arguments.length == 1) {
    return _unwrapArg(n.arguments.first);
  }
  return n;
}

Token? _constKeyword(AstNode n) {
  if (n is InstanceCreationExpression && n.keyword?.keyword == Keyword.CONST) {
    return n.keyword;
  }
  if (n is TypedLiteral) return n.constKeyword;
  if (n is VariableDeclarationList && n.keyword?.keyword == Keyword.CONST) {
    return n.keyword;
  }
  return null;
}

bool _isConstCandidate(AstNode n) =>
    n is InstanceCreationExpression ||
    n is TypedLiteral ||
    (n is MethodInvocation && _ctorName(n) != null);

/// `Type` / `Type.named` when [n] looks like a constructor call.
String? _ctorName(MethodInvocation n) {
  final t = n.target;
  final m = n.methodName.name;
  if (t == null && _upper(m)) return m;
  if (t is SimpleIdentifier && _upper(t.name)) return '${t.name}.$m';
  return null;
}

String _creationName(InstanceCreationExpression n) => creationName(n);

bool _upper(String s) => s.isNotEmpty && s.codeUnitAt(0) >= 65 && s.codeUnitAt(0) <= 90;

/// Direct sub-expressions that share the const context of [n].
Iterable<Expression> _constChildren(AstNode n) sync* {
  ArgumentList? args;
  if (n is InstanceCreationExpression) args = n.argumentList;
  if (n is MethodInvocation) args = n.argumentList;
  if (args != null) {
    for (final a in args.arguments) {
      yield a.argumentExpression;
    }
  }
  if (n is ListLiteral) yield* n.elements.whereType<Expression>();
  if (n is SetOrMapLiteral) {
    for (final e in n.elements) {
      if (e is Expression) yield e;
      if (e is MapLiteralEntry) {
        yield e.key;
        yield e.value;
      }
    }
  }
  if (n is ParenthesizedExpression) yield n.expression;
  if (n is ConditionalExpression) {
    yield n.thenExpression;
    yield n.elseExpression;
  }
}

void _pushDown(AstNode node, SourceSpan region, String source, void Function(SourceEdit) add) {
  for (final c in _constChildren(node)) {
    final onPath = c.offset <= region.offset && c.end >= region.end;
    final overlaps = c.offset < region.end && c.end > region.offset;
    if (onPath && !_isInside(c, region)) {
      _pushDown(c, region, source, add);
    } else if (!overlaps &&
        _isConstCandidate(c) &&
        _constKeyword(c) == null &&
        _definitelyConst(c)) {
      add(SourceEdit.insert(c.offset, 'const '));
    }
  }
}

/// Adds `const` to [n] when it is certainly constant; otherwise to its
/// largest constant sub-expressions (e.g. `child: const Text('a')` inside a
/// button with a callback). Only used inside freshly edited text.
void _constifyDeep(AstNode n, String source, void Function(SourceEdit) add) {
  if (_constKeyword(n) != null) return;
  if (_isConstCandidate(n) && _definitelyConst(n)) {
    add(SourceEdit.insert(n.offset, 'const '));
    for (final c in _constChildren(n)) {
      _removeInnerConst(c, source, add);
    }
    return;
  }
  if (n is FunctionExpression) {
    final body = n.body;
    if (body is ExpressionFunctionBody) _constifyDeep(body.expression, source, add);
    return;
  }
  if (_isConstCandidate(n) || n is ParenthesizedExpression || n is ConditionalExpression) {
    for (final c in _constChildren(n)) {
      _constifyDeep(c, source, add);
    }
  }
}

void _removeInnerConst(AstNode n, String source, void Function(SourceEdit) add) {
  final kw = _constKeyword(n);
  if (kw != null && n is! VariableDeclarationList) {
    add(SourceEdit(kw.offset, _kwLengthWithSpace(source, kw), ''));
  }
  for (final c in _constChildren(n)) {
    _removeInnerConst(c, source, add);
  }
}

/// True when [e] can't possibly be a constant expression.
bool _definitelyNonConst(AstNode e) {
  switch (e) {
    case FunctionExpression():
    case StringInterpolation():
    case IndexExpression():
    case CascadeExpression():
    case AwaitExpression():
    case ThisExpression():
    case AssignmentExpression():
    case PostfixExpression():
      return true;
    case SimpleIdentifier():
      return !_constName(e.name);
    case PrefixedIdentifier():
      if (e.prefix.name == 'widget') return true;
      return !_constName(e.prefix.name) && !const {'double', 'int'}.contains(e.prefix.name);
    case PropertyAccess():
      // Colors.red.shade100, Theme.of(context).x, widget.a.b
      return true;
    case ParenthesizedExpression():
      return _definitelyNonConst(e.expression);
    case PrefixExpression():
      return _definitelyNonConst(e.operand);
    case BinaryExpression():
      return _definitelyNonConst(e.leftOperand) || _definitelyNonConst(e.rightOperand);
    case ConditionalExpression():
      return _definitelyNonConst(e.condition) ||
          _definitelyNonConst(e.thenExpression) ||
          _definitelyNonConst(e.elseExpression);
    case InstanceCreationExpression():
      if (e.isConst) return false;
      if (nonConstConstructors.contains(_creationName(e))) return true;
      return e.argumentList.arguments.any((a) => _definitelyNonConst(a.argumentExpression));
    case MethodInvocation():
      final name = _ctorName(e);
      if (name == null) return true;
      if (nonConstConstructors.contains(name)) return true;
      return e.argumentList.arguments.any((a) => _definitelyNonConst(a.argumentExpression));
    case ListLiteral():
      if (e.constKeyword != null) return false;
      return e.elements.any((x) => x is! Expression || _definitelyNonConst(x));
    case SetOrMapLiteral():
      if (e.constKeyword != null) return false;
      return e.elements.any(
        (x) => x is MapLiteralEntry
            ? _definitelyNonConst(x.key) || _definitelyNonConst(x.value)
            : x is! Expression || _definitelyNonConst(x),
      );
    default:
      return false;
  }
}

bool _constName(String n) => _upper(n) || RegExp(r'^k[A-Z]').hasMatch(n);

/// Constructors known to be const (so adding `const` is safe).
final Set<String> _knownConstCtors = {
  for (final s in widgetSpecs)
    if (!nonConstConstructors.contains(s.name)) s.name,
  'Text',
  'Icon',
  'SizedBox.shrink',
  'SizedBox.expand',
  'SizedBox.square',
  'EdgeInsets.all',
  'EdgeInsets.symmetric',
  'EdgeInsets.only',
  'EdgeInsets.fromLTRB',
  'EdgeInsetsDirectional.only',
  'EdgeInsetsDirectional.all',
  'Color',
  'TextStyle',
  'BoxDecoration',
  'BorderRadius.all',
  'BorderRadius.only',
  'BorderRadius.vertical',
  'BorderRadius.horizontal',
  'Radius.circular',
  'Radius.elliptical',
  'BorderSide',
  'BoxShadow',
  'Offset',
  'Size',
  'LinearGradient',
  'Alignment',
  'InputDecoration',
  'SnackBar',
  'AlertDialog',
  'TextSpan',
  'SingleActivator',
  'CircularProgressIndicator',
  'LinearProgressIndicator',
  'Chip',
  'DropdownMenuItem',
  'SwitchListTile',
  'CheckboxListTile',
  'Material',
  'Tooltip',
  'Badge',
  'NavigationDestination',
  'Tab',
  'ClipRRect',
  'ColoredBox',
  'DecoratedBox',
  'ConstrainedBox',
  'FittedBox',
  'FractionallySizedBox',
  'LimitedBox',
  'Transform',
  'RoundedRectangleBorder',
  'StadiumBorder',
  'CircleBorder',
};

/// True only when [e] is certainly a constant expression.
bool _definitelyConst(AstNode e) {
  switch (e) {
    case IntegerLiteral():
    case DoubleLiteral():
    case BooleanLiteral():
    case NullLiteral():
    case SimpleStringLiteral():
      return true;
    case AdjacentStrings():
      return e.strings.every((s) => s is SimpleStringLiteral);
    case PrefixedIdentifier():
      return _upper(e.prefix.name) || e.prefix.name == 'double';
    case ParenthesizedExpression():
      return _definitelyConst(e.expression);
    case PrefixExpression():
      return e.operator.lexeme == '-' && _definitelyConst(e.operand);
    case BinaryExpression():
      return const {'+', '-', '*', '/'}.contains(e.operator.lexeme) &&
          _definitelyConst(e.leftOperand) &&
          _definitelyConst(e.rightOperand);
    case InstanceCreationExpression():
      if (e.isConst) return true;
      return _knownConstCtors.contains(_creationName(e)) &&
          e.argumentList.arguments.every((a) => _definitelyConst(a.argumentExpression));
    case MethodInvocation():
      final name = _ctorName(e);
      if (name == null || !_knownConstCtors.contains(name)) return false;
      return e.argumentList.arguments.every((a) => _definitelyConst(a.argumentExpression));
    case ListLiteral():
      return e.constKeyword != null ||
          e.elements.every((x) => x is Expression && _definitelyConst(x));
    default:
      return false;
  }
}
