import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../model/loom_expr.dart';
import 'actions_codec.dart';
import 'app_widgets.dart' show valueStateStatement;

import '../../app/i18n.dart';

/// A block of an action flow (FlutterFlow's Action Flow Editor).
sealed class FlowNode {}

/// One action (navigate, snackbar, custom code...).
final class FlowAction extends FlowNode {
  FlowAction(this.step);
  ActionStep step;

  /// Followed by FlutterFlow's `_shouldSetState = true;` (null = decide by
  /// the rule: actions with an output in `_model`).
  bool? setsShouldSetState;
}

/// `if (condition) { then } else { otherwise }`.
final class FlowCondition extends FlowNode {
  FlowCondition(this.condition, [List<FlowNode>? then, List<FlowNode>? otherwise])
    : then = then ?? [],
      otherwise = otherwise ?? [];
  String condition;
  final List<FlowNode> then;
  final List<FlowNode> otherwise;
}

/// `return;` — stops the flow (FlutterFlow "Terminate").
final class FlowStop extends FlowNode {
  FlowStop({this.rebuildIfNeeded});

  /// Preceded by `if (_shouldSetState) safeSetState(() {});` (null = decide
  /// by the rule).
  bool? rebuildIfNeeded;
}

/// FlutterFlow "Loop": runs [body] once for each item of [list]
/// (`for (final item in list) { … }`). Inside it [item] is the current one.
final class FlowLoop extends FlowNode {
  FlowLoop({this.list = '', this.item = 'item', List<FlowNode>? body}) : body = body ?? [];

  /// Dart expression of the list (`_model.itens`, `FFAppState().carrinho`).
  String list;

  /// Name of the variable holding the current item.
  String item;
  final List<FlowNode> body;
}

/// FlutterFlow "Start Periodic Action": runs [body] every [intervalMs].
///
/// ```dart
/// _model.instantTimer = InstantTimer.periodic(
///   duration: Duration(milliseconds: 3000),
///   callback: (timer) async { ... },
///   startImmediately: true,
/// );
/// ```
/// Without FlutterFlow ([flutterFlow] false) it is `Timer.periodic`.
final class FlowPeriodic extends FlowNode {
  FlowPeriodic({
    this.target = '_model.instantTimer',
    this.intervalMs = '1000',
    this.startImmediately = true,
    this.flutterFlow = true,
    List<FlowNode>? body,
  }) : body = body ?? [];

  /// Where the timer is kept (`_model.instantTimer`), empty = not kept.
  String target;

  /// Dart expression of the interval in milliseconds.
  String intervalMs;
  bool startImmediately;
  bool flutterFlow;
  final List<FlowNode> body;
}

/// FlutterFlow "Parallel Actions": every branch runs at the same time.
///
/// ```dart
/// await Future.wait([
///   Future(() async { ... }),
///   Future(() async { ... }),
/// ]);
/// ```
final class FlowParallel extends FlowNode {
  FlowParallel([List<List<FlowNode>>? branches]) : branches = branches ?? [[], []];
  final List<List<FlowNode>> branches;
}

/// A parsed callback: its blocks and whether it was `async`.
class ActionFlow {
  ActionFlow(
    this.nodes, {
    this.isAsync = false,
    this.params = const [],
    this.ffShouldSetState = false,
    this.endRebuild,
    this.valueState,
  });

  /// A Checkbox / Switch / Slider keeps its value in the page with this
  /// statement (`setState(() => switchValue = value)`): it is not a block,
  /// and is written back first so the actions never untie the widget.
  String? valueState;

  /// The callback ended with `if (_shouldSetState) safeSetState(() {});`
  /// (null = decide by the rule).
  bool? endRebuild;
  final List<FlowNode> nodes;
  bool isAsync;
  final List<String> params;

  /// FlutterFlow's `_shouldSetState` bookkeeping was in the code: it is not
  /// shown as blocks and is written back automatically (see
  /// [buildFlowClosure]).
  bool ffShouldSetState;

  /// Number of action blocks (for summaries).
  int get actionCount => _count(nodes);

  static int _count(List<FlowNode> l) => l.fold(
    0,
    (a, n) =>
        a +
        switch (n) {
          FlowAction() => 1,
          FlowStop() => 1,
          FlowCondition() => 1 + _count(n.then) + _count(n.otherwise),
          FlowPeriodic() => 1 + _count(n.body),
          FlowLoop() => 1 + _count(n.body),
          FlowParallel() => 1 + n.branches.fold(0, (a, b) => a + _count(b)),
        },
  );
}

