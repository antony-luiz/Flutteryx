// Evaluates Dart expressions while a page is being tested in the canvas
// ("Testar"): state variables, conditions, texts with `${…}`, lists, the
// sample data of the project. It covers the Dart the editor writes and the
// usual expressions around it; anything else is [playUnknown], and the
// caller falls back to what the design-time preview shows.

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter/widgets.dart' show TextEditingController;

/// "Can't be computed here."
const Object playUnknown = _PlayUnknown();

class _PlayUnknown {
  const _PlayUnknown();
  @override
  String toString() => '?';
}

/// An object created by a constructor of the project (`Task(title: 'x')`):
/// its type and the values of its arguments, read back as properties
/// (`task.title`).
class PlayObject {
  const PlayObject(this.type, this.fields);
  final String type;
  final Map<String, Object?> fields;

  @override
  bool operator ==(Object other) =>
      other is PlayObject && other.type == type && _same(other.fields, fields);

  static bool _same(Map<String, Object?> a, Map<String, Object?> b) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (a[k] != b[k]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(type, fields.length);

  @override
  String toString() => '$type(${fields.entries.map((e) => '${e.key}: ${e.value}').join(', ')})';
}

/// The expression written as [source], parsed (null when it isn't one).
Expression? parsePlayExpression(String source) {
  final unit = parseString(content: 'var __x = $source\n;', throwIfDiagnostics: false).unit;
  final d = unit.declarations.firstOrNull;
  if (d is! TopLevelVariableDeclaration) return null;
  return d.variables.variables.firstOrNull?.initializer;
}

class PlayEvaluator {
  PlayEvaluator({required this.resolve, required this.special});

  /// A bare name: a local, a state field of the page, a constant of the
  /// project. [playUnknown] when there is none.
  final Object? Function(String name) resolve;

  /// `_model.name`, `widget.name` or the App State's `name` ([owner] is
  /// `_model`, `widget` or `app`).
  final Object? Function(String owner, String name) special;

  static final _cache = <String, Expression?>{};

  Object? evalSource(String source) {
    if (_cache.length > 4000) _cache.clear();
    final e = _cache.putIfAbsent(source, () => parsePlayExpression(source));
    if (e == null) return playUnknown;
    try {
      return eval(e);
    } catch (_) {
      return playUnknown;
    }
  }

  static bool _isAppState(Expression? e) =>
      e is MethodInvocation &&
      e.target == null &&
      (e.methodName.name == 'AppState' || e.methodName.name == 'FFAppState') &&
      e.argumentList.arguments.isEmpty;

  /// `widget` / `widget!` / `_model`.
  static String? _ownerOf(Expression? e) {
    var x = e;
    if (x is PostfixExpression && x.operator.lexeme == '!') x = x.operand;
    if (x is ParenthesizedExpression) x = x.expression;
    if (x is SimpleIdentifier && (x.name == 'widget' || x.name == '_model')) return x.name;
    return null;
  }

