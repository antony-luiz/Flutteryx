import '../model/loom_node.dart';

import '../../app/i18n.dart';

/// A text replacement on the original source.
class SourceEdit {
  const SourceEdit(this.offset, this.length, this.text);
  const SourceEdit.insert(this.offset, this.text) : length = 0;
  const SourceEdit.delete(this.offset, this.length) : text = '';

  final int offset;
  final int length;
  final String text;
  int get end => offset + length;

  @override
  String toString() => 'Edit($offset+$length -> ${text.length} chars)';
}

/// Applies non-overlapping [edits] (all relative to [source]) and returns
/// the new source plus the spans the edits occupy in the new text.
(String, List<SourceSpan>) applyEdits(String source, List<SourceEdit> edits) {
  final sorted = [...edits]
    ..sort((a, b) {
      final c = a.offset.compareTo(b.offset);
      if (c != 0) return c;
      // At the same offset, insertions go before replacements so a removal
      // starting at X never swallows text inserted at X.
      return a.length.compareTo(b.length);
    });
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i].offset < sorted[i - 1].end) {
      throw StateError(trf('Overlapping edits: {0} / {1}', [sorted[i - 1], sorted[i]]));
    }
  }
  final b = StringBuffer();
  final regions = <SourceSpan>[];
  var pos = 0;
  for (final e in sorted) {
    b.write(source.substring(pos, e.offset));
    regions.add(SourceSpan(b.length, e.text.length));
    b.write(e.text);
    pos = e.end;
  }
  b.write(source.substring(pos));
  return (b.toString(), regions);
}

/// Text layout helpers shared by the edit operations.
class TextLayout {
  TextLayout(this.source) : eol = source.contains('\r\n') ? '\r\n' : '\n';

  final String source;

  /// Line ending used by the file (preserved by inserted text).
  final String eol;

  int lineStart(int offset) {
    var i = offset;
    while (i > 0 && source.codeUnitAt(i - 1) != 0x0A) {
      i--;
    }
    return i;
  }

  int lineEnd(int offset) {
    var i = offset;
    while (i < source.length && source.codeUnitAt(i) != 0x0A) {
      i++;
    }
    if (i > 0 && i <= source.length && source.codeUnitAt(i - 1) == 0x0D) {
      return i - 1;
    }
    return i;
  }

  /// Leading whitespace of the line containing [offset].
  String indentAt(int offset) {
    final s = lineStart(offset);
    var i = s;
    while (i < source.length && (source.codeUnitAt(i) == 0x20 || source.codeUnitAt(i) == 0x09)) {
      i++;
    }
    return source.substring(s, i);
  }

  /// True when only whitespace precedes [offset] on its line.
  bool startsLine(int offset) {
    final s = lineStart(offset);
    return source.substring(s, offset).trim().isEmpty;
  }

  bool hasNewlineBetween(int a, int b) => a < b && source.substring(a, b).contains('\n');

  /// Offset of the first non-whitespace char at or after [offset].
  int skipWhitespace(int offset) {
    var i = offset;
    while (i < source.length && _isWs(source.codeUnitAt(i))) {
      i++;
    }
    return i;
  }

  /// Offset of the first non-whitespace/non-comment char at or after
  /// [offset].
  int skipTrivia(int offset) {
    var i = offset;
    while (i < source.length) {
      final c = source.codeUnitAt(i);
      if (_isWs(c)) {
        i++;
      } else if (source.startsWith('//', i)) {
        while (i < source.length && source.codeUnitAt(i) != 0x0A) {
          i++;
        }
      } else if (source.startsWith('/*', i)) {
        final e = source.indexOf('*/', i + 2);
        i = e < 0 ? source.length : e + 2;
      } else {
        break;
      }
    }
    return i;
  }

  /// Unit of indentation used by the file (2 spaces default).
  String get indentUnit => '  ';

  /// Re-indents continuation lines of [text] from [from] to [to].
  String reindent(String text, String from, String to) {
    if (from == to || !text.contains('\n')) return text;
    final lines = text.split('\n');
    for (var i = 1; i < lines.length; i++) {
      final l = lines[i];
      if (l.startsWith(from)) {
        lines[i] = to + l.substring(from.length);
      } else if (l.trim().isEmpty) {
        // keep blank lines
      } else if (from.length > to.length) {
        // Line less indented than expected: strip what we can.
        final strip = l.length - l.trimLeft().length;
        final keep = strip - (from.length - to.length);
        lines[i] = (keep > 0 ? ' ' * keep : '') + l.trimLeft();
      } else {
        lines[i] = to.substring(0, to.length - from.length) + l;
      }
    }
    return lines.join('\n');
  }

