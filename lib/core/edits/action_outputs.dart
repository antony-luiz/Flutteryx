import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

import 'actions_codec.dart';
import 'local_db_actions.dart';
import 'source_edit.dart';

/// Action outputs (FlutterFlow "Action Output Variable Name"): the result of
/// a custom action, API call or Supabase query kept in a field and used later
/// in the page: of the page model (`_model.name`) in FlutterFlow projects, of
/// the page's `State` (`name`) otherwise.

/// The comment FlutterFlow writes above an action output field.
const actionOutputMarker = 'Stores action output result for';

/// Kinds of action whose result can be stored.
const outputKinds = {
  StepKind.customAction,
  StepKind.apiCall,
  StepKind.supabase,
  StepKind.confirmDialog,
  StepKind.datePicker,
  StepKind.stripe,
  StepKind.push,
  StepKind.pickImage,
  StepKind.uploadFile,
  StepKind.downloadFile,
  StepKind.localDb,
  StepKind.biometrics,
  StepKind.location,
};

/// `_model.name` / `name` → `name`: a target that can be an output field.
String? outputFieldOf(String target) {
  final m = RegExp(r'^(?:_model\.)?([A-Za-z_]\w*)$').firstMatch(target.trim());
  if (m == null || const {'true', 'false', 'null', 'this'}.contains(m[1])) return null;
  return m[1];
}

/// Steps whose result goes to a field (a new output or a page variable).
Iterable<ActionStep> outputSteps(Iterable<ActionStep> steps) =>
    steps.where((s) => outputKinds.contains(s.kind) && outputFieldOf(s.value) != null);

/// `Future<String?>` → `String?`; `void`/nothing → `dynamic`.
String _unwrapFuture(String? t) {
  var r = (t ?? '').trim();
  final m = RegExp(r'^Future(?:Or)?<(.*)>$').firstMatch(r);
  if (m != null) r = m[1]!.trim();
  if (r.isEmpty || r == 'void' || r == 'Future') return 'dynamic';
  return r;
}

String _nullable(String t) => t == 'dynamic' || t.endsWith('?') ? t : '$t?';

/// The Dart type of the result of [s]. [actionReturns]: custom action name
/// → declared return type (`Future<String?>`).
String outputType(ActionStep s, {Map<String, String?> actionReturns = const {}}) {
  switch (s.kind) {
    case StepKind.customAction:
      return _nullable(_unwrapFuture(actionReturns[s.field]));
    case StepKind.apiCall:
      return 'ApiCallResponse?';
    case StepKind.supabase:
      final op = SupaOp.of(s.title);
      final table = s.page;
      if (table != null && table.isNotEmpty) {
        final row = '${table.replaceFirst(RegExp(r'Table$'), '')}Row';
        return op == SupaOp.insert ? '$row?' : 'List<$row>?';
      }
      return op == SupaOp.select ? 'List<Map<String, dynamic>>?' : 'dynamic';
    case StepKind.confirmDialog:
    case StepKind.stripe:
    case StepKind.biometrics:
      return 'bool?';
    case StepKind.location:
      return s.title == 'latlng' ? 'LatLng?' : 'Position?';
    case StepKind.push:
      return s.title == 'token' ? 'String?' : 'bool?';
    case StepKind.pickImage:
    case StepKind.uploadFile:
    case StepKind.downloadFile:
      return 'String?';
    case StepKind.datePicker:
      return s.title == 'time' ? 'TimeOfDay?' : 'DateTime?';
    case StepKind.localDb:
      return localDbOutputType(s);
    default:
      return 'dynamic';
  }
}

/// What the output comment names (`Custom Action - abrirPagamento`); the
/// Supabase table name is the last part, so plain row maps know their columns.
String outputSource(ActionStep s) => switch (s.kind) {
  StepKind.customAction => 'Custom Action - ${s.field}',
  StepKind.apiCall => 'Backend Call - API (${s.field})',
  StepKind.supabase =>
    'Backend Call - ${switch (SupaOp.of(s.title)) {
      SupaOp.select => 'Query Rows',
      SupaOp.insert => 'Insert Row',
      SupaOp.update => 'Update Row(s)',
      SupaOp.delete => 'Delete Row(s)',
    }} - ${s.field.isNotEmpty ? s.field : (s.page ?? '')}',
  StepKind.confirmDialog => 'Alert Dialog - Confirm Dialog',
  StepKind.datePicker => 'Date/Time Picker',
  StepKind.stripe => 'Stripe Payment - ${s.field}',
  StepKind.push => 'Push Notification - ${s.title}',
  StepKind.pickImage => 'Upload/Download Media - ${s.title}',
  StepKind.uploadFile => 'Supabase Storage - Upload (${s.text})',
  StepKind.downloadFile => 'Upload/Download Media - Download',
  StepKind.localDb => 'Local Database - ${s.title} - ${s.field}',
  StepKind.biometrics => 'Biometric Verification',
  StepKind.location => 'Get Current Location',
  _ => s.kind.name,
};

/// The Supabase table named by an output comment (`… - clientes]`).
String? outputTableOf(String comment) =>
    RegExp(r'\[Backend Call - [^\]]*? - (\w+)\]').firstMatch(comment)?[1];

