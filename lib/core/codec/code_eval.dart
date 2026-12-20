part of 'expr_eval.dart';

// A small evaluator of Dart code for the canvas, over the analyzer's syntax
// tree. It runs what the expression evaluator can't (comparisons, records,
// `switch`, list methods with closures, the statements of `build` before
// its `return`, the project's own classes, enums and top-level variables),
// never the app itself: no I/O, no `setState`, and every loop is capped.

/// A record (`(Icons.star, 'Título', 'Texto')`, `(name: 'a', n: 1)`).
class RecordValue {
  const RecordValue(this.positional, this.named);
  final List<Object?> positional;
  final Map<String, Object?> named;

  @override
  String toString() =>
      '(${[...positional.map((v) => '$v'), for (final e in named.entries) '${e.key}: ${e.value}'].join(', ')})';
}

/// An object of a class of the project (`GameWorld(name: 'Floresta')`):
/// fields set by its constructor; the others come from their initializers,
/// getters run when read, and fields with no value get a made-up one.
class DataObject {
  DataObject(this.type, this.fields);
  final String type;
  final Map<String, Object?> fields;

  @override
  String toString() => "Instance of '$type'";
}

/// A value of an enum of the project (`Suit.hearts`).
class EnumValue {
  const EnumValue(this.type, this.name, this.index);
  final String type;
  final String name;
  final int index;

  @override
  bool operator ==(Object other) => other is EnumValue && other.type == type && other.name == name;

  @override
  int get hashCode => Object.hash(type, name);

  @override
  String toString() => '$type.$name';
}

/// A class of the project used by name (`GameController.handSize`,
/// `Suit.values`).
class ClassRef {
  const ClassRef(this.name);
  final String name;
}

/// The widget being drawn, inside its own code: its State's getters and
/// methods (`_rapidLevel`, `_format(x)`) run on the starting values.
class SelfRef {
  const SelfRef(this.className);
  final String className;
}

/// A function literal (`(x) => x * 2`) with the variables it sees.
class CodeClosure {
  CodeClosure(this.fn, this.env);
  final ast.FunctionExpression fn;
  final EvalEnv env;
}

/// A widget written in code that is not part of the drawn tree (a local
/// `content = Padding(…)`, `items.map((e) => Chip(…))`): the canvas parses
/// [source] and draws it with the variables of [env].
class WidgetCode {
  const WidgetCode(this.source, this.env);
  final String source;
  final EvalEnv env;
}

/// The project's own code, for the canvas: each top-level declaration by
/// name (from [ParsedFile.declarations]).
class ProjectData {
  ProjectData._();

  static Map<String, String> _decls = const {};
  static Set<String> _widgets = const {};
  static List<ParsedFile> _last = const [];
  static final _values = <String, Object?>{};

  /// Whether a type is a widget the canvas can draw (set by the
  /// interpreter: its builders).
  static bool Function(String type)? isWidgetType;

  /// Uses the declarations of [files] (cheap when they didn't change).
  static void use(Iterable<ParsedFile> files) {
    final list = files.toList();
    if (list.length == _last.length) {
      var same = true;
      for (var i = 0; i < list.length && same; i++) {
        same = identical(list[i], _last[i]);
      }
      if (same) return;
    }
    _last = list;
    _decls = {for (final f in list) ...f.declarations};
    _widgets = {
      for (final f in list)
        for (final c in f.classes) c.name,
    };
    _values.clear();
  }

  static void clear() => use(const []);

  static bool _isWidget(String type) {
    final base = type.split('.').first;
    return _widgets.contains(base) ||
        (isWidgetType?.call(type) ?? false) ||
        (isWidgetType?.call(base) ?? false);
  }

  static ast.CompilationUnitMember? _decl(String name) {
    final src = _decls[name];
    if (src == null) return null;
    return _cached('d:$src', () {
      final unit = parseString(content: src, throwIfDiagnostics: false).unit;
      return unit.declarations.firstOrNull;
    });
  }

  static ast.ClassDeclaration? _class(String name) {
    final d = _decl(name);
    return d is ast.ClassDeclaration ? d : null;
  }

  static ast.EnumDeclaration? _enum(String name) {
    final d = _decl(name);
    return d is ast.EnumDeclaration ? d : null;
  }
}

/// Parsed code by source (bounded): the canvas evaluates the same code on
/// every frame.
final _astCache = <String, Object?>{};

T? _cached<T>(String key, T? Function() parse) {
  if (_astCache.containsKey(key)) return _astCache[key] as T?;
  if (_astCache.length > 4000) _astCache.clear();
  final v = parse();
  _astCache[key] = v;
  return v;
}

ast.Expression? _parseCode(String src) => _cached('e:$src', () {
  final wrapped = 'final __x = $src;';
  final r = parseString(content: wrapped, throwIfDiagnostics: false);
  if (r.errors.any((e) => e.severity.name.toLowerCase() == 'error')) return null;
  final d = r.unit.declarations.firstOrNull;
  if (d is! ast.TopLevelVariableDeclaration) return null;
  return d.variables.variables.single.initializer;
});

List<ast.Statement>? _parseStatements(String src) => _cached('s:$src', () {
  final wrapped = 'void __f() async {\n$src\n}';
  final r = parseString(content: wrapped, throwIfDiagnostics: false);
  final d = r.unit.declarations.firstOrNull;
  if (d is! ast.FunctionDeclaration) return null;
  final body = d.functionExpression.body;
  return body is ast.BlockFunctionBody ? body.block.statements.toList() : null;
});

LoomExpr? _loomOf(String src) => _cached('l:$src', () => parseExpression(src));

/// Code being evaluated right now (normalized source): the expression
/// evaluator hands what it can't compute to this one and back, and this
/// stops the loop. Its size also caps how deep calls go.
final _codeGuard = <String>{};

/// Evaluates [src] with the code evaluator ([unknown] when it can't).
Object? _evalCode(String src, EvalEnv env) {
  final e = _parseCode(src);
  if (e == null) return unknown;
  final key = e.toSource();
  if (_codeGuard.contains(key) || _codeGuard.length > 60) return unknown;
  _codeGuard.add(key);
  try {
    return _Code(env, _Budget()).expr(e);
  } catch (_) {
    return unknown;
  } finally {
    _codeGuard.remove(key);
  }
}

