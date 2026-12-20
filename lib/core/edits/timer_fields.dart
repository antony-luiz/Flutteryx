import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import 'action_flow.dart';
import 'source_edit.dart';
import 'widget_ops.dart' show ensureImport;

/// Periodic blocks anywhere in [nodes].
Iterable<FlowPeriodic> flowPeriodics(List<FlowNode> nodes) sync* {
  for (final n in nodes) {
    switch (n) {
      case FlowPeriodic():
        yield n;
        yield* flowPeriodics(n.body);
      case FlowLoop():
        yield* flowPeriodics(n.body);
      case FlowCondition():
        yield* flowPeriodics(n.then);
        yield* flowPeriodics(n.otherwise);
      case FlowParallel():
        for (final b in n.branches) {
          yield* flowPeriodics(b);
        }
      case FlowAction() || FlowStop():
        break;
    }
  }
}

/// Declares `InstantTimer? <name>;` in the FlutterFlow model and cancels it
/// in `dispose()`, as FlutterFlow does for "Start Periodic Action".
String ensureTimerField(String modelSource, String name) {
  if (RegExp('InstantTimer\\?\\s+${RegExp.escape(name)}\\s*;').hasMatch(modelSource)) {
    return modelSource;
  }
  final unit = parseString(content: modelSource, throwIfDiagnostics: false).unit;
  ClassDeclaration? model;
  for (final d in unit.declarations) {
    if (d is ClassDeclaration && d.namePart.typeName.lexeme.endsWith('Model')) model = d;
  }
  if (model == null) return modelSource;
  final eol = modelSource.contains('\r\n') ? '\r\n' : '\n';
  final body = model.body as BlockClassBody;
  final edits = <SourceEdit>[
    SourceEdit.insert(body.leftBracket.end, '$eol  InstantTimer? $name;$eol'),
  ];
  for (final m in body.members) {
    if (m is MethodDeclaration && m.name.lexeme == 'dispose') {
      final b = m.body;
      if (b is BlockFunctionBody) {
        edits.add(SourceEdit.insert(b.block.leftBracket.end, '$eol    $name?.cancel();'));
      }
    }
  }
  final out = applyEdits(modelSource, edits).$1;
  return ensureImport(out, '/flutter_flow/instant_timer.dart');
}
