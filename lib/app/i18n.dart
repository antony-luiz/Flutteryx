import 'dart:io';

import 'i18n_en.dart';

/// Interface language. The Portuguese text is the key: `tr('Salvar')` shows
/// "Save" in English. Dictionary in i18n_en.dart (test/i18n_test.dart
/// checks that every `tr` text has a translation).
enum AppLanguage { en, pt }

/// Current language; set from the settings at startup and when changed.
AppLanguage appLanguage = AppLanguage.pt;

/// `system` follows the computer (Portuguese → pt, anything else → en);
/// `en` / `pt` force one.
AppLanguage resolveLanguage(String setting, {String? localeName}) {
  switch (setting) {
    case 'en':
      return AppLanguage.en;
    case 'pt':
      return AppLanguage.pt;
  }
  final l = (localeName ?? Platform.localeName).toLowerCase();
  return l.startsWith('pt') ? AppLanguage.pt : AppLanguage.en;
}

/// [pt] in the current language.
String tr(String pt) => appLanguage == AppLanguage.pt ? pt : (enStrings[pt] ?? pt);

/// [pt] with `{0}`, `{1}`… replaced by [args], in the current language.
String trf(String pt, List<Object?> args) {
  var s = tr(pt);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}