/// Parses a callback into blocks: `if/else` become conditions (recursively),
/// `return;` stops, recognised statements become actions, and runs of other
/// statements become one custom-code action.
ActionFlow parseFlow(ExprFunction? fn) {
  if (fn == null) return ActionFlow([]);
  final body = fn.isBlock ? fn.bodySource : '${fn.bodySource};';
  final wrapped = 'void __f() async {\n$body\n}';
  final result = parseString(content: wrapped, throwIfDiagnostics: false);
  if (result.errors.any((e) => e.severity.name.toLowerCase() == 'error')) {
    return ActionFlow(
      [FlowAction(ActionStep(StepKind.custom, code: fn.bodySource.trim()))],
      isAsync: fn.isAsync,
      params: fn.params,
    );
  }
  final f = result.unit.declarations.single as FunctionDeclaration;
  final block = (f.functionExpression.body as BlockFunctionBody).block;
  _sawShouldSetState = false;
  // The value-keeping statement of a checkbox / switch / slider is hidden.
  final first = block.statements.firstOrNull;
  final state = first is ExpressionStatement && fn.params.isNotEmpty
      ? valueStateStatement(wrapped.substring(first.offset, first.end))
      : null;
  final keepsValue =
      state != null && '$state;' == wrapped.substring(first!.offset, first.end).trim();
  final nodes = _statements(
    keepsValue ? block.statements.skip(1).toList() : block.statements,
    wrapped,
  );
  final last = block.statements.lastOrNull;
  return ActionFlow(
    nodes,
    isAsync: fn.isAsync,
    params: fn.params,
    ffShouldSetState: _sawShouldSetState,
    endRebuild: _sawShouldSetState ? (last is IfStatement && _isShouldSetState(last)) : null,
    valueState: keepsValue ? state : null,
  );
}

/// Set while parsing when FlutterFlow's `_shouldSetState` lines are seen.
bool _sawShouldSetState = false;

/// `var _shouldSetState = false;`, `_shouldSetState = true;` and
/// `if (_shouldSetState) safeSetState(() {});` — FlutterFlow plumbing.
bool _isShouldSetState(Statement s) {
  if (s is VariableDeclarationStatement) {
    return s.variables.variables.length == 1 &&
        s.variables.variables.single.name.lexeme == '_shouldSetState';
  }
  if (s is ExpressionStatement) {
    final e = s.expression;
    return e is AssignmentExpression && e.leftHandSide.toSource() == '_shouldSetState';
  }
  if (s is IfStatement && s.elseStatement == null && s.caseClause == null) {
    if (s.expression.toSource() != '_shouldSetState') return false;
    final t = s.thenStatement;
    final only = t is Block ? (t.statements.length == 1 ? t.statements.single : null) : t;
    return only != null && isRebuildStatement(only);
  }
  return false;
}

/// Steps after which FlutterFlow sets `_shouldSetState = true`: actions
/// whose output goes to a page-state variable.
bool _hasOutput(ActionStep s) =>
    (s.kind == StepKind.customAction || s.kind == StepKind.supabase) &&
    s.value.trim().startsWith('_model.');

bool _anyOutput(List<FlowNode> nodes) => nodes.any(
  (n) => switch (n) {
    FlowAction() => _hasOutput(n.step),
    FlowCondition() => _anyOutput(n.then) || _anyOutput(n.otherwise),
    FlowPeriodic() => false,
    FlowLoop() => _anyOutput(n.body),
    FlowParallel() => false,
    FlowStop() => false,
  },
);

