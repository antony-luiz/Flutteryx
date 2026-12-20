/// A text field's initial text and borders, as FlutterFlow writes them:
/// `_model.clienteTextController ??= TextEditingController(text:
/// widget!.cliente);` in `initState` (plain apps: the `State` field), and
/// the four `OutlineInputBorder`s of its `InputDecoration`.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'source_edit.dart';

/// `Name(args)` written with or without `new`/`const` (unresolved code
/// parses `Name(…)` as a call): its name and arguments.
(String, ArgumentList)? _call(Expression? e) => switch (e) {
  InstanceCreationExpression() => (e.constructorName.type.name.lexeme, e.argumentList),
  MethodInvocation(target: null) => (e.methodName.name, e.argumentList),
  _ => null,
};

Map<String, Expression> _named(ArgumentList args) => {
  for (final a in args.arguments)
    if (a is NamedArgument) a.name.lexeme: a.argumentExpression,
};

/// Where [field]'s `TextEditingController(…)` is created in [source].
Expression? _creationOf(String source, String field) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final v = _Finder(field);
  unit.accept(v);
  return v.found;
}

class _Finder extends RecursiveAstVisitor<void> {
  _Finder(this.field);
  final String field;
  Expression? found;

  bool _isController(Expression? e) => _call(e)?.$1 == 'TextEditingController';

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final l = node.leftHandSide.toSource().replaceFirst('_model.', '');
    if (found == null && l == field && _isController(node.rightHandSide)) {
      found = node.rightHandSide;
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (found == null && node.name.lexeme == field && _isController(node.initializer)) {
      found = node.initializer;
    }
    super.visitVariableDeclaration(node);
  }
}

/// The initial text of [field] (`widget!.cliente`), or null when it
/// starts empty or isn't found.
String? initialTextOf(String source, String field) {
  final args = _call(_creationOf(source, field))?.$2;
  final text = args == null ? null : _named(args)['text'];
  return text == null ? null : source.substring(text.offset, text.end);
}

/// Whether [field]'s controller is created in [source] (so its initial
/// text can be set).
bool hasTextController(String source, String field) => _creationOf(source, field) != null;

/// [source] with [field] starting with [text] (null/empty: empty). A field
/// of a `State` that reads `widget.` becomes `late` (only then can it).
/// Unchanged when the controller isn't found.
String setInitialText(String source, String field, String? text) {
  final c = _creationOf(source, field);
  if (c == null) return source;
  final t = text?.trim() ?? '';
  final edits = [
    SourceEdit(
      c.offset,
      c.length,
      t.isEmpty ? 'TextEditingController()' : 'TextEditingController(text: $t)',
    ),
  ];
  final decl = c.parent;
  if (decl is VariableDeclaration && t.contains('widget')) {
    final list = decl.parent;
    if (list is VariableDeclarationList && list.lateKeyword == null) {
      edits.add(SourceEdit.insert(list.offset, 'late '));
    }
  }
  return applyEdits(source, edits).$1;
}

/// Border of a text field: the same look for its four states, colors apart.
class FieldBorder {
  const FieldBorder({
    this.kind = 'outline',
    this.radius = 8,
    this.width = 1,
    this.color,
    this.focused,
    this.error,
    this.focusedError,
  });

  /// `outline` (OutlineInputBorder), `underline`, `none`.
  final String kind;
  final double radius;
  final double width;

  /// Color sources (`Color(0xFF2C2C2C)`, `FlutterFlowTheme.of(context).error`).
  final String? color, focused, error, focusedError;

  FieldBorder copyWith({
    String? kind,
    double? radius,
    double? width,
    String? color,
    String? focused,
    String? error,
    String? focusedError,
  }) => FieldBorder(
    kind: kind ?? this.kind,
    radius: radius ?? this.radius,
    width: width ?? this.width,
    color: color ?? this.color,
    focused: focused ?? this.focused,
    error: error ?? this.error,
    focusedError: focusedError ?? this.focusedError,
  );
}

