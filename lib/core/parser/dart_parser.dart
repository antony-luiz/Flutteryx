import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

import '../model/loom_expr.dart';
import '../model/loom_node.dart';
import '../schema/widget_schema.dart';

/// Parses one Dart file into [ParsedFile]. Pure and synchronous: callers run
/// it in an isolate when parsing many files.
///
/// [projectWidgets] are widget class names declared anywhere in the project
/// (used to tag [LoomNodeKind.customWidget]).
ParsedFile parseDartFile(String path, String source, {Set<String> projectWidgets = const {}}) {
  final result = parseString(content: source, throwIfDiagnostics: false);
  final unit = result.unit;
  final problems = [
    for (final e in result.errors)
      if (e.severity.name.toLowerCase() == 'error')
        SyntaxProblem(
          e.message,
          e.offset,
          result.lineInfo.getLocation(e.offset).lineNumber,
          result.lineInfo.getLocation(e.offset).columnNumber,
        ),
  ];

  final imports = <String>[];
  for (final d in unit.directives) {
    if (d is ImportDirective) {
      final uri = d.uri.stringValue;
      if (uri != null) imports.add(uri);
    }
  }

  final classDecls = <String, ClassDeclaration>{};
  for (final d in unit.declarations) {
    if (d is ClassDeclaration) classDecls[d.namePart.typeName.lexeme] = d;
  }
  final localWidgets = {
    ...projectWidgets,
    for (final e in classDecls.entries)
      if (_widgetKind(e.value) != null) e.key,
  };

  final classes = <WidgetClassInfo>[];
  for (final entry in classDecls.entries) {
    final kind = _widgetKind(entry.value);
    if (kind == null) continue;
    final name = entry.key;
    final widgetClass = entry.value;
    ClassDeclaration buildClass = widgetClass;
    String? stateName;
    if (kind == 'stateful') {
      // Find `class _XState extends State<X>`.
      for (final c in classDecls.values) {
        final sup = c.extendsClause?.superclass;
        if (sup != null && sup.name.lexeme == 'State' && sup.typeArguments?.arguments.length == 1) {
          final arg = sup.typeArguments!.arguments.first;
          if (arg is NamedType && arg.name.lexeme == name) {
            buildClass = c;
            stateName = c.namePart.typeName.lexeme;
            break;
          }
        }
      }
    }
    final builder = _TreeBuilder(
      path: path,
      source: source,
      projectWidgets: localWidgets,
      methods: _methods(buildClass),
    );
    LoomNode? root;
    SourceSpan? bodySpan;
    final build = builder.methods['build'];
    if (build != null) {
      bodySpan = SourceSpan(build.body.offset, build.body.length);
      final ret = _returnedExpression(build.body);
      if (ret != null) root = builder.node(ret, name, null);
    }
    classes.add(
      WidgetClassInfo(
        name: name,
        file: path,
        isStateful: kind == 'stateful',
        span: SourceSpan(widgetClass.offset, widgetClass.length),
        root: root,
        buildBodySpan: bodySpan,
        stateClassName: stateName,
        fields: _fields(widgetClass),
        params: _params(widgetClass),
        constants: {..._constants(source, widgetClass), ..._constants(source, buildClass)},
        stateValues: kind == 'stateful' && buildClass != widgetClass
            ? _stateValues(source, buildClass)
            : const {},
        buildPrelude: build == null ? '' : _bodyPrelude(source, build.body),
      ),
    );
  }

  return ParsedFile(
    path: path,
    source: source,
    classes: classes,
    syntaxErrors: problems,
    imports: imports,
    declarations: _declarations(source, unit),
  );
}

/// Quick pass collecting widget class names (for [parseDartFile]'s
/// `projectWidgets`).
Set<String> collectWidgetClassNames(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  return {
    for (final d in unit.declarations)
      if (d is ClassDeclaration && _widgetKind(d) != null) d.namePart.typeName.lexeme,
  };
}

/// Parses a standalone expression (used to validate user-typed code and to
/// decode values typed in expression fields).
LoomExpr? parseExpression(String code) {
  final wrapped = 'final __x = $code;';
  final result = parseString(content: wrapped, throwIfDiagnostics: false);
  if (result.errors.any((e) => e.severity.name.toLowerCase() == 'error')) return null;
  final decl = result.unit.declarations.single as TopLevelVariableDeclaration;
  final init = decl.variables.variables.single.initializer;
  if (init == null) return null;
  return exprFromAst(init, wrapped, offsetShift: -'final __x = '.length);
}