/// `dart:math` functions the canvas computes (`sin(a)`, `math.max(a, b)`).
const _mathNames = {
  'max',
  'min',
  'pow',
  'sqrt',
  'sin',
  'cos',
  'tan',
  'asin',
  'acos',
  'atan',
  'atan2',
  'exp',
  'log', //
};

/// `dart:math` constants (`pi`, `math.pi`).
const _mathConstants = <String, double>{
  'pi': math.pi,
  'e': math.e,
  'ln2': math.ln2,
  'ln10': math.ln10,
  'sqrt2': math.sqrt2,
};

/// The values of the arguments of a call (`_card(world, tier: 2)`):
/// positional and named. Null when [src] is not a call.
(List<Object?>, Map<String, Object?>)? callArguments(String src, EvalEnv env) {
  final e = _parseCode(src);
  final list = switch (e) {
    ast.MethodInvocation() => e.argumentList,
    ast.FunctionExpressionInvocation() => e.argumentList,
    _ => null,
  };
  if (list == null) return null;
  try {
    return _Code(env, _Budget()).args(list);
  } catch (_) {
    return null;
  }
}

/// Runs the statements of a body before its `return` (`final t = …;`,
/// `if (x) content = …;`) and returns the local variables they set.
Map<String, Object?> runPrelude(String code, EvalEnv env) {
  if (code.trim().isEmpty) return const {};
  final sts = _parseStatements(code);
  if (sts == null) return const {};
  final scope = <String, Object?>{};
  try {
    _Code(env.child(scope), _Budget(), {scope}).block(sts);
  } catch (_) {}
  return scope;
}

class _Budget {
  int steps = 0;
}

class _Break {
  const _Break();
}

class _Continue {
  const _Continue();
}

class _Return {
  const _Return(this.value);
  final Object? value;
}

/// Evaluates code with the variables of [env]. [owned] are the local
/// scopes this run created (only those can be assigned).
class _Code {
  _Code(this.env, this.budget, [Set<Map<String, Object?>>? owned]) : owned = owned ?? {};
  EvalEnv env;
  final _Budget budget;
  final Set<Map<String, Object?>> owned;

  void _tick() {
    if (++budget.steps > 20000) throw StateError('too much work');
  }

  // ---------------------------------------------------------------- values

  Object? expr(ast.Expression e) {
    _tick();
    switch (e) {
      case ast.IntegerLiteral():
        return e.value;
      case ast.DoubleLiteral():
        return e.value;
      case ast.BooleanLiteral():
        return e.value;
      case ast.NullLiteral():
        return null;
      case ast.SimpleStringLiteral():
        return e.value;
      case ast.AdjacentStrings():
        final b = StringBuffer();
        for (final s in e.strings) {
          final v = expr(s);
          if (v is! String) return unknown;
          b.write(v);
        }
        return b.toString();
      case ast.StringInterpolation():
        final b = StringBuffer();
        for (final el in e.elements) {
          if (el is ast.InterpolationString) {
            b.write(el.value);
          } else if (el is ast.InterpolationExpression) {
            final v = expr(el.expression);
            if (identical(v, unknown) || v is WidgetCode) return unknown;
            b.write(v);
          }
        }
        return b.toString();
      case ast.ParenthesizedExpression():
        return expr(e.expression);
      case ast.SimpleIdentifier():
        return ident(e.name);
      case ast.PrefixedIdentifier():
        final v = _ref([e.prefix.name, e.identifier.name], env);
        if (!identical(v, unknown)) return v;
        if (e.prefix.name == 'math' && !env.has('math')) {
          return _mathConstants[e.identifier.name] ?? unknown;
        }
        final t = ident(e.prefix.name);
        return identical(t, unknown) ? unknown : member(t, e.identifier.name);
      case ast.PropertyAccess():
        final target = e.target;
        if (target == null) return unknown;
        final t = expr(target);
        if (e.isNullAware && t == null) return null;
        if (identical(t, unknown)) return legacy(e);
        return member(t, e.propertyName.name);
      case ast.MethodInvocation():
        return invocation(e);
      case ast.InstanceCreationExpression():
        final type = e.constructorName.type.name.lexeme;
        final ctor = e.constructorName.name?.name;
        if (ProjectData._class(type) != null && !ProjectData._isWidget(type)) {
          return construct(type, ctor, e.argumentList);
        }
        return flutterCall(e, ctor == null ? type : '$type.$ctor');
      case ast.FunctionExpression():
        return CodeClosure(e, env);
      case ast.FunctionExpressionInvocation():
        final (pos, named) = args(e.argumentList);
        return callFn(expr(e.function), pos, named);
      case ast.BinaryExpression():
        return binary(e);
      case ast.PrefixExpression():
        final op = e.operator.lexeme;
        if (op == '++' || op == '--') return step(e.operand, op == '++' ? 1 : -1, prefix: true);
        final v = expr(e.operand);
        if (op == '!') return v is bool ? !v : unknown;
        if (op == '-') return v is num ? -v : unknown;
        return unknown;
      case ast.PostfixExpression():
        final op = e.operator.lexeme;
        if (op == '++' || op == '--') return step(e.operand, op == '++' ? 1 : -1);
        return expr(e.operand);
      case ast.ConditionalExpression():
        // Unknown conditions show the "else" branch (the common state).
        final c = expr(e.condition);
        return expr(c == true ? e.thenExpression : e.elseExpression);
      case ast.IndexExpression():
        final target = e.target;
        if (target == null) return unknown;
        final t = expr(target);
        final i = expr(e.index);
        if (identical(t, unknown) || identical(i, unknown)) return legacy(e);
        return index(t, i);
      case ast.ListLiteral():
        return collection(e.elements);
      case ast.SetOrMapLiteral():
        if (e.isMap) {
          final m = <Object?, Object?>{};
          for (final el in e.elements) {
            if (el is ast.MapLiteralEntry) m[expr(el.key)] = expr(el.value);
          }
          return m;
        }
        return collection(e.elements).toSet();
      case ast.RecordLiteral():
        final pos = <Object?>[];
        final named = <String, Object?>{};
        for (final f in e.fields) {
          if (f is ast.RecordLiteralNamedField) {
            named[f.name.lexeme] = expr(f.fieldExpression);
          } else {
            pos.add(expr(f.fieldExpression));
          }
        }
        return RecordValue(pos, named);
      case ast.IsExpression():
        final r = isType(expr(e.expression), e.type.toSource());
        if (r == null) return unknown;
        return e.notOperator == null ? r : !r;
      case ast.AsExpression():
        return expr(e.expression);
      case ast.CascadeExpression():
        return expr(e.target);
      case ast.ThisExpression():
        return env.has('this') ? env.lookup('this') : unknown;
      case ast.SwitchExpression():
        final v = expr(e.expression);
        if (identical(v, unknown)) return unknown;
        for (final c in e.cases) {
          if (matches(c.guardedPattern.pattern, v)) return expr(c.expression);
        }
        return unknown;
      case ast.AssignmentExpression():
        return assign(e);
      case ast.AwaitExpression() || ast.ThrowExpression():
        return unknown;
      default:
        return legacy(e);
    }
  }