  static bool _isWs(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;
}

/// A comma-separated list between brackets: argument lists and list
/// literals. Offsets are absolute.
class SeparatedList {
  SeparatedList({
    required this.open,
    required this.close,
    required this.items,
    required this.layout,
  });

  /// Offset of the opening bracket.
  final int open;

  /// Offset of the closing bracket.
  final int close;
  final List<SourceSpan> items;
  final TextLayout layout;

  String get _src => layout.source;
  String get eol => layout.eol;

  /// One item per line?
  bool get isMultiline {
    if (items.isEmpty) return false;
    return layout.hasNewlineBetween(open, items.first.offset);
  }

  /// Offset just after the comma following item [i], or null.
  int? commaAfter(int i) {
    final p = layout.skipTrivia(items[i].end);
    if (p < _src.length && _src.codeUnitAt(p) == 0x2C) return p + 1;
    return null;
  }

  String get itemIndent => items.isEmpty
      ? layout.indentAt(open) + layout.indentUnit
      : layout.indentAt(items.first.offset);

  /// Inserts [text] so it becomes item [index].
  SourceEdit insert(int index, String text, {String? fromIndent}) {
    final indent = itemIndent;
    String fit(String t) => fromIndent == null ? t : layout.reindent(t, fromIndent, indent);
    if (items.isEmpty) {
      return SourceEdit.insert(open + 1, text);
    }
    if (index < items.length) {
      final at = items[index].offset;
      if (isMultiline && layout.startsLine(at)) {
        return SourceEdit.insert(at, '${fit(text)},$eol$indent');
      }
      return SourceEdit.insert(at, '${fit(text)}, ');
    }
    // Append.
    final last = items.length - 1;
    final comma = commaAfter(last);
    if (isMultiline) {
      if (comma != null) {
        return SourceEdit.insert(comma, '$eol$indent${fit(text)},');
      }
      return SourceEdit.insert(items[last].end, ',$eol$indent${fit(text)}');
    }
    if (comma != null) return SourceEdit.insert(comma, ' $text,');
    return SourceEdit.insert(items[last].end, ', $text');
  }

  /// Removes item [i] together with its separator.
  SourceEdit remove(int i) {
    if (items.length == 1) {
      // Empty the brackets entirely.
      return SourceEdit(open + 1, close - open - 1, '');
    }
    if (i < items.length - 1) {
      final start = _lineAwareStart(i);
      final next = items[i + 1].offset;
      final comma = commaAfter(i);
      if (start < items[i].offset && comma != null) {
        // Item starts its own line: remove its lines through the end of the
        // line holding its comma, keeping comments that precede the next
        // item.
        final lineEnd = layout.lineEnd(comma);
        if (lineEnd <= next && _src.substring(comma, lineEnd).trim().isEmpty ||
            lineEnd <= next && _src.substring(comma, lineEnd).trim().startsWith('//')) {
          var to = lineEnd;
          if (to < _src.length && _src.codeUnitAt(to) == 0x0D) to++;
          if (to < _src.length && _src.codeUnitAt(to) == 0x0A) to++;
          if (to <= next) return SourceEdit(start, to - start, '');
        }
      }
      return SourceEdit(items[i].offset, next - items[i].offset, '');
    }
    // Last item: remove from end of previous item (keeping its comma).
    final prevComma = commaAfter(i - 1);
    final ownComma = commaAfter(i);
    // Without its own trailing comma (`Icon(x, size: 16)`) the previous
    // comma goes too, so no `Icon(x,)` is left.
    final from = ownComma == null ? items[i - 1].end : prevComma ?? items[i - 1].end;
    final to = ownComma != null && prevComma != null ? ownComma : items[i].end;
    return SourceEdit(from, to - from, '');
  }

  int _lineAwareStart(int i) {
    final o = items[i].offset;
    if (isMultiline && layout.startsLine(o)) return layout.lineStart(o);
    return o;
  }

  SourceEdit replace(int i, String text) => SourceEdit(items[i].offset, items[i].length, text);
}
