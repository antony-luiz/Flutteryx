/// FlutterFlow's "Combine Text": pieces of fixed text and values joined in
/// one string (`'https://site.com/cliente?id=${row?.idPrincipal}'`).
///
/// Pure Dart (flutteryx-check builds with it).
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

/// One piece: fixed [text], or a value ([code], Dart).
class TextPart {
  const TextPart.text(this.text) : code = null;
  const TextPart.value(String this.code) : text = '';
  final String text;
  final String? code;

  bool get isValue => code != null;
}

/// The pieces of [source] when it is a string with values in it
/// (`'a${x}b'`), or null (a plain string, a variable, other code).
List<TextPart>? combinedTextOf(String source) {
  final unit = parseString(content: 'final x = ${source.trim()};', throwIfDiagnostics: false).unit;
  final decl = unit.declarations.firstOrNull;
  if (decl is! TopLevelVariableDeclaration) return null;
  final e = decl.variables.variables.first.initializer;
  final List<StringLiteral>? strings = switch (e) {
    StringInterpolation() => [e],
    AdjacentStrings(:final strings) => strings,
    _ => null,
  };
  if (strings == null) return null;
  final out = <TextPart>[];
  for (final s in strings) {
    if (s is SimpleStringLiteral) {
      if (s.isRaw) return null;
      out.add(TextPart.text(s.value));
    } else if (s is StringInterpolation) {
      for (final el in s.elements) {
        if (el is InterpolationString) {
          if (el.value.isNotEmpty) out.add(TextPart.text(el.value));
        } else if (el is InterpolationExpression) {
          out.add(TextPart.value(el.expression.toSource()));
        }
      }
    } else {
      return null;
    }
  }
  if (!out.any((p) => p.isValue)) return null;
  // Neighbour texts read as one.
  final merged = <TextPart>[];
  for (final p in out) {
    final last = merged.lastOrNull;
    if (!p.isValue && last != null && !last.isValue) {
      merged[merged.length - 1] = TextPart.text(last.text + p.text);
    } else {
      merged.add(p);
    }
  }
  return merged;
}

/// [parts] as one Dart string (`'a${x}b'`); empty values are skipped.
String combinedTextCode(List<TextPart> parts) {
  final b = StringBuffer("'");
  for (final p in parts) {
    if (p.isValue) {
      final c = p.code!.trim();
      if (c.isNotEmpty) b.write('\${$c}');
    } else {
      b.write(
        p.text
            .replaceAll(r'\', r'\\')
            .replaceAll("'", r"\'")
            .replaceAll(r'$', r'\$')
            .replaceAll('\n', r'\n'),
      );
    }
  }
  b.write("'");
  return b.toString();
}