  Object? eval(Expression e) {
    switch (e) {
      case IntegerLiteral():
        return e.value ?? playUnknown;
      case DoubleLiteral():
        return e.value;
      case BooleanLiteral():
        return e.value;
      case NullLiteral():
        return null;
      case SimpleStringLiteral():
        return e.value;
      case AdjacentStrings():
        final b = StringBuffer();
        for (final s in e.strings) {
          final v = eval(s);
          if (v == playUnknown) return playUnknown;
          b.write(v);
        }
        return b.toString();
      case StringInterpolation():
        final b = StringBuffer();
        for (final part in e.elements) {
          if (part is InterpolationString) {
            b.write(part.value);
          } else if (part is InterpolationExpression) {
            final v = eval(part.expression);
            if (v == playUnknown) return playUnknown;
            b.write(v);
          }
        }
        return b.toString();
      case ParenthesizedExpression():
        return eval(e.expression);
      case PrefixExpression():
        final v = eval(e.operand);
        if (v == playUnknown) return playUnknown;
        return switch (e.operator.lexeme) {
          '!' => v is bool ? !v : playUnknown,
          '-' => v is num ? -v : playUnknown,
          _ => playUnknown,
        };
      case PostfixExpression():
        // `x!`: the value itself.
        return e.operator.lexeme == '!' ? eval(e.operand) : playUnknown;
      case ConditionalExpression():
        final c = eval(e.condition);
        if (c is! bool) return playUnknown;
        return eval(c ? e.thenExpression : e.elseExpression);
      case BinaryExpression():
        return _binary(e);
      case ListLiteral():
        final out = <Object?>[];
        for (final x in e.elements) {
          if (x is! Expression) return playUnknown;
          final v = eval(x);
          if (v == playUnknown) return playUnknown;
          out.add(v);
        }
        return out;
      case SetOrMapLiteral():
        final out = <Object?, Object?>{};
        for (final x in e.elements) {
          if (x is! MapLiteralEntry) return playUnknown;
          final k = eval(x.key), v = eval(x.value);
          if (k == playUnknown || v == playUnknown) return playUnknown;
          out[k] = v;
        }
        return out;
      case SimpleIdentifier():
        return resolve(e.name);
      case PrefixedIdentifier():
        // `_model.x`, `widget.x`, `Icons.x`, `task.title`.
        final owner = _ownerOf(e.prefix);
        if (owner != null) return special(owner, e.identifier.name);
        final target = resolve(e.prefix.name);
        if (target == playUnknown) {
          // An enum value (`Status.pago`, `BotaoVariant.secundario`): its
          // name, so comparisons and switches work.
          final p = e.prefix.name;
          return p.isNotEmpty && p[0] == p[0].toUpperCase() && p[0] != '_'
              ? e.toSource()
              : playUnknown;
        }
        return property(target, e.identifier.name);
      case PropertyAccess():
        final t = e.target;
        if (_isAppState(t)) return special('app', e.propertyName.name);
        final owner = _ownerOf(t);
        if (owner != null) return special(owner, e.propertyName.name);
        if (t == null) return playUnknown;
        final target = eval(t);
        if (target == playUnknown) return playUnknown;
        if (target == null && e.operator.lexeme == '?.') return null;
        return property(target, e.propertyName.name);
      case IndexExpression():
        final t = e.target == null ? playUnknown : eval(e.target!);
        final i = eval(e.index);
        if (t is List && i is int) return i >= 0 && i < t.length ? t[i] : playUnknown;
        if (t is Map) return t[i];
        if (t is String && i is int && i >= 0 && i < t.length) return t[i];
        return playUnknown;
      case MethodInvocation():
        return _invoke(e);
      case SwitchExpression():
        final subject = eval(e.expression);
        if (subject == playUnknown) return playUnknown;
        for (final c in e.cases) {
          final pat = c.guardedPattern.pattern;
          if (c.guardedPattern.whenClause != null) return playUnknown;
          if (pat is WildcardPattern) return eval(c.expression);
          if (pat is! ConstantPattern) return playUnknown;
          final v = eval(pat.expression);
          if (v == playUnknown) return playUnknown;
          if (v == subject) return eval(c.expression);
        }
        return playUnknown;
      case InstanceCreationExpression():
        return _create(e.constructorName.type.name.lexeme, e.argumentList);
      default:
        return playUnknown;
    }
  }

  Object? _binary(BinaryExpression e) {
    final op = e.operator.lexeme;
    final l = eval(e.leftOperand);
    // Short circuits first: the right side may not be computable.
    if (op == '&&' && l == false) return false;
    if (op == '||' && l == true) return true;
    if (op == '??' && l != null && l != playUnknown) return l;
    final r = eval(e.rightOperand);
    if (op == '??') return l == null ? r : playUnknown;
    if (l == playUnknown || r == playUnknown) return playUnknown;
    switch (op) {
      case '==':
        return l == r;
      case '!=':
        return l != r;
      case '&&':
        return l is bool && r is bool ? l && r : playUnknown;
      case '||':
        return l is bool && r is bool ? l || r : playUnknown;
    }
    if (op == '+' && l is String) return '$l$r';
    if (op == '+' && l is List && r is List) return [...l, ...r];
    if (l is! num || r is! num) return playUnknown;
    return switch (op) {
      '+' => l + r,
      '-' => l - r,
      '*' => l * r,
      '/' => r == 0 ? playUnknown : l / r,
      '~/' => r == 0 ? playUnknown : l ~/ r,
      '%' => r == 0 ? playUnknown : l % r,
      '<' => l < r,
      '>' => l > r,
      '<=' => l <= r,
      '>=' => l >= r,
      _ => playUnknown,
    };
  }

  PlayObject _create(String type, ArgumentList args) {
    final fields = <String, Object?>{};
    var i = 0;
    for (final a in args.arguments) {
      if (a is NamedArgument) {
        final v = eval(a.argumentExpression);
        fields[a.name.lexeme] = v == playUnknown ? null : v;
      } else {
        final v = eval(a.argumentExpression);
        fields['#${i++}'] = v == playUnknown ? null : v;
      }
    }
    return PlayObject(type, fields);
  }