  /// What the expression evaluator gives for [e] (Flutter constructors,
  /// themes, colors…).
  Object? legacy(ast.Expression e) {
    final key = e.toSource();
    if (_codeGuard.contains(key)) return unknown;
    final le = _loomOf(key);
    if (le == null || le is ExprUnknown) return unknown;
    _codeGuard.add(key);
    try {
      return _eval(le, env);
    } catch (_) {
      return unknown;
    } finally {
      _codeGuard.remove(key);
    }
  }

  /// A Flutter constructor or static call: the expression evaluator's
  /// value, or the widget as code to draw.
  Object? flutterCall(ast.Expression e, String type) {
    final v = legacy(e);
    if (!identical(v, unknown)) return v;
    if (_isUpper(type) && ProjectData._isWidget(type)) return WidgetCode(e.toSource(), env);
    return unknown;
  }

  Object? ident(String name) {
    if (env.has(name)) return env.lookup(name);
    final play = env.play;
    if (play != null) {
      final v = play(name, env);
      if (!identical(v, unknown)) return v;
    }
    if (env.has('this')) {
      final self = env.lookup('this');
      if (self is SelfRef || self is DataObject || self is EnumValue) {
        final v = memberOrMissing(self, name);
        if (!identical(v, _missing)) return v;
      }
    }
    return global(name);
  }

  /// A top-level variable, class or enum of the project.
  Object? global(String name) {
    final d = ProjectData._decl(name);
    if (d == null) return _mathConstants[name] ?? unknown;
    if (d is ast.ClassDeclaration || d is ast.EnumDeclaration) return ClassRef(name);
    if (d is! ast.TopLevelVariableDeclaration) return unknown;
    final cache = ProjectData._values;
    if (cache.containsKey(name)) return cache[name];
    cache[name] = unknown; // while computing (a variable that uses itself)
    for (final v in d.variables.variables) {
      if (v.name.lexeme != name) continue;
      final init = v.initializer;
      final value = init == null ? null : _Code(env.fresh(const {}), budget).expr(init);
      // Values from the screen's context aren't kept for other frames.
      cache[name] = value;
      return value;
    }
    return unknown;
  }

  (List<Object?>, Map<String, Object?>) args(ast.ArgumentList list) {
    final pos = <Object?>[];
    final named = <String, Object?>{};
    for (final a in list.arguments) {
      if (a is ast.NamedArgument) {
        named[a.name.lexeme] = expr(a.argumentExpression);
      } else {
        pos.add(expr(a.argumentExpression));
      }
    }
    return (pos, named);
  }

  Object? invocation(ast.MethodInvocation e) {
    final name = e.methodName.name;
    final target = e.realTarget;
    if (target == null) {
      if (env.has(name)) {
        final (pos, named) = args(e.argumentList);
        return callFn(env.lookup(name), pos, named);
      }
      if (env.has('this')) {
        final self = env.lookup('this');
        final m = _method(self, name);
        if (m != null) {
          final (pos, named) = args(e.argumentList);
          return runFunction(m.parameters, m.body, pos, named, selfOf(self));
        }
      }
      final d = ProjectData._decl(name);
      if (d is ast.FunctionDeclaration) {
        final (pos, named) = args(e.argumentList);
        final f = d.functionExpression;
        return runFunction(f.parameters, f.body, pos, named, env.fresh(const {}));
      }
      if (d is ast.ClassDeclaration && !ProjectData._isWidget(name)) {
        return construct(name, null, e.argumentList);
      }
      if (_mathNames.contains(name)) {
        final (pos, _) = args(e.argumentList);
        return mathCall(name, pos);
      }
      return flutterCall(e, name);
    }
    if (target is ast.SimpleIdentifier && !env.has(target.name)) {
      final t = target.name;
      if (t == 'math') {
        final (pos, _) = args(e.argumentList);
        return mathCall(name, pos);
      }
      if (const {'int', 'double', 'num', 'List', 'String'}.contains(t)) {
        final (pos, named) = args(e.argumentList);
        final r = staticCall(t, name, pos, named);
        if (!identical(r, unknown)) return r;
      }
      final cls = ProjectData._class(t);
      if (cls != null && !ProjectData._isWidget(t)) {
        if (_constructor(cls, name) != null) return construct(t, name, e.argumentList);
        final m = _method(ClassRef(t), name);
        if (m != null) {
          final (pos, named) = args(e.argumentList);
          return runFunction(m.parameters, m.body, pos, named, env.fresh(const {}));
        }
      }
      if (_isUpper(t) && ProjectData._decl(t) == null) return flutterCall(e, '$t.$name');
    }
    final recv = expr(target);
    if (e.isNullAware && recv == null) return null;
    if (identical(recv, unknown)) return legacy(e);
    final (pos, named) = args(e.argumentList);
    final r = invoke(recv, name, pos, named);
    if (!identical(r, unknown)) return r;
    return legacy(e);
  }

  // ------------------------------------------------------------ operators

