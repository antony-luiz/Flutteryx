import 'package:flutter/painting.dart';

/// Syntax colors for the code views, in the design system's palette
/// (DESIGN.md): mostly greys, keywords in the accent, soft green strings.
Map<String, TextStyle> loomCodeTheme({required bool dark}) {
  final base = dark ? const Color(0xFFC9CCD1) : const Color(0xFF3A3D43);
  final strong = dark ? const Color(0xFFE7E8EA) : const Color(0xFF17181B);
  final accent = dark ? const Color(0xFF51CADE) : const Color(0xFF0091B5);
  final string = dark ? const Color(0xFF8FD3A8) : const Color(0xFF2E7D52);
  final number = dark ? const Color(0xFFE3B341) : const Color(0xFF9A6700);
  final muted = dark ? const Color(0xFF7A7F88) : const Color(0xFF6B6F77);
  final comment = dark ? const Color(0xFF5C6068) : const Color(0xFF9A9DA4);
  final fn = dark ? const Color(0xFF9FC9F0) : const Color(0xFF2F6DB0);
  return {
    'root': TextStyle(color: base),
    'comment': TextStyle(color: comment, fontStyle: FontStyle.italic),
    'quote': TextStyle(color: comment, fontStyle: FontStyle.italic),
    'doctag': TextStyle(color: muted),
    'keyword': TextStyle(color: accent),
    'literal': TextStyle(color: accent),
    'built_in': TextStyle(color: strong),
    'type': TextStyle(color: strong),
    'title.class_': TextStyle(color: strong, fontWeight: FontWeight.w600),
    'class-title': TextStyle(color: strong, fontWeight: FontWeight.w600),
    'title': TextStyle(color: fn),
    'title.function_': TextStyle(color: fn),
    'string': TextStyle(color: string),
    'regexp': TextStyle(color: string),
    'subst': TextStyle(color: base),
    'number': TextStyle(color: number),
    'meta': TextStyle(color: muted),
    'attr': TextStyle(color: base),
    'variable': TextStyle(color: base),
    'params': TextStyle(color: base),
    'symbol': TextStyle(color: accent),
    'emphasis': const TextStyle(fontStyle: FontStyle.italic),
    'strong': const TextStyle(fontWeight: FontWeight.bold),
  };
}
