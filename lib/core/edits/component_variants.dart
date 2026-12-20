// Variants of a component (like a design tool's): `enum XVariant { … }` in
// the component's file, a `variant` parameter with the first one as its
// default, and the properties that change written as Dart switch
// expressions: `color: switch (variant) { XVariant.primario => …, … }`.
// Plain Dart, readable without the editor.

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// The variant the canvas shows and the property panel edits
/// (`BotaoVariant.secundario`); null: all of them (edits apply to every
/// variant).
final editingVariantName = ValueNotifier<String?>(null);

/// The enum of [cls]'s variants (`BotaoVariant`).
String variantEnumOf(String cls) => '${cls}Variant';

/// The variants of [cls] declared in [src] (empty when it has none).
List<String> variantsIn(String src, String cls) {
  final m = RegExp('\\benum\\s+${variantEnumOf(cls)}\\s*\\{([^}]*)\\}').firstMatch(src);
  if (m == null) return const [];
  return [
    for (final v in m[1]!.split(','))
      if (v.trim().isNotEmpty) v.trim().replaceFirst(RegExp(r'\(.*$'), ''),
  ];
}

/// How the component's build reads its variant: `widget.variant` in a
/// StatefulWidget's State, `variant` in a StatelessWidget.
String variantSubjectIn(String src, String cls) =>
    RegExp('extends\\s+State<$cls>').hasMatch(src) ? 'widget.variant' : 'variant';

/// [src] with the enum of [cls] holding [variants] (added at the end of the
/// file, rewritten, or removed when [variants] is empty).
String writeVariantEnum(String src, String cls, List<String> variants) {
  final name = variantEnumOf(cls);
  final decl = RegExp('\\n*(?:/// [^\\n]*\\n)*enum\\s+$name\\s*\\{[^}]*\\}[ \\t]*\\n?')
      .firstMatch(src);
  final text = variants.isEmpty
      ? ''
      : '\n\n/// Variants of $cls (how it looks: one per use).\nenum $name { ${variants.join(', ')} }\n';
  if (decl != null) return src.replaceRange(decl.start, decl.end, text.isEmpty ? '\n' : text);
  if (text.isEmpty) return src;
  return '${src.trimRight()}$text';
}

/// One variant switch found in a file: where it is and its value per
/// variant (Dart source).
class VariantSwitch {
  const VariantSwitch(this.offset, this.end, this.values);
  final int offset;
  final int end;
  final Map<String, String> values;
}

/// `switch (variant) { E.a => x, E.b => y }` → its values, or null when
/// [e] is something else.
Map<String, String>? variantValuesOf(Expression e, String enumName) {
  if (e is! SwitchExpression) return null;
  final subject = e.expression.toSource();
  if (subject != 'variant' && subject != 'widget.variant') return null;
  final out = <String, String>{};
  for (final c in e.cases) {
    final pat = c.guardedPattern.pattern;
    if (c.guardedPattern.whenClause != null || pat is! ConstantPattern) return null;
    final m = RegExp('^$enumName\\.(\\w+)\$').firstMatch(pat.expression.toSource());
    if (m == null) return null;
    out[m[1]!] = c.expression.toSource();
  }
  return out;
}

/// The value per variant of the source [source] when it is a variant
/// switch of [enumName], else null.
Map<String, String>? readVariantSwitch(String? source, String enumName) {
  if (source == null || !source.trimLeft().startsWith('switch')) return null;
  final unit = parseString(content: 'final x = $source;', throwIfDiagnostics: false).unit;
  final d = unit.declarations.firstOrNull;
  if (d is! TopLevelVariableDeclaration) return null;
  final init = d.variables.variables.first.initializer;
  return init == null ? null : variantValuesOf(init, enumName);
}

/// The switch written for [values] (one value for every variant collapses
/// to that value).
String variantSwitchCode(
  String enumName,
  String subject,
  List<String> variants,
  Map<String, String> values,
) {
  final all = [for (final v in variants) values[v] ?? 'null'];
  if (all.toSet().length == 1) return all.first;
  return 'switch ($subject) { '
      '${[for (var i = 0; i < variants.length; i++) '$enumName.${variants[i]} => ${all[i]}'].join(', ')} }';
}