  Object? binary(ast.BinaryExpression e) {
    final op = e.operator.lexeme;
    if (op == '??') {
      final l = expr(e.leftOperand);
      // `a ?? b` shows a, or b when a is null or can't be computed.
      if (l != null && !identical(l, unknown)) return l;
      return expr(e.rightOperand);
    }
    final l = expr(e.leftOperand);
    if (op == '&&' && l == false) return false;
    if (op == '||' && l == true) return true;
    final r = expr(e.rightOperand);
    if (identical(l, unknown) || identical(r, unknown)) return unknown;
    switch (op) {
      case '&&' || '||':
        return l is bool && r is bool ? r : unknown;
      case '==' || '!=':
        final same = equal(l, r);
        if (same == null) return unknown;
        return op == '==' ? same : !same;
      case '+':
        if (l is String && r is String) return l + r;
      case '*':
        if (l is String && r is int) return l * r;
    }
    if (l is! num || r is! num) return unknown;
    return switch (op) {
      '+' => l + r,
      '-' => l - r,
      '*' => l * r,
      '/' => l / r,
      '~/' => r == 0 ? unknown : l ~/ r,
      '%' => r == 0 ? unknown : l % r,
      '<' => l < r,
      '>' => l > r,
      '<=' => l <= r,
      '>=' => l >= r,
      _ => unknown,
    };
  }

  /// `a == b`; null when it can't be known (made-up data is only known not
  /// to be null).
  bool? equal(Object? a, Object? b) {
    bool vague(Object? v) =>
        v is SampleData || v is SampleSnapshot || v is ExprFunction || v is CodeClosure;
    if ((vague(a) && b != null) || (vague(b) && a != null)) return null;
    // A component's variant is kept as its name (`'ButtonVariant.primary'`).
    if (a is String && b is EnumValue) return a == '$b';
    if (b is String && a is EnumValue) return b == '$a';
    return a == b;
  }

  bool? isType(Object? v, String type) {
    final nullable = type.endsWith('?');
    final t = type.replaceAll('?', '').replaceAll(RegExp(r'<.*>'), '').trim();
    if (v == null) return nullable || t == 'Null' || t == 'dynamic';
    if (identical(v, unknown)) return null;
    switch (t) {
      case 'Object' || 'dynamic':
        return true;
      case 'String':
        return v is String;
      case 'int':
        return v is int;
      case 'double':
        return v is double;
      case 'num':
        return v is num;
      case 'bool':
        return v is bool;
      case 'List' || 'Iterable':
        return v is List;
      case 'Map':
        return v is Map;
      case 'Widget':
        return v is Widget || v is WidgetCode;
    }
    if (v is DataObject) return _isSubclass(v.type, t);
    if (v is EnumValue) return v.type == t;
    return null;
  }

  bool matches(ast.DartPattern p, Object? v) {
    switch (p) {
      case ast.WildcardPattern():
        return true;
      case ast.ConstantPattern():
        return equal(expr(p.expression), v) == true;
      case ast.LogicalOrPattern():
        return matches(p.leftOperand, v) || matches(p.rightOperand, v);
      case ast.LogicalAndPattern():
        return matches(p.leftOperand, v) && matches(p.rightOperand, v);
      case ast.ParenthesizedPattern():
        return matches(p.pattern, v);
      case ast.RelationalPattern():
        final o = expr(p.operand);
        if (o is! num || v is! num) {
          final same = equal(v, o);
          if (same == null) return false;
          return switch (p.operator.lexeme) {
            '==' => same,
            '!=' => !same,
            _ => false,
          };
        }
        return switch (p.operator.lexeme) {
          '<' => v < o,
          '>' => v > o,
          '<=' => v <= o,
          '>=' => v >= o,
          '==' => v == o,
          '!=' => v != o,
          _ => false,
        };
      case ast.ObjectPattern():
        return isType(v, p.type.toSource()) ?? false;
      case ast.DeclaredVariablePattern():
        final t = p.type;
        return t == null || (isType(v, t.toSource()) ?? false);
      default:
        return false;
    }
  }

  Object? index(Object? t, Object? i) {
    if (t is List && i is int) return i >= 0 && i < t.length ? t[i] : unknown;
    if (t is Map) return t[i];
    if (t is String && i is int) return i >= 0 && i < t.length ? t[i] : unknown;
    if (t is SampleData) return SampleData(t.name);
    if (t is ColorSwatch && i != null) return t[i] ?? unknown;
    return unknown;
  }

  List<Object?> collection(Iterable<ast.CollectionElement> elements) {
    final out = <Object?>[];
    void add(_Code c, ast.CollectionElement el) {
      c._tick();
      switch (el) {
        case ast.Expression():
          out.add(c.expr(el));
        case ast.SpreadElement():
          final v = c.expr(el.expression);
          if (v is Iterable) out.addAll(v);
        case ast.IfElement():
          // `if` items are shown in the canvas unless known to be false.
          final cond = c.expr(el.expression);
          if (cond != false) {
            add(c, el.thenElement);
          } else if (el.elseElement != null) {
            add(c, el.elseElement!);
          }
        case ast.ForElement():
          c.loop(el.forLoopParts, (inner) {
            add(inner, el.body);
            return true;
          });
        default:
      }
    }

    for (final el in elements) {
      add(this, el);
    }
    return out;
  }

  // --------------------------------------------------------- object model

  Object? member(Object? v, String name) {
    final r = memberOrMissing(v, name);
    if (!identical(r, _missing)) return r;
    return _property(v, name, env);
  }