const _borderArgs = [
  'border',
  'enabledBorder',
  'focusedBorder',
  'errorBorder',
  'focusedErrorBorder',
];

const _prefix = 'final x = ';

/// `InputDecoration(…)` of [source] parsed, with the text it was parsed in.
(ArgumentList, String)? _decoration(String? source) {
  if (source == null || source.trim().isEmpty) return null;
  final text = '$_prefix${source.trim()};';
  final unit = parseString(content: text, throwIfDiagnostics: false).unit;
  final decl = unit.declarations.firstOrNull;
  if (decl is! TopLevelVariableDeclaration) return null;
  final c = _call(decl.variables.variables.first.initializer);
  return c == null || c.$1 != 'InputDecoration' ? null : (c.$2, text);
}

/// The border of an `InputDecoration(…)` [decoration], or null when it has
/// none set.
FieldBorder? fieldBorderOf(String? decoration) {
  final d = _decoration(decoration);
  if (d == null) return null;
  final args = _named(d.$1);
  if (!_borderArgs.any(args.containsKey)) return null;
  final borders = [
    for (final k in _borderArgs)
      if (args[k] != null) args[k]!,
  ];
  if (borders.every((e) => e.toSource() == 'InputBorder.none')) {
    return const FieldBorder(kind: 'none');
  }
  String? colorOf(String key) {
    final b = _call(args[key]);
    final side = b == null ? null : _call(_named(b.$2)['borderSide']);
    return side == null ? null : _named(side.$2)['color']?.toSource();
  }

  final main = _call(args['enabledBorder'] ?? args['border']);
  var kind = 'outline';
  var radius = 4.0, width = 1.0;
  if (main != null) {
    if (main.$1 == 'UnderlineInputBorder') kind = 'underline';
    final a = _named(main.$2);
    final r = RegExp(r'circular\(\s*([\d.]+)\s*\)').firstMatch(a['borderRadius']?.toSource() ?? '');
    if (r != null) radius = double.parse(r[1]!);
    final side = _call(a['borderSide']);
    if (side != null) {
      width = double.tryParse(_named(side.$2)['width']?.toSource() ?? '') ?? width;
    }
  }
  return FieldBorder(
    kind: kind,
    radius: radius,
    width: width,
    color: colorOf('enabledBorder') ?? colorOf('border'),
    focused: colorOf('focusedBorder'),
    error: colorOf('errorBorder'),
    focusedError: colorOf('focusedErrorBorder'),
  );
}

/// [decoration] (an `InputDecoration(…)`, or null) with border [b] in its
/// four states (null removes them). Its other settings stay.
String setFieldBorder(String? decoration, FieldBorder? b) {
  final d = _decoration(decoration);
  final keep = <String>[
    if (d != null)
      for (final a in d.$1.arguments)
        if (!(a is NamedArgument && _borderArgs.contains(a.name.lexeme)))
          d.$2.substring(a.offset, a.end),
  ];
  String border(String? color) {
    final cls = b!.kind == 'underline' ? 'UnderlineInputBorder' : 'OutlineInputBorder';
    final w = _n(b.width);
    final side = color == null ? 'BorderSide(width: $w)' : 'BorderSide(color: $color, width: $w)';
    return '$cls(borderSide: $side, borderRadius: BorderRadius.circular(${_n(b.radius)}))';
  }

  final borders = b == null
      ? const <String>[]
      : b.kind == 'none'
      ? ['border: InputBorder.none']
      : [
          'enabledBorder: ${border(b.color)}',
          'focusedBorder: ${border(b.focused ?? b.color)}',
          'errorBorder: ${border(b.error)}',
          'focusedErrorBorder: ${border(b.focusedError ?? b.error)}',
        ];
  return 'InputDecoration(${[...keep, ...borders].join(', ')})';
}

String _n(double v) => v == v.roundToDouble() ? '${v.toInt()}.0' : '$v';
