import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import 'source_edit.dart';
import 'widget_ops.dart' show ensureImport;

/// FlutterFlow components placed on a page: the page keeps the component's
/// model (`late MenuTELA0Model menuTELA0Model;`, created in `initState` and
/// disposed in `dispose`) and the instance is wrapped in `wrapWithModel`.

/// `MenuTELA0Widget` → `MenuTELA0`.
String componentBase(String widgetClass) =>
    widgetClass.endsWith('Widget') ? widgetClass.substring(0, widgetClass.length - 6) : widgetClass;

ClassDeclaration? _modelClass(CompilationUnit unit) {
  for (final d in unit.declarations) {
    if (d is ClassDeclaration && d.namePart.typeName.lexeme.endsWith('Model')) return d;
  }
  return null;
}

/// A free field name for [base]'s model in the page model:
/// `menuTELA0Model`, then `menuTELA0Model1`, `menuTELA0Model2`… as FlutterFlow.
String nextComponentModelField(String modelSource, String base) {
  final stem = '${base[0].toLowerCase()}${base.substring(1)}Model';
  bool taken(String n) => RegExp('\\b${RegExp.escape(n)}\\b').hasMatch(modelSource);
  if (!taken(stem)) return stem;
  for (var i = 1; ; i++) {
    if (!taken('$stem$i')) return '$stem$i';
  }
}

/// The page-instance wrapper FlutterFlow writes around a component.
String wrapWithModelSource(String field, String instance) =>
    'wrapWithModel(model: _model.$field, updateCallback: () => safeSetState(() {}), '
    'child: $instance)';

/// Declares [field] (a [modelClass]) in the page model, creates it in
/// `initState` and disposes it in `dispose`; imports the component
/// ([importUri]). Unchanged when the model class isn't found.
String addComponentModel(
  String modelSource, {
  required String field,
  required String modelClass,
  required String importUri,
}) {
  final unit = parseString(content: modelSource, throwIfDiagnostics: false).unit;
  final model = _modelClass(unit);
  final body = model?.body;
  if (body is! BlockClassBody) return modelSource;
  final eol = modelSource.contains('\r\n') ? '\r\n' : '\n';
  final label = '${modelClass[0].toLowerCase()}${modelClass.substring(1, modelClass.length - 5)}';
  final create = '$field = createModel(context, () => $modelClass());';
  final dispose = '$field.dispose();';
  final edits = <SourceEdit>[];
  MethodDeclaration? method(String name) {
    for (final m in body.members) {
      if (m is MethodDeclaration && m.name.lexeme == name) return m;
    }
    return null;
  }

  // Field after the last field (before the methods), like FlutterFlow.
  final fields = body.members.whereType<FieldDeclaration>();
  final fieldAt = fields.isEmpty ? body.leftBracket.end : fields.last.end;
  edits.add(
    SourceEdit.insert(
      fieldAt,
      '$eol  // Model for $label component.$eol  late $modelClass $field;',
    ),
  );
  String? addTo(MethodDeclaration? m, String line) {
    final b = m?.body;
    if (b is! BlockFunctionBody) return line;
    final st = b.block.statements;
    edits.add(
      st.isEmpty
          ? SourceEdit.insert(b.block.leftBracket.end, '$eol    $line$eol  ')
          : SourceEdit.insert(st.last.end, '$eol    $line'),
    );
    return null;
  }

  final missing = <String>[
    if (addTo(method('initState'), create) case final l?)
      '$eol  @override$eol  void initState(BuildContext context) {$eol    $l$eol  }$eol',
    if (addTo(method('dispose'), dispose) case final l?)
      '$eol  @override$eol  void dispose() {$eol    $l$eol  }$eol',
  ];
  if (missing.isNotEmpty) edits.add(SourceEdit.insert(body.rightBracket.offset, missing.join()));
  final out = applyEdits(modelSource, edits).$1;
  return ensureImport(out, importUri);
}

/// Removes [field] (a component model) from the page model: its declaration
/// and comment, its `createModel` and its `dispose()`.
String removeComponentModel(String modelSource, String field) {
  final f = RegExp.escape(field);
  const nl = r'\r?\n[ \t]*', end = r'[ \t]*(?=\r?\n)';
  return modelSource
      .replaceAll(
        RegExp('$nl// Model for [^\\n]*component\\.[ \\t]*(?=\\r?\\n[ \\t]*late \\w+ $f;)'),
        '',
      )
      .replaceAll(RegExp('${nl}late \\w+ $f;$end'), '')
      .replaceAll(RegExp('$nl$f\\s*=\\s*createModel\\([^;]*\\);$end'), '')
      .replaceAll(RegExp('$nl$f\\s*\\.dispose\\(\\);$end'), '');
}
