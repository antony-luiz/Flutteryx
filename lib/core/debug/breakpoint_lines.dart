import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

/// Lines (1-based) of a closure in a source file, for putting a breakpoint
/// on an action without reading code: [first]..[last] is the whole closure
/// and [stop] the line of its first statement (where the app stops).
typedef ActionLines = ({int first, int last, int stop});

/// 1-based line of [offset] in [source].
int lineAt(String source, int offset) {
  var line = 1;
  final end = offset.clamp(0, source.length);
  for (var i = 0; i < end; i++) {
    if (source.codeUnitAt(i) == 0x0A) line++;
  }
  return line;
}

/// The lines of the closure found in [source] between [offset] and [end]
/// (a widget's `onTap: () async { ... }`, the page load's
/// `addPostFrameCallback((_) async { ... })`). Null for an empty range.
ActionLines? actionLines(String source, int offset, int end) {
  if (offset < 0 || end > source.length || end <= offset) return null;
  final first = lineAt(source, offset);
  final last = first + '\n'.allMatches(source.substring(offset, end)).length;
  final brace = source.indexOf('{', offset);
  var stop = first;
  if (brace >= 0 && brace < end) {
    // The first statement after the brace; an empty body stops on the brace.
    var i = brace + 1;
    while (i < end && ' \t\r\n'.contains(source[i])) {
      i++;
    }
    stop = i < end && source[i] != '}' ? lineAt(source, i) : lineAt(source, brace);
  }
  return (first: first, last: last, stop: stop);
}

/// Top-level functions of [source] (a custom action file): name → lines.
Map<String, ActionLines> functionLines(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  return {
    for (final d in unit.declarations)
      if (d is FunctionDeclaration)
        d.name.lexeme: ?actionLines(
          source,
          d.functionExpression.body.offset,
          d.functionExpression.body.end,
        ),
  };
}