  Object? _invoke(MethodInvocation e) {
    final name = e.methodName.name;
    final args = e.argumentList.arguments;
    final target = e.target;
    Object? arg(int i) => i < args.length ? eval(args[i].argumentExpression) : playUnknown;
    if (target == null) {
      // A constructor of the project: `Task(title: 'x')`.
      if (name.isNotEmpty && name[0] == name[0].toUpperCase() && name[0] != '_') {
        return _create(name, e.argumentList);
      }
      return playUnknown;
    }
    // Static helpers.
    if (target is SimpleIdentifier) {
      final t = target.name;
      if ((t == 'double' || t == 'num') && name == 'tryParse') {
        final v = arg(0);
        return v is String ? double.tryParse(v) : playUnknown;
      }
      if (t == 'int' && name == 'tryParse') {
        final v = arg(0);
        return v is String ? int.tryParse(v) : playUnknown;
      }
      if (t == 'DateTime' && name == 'now') return DateTime.now();
    }
    final v = eval(target);
    if (v == playUnknown) return playUnknown;
    if (v == null) return e.operator?.lexeme == '?.' ? null : playUnknown;
    if (name == 'toString' && args.isEmpty) return '$v';
    if (v is String) {
      switch (name) {
        case 'trim':
          return v.trim();
        case 'toUpperCase':
          return v.toUpperCase();
        case 'toLowerCase':
          return v.toLowerCase();
        case 'contains':
          final a = arg(0);
          return a is String ? v.contains(a) : playUnknown;
        case 'startsWith':
          final a = arg(0);
          return a is String ? v.startsWith(a) : playUnknown;
        case 'endsWith':
          final a = arg(0);
          return a is String ? v.endsWith(a) : playUnknown;
        case 'split':
          final a = arg(0);
          return a is String ? v.split(a) : playUnknown;
        case 'replaceAll':
          final a = arg(0), b = arg(1);
          return a is String && b is String ? v.replaceAll(a, b) : playUnknown;
        case 'substring':
          final a = arg(0), b = arg(1);
          if (a is! int || a < 0 || a > v.length) return playUnknown;
          return b is int && b >= a && b <= v.length ? v.substring(a, b) : v.substring(a);
      }
    }
    if (v is num) {
      switch (name) {
        case 'toInt':
          return v.toInt();
        case 'toDouble':
          return v.toDouble();
        case 'round':
          return v.round();
        case 'floor':
          return v.floor();
        case 'ceil':
          return v.ceil();
        case 'abs':
          return v.abs();
        case 'toStringAsFixed':
          final a = arg(0);
          return a is int ? v.toStringAsFixed(a) : playUnknown;
      }
    }
    if (v is List) {
      switch (name) {
        case 'contains':
          final a = arg(0);
          return a == playUnknown ? playUnknown : v.contains(a);
        case 'indexOf':
          final a = arg(0);
          return a == playUnknown ? playUnknown : v.indexOf(a);
        case 'join':
          final a = args.isEmpty ? '' : arg(0);
          return a is String ? v.join(a) : playUnknown;
        case 'take':
          final a = arg(0);
          return a is int ? v.take(a).toList() : playUnknown;
        case 'skip':
          final a = arg(0);
          return a is int ? v.skip(a).toList() : playUnknown;
        case 'toList':
          return [...v];
        case 'elementAt':
          final a = arg(0);
          return a is int && a >= 0 && a < v.length ? v[a] : playUnknown;
      }
    }
    if (v is Map && name == 'containsKey') {
      final a = arg(0);
      return a == playUnknown ? playUnknown : v.containsKey(a);
    }
    return playUnknown;
  }

  /// `value.name` for the values the test mode knows.
  Object? property(Object? v, String name) {
    if (v is PlayObject) return v.fields.containsKey(name) ? v.fields[name] : playUnknown;
    if (v is TextEditingController && name == 'text') return v.text;
    if (v is String) {
      return switch (name) {
        'length' => v.length,
        'isEmpty' => v.isEmpty,
        'isNotEmpty' => v.isNotEmpty,
        _ => playUnknown,
      };
    }
    if (v is List) {
      return switch (name) {
        'length' => v.length,
        'isEmpty' => v.isEmpty,
        'isNotEmpty' => v.isNotEmpty,
        'first' => v.isEmpty ? playUnknown : v.first,
        'last' => v.isEmpty ? playUnknown : v.last,
        'reversed' => v.reversed.toList(),
        _ => playUnknown,
      };
    }
    if (v is Map) {
      return switch (name) {
        'length' => v.length,
        'isEmpty' => v.isEmpty,
        'isNotEmpty' => v.isNotEmpty,
        'keys' => v.keys.toList(),
        'values' => v.values.toList(),
        _ => v.containsKey(name) ? v[name] : playUnknown,
      };
    }
    if (v is num) {
      return switch (name) {
        'isNegative' => v.isNegative,
        _ => playUnknown,
      };
    }
    if (v is DateTime) {
      return switch (name) {
        'year' => v.year,
        'month' => v.month,
        'day' => v.day,
        'hour' => v.hour,
        'minute' => v.minute,
        _ => playUnknown,
      };
    }
    return playUnknown;
  }
}
