/// Local state of a page or component (FlutterFlow "Page State" /
/// "Component State"): fields of the page model (`*_model.dart`) in
/// FlutterFlow projects, of the page's `State` otherwise.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import 'source_edit.dart';
import 'typed_value.dart';

/// Types offered when creating a state variable.
const localStateTypes = [
  'String',
  'int',
  'double',
  'bool',
  'DateTime',
  'List<String>',
  'List<int>',
  'List<double>',
  'List<bool>',
];

ClassDeclaration? _target(CompilationUnit unit, String? stateOf) {
  ClassDeclaration? out;
  for (final d in unit.declarations) {
    if (d is! ClassDeclaration) continue;
    final ok = stateOf == null
        ? d.namePart.typeName.lexeme.endsWith('Model')
        : d.extendsClause?.superclass.toSource() == 'State<$stateOf>';
    if (ok) out = d;
  }
  return out;
}

/// Declaration of a state variable: lists start empty, other values
/// without [initial] are nullable (`String? nome;`).
String localStateDeclaration(String type, String name, String? initial) {
  final t = type.trim();
  final init = initial?.trim() ?? '';
  if (init.isNotEmpty) return '$t $name = $init;';
  if (valueKindOf(t) == ValueKind.list) return '$t $name = [];';
  return '${t.endsWith('?') ? t : '$t?'} $name;';
}

/// FlutterFlow's helpers next to a list field (`addToX`, `removeFromX`…).
List<String> _listHelpers(String type, String name) {
  final item = RegExp(r'^List<(.+)>$').firstMatch(type.trim())?[1];
  if (item == null) return const [];
  final cap = name[0].toUpperCase() + name.substring(1);
  return [
    'void addTo$cap($item item) => $name.add(item);',
    'void removeFrom$cap($item item) => $name.remove(item);',
    'void removeAtIndexFrom$cap(int index) => $name.removeAt(index);',
    'void insertAtIndexIn$cap(int index, $item item) => $name.insert(index, item);',
    'void update${cap}AtIndex(int index, Function($item) updateFn) =>\n'
        '      $name[index] = updateFn($name[index]);',
  ];
}

/// Adds the state variable [name] to the page model ([ff]) or to the
/// `State` of [stateOf]. Unchanged when the class is missing or the name
/// is taken.
String addLocalState(
  String source, {
  required String type,
  required String name,
  String? initial,
  String? stateOf,
  bool ff = false,
  bool component = false,
}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final cls = _target(unit, stateOf);
  final body = cls?.body;
  if (body is! BlockClassBody) return source;
  for (final m in body.members) {
    if (m is FieldDeclaration && m.fields.variables.any((v) => v.name.lexeme == name)) {
      return source;
    }
  }
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final lines = [
    localStateDeclaration(type, name, initial),
    if (ff) ..._listHelpers(type, name),
  ].map((l) => '  $l').join(eol);
  if (ff) {
    // Under FlutterFlow's "Local state fields" comment (added when missing).
    final header = RegExp(r'///\s+Local state fields for this \w+\.[^\n]*\n');
    final h = header.firstMatch(source.substring(body.leftBracket.end));
    if (h != null) {
      final at = body.leftBracket.end + h.end;
      return applyEdits(source, [SourceEdit.insert(at, '$eol$lines$eol')]).$1;
    }
    final title = '  ///  Local state fields for this ${component ? 'component' : 'page'}.';
    return applyEdits(source, [
      SourceEdit.insert(body.leftBracket.end, '$eol$title$eol$eol$lines$eol'),
    ]).$1;
  }
  return applyEdits(source, [SourceEdit.insert(body.leftBracket.end, '$eol$lines$eol')]).$1;
}

