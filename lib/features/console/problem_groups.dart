import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import 'console_model.dart';

/// Warnings FlutterFlow's generated code always produces: every file imports
/// the same packages, `widget!.x` everywhere, defensive null checks…
const _importCodes = {
  'unused_import',
  'unnecessary_import',
  'duplicate_import',
  'unused_shown_name',
};
const _generatedCodes = {
  ..._importCodes,
  'unnecessary_non_null_assertion',
  'dead_code',
  'dead_null_aware_expression',
  'unnecessary_null_comparison',
  'invalid_null_aware_operator',
  'unnecessary_null_aware_operator',
  'unused_element',
  'unused_field',
  'unused_local_variable',
  'unused_catch_clause',
  'override_on_non_overriding_member',
  'undefined_hidden_name',
  'unreachable_switch_default',
};

/// Whether [w] is a warning of generated code, hidden by default in
/// FlutterFlow projects. The user's own code (`lib/custom_code/`) keeps its
/// warnings, except the boilerplate imports every custom file gets.
bool isGeneratedWarning(Problem w, {required bool flutterFlow, String? root}) {
  final code = w.code;
  if (!flutterFlow || code == null || w.severity != 'warning') return false;
  if (_importCodes.contains(code)) return true;
  final rel = root == null ? w.file : p.relative(w.file, from: root);
  if (rel.replaceAll(r'\', '/').startsWith('lib/custom_code/')) return false;
  return _generatedCodes.contains(code);
}

/// A group of warnings in the Problems panel.
class WarningGroup {
  WarningGroup(this.label, this.help);
  final String label;

  /// What it means, in plain words (empty when there is nothing to add).
  final String help;
  final items = <Problem>[];
}

/// [warnings] grouped by kind (most frequent first).
List<WarningGroup> groupWarnings(List<Problem> warnings) {
  final groups = <String, WarningGroup>{};
  for (final w in warnings) {
    final (key, label, help) = switch (w.code) {
      'unused_import' || 'unnecessary_import' || 'duplicate_import' || 'unused_shown_name' => (
        'imports',
        tr('Imports não usados'),
        tr('O arquivo importa algo que não usa. Não afeta o app.'),
      ),
      'unnecessary_non_null_assertion' => (
        'bang',
        tr("'!' sem efeito"),
        tr("Um '!' num valor que nunca é nulo. Não afeta o app."),
      ),
      'dead_code' => (
        'dead',
        tr('Código que nunca roda'),
        tr('Trechos inalcançáveis. Não afeta o app.'),
      ),
      'dead_null_aware_expression' ||
      'unnecessary_null_comparison' ||
      'invalid_null_aware_operator' ||
      'unnecessary_null_aware_operator' => (
        'null',
        tr('Verificações de nulo desnecessárias'),
        tr('Testes de nulo em valores que nunca são nulos. Não afeta o app.'),
      ),
      'unused_element' || 'unused_field' || 'unused_local_variable' || 'unused_catch_clause' => (
        'unused',
        tr('Declarações não usadas'),
        tr('Funções, campos ou variáveis que ninguém usa.'),
      ),
      _ => ('other', tr('Outros avisos'), ''),
    };
    (groups[key] ??= WarningGroup(label, help)).items.add(w);
  }
  return groups.values.toList()..sort((a, b) => b.items.length.compareTo(a.items.length));
}