/// The parts of a null-aware expression, so the canvas can show it:
/// `x!` → (x, null) and `a ?? b` → (a, b). Null for anything else.
(String, String?)? nullAwareParts(String code) {
  final wrapped = 'final __x = $code;';
  final result = parseString(content: wrapped, throwIfDiagnostics: false);
  if (result.errors.any((e) => e.severity.name.toLowerCase() == 'error')) return null;
  final decl = result.unit.declarations.single as TopLevelVariableDeclaration;
  var init = decl.variables.variables.single.initializer;
  while (init is ParenthesizedExpression) {
    init = init.expression;
  }
  String src(AstNode n) => wrapped.substring(n.offset, n.end);
  if (init is PostfixExpression && init.operator.lexeme == '!') return (src(init.operand), null);
  if (init is BinaryExpression && init.operator.lexeme == '??') {
    return (src(init.leftOperand), src(init.rightOperand));
  }
  return null;
}

/// Returns null when [code] parses as a sequence of statements; otherwise
/// the first error message.
String? validateStatements(String code) {
  final wrapped = 'void __f() {\n$code\n}';
  final result = parseString(content: wrapped, throwIfDiagnostics: false);
  for (final e in result.errors) {
    if (e.severity.name.toLowerCase() == 'error') return e.message;
  }
  return null;
}

String? _widgetKind(ClassDeclaration c) {
  final sup = c.extendsClause?.superclass.name.lexeme;
  if (sup == 'StatelessWidget') return 'stateless';
  if (sup == 'StatefulWidget') return 'stateful';
  return null;
}

Map<String, MethodDeclaration> _methods(ClassDeclaration c) => {
  for (final m in c.body.members)
    if (m is MethodDeclaration) m.name.lexeme: m,
};

Map<String, String> _constants(String source, ClassDeclaration? c) => {
  if (c != null)
    for (final m in c.body.members)
      if (m is FieldDeclaration && m.isStatic && (m.fields.isConst || m.fields.isFinal))
        for (final v in m.fields.variables)
          if (v.initializer != null)
            v.name.lexeme: source.substring(v.initializer!.offset, v.initializer!.end),
};

/// Starting values of the State's own fields (`int _level = 1;`) and of
/// plain assignments at the top of `initState` (`_name = 'Ana';`), as code.
Map<String, String> _stateValues(String source, ClassDeclaration c) {
  final out = <String, String>{};
  for (final m in c.body.members) {
    if (m is FieldDeclaration && !m.isStatic) {
      for (final v in m.fields.variables) {
        var init = v.initializer;
        // `AnimationController(...)..repeat()`: the object, not the cascade.
        if (init is CascadeExpression) init = init.target;
        if (init != null) out[v.name.lexeme] = source.substring(init.offset, init.end);
      }
    }
  }
  for (final m in c.body.members) {
    if (m is! MethodDeclaration || m.name.lexeme != 'initState') continue;
    final body = m.body;
    if (body is! BlockFunctionBody) continue;
    for (final st in body.block.statements) {
      if (st is! ExpressionStatement) continue;
      final e = st.expression;
      if (e is AssignmentExpression &&
          e.operator.lexeme == '=' &&
          e.leftHandSide is SimpleIdentifier) {
        final name = (e.leftHandSide as SimpleIdentifier).name;
        out[name] = source.substring(e.rightHandSide.offset, e.rightHandSide.end);
      }
    }
  }
  return out;
}

List<String> _fields(ClassDeclaration c) => [
  for (final m in c.body.members)
    if (m is FieldDeclaration)
      for (final v in m.fields.variables) v.name.lexeme,
];

List<WidgetParam> _params(ClassDeclaration c) {
  // Types of `this.x` parameters come from the field declarations.
  final fieldTypes = {
    for (final m in c.body.members)
      if (m is FieldDeclaration && m.fields.type != null)
        for (final v in m.fields.variables) v.name.lexeme: m.fields.type!.toSource(),
  };
  for (final m in c.body.members) {
    if (m is ConstructorDeclaration && m.name == null) {
      return [
        for (final p in m.parameters.parameters)
          if (p.name != null && p.name!.lexeme != 'key')
            WidgetParam(
              p.name!.lexeme,
              isNamed: p.isNamed,
              defaultSource: p.defaultClause?.value.toSource(),
              isRequired: p.isRequired,
              type: _paramType(p) ?? fieldTypes[p.name!.lexeme],
            ),
      ];
    }
  }
  return const [];
}

