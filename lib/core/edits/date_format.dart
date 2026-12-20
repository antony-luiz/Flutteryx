/// A date shown as text in a chosen format: FlutterFlow's
/// `dateTimeFormat("dd/MM/yyyy", data, locale: …)` (inside
/// `valueOrDefault<String>(…, '-')` when it has a default), and
/// `DateFormat('dd/MM/yyyy').format(data)` (package intl) in other projects.
///
/// Pure Dart: no Flutter import (flutteryx-check builds with it).
library;

/// Formats offered in the editor: (pattern, description). Letters follow
/// package intl (`d` day, `M` month, `y` year, `E` weekday, `H` hour,
/// `m` minute); a few are intl skeletons (`Hm`, `MMMMEEEEd`) that the
/// locale turns into its own pattern.
const dateFormatPresets = <(String, String)>[
  ('dd', 'Dia (01–31)'),
  ('d/M/y', 'Dia/mês/ano curto'),
  ('d/MM/y', 'Dia/mês com 2 dígitos/ano'),
  ('dd/MM/yyyy', 'Data completa'),
  ('MM/y', 'Mês/ano'),
  ('yyyy-MM', 'Ano-mês'),
  ('d/M H:mm', 'Dia/mês e hora'),
  ('Hm', 'Hora e minuto'),
  ('EEEE', 'Dia da semana'),
  ('MMMMEEEEd', 'Dia da semana, dia e mês por extenso'),
];

/// FlutterFlow's "x minutes ago" format (`dateTimeFormat('relative', …)`).
const relativeDateFormat = 'relative';

/// Current date and time: FlutterFlow's `getCurrentTimestamp`, else
/// `DateTime.now()`.
String currentTimeCode({required bool ff}) => ff ? 'getCurrentTimestamp' : 'DateTime.now()';

/// The parts of a formatted date.
class DateFormatValue {
  const DateFormatValue(this.date, this.format, {this.fallback, this.nullable = false});

  /// Dart of the date (`getCurrentTimestamp`, `_model.data`).
  final String date;

  /// Pattern (`dd/MM/yyyy`).
  final String format;

  /// Text when the date is empty; null for none.
  final String? fallback;

  /// The date may be null (plain projects then check it before formatting).
  final bool nullable;
}

String _quote(String s, {bool double = false}) {
  final q = double ? '"' : "'";
  final body = s.replaceAll(r'\', r'\\').replaceAll(q, '\\$q').replaceAll(r'$', r'\$');
  return '$q$body$q';
}

String? _unquote(String s) {
  final t = s.trim();
  if (t.length < 2 || !(t.startsWith("'") || t.startsWith('"')) || t[0] != t[t.length - 1]) {
    return null;
  }
  return t
      .substring(1, t.length - 1)
      .replaceAll(r"\'", "'")
      .replaceAll(r'\"', '"')
      .replaceAll(r'\$', r'$')
      .replaceAll(r'\\', r'\');
}

/// Dart that shows [v] as text.
String dateFormatCode(DateFormatValue v, {required bool ff}) {
  if (ff) {
    final call =
        'dateTimeFormat(${_quote(v.format, double: true)}, ${v.date}, '
        'locale: FFLocalizations.of(context).languageCode)';
    return v.fallback == null ? call : 'valueOrDefault<String>($call, ${_quote(v.fallback!)})';
  }
  final f = 'DateFormat(${_quote(v.format)})';
  if (!v.nullable) return '$f.format(${v.date})';
  return '${v.date} == null ? ${_quote(v.fallback ?? '')} : $f.format(${v.date}!)';
}

/// Reads [src] written by [dateFormatCode] (or by FlutterFlow).
DateFormatValue? readDateFormat(String src) {
  final s = src.trim().replaceAll(RegExp(r'\s+'), ' ');
  const str = r"""('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")""";
  RegExpMatch? m(String re) => RegExp('^$re\$').firstMatch(s);
  // FlutterFlow, with or without a default.
  final ffCall =
      r'dateTimeFormat\( ?'
      '$str'
      r' ?, ?(.+?) ?(?:, ?locale: ?[^,()]+(?:\([^()]*\))?[^,()]*)? ?,? ?\)';
  if (m(
        r'valueOrDefault ?< ?String ?> ?\( ?'
        '$ffCall'
        r' ?, ?'
        '$str'
        r' ?,? ?\)',
      )
      case final r?) {
    final f = _unquote(r[1]!);
    if (f != null) return DateFormatValue(r[2]!.trim(), f, fallback: _unquote(r[3]!));
  }
  if (m(ffCall) case final r?) {
    final f = _unquote(r[1]!);
    if (f != null) return DateFormatValue(r[2]!.trim(), f);
  }
  // package intl.
  final intl =
      r'DateFormat\( ?'
      '$str'
      r' ?\) ?\. ?format\( ?(.+?)!? ?\)';
  if (m(
        r'(.+?) ?== ?null ?\? ?'
        '$str'
        r' ?: ?'
        '$intl',
      )
      case final r? when r[1]!.trim() == r[4]!.trim()) {
    final f = _unquote(r[3]!);
    final fb = _unquote(r[2]!);
    if (f != null) {
      return DateFormatValue(
        r[1]!.trim(),
        f,
        fallback: fb == null || fb.isEmpty ? null : fb,
        nullable: true,
      );
    }
  }
  if (m(intl) case final r?) {
    final f = _unquote(r[1]!);
    if (f != null) return DateFormatValue(r[2]!.trim(), f);
  }
  return null;
}
