/// Custom widget names (FlutterFlow's widget names, like "colunaPrincipal"):
/// a `// name: x` comment first in the widget's argument list, so the name
/// moves, copies and deletes with the widget. FlutterFlow code has no such
/// comment; its names show in the state it wrote (`contatoTextController`)
/// and in a widget's query rows (`telatotalUsuariosLojasRowList`).
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/token.dart';

import '../model/loom_node.dart';
import 'page_query.dart';
import 'source_edit.dart';
import 'wrappers.dart';

final _comment = RegExp(r'\(\s*//[ \t]*name:[ \t]*([A-Za-z_]\w*)[ \t]*\r?\n');

/// A valid name: letters, digits and `_`, not starting with a digit.
bool isWidgetName(String s) => RegExp(r'^[A-Za-z_]\w*$').hasMatch(s);

/// The name written in [n]'s `// name:` comment ([src] its file), or null.
String? writtenWidgetName(LoomNode n, String src) {
  final args = n.argListSpan;
  if (args == null || args.end > src.length) return null;
  return _comment.matchAsPrefix(src, args.offset)?[1];
}

/// The name of [n] (the widget the tree shows): its comment, else the name
/// in its text field state or its query's rows. Null when unnamed.
String? widgetNameOf(LoomNode n, String src) {
  final written = writtenWidgetName(n, src);
  if (written != null) return written;
  // FlutterFlow's state: `_model.contatoTextController ??= …` (a text
  // field named "contato"), `_model.categoriaValueController` (a dropdown).
  final field = stateFieldName(n.props['controller']?.source);
  final m = field == null
      ? null
      : RegExp(r'^([a-z]\w*?)(?:Text|Value)Controller$').firstMatch(field);
  if (m != null) return m[1];
  final w = widgetQueryWrapper(n);
  final future = w?.props['future']?.source ?? w?.props['stream']?.source;
  if (w != null && future != null) {
    final q = pageQueryOf(future, w.source);
    final prefix = q == null ? null : queryNamePrefix(q);
    if (prefix != null && prefix != defaultWidgetPrefix(n)) return prefix;
  }
  return null;
}

/// The state field a widget property reads: `textController`,
/// `_model.emailTextController!`, `_model.emailTextController ??= …`.
String? stateFieldName(String? source) =>
    RegExp(r'^(?:_model\s*\.\s*)?(\w+)\s*(?:!|\?\?=[\s\S]*)?$')
        .firstMatch(source?.trim() ?? '')?[1];

/// The name FlutterFlow gives an unnamed widget in code (`container`,
/// `listView`).
String defaultWidgetPrefix(LoomNode n) {
  final t = n.baseType.replaceAll('.', '');
  return t.isEmpty ? 'widget' : t[0].toLowerCase() + t.substring(1);
}

/// Edits that write [name] in [n]'s comment (or remove it when null).
List<SourceEdit> widgetNameEdits(LoomNode n, String src, String? name) {
  final args = n.argListSpan;
  if (args == null) return const [];
  final m = _comment.matchAsPrefix(src, args.offset);
  final text = name == null ? '(' : '(\n// name: $name\n';
  final len = m == null ? 1 : m.end - args.offset;
  if (m == null && name == null) return const [];
  return [SourceEdit(args.offset, len, text)];
}

/// Edits renaming every identifier token [from] in [source] to [to]
/// (strings and comments untouched).
List<SourceEdit> identifierEdits(String source, String from, String to) {
  if (from == to) return const [];
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final out = <SourceEdit>[];
  Token? t = unit.beginToken;
  while (t != null && t.type != TokenType.EOF) {
    if (t.type == TokenType.IDENTIFIER && t.lexeme == from) {
      out.add(SourceEdit(t.offset, t.length, to));
    }
    t = t.next;
  }
  return out;
}

/// The state fields of a text field renamed after its widget [name], as
/// FlutterFlow names them: controller `nameTextController`, focus node
/// `nameFocusNode`, `nameTextControllerValidator`, `nameMask`. [controller]
/// and [focusNode] are the current names.
Map<String, String> textFieldRenames(String name, {String? controller, String? focusNode}) {
  final out = <String, String>{};
  if (controller != null) {
    final c = '${name}TextController';
    out[controller] = c;
    out['${controller}Validator'] = '${c}Validator';
    final old = RegExp(r'^(\w+?)TextController$').firstMatch(controller)?[1];
    if (old != null) out['${old}Mask'] = '${name}Mask';
  }
  if (focusNode != null) out[focusNode] = '${name}FocusNode';
  out.removeWhere((k, v) => k == v);
  return out;
}
