import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Page/component parameters, edited like FlutterFlow's "Parameters": a
/// constructor parameter (`this.x`) plus its `final` field. New ones are
/// optional (nullable) unless marked required.

ClassDeclaration? _class(CompilationUnit unit, String name) => unit.declarations
    .whereType<ClassDeclaration>()
    .where((c) => c.namePart.typeName.lexeme == name)
    .firstOrNull;

ConstructorDeclaration? _ctor(ClassDeclaration c) =>
    c.body.members.whereType<ConstructorDeclaration>().where((m) => m.name == null).firstOrNull;

/// `int` → `int?`; already-nullable types and `dynamic` stay.
String nullableType(String type) {
  final t = type.trim();
  return t.endsWith('?') || t == 'dynamic' || t == 'Object?' ? t : '$t?';
}

/// Adds `this.name` (`required this.name` when [required]) to [className]'s
/// unnamed constructor and a `final type name;` field. Null when the class
/// is missing or already has [name].
String? addParam(
  String source,
  String className, {
  required String name,
  required String type,
  bool required = false,
  String? defaultValue,
}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final c = _class(unit, className);
  if (c == null) return null;
  // With a default value the field is never null.
  final fieldType = required || defaultValue != null ? type.trim() : nullableType(type);
  final hasMember = c.body.members.any(
    (m) => m is FieldDeclaration && m.fields.variables.any((v) => v.name.lexeme == name),
  );
  final ctor = _ctor(c);
  if (hasMember || (ctor?.parameters.parameters.any((p) => p.name?.lexeme == name) ?? false)) {
    return null;
  }
  final param =
      '${required ? 'required ' : ''}this.$name${defaultValue == null ? '' : ' = $defaultValue'}';
  final field = '\n\n  final $fieldType $name;';
  final edits = <(int, int, String)>[];
  if (ctor == null) {
    // No constructor: `const X({super.key, this.name});` at the class top.
    final at = (c.body as BlockClassBody).leftBracket.end;
    edits.add((at, at, '\n  const $className({super.key, $param});$field\n'));
  } else {
    final list = ctor.parameters;
    final right = list.rightDelimiter;
    if (right != null && right.lexeme == '}') {
      // Inside the named group, after the last parameter.
      final last = list.parameters.last;
      final next = last.endToken.next!;
      final at = next.lexeme == ',' ? next.end : last.end;
      edits.add((at, at, next.lexeme == ',' ? ' $param,' : ', $param'));
    } else if (right == null) {
      // Only positional parameters (or none): open a named group.
      final at = list.rightParenthesis.offset;
      final params = list.parameters;
      final sep = params.isEmpty ? '' : (params.last.endToken.next!.lexeme == ',' ? ' ' : ', ');
      edits.add((at, at, '$sep{$param}'));
    } else {
      return null; // `[optional positional]`: not mixed with named ones.
    }
    // After the last field (FlutterFlow keeps them together), else the ctor.
    final fields = c.body.members.whereType<FieldDeclaration>().where((f) => !f.isStatic);
    final at = fields.isEmpty ? ctor.end : fields.last.end;
    edits.add((at, at, fields.isEmpty ? field : field.replaceFirst('\n\n', '\n')));
  }
  var out = source;
  for (final (s, e, t) in edits.reversed) {
    out = out.replaceRange(s, e, t);
  }
  return out;
}

/// Removes [name] from [className]'s constructor, its field and any
/// `: this.name = …` initializer. Null when not found.
String? removeParam(String source, String className, String name) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final c = _class(unit, className);
  final ctor = c == null ? null : _ctor(c);
  if (c == null || ctor == null) return null;
  final p = ctor.parameters.parameters.where((x) => x.name?.lexeme == name).firstOrNull;
  if (p == null) return null;
  final edits = <(int, int)>[];
  edits.add(_withComma(source, p.offset, p.end));
  final inits = ctor.initializers;
  for (var i = 0; i < inits.length; i++) {
    final x = inits[i];
    if (x is ConstructorFieldInitializer && x.fieldName.name == name) {
      if (inits.length == 1) {
        // ` : this.x = x ?? false` → drop the colon too.
        edits.add((ctor.separator!.offset, x.end));
      } else {
        edits.add(_withComma(source, x.offset, x.end, before: i == inits.length - 1));
      }
    }
  }
  for (final m in c.body.members) {
    if (m is FieldDeclaration && m.fields.variables.any((v) => v.name.lexeme == name)) {
      if (m.fields.variables.length != 1) return null;
      edits.add(_line(source, m.offset, m.end));
    }
  }
  edits.sort((a, b) => b.$1.compareTo(a.$1));
  var out = source;
  for (final (s, e) in edits) {
    out = out.replaceRange(s, e, '');
  }
  return out;
}

