import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'source_edit.dart';

/// Turns `class [name] extends StatelessWidget` into a StatefulWidget + State
/// pair (what "Ao carregar" needs). Fields and the constructor stay on the
/// widget; build and the other methods move to the State, where the
/// widget's fields are read as `widget.x`. Null when [name] isn't a
/// StatelessWidget of [source].
String? convertToStateful(String source, String name) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  ClassDeclaration? cls;
  for (final d in unit.declarations) {
    if (d is ClassDeclaration && d.namePart.typeName.lexeme == name) cls = d;
  }
  final ext = cls?.extendsClause?.superclass;
  if (cls == null || ext == null || ext.name.lexeme != 'StatelessWidget') return null;
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final fields = <String>{
    for (final m in cls.body.members)
      if (m is FieldDeclaration && !m.isStatic)
        for (final v in m.fields.variables) v.name.lexeme,
  };
  // Members that move to the State (everything but fields, constructors and
  // static members).
  final moved = [
    for (final m in cls.body.members)
      if (m is MethodDeclaration && !m.isStatic) m,
  ];
  final stateName = '_${name}State';
  final movedText = StringBuffer();
  for (final m in moved) {
    // `x` → `widget.x` for the widget's fields inside the moved members.
    final edits = <SourceEdit>[];
    m.accept(
      _FieldRefs(fields, (id) {
        final at = id.offset - m.offset;
        final p = id.parent;
        // `'$x'` needs braces once it becomes `${widget.x}`.
        if (p is InterpolationExpression && p.rightBracket == null) {
          edits.add(SourceEdit(at - 1, id.length + 1, '\${widget.${id.name}}'));
        } else {
          edits.add(SourceEdit.insert(at, 'widget.'));
        }
      }),
    );
    final text = source.substring(m.offset, m.end);
    // Comments/annotations above the member go with it.
    final start = m.firstTokenAfterCommentAndMetadata.precedingComments?.offset ?? m.offset;
    final lead = source.substring(start < m.offset ? start : m.offset, m.offset);
    movedText.write('$eol  $lead${applyEdits(text, edits).$1}$eol');
  }
  final edits = <SourceEdit>[
    SourceEdit(ext.offset, ext.length, 'StatefulWidget'),
    for (final m in moved) _removal(source, m),
    SourceEdit.insert(
      (cls.body as BlockClassBody).rightBracket.offset,
      '$eol  @override$eol  State<$name> createState() => $stateName();$eol',
    ),
    SourceEdit.insert(
      cls.end,
      '$eol${eol}class $stateName extends State<$name> {${movedText.toString().trimRight()}$eol}$eol',
    ),
  ];
  return applyEdits(source, edits).$1;
}

/// Removes [m] with its leading comments and line.
SourceEdit _removal(String source, ClassMember m) {
  var start = m.offset;
  final comments = m.firstTokenAfterCommentAndMetadata.precedingComments;
  if (comments != null && comments.offset < start) start = comments.offset;
  while (start > 0 && (source[start - 1] == ' ' || source[start - 1] == '\t')) {
    start--;
  }
  var end = m.end;
  while (end < source.length && (source[end] == '\r' || source[end] == '\n')) {
    end++;
    if (source[end - 1] == '\n') break;
  }
  return SourceEdit(start, end - start, '');
}

class _FieldRefs extends RecursiveAstVisitor<void> {
  _FieldRefs(this.fields, this.found);
  final Set<String> fields;
  final void Function(SimpleIdentifier id) found;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (fields.contains(node.name) && _isBareRead(node)) found(node);
    super.visitSimpleIdentifier(node);
  }

  /// A bare reference: not `a.x`, not a named-argument label, not a
  /// declaration and not shadowed by a parameter/local of the same name.
  bool _isBareRead(SimpleIdentifier n) {
    final p = n.parent;
    if (p is PrefixedIdentifier && p.identifier == n) return false;
    if (p is PropertyAccess && p.propertyName == n) return false;
    if (p is MethodInvocation && p.methodName == n && p.target != null) return false;
    if (p is Label) return false;
    if (n.inDeclarationContext()) return false;
    return !_shadowed(n);
  }

  bool _shadowed(SimpleIdentifier n) {
    for (AstNode? a = n.parent; a != null; a = a.parent) {
      final params = switch (a) {
        FunctionExpression(:final parameters) => parameters,
        MethodDeclaration(:final parameters) => parameters,
        _ => null,
      };
      if (params != null && params.parameters.any((p) => p.name?.lexeme == n.name)) return true;
      if (a is Block) {
        for (final s in a.statements) {
          if (s.offset >= n.offset) break;
          if (s is VariableDeclarationStatement &&
              s.variables.variables.any((v) => v.name.lexeme == n.name)) {
            return true;
          }
        }
      }
    }
    return false;
  }
}