/// Removes the state variable [name] (and FlutterFlow's list helpers).
String removeLocalState(String source, String name, {String? stateOf}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final body = _target(unit, stateOf)?.body;
  if (body is! BlockClassBody) return source;
  final cap = name.isEmpty ? '' : name[0].toUpperCase() + name.substring(1);
  final helpers = {
    'addTo$cap',
    'removeFrom$cap',
    'removeAtIndexFrom$cap',
    'insertAtIndexIn$cap',
    'update${cap}AtIndex',
  };
  final edits = <SourceEdit>[];
  for (final m in body.members) {
    final hit = switch (m) {
      FieldDeclaration(:final fields) =>
        fields.variables.length == 1 && fields.variables.single.name.lexeme == name,
      MethodDeclaration(:final name) => helpers.contains(name.lexeme),
      _ => false,
    };
    if (!hit) continue;
    // The whole line(s), with the indentation and line break.
    var start = m.firstTokenAfterCommentAndMetadata.offset;
    while (start > 0 && (source[start - 1] == ' ' || source[start - 1] == '\t')) {
      start--;
    }
    var end = m.end;
    if (end < source.length && source[end] == '\r') end++;
    if (end < source.length && source[end] == '\n') end++;
    edits.add(SourceEdit(start, end - start, ''));
  }
  if (edits.isEmpty) return source;
  // No run of blank lines left where the variable was.
  final out = applyEdits(source, edits).$1;
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final at = edits.map((e) => e.offset).reduce((a, b) => a < b ? a : b);
  final from = at > 4 ? at - 4 : 0;
  return out.replaceFirst(RegExp(r'\r?\n([ \t]*\r?\n){2,}'), '$eol$eol', from);
}

/// Adds FlutterFlow's widget state field (`// State field(s) for Calendar
/// widget.` + `DateTime? calendarSelectedDay;`) to the page model, or to
/// the `State` of [stateOf]. Unchanged when the class is missing or the
/// name is taken.
String addWidgetStateField(
  String source, {
  required String type,
  required String name,
  required String widget,
  String? stateOf,
  String? initial,
}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final body = _target(unit, stateOf)?.body;
  if (body is! BlockClassBody) return source;
  for (final m in body.members) {
    if (m is FieldDeclaration && m.fields.variables.any((v) => v.name.lexeme == name)) {
      return source;
    }
  }
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  // `final formKey = GlobalKey<FormState>();`: a value from the start.
  final decl = initial == null ? '$type $name;' : 'final $name = $initial;';
  final text = '$eol  // State field(s) for $widget widget.$eol  $decl$eol';
  return applyEdits(source, [SourceEdit.insert(body.leftBracket.end, text)]).$1;
}

/// FlutterFlow's text field state (`// State field(s) for TextField
/// widget.` + its focus node and controller): in the page model ([stateOf]
/// null, nullable fields disposed in the model's `dispose`) or in the `State`
/// of [stateOf] (created right away and disposed in `dispose`).
String addTextFieldState(
  String source, {
  required String controller,
  required String focusNode,
  String? stateOf,
}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final body = _target(unit, stateOf)?.body;
  if (body is! BlockClassBody) return source;
  for (final m in body.members) {
    if (m is FieldDeclaration &&
        m.fields.variables.any((v) => v.name.lexeme == controller || v.name.lexeme == focusNode)) {
      return source;
    }
  }
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final model = stateOf == null;
  final fields = model
      ? '  FocusNode? $focusNode;$eol  TextEditingController? $controller;'
      : '  final $controller = TextEditingController();$eol  final $focusNode = FocusNode();';
  final edits = <SourceEdit>[
    SourceEdit.insert(
      body.leftBracket.end,
      '$eol  // State field(s) for TextField widget.$eol$fields$eol',
    ),
  ];
  final disposeLines = model
      ? '    $focusNode?.dispose();$eol    $controller?.dispose();$eol'
      : '    $controller.dispose();$eol    $focusNode.dispose();$eol';
  MethodDeclaration? dispose;
  for (final m in body.members) {
    if (m is MethodDeclaration && m.name.lexeme == 'dispose') dispose = m;
  }
  final block = dispose?.body is BlockFunctionBody
      ? (dispose!.body as BlockFunctionBody).block
      : null;
  if (block != null) {
    // Before `super.dispose();` (a State) or at the end (a model).
    Statement? sup;
    for (final st in block.statements) {
      if (st.toSource().startsWith('super.dispose')) sup = st;
    }
    var at = sup?.offset ?? block.rightBracket.offset;
    while (at > 0 && (source[at - 1] == ' ' || source[at - 1] == '\t')) {
      at--;
    }
    // `void dispose() {}`: the lines go on their own, inside the braces.
    final empty = sup == null && source.substring(block.leftBracket.end, at).trim().isEmpty;
    edits.add(SourceEdit.insert(at, empty ? '$eol$disposeLines  ' : disposeLines));
  } else {
    final sup = model ? '' : '    super.dispose();$eol';
    edits.add(
      SourceEdit.insert(
        body.rightBracket.offset,
        '$eol  @override$eol  void dispose() {$eol$disposeLines$sup  }$eol',
      ),
    );
  }
  return applyEdits(source, edits).$1;
}

