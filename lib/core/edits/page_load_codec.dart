import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../model/loom_expr.dart';
import '../parser/dart_parser.dart';
import 'source_edit.dart';
import 'widget_ops.dart' show ensureImport;

import '../../app/i18n.dart';

/// "On page load" actions, written as FlutterFlow does:
///
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   // On page load action.
///   SchedulerBinding.instance.addPostFrameCallback((_) async { ... });
/// }
/// ```
class PageLoad {
  PageLoad._(this.source, this.state, this.initState, this.call);

  final String source;

  /// `State<Widget>` class, null when the widget is stateless.
  final ClassDeclaration? state;
  final MethodDeclaration? initState;

  /// The `addPostFrameCallback(...)` statement, when present.
  final ExpressionStatement? call;

  static PageLoad parse(String source, String widgetClass) {
    final unit = parseString(content: source, throwIfDiagnostics: false).unit;
    ClassDeclaration? state;
    for (final d in unit.declarations) {
      if (d is! ClassDeclaration) continue;
      final ext = d.extendsClause?.superclass;
      final arg = ext?.typeArguments?.arguments.firstOrNull;
      if (ext?.name.lexeme == 'State' && arg is NamedType && arg.name.lexeme == widgetClass) {
        state = d;
      }
    }
    MethodDeclaration? init;
    ExpressionStatement? call;
    for (final m in state?.body.members ?? const <ClassMember>[]) {
      if (m is MethodDeclaration && m.name.lexeme == 'initState') init = m;
    }
    final body = init?.body;
    if (body is BlockFunctionBody) {
      for (final st in body.block.statements) {
        if (st is ExpressionStatement && _isPostFrame(st.expression)) {
          call = st;
          break;
        }
      }
    }
    return PageLoad._(source, state, init, call);
  }

  static bool _isPostFrame(Expression e) {
    if (e is! MethodInvocation || e.methodName.name != 'addPostFrameCallback') return false;
    final t = e.target?.toSource() ?? '';
    return t == 'SchedulerBinding.instance' || t == 'WidgetsBinding.instance';
  }

  bool get isStateful => state != null;

  /// The callback as a closure, or null when there is none.
  ExprFunction? get callback {
    final c = call;
    if (c == null) return null;
    final arg = (c.expression as MethodInvocation).argumentList.arguments.firstOrNull;
    if (arg is! FunctionExpression) return null;
    final e = parseExpression(source.substring(arg.offset, arg.end));
    return e is ExprFunction ? e : null;
  }

  /// Sets the page-load callback to [closure] (`(_) async {...}`).
  String set(String closure) {
    final st = state;
    if (st == null) throw StateError(tr('Página sem State'));
    final c = call;
    if (c != null) {
      final arg = (c.expression as MethodInvocation).argumentList.arguments.first;
      return applyEdits(source, [SourceEdit(arg.offset, arg.length, closure)]).$1;
    }
    final eol = source.contains('\r\n') ? '\r\n' : '\n';
    final stmt =
        '$eol    // On page load action.$eol'
        '    SchedulerBinding.instance.addPostFrameCallback($closure);';
    String out;
    final init = initState;
    final body = init?.body;
    if (body is BlockFunctionBody) {
      out = applyEdits(source, [
        SourceEdit.insert(body.block.rightBracket.offset, '$stmt$eol  '),
      ]).$1;
    } else {
      // No initState yet: add one at the top of the State class.
      final open = (st.body as BlockClassBody).leftBracket.end;
      out = applyEdits(source, [
        SourceEdit.insert(
          open,
          '$eol  @override$eol  void initState() {$eol    super.initState();$stmt$eol  }$eol',
        ),
      ]).$1;
    }
    return ensureImport(out, 'package:flutter/scheduler.dart');
  }

  /// Removes the page-load callback (and FlutterFlow's comment above it).
  String remove() {
    final c = call;
    if (c == null) return source;
    var start = c.offset;
    final before = source.substring(0, start);
    final comment = RegExp(r'[ \t]*// On page load action\.[ \t]*\r?\n[ \t]*$').firstMatch(before);
    if (comment != null) start = comment.start;
    // Whole lines.
    while (start > 0 && (source[start - 1] == ' ' || source[start - 1] == '\t')) {
      start--;
    }
    var end = c.end;
    if (end < source.length && source[end] == '\r') end++;
    if (end < source.length && source[end] == '\n') end++;
    return applyEdits(source, [SourceEdit(start, end - start, '')]).$1;
  }
}
