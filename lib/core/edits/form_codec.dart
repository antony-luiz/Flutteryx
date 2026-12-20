/// Forms (FlutterFlow's Form widget and "Validate Form" action): a field's
/// "required" validation and the check that stops an action when the form
/// isn't valid.
library;

import '../codec/dart_writer.dart';

/// How a text field validates, read from its `validator:`.
class FieldValidation {
  const FieldValidation({this.required = false, this.message = '', this.minLength, this.ff});

  /// Empty is refused.
  final bool required;

  /// Text shown under the field when it is refused.
  final String message;

  /// Fewer letters are refused.
  final int? minLength;

  /// FlutterFlow's validator in the model (`_model.xValidator.asValidator(
  /// context)`): edited there, shown as is.
  final String? ff;

  bool get any => required || minLength != null || ff != null;
}

/// [source] of a `validator:` (null when the field has none).
FieldValidation validationOf(String? source) {
  final s = source?.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s == null || s.isEmpty) return const FieldValidation();
  final ff = RegExp(r'^_model\s?\.\s?(\w+)\s?\.\s?asValidator\(context\)$').firstMatch(s);
  if (ff != null) return FieldValidation(required: true, ff: ff[1]);
  final str = r"""('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")""";
  final req = RegExp(r'^\(value\) => value == null \|\| value\.isEmpty \? ' + str + r' : (.+)$')
      .firstMatch(s);
  if (req != null) {
    final min = RegExp(r'^value\.length < (\d+) \? ' + str + r' : null$').firstMatch(req[2]!);
    return FieldValidation(
      required: true,
      message: _unquote(req[1]!),
      minLength: min == null ? null : int.parse(min[1]!),
    );
  }
  final min = RegExp("^\\(value\\) => \\(value \\?\\? ''\\)\\.length < (\\d+) \\? $str : null\$")
      .firstMatch(s);
  if (min != null) {
    return FieldValidation(minLength: int.parse(min[1]!), message: _unquote(min[2]!));
  }
  return const FieldValidation();
}

/// The `validator:` for [v], or null when nothing is checked.
String? validatorCode(FieldValidation v) {
  final msg = DartWriter.string(v.message.isEmpty ? 'Campo obrigatório' : v.message);
  final min = v.minLength;
  if (v.required) {
    final rest = min == null ? 'null' : 'value.length < $min ? $msg : null';
    return '(value) => value == null || value.isEmpty ? $msg : $rest';
  }
  if (min != null) return "(value) => (value ?? '').length < $min ? $msg : null";
  return null;
}

String _unquote(String q) => q.substring(1, q.length - 1).replaceAll(r"\'", "'");

/// FlutterFlow's "Validate Form": stops the action when the form of [key]
/// isn't valid (each field shows its message).
String validateFormCode(String key) =>
    'if ($key.currentState == null || !$key.currentState!.validate()) {\n'
    'return;\n'
    '}';

/// The form key a "Validate Form" `if` checks ([condition] its condition
/// source), or null.
String? validatedFormKey(String condition) {
  final c = condition.replaceAll(RegExp(r'\s+'), '');
  final m = RegExp(r'^((?:_model\.)?\w+)\.currentState==null\|\|!\1\.currentState!\.validate\(\)$')
      .firstMatch(c);
  return m?[1];
}