List<FlowNode> _statements(List<Statement> list, String src) {
  final out = <FlowNode>[];
  final custom = <String>[];
  void flushCustom() {
    if (custom.isEmpty) return;
    out.add(FlowAction(ActionStep(StepKind.custom, code: custom.join('\n'))));
    custom.clear();
  }

  // FlutterFlow's `_shouldSetState` lines are hidden and remembered on the
  // neighbouring blocks so the code is written back exactly.
  var pendingRebuild = false;
  var skip = 0;
  for (var i = 0; i < list.length; i++) {
    final s = list[i];
    if (skip > 0) {
      skip--;
      continue;
    }
    // FlutterFlow writes login / logout as several statements.
    final auth = recogniseAuth(list, i);
    if (auth != null) {
      flushCustom();
      out.add(FlowAction(auth.$1));
      skip = auth.$2 - 1;
      pendingRebuild = false;
      continue;
    }
    if (_isShouldSetState(s)) {
      _sawShouldSetState = true;
      if (s is IfStatement) {
        pendingRebuild = true;
      } else if (s is ExpressionStatement) {
        flushCustom();
        final l = out.lastOrNull;
        if (l is FlowAction) l.setsShouldSetState = true;
      }
      continue;
    }
    final wasPending = pendingRebuild;
    pendingRebuild = false;
    // for (final item in list) { … }
    if (s is ForStatement) {
      final parts = s.forLoopParts;
      if (parts is ForEachPartsWithDeclaration && s.awaitKeyword == null) {
        flushCustom();
        out.add(
          FlowLoop(
            list: src.substring(parts.iterable.offset, parts.iterable.end),
            item: parts.loopVariable.name.lexeme,
            body: _branch(s.body, src),
          ),
        );
        continue;
      }
    }
    final periodic = _periodic(s, src);
    if (periodic != null) {
      flushCustom();
      out.add(periodic);
      continue;
    }
    final parallel = _parallel(s, src);
    if (parallel != null) {
      flushCustom();
      out.add(parallel);
      continue;
    }
    // "Validar formulário" is one block, not a condition.
    final validate = s is IfStatement ? recogniseStatement(s) : null;
    if (validate != null) {
      flushCustom();
      out.add(FlowAction(validate));
      continue;
    }
    if (s is IfStatement && s.caseClause == null) {
      flushCustom();
      out.add(
        FlowCondition(
          src.substring(s.expression.offset, s.expression.end),
          _branch(s.thenStatement, src),
          s.elseStatement == null ? [] : _branch(s.elseStatement!, src),
        ),
      );
      continue;
    }
    if (s is ReturnStatement && s.expression == null) {
      flushCustom();
      out.add(FlowStop(rebuildIfNeeded: _sawShouldSetState ? wasPending : null));
      continue;
    }
    // `x = v;` + `FFAppState().update(() {});` is one "update state" block
    // (FlutterFlow "Update App State" › Rebuild All Pages / Current Page).
    final last = out.lastOrNull;
    final isState = last is FlowAction && _isState(last.step.kind) && !last.step.rebuild;
    final rk = _rebuildKind(s);
    if (custom.isEmpty &&
        isState &&
        rk != null &&
        (rk != 'update' || last.step.kind == StepKind.appState)) {
      last.step = last.step.copyWith(rebuild: true, rebuildCall: rk);
      continue;
    }
    final step = recogniseStatement(s);
    // Consecutive updates of the same state are one block with several fields.
    if (custom.isEmpty &&
        isState &&
        step != null &&
        step.kind == last.step.kind &&
        step.stateClass == last.step.stateClass) {
      last.step = last.step.copyWith(updates: [...last.step.allUpdates, ...step.allUpdates]);
      continue;
    }
    // FlutterFlow writes "unfocus" as two statements.
    if (step?.kind == StepKind.unfocus &&
        custom.isEmpty &&
        last is FlowAction &&
        last.step.kind == StepKind.unfocus) {
      continue;
    }
    if (step != null) {
      flushCustom();
      out.add(FlowAction(step));
    } else {
      custom.add(src.substring(s.offset, s.end));
    }
  }
  flushCustom();
  return out;
}

bool _isState(StepKind k) => k == StepKind.appState || k == StepKind.pageState;

/// Which rebuild call a statement is (see [ActionStep.rebuildCall]).
String? _rebuildKind(Statement s) {
  if (!isRebuildStatement(s)) return null;
  final src = s.toSource();
  if (src.startsWith('FFAppState()') || src.startsWith('AppState()')) return 'update';
  if (src.startsWith('safeSetState')) return 'safe';
  if (src.startsWith('setState')) return 'set';
  if (src.startsWith('_model.updatePage')) return 'updatePage';
  return null;
}