String? _paramType(FormalParameter p) => p.type?.toSource();

/// The statements of a block body before its last top-level `return`
/// (empty for `=> x` and when there are none).
String _bodyPrelude(String source, FunctionBody body) {
  if (body is! BlockFunctionBody) return '';
  final sts = body.block.statements;
  final ret = sts.reversed.whereType<ReturnStatement>().firstOrNull;
  if (ret == null || identical(sts.first, ret)) return '';
  return source.substring(sts.first.offset, ret.offset);
}

/// Code of each top-level declaration by name (see [ParsedFile.declarations]).
Map<String, String> _declarations(String source, CompilationUnit unit) {
  final out = <String, String>{};
  String src(AstNode n) => source.substring(n.offset, n.end);
  for (final d in unit.declarations) {
    switch (d) {
      case ClassDeclaration():
        out[d.namePart.typeName.lexeme] = src(d);
      case EnumDeclaration():
        out[d.namePart.typeName.lexeme] = src(d);
      case FunctionDeclaration():
        out[d.name.lexeme] = src(d);
      case TopLevelVariableDeclaration():
        for (final v in d.variables.variables) {
          out[v.name.lexeme] = src(d);
        }
      default:
    }
  }
  return out;
}

/// The widget expression a function body returns: `=> X` or the last
/// top-level `return X;` of a block.
Expression? _returnedExpression(FunctionBody body) {
  if (body is ExpressionFunctionBody) return body.expression;
  if (body is BlockFunctionBody) {
    for (final s in body.block.statements.reversed) {
      if (s is ReturnStatement) return s.expression;
    }
  }
  return null;
}

bool _isUpper(String s) => s.isNotEmpty && s.codeUnitAt(0) >= 65 && s.codeUnitAt(0) <= 90;

class _TreeBuilder {
  _TreeBuilder({
    required this.path,
    required this.source,
    required this.projectWidgets,
    required this.methods,
  });

  final String path;
  final String source;
  final Set<String> projectWidgets;
  final Map<String, MethodDeclaration> methods;
  final _helperStack = <String>[];

  SourceSpan _span(AstNode n) => SourceSpan(n.offset, n.length);
  String _src(AstNode n) => source.substring(n.offset, n.end);

  LoomNode _opaque(AstNode n, String id) => LoomNode(
    id: id,
    kind: LoomNodeKind.opaque,
    type: '</>',
    span: _span(n),
    file: path,
    source: _src(n),
    isCollectionElement: n is CollectionElement && n is! Expression,
  );

  /// Builds the node for a collection element (list item).
  LoomNode element(CollectionElement e, String id) {
    if (e is Expression) return node(e, id, null);
    if (e is IfElement) {
      final cond = _src(e.expression);
      return _withParents(
        LoomNode(
          id: id,
          kind: LoomNodeKind.conditional,
          type: 'if',
          label: cond,
          conditionSpan: _span(e.expression),
          isCollectionElement: true,
          span: _span(e),
          file: path,
          source: _src(e),
          slots: [
            LoomSlot(name: 'then', multi: false, children: [element(e.thenElement, '$id/then')]),
            if (e.elseElement != null)
              LoomSlot(name: 'else', multi: false, children: [element(e.elseElement!, '$id/else')]),
          ],
        ),
      );
    }
    if (e is ForElement) {
      final parts = e.forLoopParts;
      return _withParents(
        LoomNode(
          id: id,
          kind: LoomNodeKind.loop,
          type: 'for',
          label: _src(parts),
          isCollectionElement: true,
          span: _span(e),
          file: path,
          source: _src(e),
          slots: [
            LoomSlot(name: 'body', multi: false, children: [element(e.body, '$id/body')]),
          ],
        ),
      );
    }
    if (e is SpreadElement) {
      final loop = _mapLoop(e.expression, id, outer: e);
      if (loop != null) return loop;
    }
    return _opaque(e, id);
  }