  /// [_missing] when [v] has no such member.
  Object? memberOrMissing(Object? v, String name) {
    switch (v) {
      case RecordValue():
        if (name.startsWith(r'$')) {
          final i = int.tryParse(name.substring(1));
          if (i != null && i >= 1 && i <= v.positional.length) return v.positional[i - 1];
        }
        return v.named.containsKey(name) ? v.named[name] : _missing;
      case DataObject():
        if (v.fields.containsKey(name)) return v.fields[name];
        return classMember(v.type, name, v);
      case SelfRef():
        return classMember(v.className, name, v);
      case EnumValue():
        if (name == 'name') return v.name;
        if (name == 'index') return v.index;
        return enumMember(v, name);
      case ClassRef():
        return staticMember(v.name, name);
      case MapEntry():
        return switch (name) {
          'key' => v.key,
          'value' => v.value,
          _ => _missing,
        };
      case Map():
        return switch (name) {
          'length' => v.length,
          'isEmpty' => v.isEmpty,
          'isNotEmpty' => v.isNotEmpty,
          'keys' => v.keys.toList(),
          'values' => v.values.toList(),
          'entries' => v.entries.toList(),
          _ => _missing,
        };
      case List():
        return switch (name) {
          'length' => v.length,
          'isEmpty' => v.isEmpty,
          'isNotEmpty' => v.isNotEmpty,
          'first' => v.isEmpty ? unknown : v.first,
          'last' => v.isEmpty ? unknown : v.last,
          'single' => v.length == 1 ? v.single : unknown,
          'reversed' => v.reversed.toList(),
          _ => _missing,
        };
      case Set():
        return memberOrMissing(v.toList(), name);
      case String():
        return switch (name) {
          'length' => v.length,
          'isEmpty' => v.isEmpty,
          'isNotEmpty' => v.isNotEmpty,
          _ => _missing,
        };
      case num():
        return switch (name) {
          'isNegative' => v.isNegative,
          'isFinite' => v.isFinite,
          'sign' => v.sign,
          'isEven' when v is int => v.isEven,
          'isOdd' when v is int => v.isOdd,
          _ => _missing,
        };
    }
    return _missing;
  }

  /// A field or getter of a class of the project, read on [self].
  Object? classMember(String type, String name, Object self) {
    final cls = ProjectData._class(type);
    if (cls == null) return _missing;
    for (final m in cls.body.members) {
      if (m is ast.FieldDeclaration && !m.isStatic) {
        for (final v in m.fields.variables) {
          if (v.name.lexeme != name) continue;
          final init = v.initializer;
          if (self is SelfRef) {
            // The State's starting values are in the env already; others
            // stay unknown (controllers, late fields).
            return init == null ? unknown : _Code(selfOf(self), budget).expr(init);
          }
          final value = init == null
              ? madeUp(name, m.fields.type?.toSource())
              : _Code(selfOf(self), budget).expr(init);
          if (self is DataObject) self.fields[name] = value;
          return value;
        }
      }
      if (m is ast.MethodDeclaration && m.isGetter && !m.isStatic && m.name.lexeme == name) {
        return runFunction(null, m.body, const [], const {}, selfOf(self));
      }
    }
    final sup = cls.extendsClause?.superclass.name.lexeme;
    if (sup != null && sup != type) return classMember(sup, name, self);
    return _missing;
  }

  Object? enumMember(EnumValue v, String name) {
    final en = ProjectData._enum(v.type);
    if (en == null) return _missing;
    for (final m in en.body.members) {
      if (m is ast.FieldDeclaration && !m.isStatic) {
        for (final f in m.fields.variables) {
          if (f.name.lexeme == name) return enumFields(v, en)[name] ?? unknown;
        }
      }
      if (m is ast.MethodDeclaration && m.isGetter && !m.isStatic && m.name.lexeme == name) {
        return runFunction(null, m.body, const [], const {}, selfOf(v));
      }
    }
    return _missing;
  }

  /// Fields of an enhanced enum value, from its constant's arguments.
  Map<String, Object?> enumFields(EnumValue v, ast.EnumDeclaration en) {
    final c = en.body.constants.elementAtOrNull(v.index);
    final ctor = en.body.members.whereType<ast.ConstructorDeclaration>().firstOrNull;
    final list = c?.arguments?.argumentList;
    if (c == null || ctor == null || list == null) return const {};
    final (pos, named) = _Code(env.fresh(const {}), budget).args(list);
    return bindFields(ctor, pos, named);
  }

  Object? staticMember(String type, String name) {
    final en = ProjectData._enum(type);
    if (en != null) {
      final names = [for (final c in en.body.constants) c.name.lexeme];
      if (name == 'values') {
        return [for (var i = 0; i < names.length; i++) EnumValue(type, names[i], i)];
      }
      final i = names.indexOf(name);
      if (i >= 0) return EnumValue(type, name, i);
    }
    final members = en?.body.members ?? ProjectData._class(type)?.body.members;
    if (members == null) return _missing;
    for (final m in members) {
      if (m is ast.FieldDeclaration && m.isStatic) {
        for (final v in m.fields.variables) {
          if (v.name.lexeme != name) continue;
          final key = '$type.$name';
          final cache = ProjectData._values;
          if (cache.containsKey(key)) return cache[key];
          cache[key] = unknown;
          final init = v.initializer;
          return cache[key] = init == null ? null : _Code(env.fresh(const {}), budget).expr(init);
        }
      }
      if (m is ast.MethodDeclaration && m.isGetter && m.isStatic && m.name.lexeme == name) {
        return runFunction(null, m.body, const [], const {}, env.fresh(const {}));
      }
    }
    return _missing;
  }

  /// A made-up value for a field with no value, by its declared type.
  Object? madeUp(String name, String? type) {
    if (type == null) return SampleData(name);
    if (type.endsWith('?')) return null;
    final t = type.replaceAll(RegExp(r'<.*>'), '').trim();
    final sample = genericSample(name);
    switch (t) {
      case 'int':
        return sample is num ? sample.toInt() : 0;
      case 'double' || 'num':
        return sample is num ? sample.toDouble() : 0.0;
      case 'String':
        return '${sample ?? name}';
      case 'bool':
        return false;
      case 'List' || 'Set' || 'Iterable':
        return const [];
      case 'Map':
        return const {};
    }
    if (ProjectData._enum(t) != null) {
      final values = staticMember(t, 'values');
      return values is List && values.isNotEmpty ? values.first : unknown;
    }
    if (ProjectData._class(t) != null && !ProjectData._isWidget(t)) {
      return DataObject(t, {});
    }
    return unknown;
  }

  bool _isSubclass(String type, String of) {
    var t = type;
    for (var i = 0; i < 8; i++) {
      if (t == of) return true;
      final sup = ProjectData._class(t)?.extendsClause?.superclass.name.lexeme;
      if (sup == null) return false;
      t = sup;
    }
    return false;
  }

  /// The env a member of [self] runs in: `this` is [self].
  EvalEnv selfOf(Object? self) {
    if (self is SelfRef) return env;
    return env.fresh({'this': self});
  }