/// `x = InstantTimer.periodic(...)` / `Timer.periodic(...)` → periodic block.
FlowPeriodic? _periodic(Statement s, String src) {
  if (s is! ExpressionStatement) return null;
  var e = s.expression;
  var target = '';
  if (e is AssignmentExpression && e.operator.lexeme == '=') {
    target = e.leftHandSide.toSource();
    e = e.rightHandSide;
  }
  if (e is! MethodInvocation || e.methodName.name != 'periodic') return null;
  final cls = e.target?.toSource();
  String? ms(Expression? d) {
    // Duration(milliseconds: 3000)
    final args = switch (d) {
      InstanceCreationExpression() => d.argumentList.arguments,
      MethodInvocation() when d.methodName.name == 'Duration' => d.argumentList.arguments,
      _ => null,
    };
    if (args == null || args.length != 1) return null;
    final a = args.single;
    if (a is! NamedArgument || a.name.lexeme != 'milliseconds') return null;
    return a.argumentExpression.toSource();
  }

  List<FlowNode>? body(Expression? f) {
    if (f is! FunctionExpression) return null;
    final b = f.body;
    if (b is! BlockFunctionBody) return null;
    return _statements(b.block.statements, src);
  }

  final args = e.argumentList.arguments;
  if (cls == 'InstantTimer') {
    Expression? named(String n) => args
        .whereType<NamedArgument>()
        .where((a) => a.name.lexeme == n)
        .firstOrNull
        ?.argumentExpression;
    final interval = ms(named('duration'));
    final b = body(named('callback'));
    if (interval == null || b == null) return null;
    return FlowPeriodic(
      target: target,
      intervalMs: interval,
      startImmediately: named('startImmediately')?.toSource() == 'true',
      body: b,
    );
  }
  if (cls == 'Timer' && args.length == 2 && args.first is! NamedArgument) {
    final interval = ms(args.first.argumentExpression);
    final b = body(args[1].argumentExpression);
    if (interval == null || b == null) return null;
    return FlowPeriodic(
      target: target,
      intervalMs: interval,
      startImmediately: false,
      flutterFlow: false,
      body: b,
    );
  }
  return null;
}

/// `await Future.wait([Future(() async { … }), …]);` → its branches.
FlowParallel? _parallel(Statement s, String src) {
  if (s is! ExpressionStatement) return null;
  final e = s.expression;
  if (e is! AwaitExpression) return null;
  final call = e.expression;
  if (call is! MethodInvocation ||
      call.methodName.name != 'wait' ||
      call.target?.toSource() != 'Future' ||
      call.argumentList.arguments.length != 1) {
    return null;
  }
  final list = call.argumentList.arguments.single;
  if (list is! ListLiteral || list.elements.isEmpty) return null;
  final branches = <List<FlowNode>>[];
  for (final el in list.elements) {
    final args = switch (el) {
      InstanceCreationExpression() when el.constructorName.type.name.lexeme == 'Future' =>
        el.argumentList.arguments,
      MethodInvocation() when el.target == null && el.methodName.name == 'Future' =>
        el.argumentList.arguments,
      _ => null,
    };
    final f = args?.length == 1 ? args!.single : null;
    if (f is! FunctionExpression || f.body is! BlockFunctionBody) return null;
    branches.add(_statements((f.body as BlockFunctionBody).block.statements, src));
  }
  return FlowParallel(branches);
}

List<FlowNode> _branch(Statement s, String src) =>
    s is Block ? _statements(s.statements, src) : _statements([s], src);

/// Dart closure for [flow]. `async` is kept when the original was async or
/// some custom code awaits.
///
String _squash(String s) => s.replaceAll(RegExp(r'\s+'), '');

/// The block whose code contains [line] (a line of the file, e.g. where the
/// analyzer found an error), searching conditions and repeated blocks too.
FlowNode? flowNodeWithLine(List<FlowNode> nodes, String line) {
  final t = _squash(line);
  if (t.length < 4) return null;
  for (final n in nodes) {
    switch (n) {
      case FlowAction():
        if (_squash(n.step.toDart()).contains(t)) return n;
      case FlowCondition():
        final c = _squash(n.condition);
        if (c.isNotEmpty && (c.contains(t) || t.contains(c))) return n;
        final inner = flowNodeWithLine(n.then, line) ?? flowNodeWithLine(n.otherwise, line);
        if (inner != null) return inner;
      case FlowPeriodic():
        final inner = flowNodeWithLine(n.body, line);
        if (inner != null) return inner;
      case FlowLoop():
        final l = _squash(n.list);
        if (l.isNotEmpty && t.contains('in$l)')) return n;
        final inner = flowNodeWithLine(n.body, line);
        if (inner != null) return inner;
      case FlowParallel():
        for (final b in n.branches) {
          final inner = flowNodeWithLine(b, line);
          if (inner != null) return inner;
        }
      case FlowStop():
        break;
    }
  }
  return null;
}