  /// Builds the node for a widget-valued expression.
  LoomNode node(Expression e, String id, String? slotName) {
    if (e is ParenthesizedExpression) return node(e.expression, id, slotName);

    if (e is InstanceCreationExpression) {
      final name = creationName(e);
      return _widget(
        e,
        id,
        name,
        e.argumentList,
        isConst: e.isConst,
        constKeyword: e.keyword?.keyword == Keyword.CONST ? e.keyword : null,
      );
    }

    if (e is MethodInvocation) {
      final target = e.target;
      final method = e.methodName.name;
      // FlutterFlow animations: `Row(...).animateOnPageLoad(...)`. The node is
      // the widget, but its span covers the whole chain so moving/removing
      // keeps the code valid.
      if (target != null && _widgetExtensions.contains(method)) {
        final inner = node(target, id, slotName);
        if (inner.kind != LoomNodeKind.opaque) {
          // animationsMap['containerOnPageLoadAnimation']!
          var arg = e.argumentList.arguments.firstOrNull?.argumentExpression;
          if (arg is PostfixExpression) arg = arg.operand;
          final idx = arg is IndexExpression ? arg.index : null;
          final key = idx is SimpleStringLiteral ? idx.value : null;
          return _withParents(
            inner.withSpan(_span(e), _src(e), animation: NodeAnimation(method, key)),
          );
        }
      }
      if (target == null && _isUpper(method)) {
        return _widget(e, id, method, e.argumentList);
      }
      if (target is SimpleIdentifier &&
          _isUpper(target.name) &&
          !valueTypes.contains(target.name)) {
        return _widget(e, id, '${target.name}.$method', e.argumentList);
      }
      // Project widget behind an import prefix: `custom_widgets.MyMap(...)`.
      if (target is SimpleIdentifier && _isUpper(method) && projectWidgets.contains(method)) {
        return _widget(e, id, '${target.name}.$method', e.argumentList);
      }
      if (target == null) {
        final helper = _helper(e, id, method);
        if (helper != null) return helper;
        // Top-level wrapper functions such as FlutterFlow's
        // `wrapWithModel(model: ..., child: X)`.
        final hasChild = e.argumentList.arguments.any(
          (a) => a is NamedArgument && a.name.lexeme == 'child',
        );
        if (hasChild) return _widget(e, id, method, e.argumentList);
      }
      final loop = _mapLoop(e, id, outer: e);
      if (loop != null) return loop;
    }

    if (e is ConditionalExpression) {
      return _withParents(
        LoomNode(
          id: id,
          kind: LoomNodeKind.conditional,
          type: '?:',
          label: _src(e.condition),
          conditionSpan: _span(e.condition),
          span: _span(e),
          file: path,
          source: _src(e),
          slots: [
            LoomSlot(
              name: 'then',
              multi: false,
              children: [node(e.thenExpression, '$id/then', null)],
            ),
            LoomSlot(
              name: 'else',
              multi: false,
              children: [node(e.elseExpression, '$id/else', null)],
            ),
          ],
        ),
      );
    }

    return _opaque(e, id);
  }

  /// `items.map((e) => W).toList()` / `...items.map((e) => W)`.
  LoomNode? _mapLoop(Expression e, String id, {required AstNode outer}) {
    var inv = e;
    if (inv is MethodInvocation &&
        inv.methodName.name == 'toList' &&
        inv.target is MethodInvocation) {
      inv = inv.target!;
    }
    if (inv is! MethodInvocation || inv.methodName.name != 'map') return null;
    final args = inv.argumentList.arguments;
    if (args.length != 1 || args.first is! FunctionExpression) return null;
    final fn = args.first as FunctionExpression;
    final ret = _returnedExpression(fn.body);
    if (ret == null) return null;
    final param = fn.parameters?.parameters.firstOrNull?.name?.lexeme ?? '_';
    return _withParents(
      LoomNode(
        id: id,
        kind: LoomNodeKind.loop,
        type: 'for',
        label: '$param in ${inv.target == null ? '?' : _src(inv.target!)}',
        isCollectionElement: outer is SpreadElement,
        span: _span(outer),
        file: path,
        source: _src(outer),
        slots: [
          LoomSlot(name: 'body', multi: false, children: [node(ret, '$id/body', null)]),
        ],
      ),
    );
  }