/// FlutterFlow creates a model's text field controller in the page's
/// `initState` (`_model.x ??= TextEditingController();`): adds those lines
/// to the `State` of [stateOf] (creating `initState` when missing).
String addModelInitLines(String source, String stateOf, List<String> lines) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final body = _target(unit, stateOf)?.body;
  if (body is! BlockClassBody) return source;
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final text = lines.map((l) => '    $l$eol').join();
  for (final m in body.members) {
    if (m is! MethodDeclaration || m.name.lexeme != 'initState') continue;
    final b = m.body;
    if (b is! BlockFunctionBody) return source;
    // After `_model = createModel(…)` / `super.initState()`, before the rest.
    Statement? after;
    for (final st in b.block.statements) {
      final s = st.toSource();
      if (s.startsWith('super.initState') || s.contains('createModel(')) after = st;
    }
    final at = after == null ? b.block.leftBracket.end : after.end;
    return applyEdits(source, [SourceEdit.insert(at, '$eol$text')]).$1;
  }
  return applyEdits(source, [
    SourceEdit.insert(
      body.leftBracket.end,
      '$eol  @override$eol  void initState() {$eol    super.initState();$eol$text  }$eol',
    ),
  ]).$1;
}

/// Removes a widget state field [name] that nothing uses any more: its
/// declaration, the lines that create and dispose it, and the `// State
/// field(s) for … widget.` comment left with no field under it.
String removeWidgetStateField(String source, String name, {String? stateOf}) {
  var out = removeLocalState(source, name, stateOf: stateOf);
  out = stripWidgetStateLines(out, name);
  return out;
}

/// Lines of [source] that only create or dispose [name]
/// (`_model.x ??= TextEditingController();`, `x?.dispose();`), and
/// `// State field(s) for … widget.` comments left with no field below.
String stripWidgetStateLines(String source, String name) {
  final n = RegExp.escape(name);
  final line = RegExp(
    r'^[ \t]*(?:(?:_model\.)?' +
        n +
        r'\s*\?\?=\s*[^;\n]*;|(?:_model\.)?' +
        n +
        r'\??\.dispose\(\);)[ \t]*\r?\n',
    multiLine: true,
  );
  var out = source.replaceAll(line, '');
  // A widget state comment followed by a blank line, `}` or another one.
  final orphan = RegExp(
    r'^[ \t]*// State field\(s\) for \w+ widget\.[ \t]*\r?\n(?=[ \t]*(?:\r?\n|}|// State field))',
    multiLine: true,
  );
  out = out.replaceAll(orphan, '');
  // An empty `dispose`/`initState` override left behind.
  out = out.replaceAll(
    RegExp(r'\r?\n[ \t]*@override[ \t]*\r?\n[ \t]*void dispose\(\) \{\s*super\.dispose\(\);\s*\}'),
    '',
  );
  return out;
}

/// [source] without the widget class [cls] and its `State` class (doc
/// comments and annotations included): deleting a page that shares its file
/// (a page in main.dart) leaves nothing behind.
String removeWidgetClass(String source, String cls) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final spans = <(int, int)>[];
  for (final d in unit.declarations) {
    if (d is! ClassDeclaration) continue;
    final name = d.namePart.typeName.lexeme;
    final isState = d.extendsClause?.superclass.toSource() == 'State<$cls>';
    if (name != cls && !isState) continue;
    var start = d.offset;
    while (start > 0 && (source[start - 1] == ' ' || source[start - 1] == '\t')) {
      start--;
    }
    var end = d.end;
    if (end < source.length && source[end] == '\r') end++;
    if (end < source.length && source[end] == '\n') end++;
    spans.add((start, end));
  }
  if (spans.isEmpty) return source;
  spans.sort((a, b) => b.$1.compareTo(a.$1));
  var out = source;
  for (final (s, e) in spans) {
    out = out.replaceRange(s, e, '');
  }
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  return out.replaceAll(RegExp(r'(\r?\n){3,}'), '$eol$eol');
}