  ast.MethodDeclaration? _method(Object? self, String name) {
    final (type, wantStatic) = switch (self) {
      DataObject() => (self.type, false),
      SelfRef() => (self.className, false),
      EnumValue() => (self.type, false),
      ClassRef() => (self.name, true),
      _ => (null, false),
    };
    if (type == null) return null;
    final members = ProjectData._class(type)?.body.members ?? ProjectData._enum(type)?.body.members;
    if (members == null) return null;
    for (final m in members) {
      if (m is ast.MethodDeclaration &&
          !m.isGetter &&
          !m.isSetter &&
          m.isStatic == wantStatic &&
          m.name.lexeme == name) {
        return m;
      }
    }
    if (self is DataObject) {
      final sup = ProjectData._class(type)?.extendsClause?.superclass.name.lexeme;
      if (sup != null && sup != type) return _method(DataObject(sup, self.fields), name);
    }
    return null;
  }

  ast.ConstructorDeclaration? _constructor(ast.ClassDeclaration cls, String? name) {
    for (final m in cls.body.members) {
      if (m is ast.ConstructorDeclaration && m.name?.lexeme == name) return m;
    }
    return null;
  }

  /// `GameWorld(name: 'Floresta', level: 2)`.
  Object? construct(String type, String? ctorName, ast.ArgumentList list) {
    final cls = ProjectData._class(type);
    if (cls == null) return unknown;
    final (pos, named) = args(list);
    final ctor = _constructor(cls, ctorName);
    if (ctor == null) return ctorName == null ? DataObject(type, {}) : unknown;
    if (ctor.factoryKeyword != null) {
      return runFunction(ctor.parameters, ctor.body, pos, named, env.fresh(const {}));
    }
    return DataObject(type, bindFields(ctor, pos, named));
  }

  /// The fields a constructor sets from its arguments (`this.x`,
  /// `super.x` and `: x = …`).
  Map<String, Object?> bindFields(
    ast.ConstructorDeclaration ctor,
    List<Object?> pos,
    Map<String, Object?> named,
  ) {
    final fields = <String, Object?>{};
    final params = <String, Object?>{};
    var i = 0;
    for (final p in ctor.parameters.parameters) {
      final name = p.name?.lexeme;
      if (name == null) continue;
      Object? value;
      final given = p.isNamed ? named.containsKey(name) : i < pos.length;
      if (given) {
        value = p.isNamed ? named[name] : pos[i];
      } else {
        final d = p.defaultClause?.value;
        value = d == null ? null : _Code(env.fresh(params), budget).expr(d);
      }
      if (!p.isNamed) i++;
      params[name] = value;
      if (p is ast.FieldFormalParameter || p is ast.SuperFormalParameter) fields[name] = value;
    }
    for (final init in ctor.initializers) {
      if (init is ast.ConstructorFieldInitializer) {
        fields[init.fieldName.name] = _Code(env.fresh({...params}), budget).expr(init.expression);
      }
    }
    return fields;
  }

  // ------------------------------------------------------------- calls

  Object? callFn(Object? f, List<Object?> pos, [Map<String, Object?> named = const {}]) {
    if (f is ExprFunction) {
      final fn = _parseCode(f.source);
      if (fn is! ast.FunctionExpression) return unknown;
      f = CodeClosure(fn, env);
    }
    if (f is! CodeClosure) return unknown;
    return _Code(f.env, budget, owned).runFunction(f.fn.parameters, f.fn.body, pos, named, f.env);
  }

  Object? runFunction(
    ast.FormalParameterList? params,
    ast.FunctionBody body,
    List<Object?> pos,
    Map<String, Object?> named,
    EvalEnv base,
  ) {
    if (_codeGuard.length > 60) return unknown;
    final scope = <String, Object?>{};
    var i = 0;
    for (final p in params?.parameters ?? const <ast.FormalParameter>[]) {
      final name = p.name?.lexeme;
      if (name == null) continue;
      if (p.isNamed) {
        final d = p.defaultClause?.value;
        scope[name] = named.containsKey(name)
            ? named[name]
            : d == null
            ? null
            : _Code(base, budget).expr(d);
      } else {
        final d = p.defaultClause?.value;
        scope[name] = i < pos.length
            ? pos[i]
            : d == null
            ? null
            : _Code(base, budget).expr(d);
        i++;
      }
    }
    final inner = _Code(base.child(scope), budget, {...owned, scope});
    final key = 'fn:${body.offset}:${body.hashCode}';
    _codeGuard.add(key);
    try {
      if (body is ast.ExpressionFunctionBody) return inner.expr(body.expression);
      if (body is ast.BlockFunctionBody) {
        if (body.isAsynchronous || body.isGenerator) return unknown;
        final r = inner.block(body.block.statements);
        return r is _Return ? r.value : null;
      }
      return unknown;
    } finally {
      _codeGuard.remove(key);
    }
  }

  Object? mathCall(String name, List<Object?> a) {
    final x = a.elementAtOrNull(0), y = a.elementAtOrNull(1);
    return switch (name) {
      'max' when x is num && y is num => math.max(x, y),
      'min' when x is num && y is num => math.min(x, y),
      'pow' when x is num && y is num => math.pow(x, y),
      'sqrt' when x is num => math.sqrt(x),
      'sin' when x is num => math.sin(x),
      'cos' when x is num => math.cos(x),
      'tan' when x is num => math.tan(x),
      'asin' when x is num => math.asin(x),
      'acos' when x is num => math.acos(x),
      'atan' when x is num => math.atan(x),
      'atan2' when x is num && y is num => math.atan2(x, y),
      'exp' when x is num => math.exp(x),
      'log' when x is num => math.log(x),
      _ => unknown,
    };
  }