  LoomNode? _helper(MethodInvocation e, String id, String method) {
    final decl = methods[method];
    if (decl == null || _helperStack.contains(method)) {
      return null;
    }
    final ret = _returnedExpression(decl.body);
    _helperStack.add(method);
    try {
      return _withParents(
        LoomNode(
          id: id,
          kind: LoomNodeKind.helperCall,
          type: '$method()',
          label: method,
          span: _span(e),
          file: path,
          source: _src(e),
          slots: [
            if (ret != null)
              LoomSlot(
                name: 'helper',
                multi: false,
                builderParams: [
                  for (final p in decl.parameters?.parameters ?? <FormalParameter>[])
                    if (!p.isNamed) p.name?.lexeme ?? '_',
                ],
                namedParams: [
                  for (final p in decl.parameters?.parameters ?? <FormalParameter>[])
                    if (p.isNamed && p.name != null) p.name!.lexeme,
                ],
                prelude: _bodyPrelude(source, decl.body),
                children: [node(ret, '$id/helper', null)],
              ),
          ],
        ),
      );
    } finally {
      _helperStack.removeLast();
    }
  }

  LoomNode _widget(
    Expression e,
    String id,
    String type,
    ArgumentList args, {
    bool isConst = false,
    Token? constKeyword,
  }) {
    final spec = specFor(type);
    final props = <String, LoomProp>{};
    final slots = <LoomSlot>[];
    var positional = 0;
    for (final arg in args.arguments) {
      if (arg is NamedArgument) {
        final name = arg.name.lexeme;
        final value = arg.argumentExpression;
        final slotSpec = spec?.slot(name);
        final isMulti = slotSpec?.multi ?? (spec == null && genericMultiSlots.contains(name));
        final isBuilder = slotSpec?.builder ?? (spec == null && genericBuilderSlots.contains(name));
        final isSingle = slotSpec != null
            ? !slotSpec.multi && !slotSpec.builder
            : genericSingleSlots.contains(name);

        final (list, ops) = _listWithOps(value, '$id/$name');
        if (isMulti && list != null) {
          slots.add(
            LoomSlot(
              name: name,
              multi: true,
              argSpan: _span(arg),
              valueSpan: _span(value),
              listSpan: _span(list),
              isConstList: list.constKeyword != null,
              listOps: ops,
              children: [
                for (var i = 0; i < list.elements.length; i++)
                  element(list.elements[i], '$id/$name.$i'),
              ],
            ),
          );
          continue;
        }
        if (isBuilder && value is FunctionExpression) {
          final ret = _returnedExpression(value.body);
          if (ret != null) {
            slots.add(
              LoomSlot(
                name: name,
                multi: false,
                argSpan: _span(arg),
                valueSpan: _span(value),
                builderParams: [
                  for (final p in value.parameters?.parameters ?? <FormalParameter>[])
                    p.name?.lexeme ?? '_',
                ],
                prelude: _bodyPrelude(source, value.body),
                children: [node(ret, '$id/$name', name)],
              ),
            );
            continue;
          }
        }
        if (isSingle && _looksLikeWidget(value)) {
          slots.add(
            LoomSlot(
              name: name,
              multi: false,
              argSpan: _span(arg),
              valueSpan: _span(value),
              children: [node(value, '$id/$name', name)],
            ),
          );
          continue;
        }
        props[name] = LoomProp(
          name: name,
          argSpan: _span(arg),
          valueSpan: _span(value),
          value: exprFromAst(value, source),
        );
      } else {
        final key = '#${positional++}';
        props[key] = LoomProp(
          name: key,
          argSpan: _span(arg),
          valueSpan: _span(arg),
          value: exprFromAst(arg.argumentExpression, source),
        );
      }
    }
    final baseType = baseTypeOf(type);
    final kind = spec == null && projectWidgets.contains(baseType)
        ? LoomNodeKind.customWidget
        : LoomNodeKind.widget;
    return _withParents(
      LoomNode(
        id: id,
        kind: kind,
        type: type,
        span: _span(e),
        file: path,
        source: _src(e),
        props: props,
        slots: slots,
        isConst: isConst,
        constKeywordSpan: constKeyword == null
            ? null
            : SourceSpan(constKeyword.offset, constKeyword.length),
        argListSpan: _span(args),
      ),
    );
  }

  static const _listExtensions = {'divide', 'addToStart', 'addToEnd', 'around'};
  static const _widgetExtensions = {'animateOnPageLoad', 'animateOnActionTrigger', 'animate'};

