import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Texts of [source] that are shown translated: literal arguments of
/// `tr(...)` / `trf(...)`, plus labels translated where they are shown
/// (enum labels, widget property labels, theme color groups). Used by the
/// missing-translation test and tool/i18n_keys.dart.
Set<String> translatableTexts(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final v = _KeyVisitor();
  unit.accept(v);
  return v.keys;
}

String? _literal(Expression e) => switch (e) {
  SimpleStringLiteral() => e.value,
  AdjacentStrings() when e.strings.every((s) => s is SimpleStringLiteral) =>
    e.strings.map((s) => (s as SimpleStringLiteral).value).join(),
  _ => null,
};

class _KeyVisitor extends RecursiveAstVisitor<void> {
  final keys = <String>{};

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final args = node.argumentList.arguments;
    if (node.target == null && (name == 'tr' || name == 'trf') && args.isNotEmpty) {
      final k = _literal(args.first.argumentExpression);
      if (k != null) keys.add(k);
    }
    // PropSpec('width', PropType.number, 'Largura', ...).
    if (node.target == null && name == 'PropSpec' && args.length >= 3) {
      final k = _literal(args[2].argumentExpression);
      if (k != null) keys.add(k);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final args = node.argumentList.arguments;
    if (node.constructorName.type.name.lexeme == 'PropSpec' && args.length >= 3) {
      final k = _literal(args[2].argumentExpression);
      if (k != null) keys.add(k);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) {
    // Enums whose label goes through tr (`String get label => tr(_label)`).
    final translated = node.body.members.any(
      (m) => m is MethodDeclaration && m.name.lexeme == 'label' && m.toSource().contains('tr('),
    );
    if (translated) {
      final ctor = node.body.members.whereType<ConstructorDeclaration>().firstOrNull;
      final params = ctor?.parameters.parameters.map((p) => p.name?.lexeme).toList() ?? [];
      final i = params.indexOf('_label');
      for (final c in node.body.constants) {
        final args = c.arguments?.argumentList.arguments ?? const <Argument>[];
        if (i >= 0 && i < args.length) {
          final k = _literal(args[i].argumentExpression);
          if (k != null) keys.add(k);
        }
      }
    }
    super.visitEnumDeclaration(node);
  }

  @override
  void visitTopLevelVariableDeclaration(TopLevelVariableDeclaration node) {
    // Theme color groups (keys shown with tr).
    for (final v in node.variables.variables) {
      if (v.name.lexeme == 'flutterFlowColorGroups' && v.initializer is SetOrMapLiteral) {
        for (final e in (v.initializer! as SetOrMapLiteral).elements) {
          if (e is MapLiteralEntry) {
            final k = _literal(e.key);
            if (k != null) keys.add(k);
          }
        }
      }
    }
    super.visitTopLevelVariableDeclaration(node);
  }
}