/// [s, e) plus the comma after it (or before it, for the last item).
(int, int) _withComma(String src, int s, int e, {bool before = false}) {
  if (!before) {
    var j = e;
    while (j < src.length && (src[j] == ' ' || src[j] == '\n' || src[j] == '\r')) {
      j++;
    }
    if (j < src.length && src[j] == ',') {
      j++;
      while (j < src.length && (src[j] == ' ' || src[j] == '\t')) {
        j++;
      }
      // The whole line when the item was alone on it.
      final ls = src.lastIndexOf('\n', s - 1) + 1;
      if (src.substring(ls, s).trim().isEmpty && j < src.length && src[j] == '\n' ||
          src.substring(ls, s).trim().isEmpty && src.startsWith('\r\n', j)) {
        return (ls, j + (src[j] == '\r' ? 2 : 1));
      }
      return (s, j);
    }
  }
  var i = s;
  while (i > 0 && (src[i - 1] == ' ' || src[i - 1] == '\n' || src[i - 1] == '\r')) {
    i--;
  }
  if (i > 0 && src[i - 1] == ',') return (i - 1, e);
  return (s, e);
}

/// [s, e) widened to whole lines when nothing else is on them.
(int, int) _line(String src, int s, int e) {
  final ls = src.lastIndexOf('\n', s - 1) + 1;
  var le = src.indexOf('\n', e);
  if (le < 0) le = src.length;
  if (src.substring(ls, s).trim().isNotEmpty || src.substring(e, le).trim().isNotEmpty) {
    return (s, e);
  }
  // Also one blank line before, so no double gap remains.
  var start = ls;
  final prev = src.lastIndexOf('\n', ls - 2) + 1;
  if (ls > 0 && src.substring(prev, ls).trim().isEmpty) start = prev;
  return (start, le < src.length ? le + 1 : le);
}

/// Whether [className]'s file reads `widget.name` / `widget!.name` or the
/// field directly inside the widget class.
bool usesParam(String source, String name) =>
    RegExp('widget!?\\.${RegExp.escape(name)}\\b').hasMatch(source);

/// `required this.x` → `this.x` for a nullable [type], or
/// `this.x = [def]` otherwise. Null when not found.
String? makeOptional(String classSource, String name, String? type, String def) {
  final re = RegExp('required\\s+this\\.${RegExp.escape(name)}\\b');
  final m = re.firstMatch(classSource);
  if (m == null) return null;
  final nullable = type != null && (type.endsWith('?') || type == 'dynamic');
  return classSource.replaceRange(m.start, m.end, nullable ? 'this.$name' : 'this.$name = $def');
}

// ---------------------------------------------------------------- FlutterFlow

/// FlutterFlow's `ParamType` and `isList` for a Dart type, or null when the
/// type has no simple route serialisation.
(String, bool)? ffParamType(String? type) {
  if (type == null) return null;
  var t = type.trim();
  if (t.endsWith('?')) t = t.substring(0, t.length - 1);
  var list = false;
  final m = RegExp(r'^List<(.+)>$').firstMatch(t);
  if (m != null) {
    list = true;
    t = m.group(1)!.trim();
    if (t.endsWith('?')) t = t.substring(0, t.length - 1);
  }
  const known = {'String', 'int', 'double', 'bool', 'DateTime', 'Color', 'LatLng'};
  if (known.contains(t)) return (t, list);
  if (t == 'dynamic') return ('JSON', list);
  if (t.endsWith('Row')) return ('SupabaseRow', list);
  return null;
}

String _getParam(String name, (String, bool) t, String? rowClass) {
  final (type, list) = t;
  final extra = [
    if (list) 'isList: true',
    if (type == 'SupabaseRow' && rowClass != null) 'structBuilder: (data) => $rowClass(data)',
  ];
  return "$name: params.getParam${type == 'SupabaseRow' && rowClass != null ? '<$rowClass>' : ''}("
      "'$name', ParamType.$type${extra.map((e) => ', $e').join()}),";
}

FunctionExpression? _routeBuilder(CompilationUnit unit, String widget) {
  FunctionExpression? found;
  unit.accept(_RouteFinder(widget, (f) => found ??= f));
  return found;
}

class _RouteFinder extends RecursiveAstVisitor<void> {
  _RouteFinder(this.widget, this.onFound);
  final String widget;
  final void Function(FunctionExpression) onFound;

  @override
  void visitNamedArgument(NamedArgument node) {
    final f = node.argumentExpression;
    if (node.name.lexeme == 'builder' &&
        f is FunctionExpression &&
        f.body is ExpressionFunctionBody) {
      final e = (f.body as ExpressionFunctionBody).expression;
      final name = switch (e) {
        InstanceCreationExpression() => e.constructorName.type.name.lexeme,
        MethodInvocation() when e.target == null => e.methodName.name,
        _ => null,
      };
      if (name == widget) onFound(f);
    }
    super.visitNamedArgument(node);
  }
}