  /// `[...]` or `[...].divide(X).addToEnd(Y)` (FlutterFlow): the list
  /// literal and the extension calls.
  (ListLiteral?, List<ListOp>) _listWithOps(Expression v, String id) {
    final ops = <ListOp>[];
    var e = v;
    while (e is MethodInvocation &&
        _listExtensions.contains(e.methodName.name) &&
        e.target != null &&
        e.argumentList.arguments.length == 1) {
      final arg = e.argumentList.arguments.first.argumentExpression;
      ops.insert(0, ListOp(e.methodName.name, node(arg, '$id~${e.methodName.name}', null)));
      e = e.target!;
    }
    return (e is ListLiteral ? e : null, ops);
  }

  bool _looksLikeWidget(Expression v) {
    if (v is StringLiteral || v is StringInterpolation) return false;
    if (v is NullLiteral || v is BooleanLiteral) return false;
    if (v is IntegerLiteral || v is DoubleLiteral) return false;
    if (v is InstanceCreationExpression) {
      return !valueTypes.contains(v.constructorName.type.name.lexeme);
    }
    if (v is MethodInvocation && v.target is SimpleIdentifier) {
      return !valueTypes.contains((v.target! as SimpleIdentifier).name);
    }
    return true;
  }

  LoomNode _withParents(LoomNode n) {
    for (final s in n.slots) {
      for (final c in s.children) {
        c.parent = n;
        c.parentSlot = s.name;
      }
    }
    return n;
  }
}

/// Converts an analyzer expression to the [LoomExpr] IR. [offsetShift] is
/// added to node offsets (used when parsing wrapped snippets).
LoomExpr exprFromAst(AstNode e, String source, {int offsetShift = 0}) {
  final expr = _expr(e, source);
  _shift(expr, e, offsetShift);
  return expr;
}

void _shift(LoomExpr x, AstNode n, int shift) {
  x.offset = _unparen(n).offset + shift;
}

AstNode _unparen(AstNode n) {
  var x = n;
  while (x is ParenthesizedExpression) {
    x = x.expression;
  }
  return x;
}