  Object? staticCall(String type, String name, List<Object?> pos, Map<String, Object?> named) {
    final a = pos.elementAtOrNull(0);
    switch ('$type.$name') {
      case 'int.parse' || 'int.tryParse':
        return a is String ? int.tryParse(a) : unknown;
      case 'double.parse' || 'double.tryParse':
        return a is String ? double.tryParse(a) : unknown;
      case 'num.parse' || 'num.tryParse':
        return a is String ? num.tryParse(a) : unknown;
      case 'List.generate':
        final n = a, f = pos.elementAtOrNull(1);
        if (n is! int) return unknown;
        return [
          for (var i = 0; i < n.clamp(0, 200); i++) callFn(f, [i]),
        ];
      case 'List.filled':
        final n = a;
        if (n is! int) return unknown;
        return List.filled(n.clamp(0, 200), pos.elementAtOrNull(1));
      case 'List.of' || 'List.from':
        return a is Iterable ? a.toList() : unknown;
    }
    return unknown;
  }

  /// A method on a value.
  Object? invoke(Object? recv, String name, List<Object?> pos, Map<String, Object?> named) {
    final a = pos.elementAtOrNull(0), b = pos.elementAtOrNull(1);
    if (recv is CodeClosure && name == 'call') return callFn(recv, pos, named);
    if (recv is DataObject || recv is EnumValue || recv is ClassRef) {
      final m = _method(recv, name);
      if (m != null) {
        return runFunction(
          m.parameters,
          m.body,
          pos,
          named,
          recv is ClassRef ? env.fresh(const {}) : selfOf(recv),
        );
      }
      if (name == 'toString' && recv is! ClassRef) return '$recv';
      final cls = recv is ClassRef ? ProjectData._class(recv.name) : null;
      final ctor = cls == null ? null : _constructor(cls, name);
      if (recv is ClassRef && ctor != null) {
        return DataObject(recv.name, bindFields(ctor, pos, named));
      }
      return unknown;
    }
    if (recv is SampleData) {
      // Made-up data: a list of 3 made-up items, or more made-up data.
      final items = [for (var i = 0; i < 3; i++) SampleData(recv.name)];
      return switch (name) {
        'map' => [
          for (final x in items) callFn(a, [x]),
        ],
        'where' || 'toList' || 'take' || 'skip' || 'sublist' => items,
        'any' || 'contains' => true,
        'every' => true,
        'join' => items.join(a is String ? a : ''),
        _ => SampleData(recv.name),
      };
    }
    if (recv is String) {
      switch (name) {
        case 'toUpperCase':
          return recv.toUpperCase();
        case 'toLowerCase':
          return recv.toLowerCase();
        case 'trim':
          return recv.trim();
        case 'substring':
          if (a is int && a <= recv.length) {
            return b is int ? recv.substring(a, b.clamp(a, recv.length)) : recv.substring(a);
          }
        case 'contains':
          if (a is String) return recv.contains(a);
        case 'startsWith':
          if (a is String) return recv.startsWith(a);
        case 'endsWith':
          if (a is String) return recv.endsWith(a);
        case 'split':
          if (a is String) return recv.split(a);
        case 'replaceAll':
          if (a is String && b is String) return recv.replaceAll(a, b);
        case 'padLeft':
          if (a is int) return recv.padLeft(a, b is String ? b : ' ');
        case 'padRight':
          if (a is int) return recv.padRight(a, b is String ? b : ' ');
        case 'toString':
          return recv;
        case 'compareTo':
          if (a is String) return recv.compareTo(a);
      }
      return unknown;
    }
    if (recv is num) {
      switch (name) {
        case 'toString':
          return recv.toString();
        case 'toStringAsFixed':
          if (a is int) return recv.toStringAsFixed(a);
        case 'round':
          return recv.round();
        case 'floor':
          return recv.floor();
        case 'ceil':
          return recv.ceil();
        case 'toInt':
          return recv.toInt();
        case 'toDouble':
          return recv.toDouble();
        case 'abs':
          return recv.abs();
        case 'clamp':
          if (a is num && b is num && a <= b) return recv.clamp(a, b);
        case 'compareTo':
          if (a is num) return recv.compareTo(a);
        case 'remainder':
          if (a is num && a != 0) return recv.remainder(a);
      }
      return unknown;
    }
    if (recv is bool && name == 'toString') return '$recv';
    if (recv is Map) {
      switch (name) {
        case 'containsKey':
          return recv.containsKey(a);
        case 'containsValue':
          return recv.containsValue(a);
        case 'map':
          return unknown;
      }
      return unknown;
    }
    if (recv is Set) return invoke(recv.toList(), name, pos, named);
    if (recv is List) return listCall(recv, name, pos, named);
    return unknown;
  }

  Object? listCall(List<Object?> l, String name, List<Object?> pos, Map<String, Object?> named) {
    final a = pos.elementAtOrNull(0), b = pos.elementAtOrNull(1);
    bool test(Object? x) => callFn(a, [x]) == true;
    switch (name) {
      case 'map':
        return [
          for (final x in l) callFn(a, [x]),
        ];
      case 'where':
        return [
          for (final x in l)
            if (test(x)) x,
        ];
      case 'any':
        return l.any(test);
      case 'every':
        return l.every(test);
      case 'firstWhere':
        for (final x in l) {
          if (test(x)) return x;
        }
        return named['orElse'] == null ? unknown : callFn(named['orElse'], const []);
      case 'indexWhere':
        return l.indexWhere(test);
      case 'expand':
        return [
          for (final x in l)
            if (callFn(a, [x]) case final Iterable<Object?> r) ...r,
        ];
      case 'fold':
        var acc = a;
        for (final x in l) {
          acc = callFn(b, [acc, x]);
          if (identical(acc, unknown)) return unknown;
        }
        return acc;
      case 'reduce':
        if (l.isEmpty) return unknown;
        var acc = l.first;
        for (final x in l.skip(1)) {
          acc = callFn(a, [acc, x]);
          if (identical(acc, unknown)) return unknown;
        }
        return acc;
      case 'join':
        if (l.any((x) => identical(x, unknown))) return unknown;
        return l.join(a is String ? a : '');
      case 'contains':
        return l.contains(a);
      case 'indexOf':
        return l.indexOf(a);
      case 'take':
        if (a is int) return l.take(a).toList();
      case 'skip':
        if (a is int) return l.skip(a).toList();
      case 'sublist':
        if (a is int && a <= l.length) {
          return l.sublist(a, b is int ? b.clamp(a, l.length) : null);
        }
      case 'elementAt':
        if (a is int && a >= 0 && a < l.length) return l[a];
      case 'toList' || 'toSet':
        return [...l];
      case 'asMap':
        return l.asMap();
      case 'followedBy':
        if (a is Iterable) return [...l, ...a];
      case 'whereType':
        return l;
      case 'cast':
        return l;
    }
    return unknown;
  }