/// FlutterFlow's `_shouldSetState` is written like FlutterFlow does when the
/// flow had it or stores an action output in `_model`: declared at the top,
/// set after those actions, and the page rebuilt before every stop and at
/// the end.
String buildFlowClosure(ActionFlow flow, {bool Function(String page)? isConstPage}) {
  final b = StringBuffer();
  final should = flow.ffShouldSetState || _anyOutput(flow.nodes);
  // FlutterFlow only rebuilds before a stop once an output action came first.
  var outputSeen = false;
  // Inside a periodic callback `return` only ends that tick.
  void write(List<FlowNode> nodes, String indent, {bool inTimer = false}) {
    for (final n in nodes) {
      switch (n) {
        case FlowAction():
          final code = n.step.toDart(
            constPage: n.step.page == null || (isConstPage?.call(n.step.page!) ?? true),
          );
          if (code.isEmpty) continue;
          for (final line in code.split('\n')) {
            b.write('$indent${line.trimRight()}\n');
          }
          if (should && !inTimer && (n.setsShouldSetState ?? _hasOutput(n.step))) {
            b.write('${indent}_shouldSetState = true;\n');
            outputSeen = true;
          }
        case FlowStop():
          if (should && !inTimer && (n.rebuildIfNeeded ?? outputSeen)) {
            b.write('${indent}if (_shouldSetState) safeSetState(() {});\n');
          }
          b.write('${indent}return;\n');
        case FlowPeriodic():
          final ms = n.intervalMs.trim().isEmpty ? '1000' : n.intervalMs.trim();
          final assign = n.target.trim().isEmpty ? '' : '${n.target.trim()} = ';
          if (n.flutterFlow) {
            b.write('$indent${assign}InstantTimer.periodic(\n');
            b.write('$indent  duration: Duration(milliseconds: $ms),\n');
            b.write('$indent  callback: (timer) async {\n');
            write(n.body, '$indent    ', inTimer: true);
            b.write('$indent  },\n');
            b.write('$indent  startImmediately: ${n.startImmediately},\n');
            b.write('$indent);\n');
          } else {
            b.write(
              '$indent${assign}Timer.periodic(Duration(milliseconds: $ms), (timer) async {\n',
            );
            write(n.body, '$indent  ', inTimer: true);
            b.write('$indent});\n');
          }
        case FlowLoop():
          final list = n.list.trim().isEmpty ? 'const []' : n.list.trim();
          final item = n.item.trim().isEmpty ? 'item' : n.item.trim();
          b.write('${indent}for (final $item in $list) {\n');
          write(n.body, '$indent  ', inTimer: inTimer);
          b.write('$indent}\n');
        case FlowParallel():
          // `return` inside a branch only ends that branch.
          b.write('${indent}await Future.wait([\n');
          for (final branch in n.branches) {
            b.write('$indent  Future(() async {\n');
            write(branch, '$indent    ', inTimer: true);
            b.write('$indent  }),\n');
          }
          b.write('$indent]);\n');
        case FlowCondition():
          final cond = n.condition.trim().isEmpty ? 'true' : n.condition.trim();
          b.write('${indent}if ($cond) {\n');
          write(n.then, '$indent  ', inTimer: inTimer);
          if (n.otherwise.isNotEmpty) {
            b.write('$indent} else {\n');
            write(n.otherwise, '$indent  ', inTimer: inTimer);
          }
          b.write('$indent}\n');
      }
    }
  }

  if (flow.valueState != null) b.write('  ${flow.valueState};\n');
  if (should) b.write('  var _shouldSetState = false;\n');
  write(flow.nodes, '  ');
  if (should && (flow.endRebuild ?? (flow.nodes.isEmpty || flow.nodes.last is! FlowStop))) {
    b.write('  if (_shouldSetState) safeSetState(() {});\n');
  }
  final body = b.toString();
  final isAsync = flow.isAsync || RegExp(r'\bawait\b').hasMatch(body);
  return '(${flow.params.join(', ')})${isAsync ? ' async' : ''} {\n$body}';
}

/// Short label for a block (canvas cards and summaries).
String flowLabel(FlowNode n) => switch (n) {
  FlowAction() => n.step.label,
  FlowStop() => tr('Parar'),
  FlowCondition() => trf('Se {0}', [n.condition]),
  FlowPeriodic() => 'A cada ${n.intervalMs} ms',
  FlowLoop() => trf('Para cada item de {0}', [n.list]),
  FlowParallel() => tr('Ações em paralelo'),
};