LoomExpr _expr(AstNode e, String source) {
  String src(AstNode n) => source.substring(n.offset, n.end);
  LoomExpr sub(AstNode n) {
    final x = _expr(n, source);
    x.offset = _unparen(n).offset;
    return x;
  }

  SourceSpan span(AstNode n) => SourceSpan(n.offset, n.length);
  final s = src(e);

  if (e is ParenthesizedExpression) return _expr(e.expression, source);
  if (e is IntegerLiteral) return ExprLiteral(s, e.value);
  if (e is DoubleLiteral) return ExprLiteral(s, e.value);
  if (e is BooleanLiteral) return ExprLiteral(s, e.value);
  if (e is NullLiteral) return ExprLiteral(s, null);
  if (e is SimpleStringLiteral) return ExprLiteral(s, e.value);
  if (e is AdjacentStrings) {
    if (e.strings.every((x) => x is SimpleStringLiteral)) {
      return ExprLiteral(s, e.strings.map((x) => (x as SimpleStringLiteral).value).join());
    }
    return ExprInterpolation(s, s);
  }
  if (e is StringInterpolation) {
    final body = s.length >= 2 ? _stripQuotes(s) : s;
    return ExprInterpolation(s, body);
  }
  if (e is SimpleIdentifier) return ExprRef(s, [e.name]);
  // Dart 3.10 dot shorthands (`.center`, `.all(8)`): the type comes from
  // the context, resolved by the evaluator.
  if (e is DotShorthandPropertyAccess) return ExprRef(s, ['.', e.propertyName.name]);
  if (e is PrefixedIdentifier) {
    return ExprRef(s, [e.prefix.name, e.identifier.name]);
  }
  if (e is PropertyAccess && e.target != null) {
    final t = sub(e.target!);
    if (t is ExprRef) return ExprRef(s, [...t.segments, e.propertyName.name]);
    return ExprProperty(s, t, e.propertyName.name);
  }
  if (e is PrefixExpression && e.operator.lexeme == '-') {
    return ExprArithmetic(s, '-', null, sub(e.operand));
  }
  if (e is BinaryExpression && const {'+', '-', '*', '/', '~/'}.contains(e.operator.lexeme)) {
    return ExprArithmetic(s, e.operator.lexeme, sub(e.leftOperand), sub(e.rightOperand));
  }
  if (e is ConditionalExpression) {
    return ExprConditional(s, sub(e.condition), sub(e.thenExpression), sub(e.elseExpression));
  }
  if (e is IndexExpression && e.target != null) {
    return ExprIndex(s, sub(e.target!), sub(e.index));
  }
  if (e is ListLiteral) {
    if (e.elements.every((x) => x is Expression)) {
      return ExprList(s, [for (final x in e.elements) sub(x)], isConst: e.constKeyword != null);
    }
    return ExprUnknown(s);
  }
  if (e is FunctionExpression) {
    final params = [
      for (final p in e.parameters?.parameters ?? <FormalParameter>[]) p.name?.lexeme ?? '_',
    ];
    final body = e.body;
    if (body is BlockFunctionBody) {
      final b = body.block;
      final inner = source.substring(b.leftBracket.end, b.rightBracket.offset);
      return ExprFunction(s, params, inner, isBlock: true, isAsync: body.isAsynchronous);
    }
    if (body is ExpressionFunctionBody) {
      return ExprFunction(
        s,
        params,
        src(body.expression),
        isBlock: false,
        isAsync: body.isAsynchronous,
      );
    }
    return ExprUnknown(s);
  }

  ExprCall call({
    String? type,
    String? ctor,
    LoomExpr? receiver,
    String? method,
    required ArgumentList args,
    bool isConst = false,
    Token? constKeyword,
  }) {
    final positional = <LoomExpr>[];
    final named = <String, LoomExpr>{};
    final spans = <String, SourceSpan>{};
    for (final a in args.arguments) {
      if (a is NamedArgument) {
        named[a.name.lexeme] = sub(a.argumentExpression);
        spans[a.name.lexeme] = span(a);
      } else {
        spans['#${positional.length}'] = span(a);
        positional.add(sub(a.argumentExpression));
      }
    }
    return ExprCall(
      s,
      type: type,
      constructor: ctor,
      receiver: receiver,
      method: method,
      positional: positional,
      named: named,
      isConst: isConst,
      argListSpan: span(args),
      argSpans: spans,
      constKeywordSpan: constKeyword == null
          ? null
          : SourceSpan(constKeyword.offset, constKeyword.length),
    );
  }

  if (e is DotShorthandInvocation) {
    return call(type: '.', ctor: e.memberName.name, args: e.argumentList);
  }
  if (e is DotShorthandConstructorInvocation) {
    return call(
      type: '.',
      ctor: e.constructorName.name,
      args: e.argumentList,
      isConst: e.isConst,
      constKeyword: e.constKeyword,
    );
  }
  if (e is InstanceCreationExpression) {
    final parts = creationName(e).split('.');
    return call(
      type: parts.first,
      ctor: parts.length > 1 ? parts[1] : null,
      args: e.argumentList,
      isConst: e.isConst,
      constKeyword: e.keyword?.keyword == Keyword.CONST ? e.keyword : null,
    );
  }
  if (e is MethodInvocation) {
    final t = e.target;
    final m = e.methodName.name;
    if (t == null && _isUpper(m)) return call(type: m, args: e.argumentList);
    if (t is SimpleIdentifier && _isUpper(t.name)) {
      return call(type: t.name, ctor: m, args: e.argumentList);
    }
    return call(receiver: t == null ? null : sub(t), method: m, args: e.argumentList);
  }
  return ExprUnknown(s);
}

/// `Type` or `Type.named` of a creation expression. Without resolution,
/// `const BorderRadius.all()` parses as prefixed type `BorderRadius.all`,
/// so a lowercase type with an import prefix is read as a named ctor.
String creationName(InstanceCreationExpression e) {
  final c = e.constructorName;
  final type = c.type;
  final name = type.name.lexeme;
  final prefix = type.importPrefix?.name.lexeme;
  if (c.name != null) {
    return prefix != null && !_isUpper(name) ? '$prefix.$name' : '$name.${c.name!.name}';
  }
  if (prefix != null) {
    return _isUpper(name) ? name : '$prefix.$name';
  }
  return name;
}

String _stripQuotes(String s) {
  var t = s;
  if (t.startsWith('r')) t = t.substring(1);
  for (final q in const ["'''", '"""', "'", '"']) {
    if (t.startsWith(q) && t.endsWith(q) && t.length >= 2 * q.length) {
      return t.substring(q.length, t.length - q.length);
    }
  }
  return t;
}
