import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Material 3 on or off in the app (`useMaterial3:` of every `ThemeData`
/// of main.dart; FlutterFlow writes `useMaterial3: false`, Flutter's default
/// is on).

/// `ThemeData(…)`, `ThemeData.light(…)`, `ThemeData.dark(…)` calls of
/// [source], as their argument lists.
List<ArgumentList> _themeDatas(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final v = _Finder();
  unit.accept(v);
  return v.found;
}

class _Finder extends RecursiveAstVisitor<void> {
  final found = <ArgumentList>[];

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (node.constructorName.type.name.lexeme == 'ThemeData') found.add(node.argumentList);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    final isCtor =
        (target == null && node.methodName.name == 'ThemeData') ||
        (target is SimpleIdentifier &&
            target.name == 'ThemeData' &&
            const {'light', 'dark', 'from'}.contains(node.methodName.name));
    if (isCtor) found.add(node.argumentList);
    super.visitMethodInvocation(node);
  }
}

NamedArgument? _m3Arg(ArgumentList a) => a.arguments
    .whereType<NamedArgument>()
    .where((n) => n.name.lexeme == 'useMaterial3')
    .firstOrNull;

/// Whether the app uses Material 3: the first `ThemeData` decides
/// (no `useMaterial3:` means on, Flutter's default). Null without one.
bool? material3Of(String mainSource) {
  final all = _themeDatas(mainSource);
  if (all.isEmpty) return null;
  final arg = _m3Arg(all.first);
  if (arg == null) return true;
  return arg.argumentExpression.toSource() != 'false';
}

/// [mainSource] with `useMaterial3: on` in every `ThemeData` (light and
/// dark), added where missing.
String setMaterial3In(String mainSource, bool on) {
  final edits = <(int, int, String)>[];
  for (final a in _themeDatas(mainSource)) {
    final arg = _m3Arg(a);
    if (arg != null) {
      final e = arg.argumentExpression;
      if (e.toSource() != '$on') edits.add((e.offset, e.end, '$on'));
    } else {
      final at = a.leftParenthesis.end;
      edits.add((at, at, a.arguments.isEmpty ? 'useMaterial3: $on' : 'useMaterial3: $on, '));
    }
  }
  var out = mainSource;
  for (final (s, e, t) in edits..sort((x, y) => y.$1.compareTo(x.$1))) {
    out = out.replaceRange(s, e, t);
  }
  return out;
}

/// A named argument of a ThemeData: where it starts, where its value
/// starts and ends, and the end including a following comma.
typedef ThemeArg = ({String name, int start, int valueStart, int end, int endWithComma});

/// Every ThemeData of [source]: just after its `(`, whether it has no
/// arguments, and its named arguments.
List<({int open, bool empty, List<ThemeArg> args})> themeDataArgLists(String source) => [
  for (final a in _themeDatas(source))
    (
      open: a.leftParenthesis.end,
      empty: a.arguments.isEmpty,
      args: [
        for (final n in a.arguments.whereType<NamedArgument>())
          (
            name: n.name.lexeme,
            start: n.offset,
            valueStart: n.argumentExpression.offset,
            end: n.end,
            endWithComma: n.endToken.next?.lexeme == ',' ? n.endToken.next!.end : n.end,
          ),
      ],
    ),
];
