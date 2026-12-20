import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/i18n.dart';
import 'package:flutterloom/app/i18n_en.dart';
import 'package:flutterloom/app/i18n_keys.dart';

void main() {
  test('every interface text has an English translation', () {
    final missing = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      for (final k in translatableTexts(f.readAsStringSync())) {
        if (!enStrings.containsKey(k)) missing.add('${f.path}: $k');
      }
    }
    expect(missing, isEmpty, reason: 'Add them to lib/app/i18n_en.dart');
  });

  test('translations keep the {n} placeholders', () {
    final re = RegExp(r'\{\d+\}');
    for (final e in enStrings.entries) {
      final a = re.allMatches(e.key).map((m) => m[0]).toList()..sort();
      final b = re.allMatches(e.value).map((m) => m[0]).toList()..sort();
      expect(b, a, reason: e.key);
    }
  });

  test('language: English unless the computer is Portuguese', () {
    expect(resolveLanguage('system', localeName: 'pt_BR'), AppLanguage.pt);
    expect(resolveLanguage('system', localeName: 'en_US'), AppLanguage.en);
    expect(resolveLanguage('system', localeName: 'es_ES'), AppLanguage.en);
    expect(resolveLanguage('pt', localeName: 'en_US'), AppLanguage.pt);
    expect(resolveLanguage('en', localeName: 'pt_BR'), AppLanguage.en);

    final before = appLanguage;
    addTearDown(() => appLanguage = before);
    appLanguage = AppLanguage.en;
    expect(tr('Salvar'), 'Save');
    expect(trf('Navegar para {0}', ['Perfil']), 'Navigate to Perfil');
    expect(tr('texto sem tradução'), 'texto sem tradução');
    appLanguage = AppLanguage.pt;
    expect(tr('Salvar'), 'Salvar');
  });
}