/// Adds `name: params.getParam('name', ParamType.X)` to the FlutterFlow route
/// that builds [widget] in nav.dart. Unchanged when the route is missing,
/// already passes it or the type isn't serialisable.
String ffAddRouteParam(String nav, String widget, String name, String? type) {
  final t = ffParamType(type);
  if (t == null) return nav;
  final unit = parseString(content: nav, throwIfDiagnostics: false).unit;
  final f = _routeBuilder(unit, widget);
  if (f == null) return nav;
  final e = (f.body as ExpressionFunctionBody).expression;
  final args = switch (e) {
    InstanceCreationExpression() => e.argumentList,
    MethodInvocation() => e.argumentList,
    _ => null,
  };
  if (args == null) return nav;
  if (args.arguments.any((a) => a is NamedArgument && a.name.lexeme == name)) return nav;
  var row = type?.replaceAll('?', '').trim();
  if (row != null && row.startsWith('List<')) row = row.substring(5, row.length - 1);
  final code = _getParam(name, t, row);
  final at = args.rightParenthesis.offset;
  final last = args.arguments.lastOrNull;
  final comma = last == null || last.endToken.next!.lexeme == ',' ? '' : ',';
  return nav.replaceRange(at, at, '$comma$code');
}

/// Removes `name:` from the FlutterFlow route that builds [widget].
String ffRemoveRouteParam(String nav, String widget, String name) {
  final unit = parseString(content: nav, throwIfDiagnostics: false).unit;
  final f = _routeBuilder(unit, widget);
  if (f == null) return nav;
  final e = (f.body as ExpressionFunctionBody).expression;
  final args = switch (e) {
    InstanceCreationExpression() => e.argumentList,
    MethodInvocation() => e.argumentList,
    _ => null,
  };
  final a = args?.arguments.where((a) => a is NamedArgument && a.name.lexeme == name).firstOrNull;
  if (a == null) return nav;
  final (s, end) = _withComma(nav, a.offset, a.end);
  return nav.replaceRange(s, end, '');
}

/// Values a FlutterFlow named navigation passes in `queryParameters:
/// {'x': serializeParam(value, ParamType.T)}.withoutNulls` (in [extra], the
/// navigation's other arguments), as `x: value` like a constructor call.
String ffQueryArgs(String extra) {
  final map = _queryMap(extra);
  if (map == null) return '';
  return [
    for (final el in map.elements)
      if (el is MapLiteralEntry && el.key is SimpleStringLiteral)
        '${(el.key as SimpleStringLiteral).value}: ${_serialized(el.value)}',
  ].join(', ');
}

String _serialized(Expression v) {
  if (v is MethodInvocation &&
      v.methodName.name == 'serializeParam' &&
      v.argumentList.arguments.isNotEmpty) {
    return v.argumentList.arguments.first.toSource();
  }
  return v.toSource();
}

SetOrMapLiteral? _queryMap(String extra) {
  final call = _call(extra);
  if (call == null) return null;
  for (final a in call.argumentList.arguments) {
    if (a is NamedArgument && a.name.lexeme == 'queryParameters') {
      var v = a.argumentExpression;
      if (v is PropertyAccess && v.propertyName.name == 'withoutNulls') v = v.target!;
      if (v is SetOrMapLiteral) return v;
    }
  }
  return null;
}

/// [extra] with its `queryParameters:` rebuilt from [args] (`x: value, …`)
/// and the page's parameter [types].
String ffSetQueryArgs(String extra, List<(String, String)> args, Map<String, String?> types) {
  final entries = [
    for (final (n, v) in args)
      () {
        final t = ffParamType(types[n]) ?? ('String', false);
        return "'$n': serializeParam($v, ParamType.${t.$1}${t.$2 ? ', isList: true' : ''})";
      }(),
  ];
  final q = entries.isEmpty ? '' : 'queryParameters: {${entries.join(', ')}}.withoutNulls';
  final parts = extra.trim().isEmpty
      ? const <String>[]
      : _topLevelArgs(extra).where((a) => !a.startsWith('queryParameters:'));
  bool isNamed(String a) => RegExp(r'^\w+\s*:(?!:)').hasMatch(a);
  // Positional ones (`context.mounted`) first, then the map, then the rest.
  final all = [...parts.where((a) => !isNamed(a)), if (q.isNotEmpty) q, ...parts.where(isNamed)];
  return all.where((a) => a.trim().isNotEmpty).join(', ');
}

/// Top-level arguments of [code] (`a, b: c`), as written.
List<String> _topLevelArgs(String code) {
  final call = _call(code);
  return call == null ? [code] : [for (final a in call.argumentList.arguments) a.toSource()];
}

MethodInvocation? _call(String args) {
  final unit = parseString(content: 'final __x = f($args);', throwIfDiagnostics: false).unit;
  final decl = unit.declarations.firstOrNull;
  if (decl is! TopLevelVariableDeclaration) return null;
  final call = decl.variables.variables.single.initializer;
  return call is MethodInvocation ? call : null;
}