  // --------------------------------------------------------- statements

  /// Runs [sts]; a [_Return], [_Break] or [_Continue] when one stops them.
  Object? block(List<ast.Statement> sts) {
    for (final st in sts) {
      final r = statement(st);
      if (r != null) return r;
    }
    return null;
  }

  Object? statement(ast.Statement st) {
    _tick();
    switch (st) {
      case ast.VariableDeclarationStatement():
        final scope = owned.isEmpty ? null : env.vars;
        for (final v in st.variables.variables) {
          final init = v.initializer;
          final value = init == null ? unknown : expr(init);
          if (scope != null && owned.contains(scope)) scope[v.name.lexeme] = value;
        }
      case ast.ExpressionStatement():
        expr(st.expression);
      case ast.IfStatement():
        if (st.caseClause != null) return null;
        // Unknown conditions take the "else" branch (the common state).
        final c = expr(st.expression);
        if (c == true) return nested(st.thenStatement);
        final e = st.elseStatement;
        if (e != null) return nested(e);
      case ast.Block():
        return nested(st);
      case ast.ReturnStatement():
        final e = st.expression;
        return _Return(e == null ? null : expr(e));
      case ast.BreakStatement():
        return const _Break();
      case ast.ContinueStatement():
        return const _Continue();
      case ast.ForStatement():
        Object? out;
        loop(st.forLoopParts, (inner) {
          final r = inner.nested(st.body);
          if (r is _Return) out = r;
          return r is! _Return && r is! _Break;
        });
        return out;
      case ast.SwitchStatement():
        final v = expr(st.expression);
        if (identical(v, unknown)) return null;
        var hit = false;
        for (final m in st.members) {
          if (!hit) {
            hit = switch (m) {
              ast.SwitchCase() => equal(expr(m.expression), v) == true,
              ast.SwitchPatternCase() => matches(m.guardedPattern.pattern, v),
              ast.SwitchDefault() => true,
            };
          }
          if (!hit) continue;
          final r = block(m.statements);
          if (r is _Break) return null;
          if (r != null) return r;
          if (m.statements.isNotEmpty) return null;
        }
      default:
    }
    return null;
  }

  /// Runs [st] in a scope of its own.
  Object? nested(ast.Statement st) {
    final scope = <String, Object?>{};
    final inner = _Code(env.child(scope), budget, {...owned, scope});
    return st is ast.Block ? inner.block(st.statements) : inner.statement(st);
  }

  /// Runs a `for` loop ([body] gets the loop's scope and returns false to
  /// stop), at most 200 times.
  void loop(ast.ForLoopParts parts, bool Function(_Code inner) body) {
    final scope = <String, Object?>{};
    final inner = _Code(env.child(scope), budget, {...owned, scope});
    var n = 0;
    switch (parts) {
      case ast.ForEachPartsWithDeclaration():
        final it = inner.expr(parts.iterable);
        final items = it is SampleData ? [for (var i = 0; i < 3; i++) SampleData(it.name)] : it;
        if (items is! Iterable) return;
        for (final x in items) {
          if (++n > 200) return;
          scope[parts.loopVariable.name.lexeme] = x;
          if (!body(inner)) return;
        }
      case ast.ForPartsWithDeclarations():
        for (final v in parts.variables.variables) {
          final init = v.initializer;
          scope[v.name.lexeme] = init == null ? null : inner.expr(init);
        }
        while (++n <= 200) {
          final c = parts.condition;
          if (c != null && inner.expr(c) != true) return;
          if (!body(inner)) return;
          for (final u in parts.updaters) {
            inner.expr(u);
          }
        }
      default:
    }
  }

  /// The local scope (created by this run) that holds [name].
  Map<String, Object?>? _scopeOf(String name) {
    EvalEnv? e = env;
    while (e != null) {
      if (e.vars.containsKey(name)) return owned.contains(e.vars) ? e.vars : null;
      e = e.parent;
    }
    return null;
  }

  Object? assign(ast.AssignmentExpression e) {
    final lhs = e.leftHandSide;
    if (lhs is! ast.SimpleIdentifier) return unknown;
    final scope = _scopeOf(lhs.name);
    final op = e.operator.lexeme;
    final old = scope?[lhs.name];
    Object? value;
    switch (op) {
      case '=':
        value = expr(e.rightHandSide);
      case '??=':
        value = old == null || identical(old, unknown) ? expr(e.rightHandSide) : old;
      default:
        final r = expr(e.rightHandSide);
        value = (old is num && r is num)
            ? switch (op) {
                '+=' => old + r,
                '-=' => old - r,
                '*=' => old * r,
                _ => unknown,
              }
            : (op == '+=' && old is String && r is String ? old + r : unknown);
    }
    if (scope != null) scope[lhs.name] = value;
    return value;
  }

  Object? step(ast.Expression target, int by, {bool prefix = false}) {
    if (target is! ast.SimpleIdentifier) return unknown;
    final scope = _scopeOf(target.name);
    final old = scope?[target.name];
    if (scope == null || old is! num) return unknown;
    scope[target.name] = old + by;
    return prefix ? old + by : old;
  }
}

const _missing = _Missing();

class _Missing {
  const _Missing();
}

bool _isUpper(String s) => s.isNotEmpty && s.codeUnitAt(0) >= 65 && s.codeUnitAt(0) <= 90;

/// Members of the new value kinds for [_property] (records, project
/// objects, enums, lists, maps…): [_missing] when not one of them.
Object? _memberOf(Object? v, String name, EvalEnv env) {
  if (v is! RecordValue &&
      v is! DataObject &&
      v is! EnumValue &&
      v is! ClassRef &&
      v is! SelfRef &&
      v is! MapEntry &&
      v is! Map &&
      v is! List &&
      v is! Set &&
      v is! num) {
    return _missing;
  }
  try {
    return _Code(env, _Budget()).memberOrMissing(v, name);
  } catch (_) {
    return unknown;
  }
}