/// The new source of a property when variant [variant] takes [value]
/// ([old] is what is written now; the other variants keep their values).
/// Null [value]: the variant goes back to the property's absence (`null`).
String? setVariantValue({
  required String? old,
  required String enumName,
  required String subject,
  required List<String> variants,
  required String variant,
  required String? value,
}) {
  final current = readVariantSwitch(old, enumName) ?? {for (final v in variants) v: old ?? 'null'};
  current[variant] = value ?? 'null';
  final code = variantSwitchCode(enumName, subject, variants, current);
  return code == 'null' ? null : code;
}

/// The variant switches of [enumName] in [src].
List<VariantSwitch> variantSwitchesIn(String src, String enumName) {
  final unit = parseString(content: src, throwIfDiagnostics: false).unit;
  final out = <VariantSwitch>[];
  unit.accept(_SwitchFinder(enumName, out));
  return out;
}

class _SwitchFinder extends RecursiveAstVisitor<void> {
  _SwitchFinder(this.enumName, this.out);
  final String enumName;
  final List<VariantSwitch> out;

  @override
  void visitSwitchExpression(SwitchExpression node) {
    final v = variantValuesOf(node, enumName);
    if (v != null) {
      out.add(VariantSwitch(node.offset, node.end, v));
      return;
    }
    super.visitSwitchExpression(node);
  }
}

/// [src] with each variant switch of [enumName] rewritten for the new list
/// [variants]: [renames] maps an old name to its new one; a variant that is
/// gone loses its branch; a new one takes the first variant's value. No
/// variant left: each switch becomes the value of [keep] (the old first).
String rewriteVariantSwitches(
  String src,
  String enumName,
  String subject,
  List<String> variants,
  Map<String, String> renames, {
  required String? keep,
}) {
  var out = src;
  for (final s in variantSwitchesIn(src, enumName).reversed) {
    final String code;
    if (variants.isEmpty) {
      code = s.values[keep] ?? s.values.values.first;
    } else {
      final values = <String, String>{
        for (final e in s.values.entries)
          if (renames.containsKey(e.key)) renames[e.key]!: e.value,
      };
      final first = s.values[keep] ?? s.values.values.first;
      for (final v in variants) {
        values.putIfAbsent(v, () => first);
      }
      code = variantSwitchCode(enumName, subject, variants, values);
    }
    out = out.replaceRange(s.offset, s.end, code);
  }
  return out;
}

/// [src] (a file using the component) with its `variant: E.old` arguments
/// renamed by [renames], or removed when the variant is gone.
String rewriteVariantArgs(String src, String enumName, Map<String, String> renames) =>
    src.replaceAllMapped(RegExp('(,\\s*)?\\bvariant:\\s*$enumName\\.(\\w+)(\\s*,)?'), (m) {
      final to = renames[m[2]!];
      if (to != null) return '${m[1] ?? ''}variant: $enumName.$to${m[3] ?? ''}';
      // Gone: the argument goes, with one of its commas.
      return m[1] != null && m[3] != null ? ',' : '';
    });

/// The value a variant switch shows for [variant] (`E.b` or just `b`), the
/// first variant's when [variant] is null or unknown. Null when [source]
/// isn't a variant switch.
String? variantBranchOf(String source, String? variant) {
  final s = source.trimLeft();
  if (!s.startsWith('switch')) return null;
  final unit = parseString(content: 'final x = $s;', throwIfDiagnostics: false).unit;
  final d = unit.declarations.firstOrNull;
  if (d is! TopLevelVariableDeclaration) return null;
  final e = d.variables.variables.first.initializer;
  if (e is! SwitchExpression) return null;
  final subject = e.expression.toSource();
  if (subject != 'variant' && subject != 'widget.variant') return null;
  final name = variant?.split('.').last;
  String? first;
  for (final c in e.cases) {
    final pat = c.guardedPattern.pattern;
    if (pat is! ConstantPattern) return null;
    final v = pat.expression.toSource().split('.').last;
    first ??= c.expression.toSource();
    if (v == name) return c.expression.toSource();
  }
  return first;
}
