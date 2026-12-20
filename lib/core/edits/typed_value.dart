/// What kind of value a variable takes, so the action editor asks for it
/// the right way (text without quotes, true/false, numbers only), and how
/// to clear it (FlutterFlow writes `''`, `[]`, `0`, `false`).
///
/// Pure Dart: no Flutter import.
library;

enum ValueKind { text, boolean, integer, decimal, list, other }

/// Kind of a Dart [type] (`String?`, `List<int>`, `bool`).
ValueKind valueKindOf(String type) {
  final t = type.trim().replaceAll(' ', '').replaceFirst(RegExp(r'\?$'), '');
  if (t == 'String') return ValueKind.text;
  if (t == 'bool') return ValueKind.boolean;
  if (t == 'int') return ValueKind.integer;
  if (t == 'double' || t == 'num') return ValueKind.decimal;
  if (RegExp(r'^(List|Iterable)(<.*>)?$').hasMatch(t)) return ValueKind.list;
  return ValueKind.other;
}

/// The empty value of [type], or null when it has none.
String? clearValueCode(String type) {
  final t = type.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  return switch (valueKindOf(t)) {
    ValueKind.text => "''",
    ValueKind.list => '[]',
    _ when t.endsWith('?') => 'null',
    ValueKind.boolean => 'false',
    ValueKind.integer => '0',
    ValueKind.decimal => '0.0',
    _ when t.startsWith('Set') => '{}',
    _ when t.startsWith('Map') => '{}',
    _ => null,
  };
}

/// Whether a variable of [varType] can fill a value of [target] (directly,
/// or by picking a field of a row, an item or the length of a list): the
/// value picker hides the rest (no texts offered for a chart's numbers).
/// An empty or unknown type on either side fits.
bool varFitsType(String varType, String target) {
  String base(String t) => t.trim().replaceAll(' ', '').replaceFirst(RegExp(r'\?$'), '');
  final v = base(varType);
  final t = base(target);
  if (t.isEmpty || v.isEmpty || v == 'dynamic' || v == 'Object') return true;
  final tk = valueKindOf(t);
  if (tk == ValueKind.text) return true; // Any value can be shown as text.
  final row = v.endsWith('Row');
  final vList = RegExp(r'^(List|Iterable)<(.+)>$').firstMatch(v);
  final vItem = vList?[2];
  bool numeric(String x) => x == 'int' || x == 'double' || x == 'num';
  switch (tk) {
    case ValueKind.list:
      if (vList == null) return row || v == 'List' || v == 'Iterable';
      final tItem = RegExp(r'^(List|Iterable)<(.+)>$').firstMatch(t)?[2];
      final vi = base(vItem!);
      if (tItem == null || vi == 'dynamic') return true;
      final ti = base(tItem);
      if (numeric(ti)) return numeric(vi) || vi.endsWith('Row');
      return vi == ti || vi.endsWith('Row');
    case ValueKind.integer:
    case ValueKind.decimal:
      // A list gives its length or an item; a row one of its fields.
      return numeric(v) || row || vList != null;
    case ValueKind.boolean:
      return v == 'bool' || row || vList != null;
    default:
      if (v == t) return true;
      if (row) return true;
      return vItem != null && base(vItem) == t;
  }
}