/// Declares `<type> <name>;` with FlutterFlow's comment when it is not there
/// yet: in the page model, or in the `State` of [stateOf].
String ensureOutputField(
  String modelSource,
  String name,
  String type,
  String source, {
  String? stateOf,
}) {
  final unit = parseString(content: modelSource, throwIfDiagnostics: false).unit;
  ClassDeclaration? model;
  for (final d in unit.declarations) {
    if (d is! ClassDeclaration) continue;
    final ok = stateOf == null
        ? d.namePart.typeName.lexeme.endsWith('Model')
        : d.extendsClause?.superclass.toSource() == 'State<$stateOf>';
    if (ok) model = d;
  }
  if (model == null) return modelSource;
  final body = model.body;
  if (body is! BlockClassBody) return modelSource;
  for (final m in body.members) {
    if (m is FieldDeclaration && m.fields.variables.any((v) => v.name.lexeme == name)) {
      return modelSource;
    }
  }
  final eol = modelSource.contains('\r\n') ? '\r\n' : '\n';
  final text = '$eol  // $actionOutputMarker [$source] action.$eol  $type $name;$eol';
  return applyEdits(modelSource, [SourceEdit.insert(body.leftBracket.end, text)]).$1;
}

/// How a list value is used (FlutterFlow "Available Options").
enum ListAccess { whole, length, first, last, at }

/// `List<XRow>?` → `XRow`; null when [type] is not a list.
String? listItemType(String type) => RegExp(r'^List<(.+)>\??$').firstMatch(type.trim())?[1]?.trim();

/// Whether a value going into [type] must not be null (FlutterFlow then
/// writes `!`: `_model.x!.elementAtOrNull(0)!.campo!`).
bool needsNonNull(String? type) {
  final t = (type ?? '').trim();
  return t.isNotEmpty && !t.endsWith('?') && t != 'dynamic' && t != 'var' && t != 'Object';
}

/// Dart for using the list [code] (of [type]) as [access]; [field] reads one
/// value of the item (`?.nome` for a row, `?['nome']` for a map). [nonNull]:
/// the value goes somewhere that can't be null, so `!` instead of `?`.
String listAccessDart(
  String code,
  String type, {
  required ListAccess access,
  int index = 0,
  String field = '',
  bool mapItem = false,
  bool nonNull = false,
}) {
  final nullable = type.trim().endsWith('?');
  final q = nullable ? (nonNull ? '!' : '?') : '';
  final b = nonNull ? '!' : '';
  final item = switch (access) {
    ListAccess.whole => nonNull && nullable ? '$code!' : code,
    ListAccess.length => '$code$q.length',
    ListAccess.first => '$code$q.firstOrNull$b',
    ListAccess.last => '$code$q.lastOrNull$b',
    ListAccess.at => '$code$q.elementAtOrNull($index)$b',
  };
  if (field.isEmpty || access == ListAccess.whole || access == ListAccess.length) return item;
  if (mapItem) return nonNull ? "$item['$field']" : "$item?['$field']";
  return nonNull ? '$item.$field!' : '$item?.$field';
}

/// [code] (of [type]) going where [target] can't be null: `x!` when [type]
/// may be null (FlutterFlow's `_model.addToDiag(_model.logcoletar!)`).
String nonNullCode(String code, String type, String? target) {
  if (!needsNonNull(target) || !type.trim().endsWith('?') || code.endsWith('!')) return code;
  final simple = RegExp(r'^[\w.()?!\[\]]+$').hasMatch(code);
  return simple ? '$code!' : '($code)!';
}

/// Removes the action output fields (marked `// Stores action output result
/// for …`) of the model, or of the State of [stateOf], that [used] says
/// nothing reads or writes anymore: renaming an output in a flow leaves no
/// old field behind.
String dropUnusedOutputFields(String source, bool Function(String name) used, {String? stateOf}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final edits = <SourceEdit>[];
  for (final d in unit.declarations) {
    if (d is! ClassDeclaration) continue;
    final ok = stateOf == null
        ? d.namePart.typeName.lexeme.endsWith('Model')
        : d.extendsClause?.superclass.toSource() == 'State<$stateOf>';
    final body = d.body;
    if (!ok || body is! BlockClassBody) continue;
    for (final m in body.members) {
      if (m is! FieldDeclaration || m.fields.variables.length != 1) continue;
      // The comment right above the field (others may come before it).
      Token? comment = m.firstTokenAfterCommentAndMetadata.precedingComments;
      while (comment?.next != null) {
        comment = comment!.next;
      }
      if (comment == null || !comment.lexeme.contains(actionOutputMarker)) continue;
      // The doc comment of the class's fields belongs to the model, not to it.
      if (comment.lexeme.startsWith('///')) continue;
      final name = m.fields.variables.single.name.lexeme;
      if (used(name)) continue;
      var start = source.lastIndexOf('\n', comment.offset) + 1;
      var end = source.indexOf('\n', m.end);
      end = end < 0 ? source.length : end + 1;
      // A blank line left above goes too.
      if (start >= 2 && source.substring(0, start).endsWith('\n\n')) start--;
      edits.add(SourceEdit(start, end - start, ''));
    }
  }
  return edits.isEmpty ? source : applyEdits(source, edits).$1;
}
