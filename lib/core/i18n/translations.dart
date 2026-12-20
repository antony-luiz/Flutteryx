/// The app's languages and translated texts, as FlutterFlow keeps them
/// (`lib/flutter_flow/internationalization.dart`: `languages()`, the
/// `kTranslationsMap` grouped by page, texts read with
/// `FFLocalizations.of(context).getText('key' /* Original */)`), and the
/// same layout in Flutteryx apps (`lib/l10n/app_translations.dart`, plain
/// Flutter, no package). Pure Dart.
library;

import 'dart:math' as math;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

import '../../app/i18n.dart';

const ffTranslationsFile = 'lib/flutter_flow/internationalization.dart';
const appTranslationsFile = 'lib/l10n/app_translations.dart';

/// Languages offered to add (code → name key).
const knownLanguages = <String, String>{
  'pt': 'Português',
  'en': 'Inglês',
  'es': 'Espanhol',
  'fr': 'Francês',
  'de': 'Alemão',
  'it': 'Italiano',
  'nl': 'Holandês',
  'ru': 'Russo',
  'ja': 'Japonês',
  'ko': 'Coreano',
  'zh_Hans': 'Chinês (simplificado)',
  'ar': 'Árabe',
  'hi': 'Hindi',
  'tr': 'Turco',
  'pl': 'Polonês',
  'uk': 'Ucraniano',
  'sv': 'Sueco',
  'he': 'Hebraico',
  'id': 'Indonésio',
  'vi': 'Vietnamita',
  'th': 'Tailandês',
};

/// One text: its key and its version in each language.
class TranslatedText {
  TranslatedText(this.key, Map<String, String> values) : values = {...values};
  final String key;
  final Map<String, String> values;
}

/// The texts of one page or component (FlutterFlow's `// pageName` group).
class TranslationGroup {
  TranslationGroup(this.name, List<TranslatedText> texts) : texts = [...texts];
  final String name;
  final List<TranslatedText> texts;
}

class Translations {
  Translations(this.languages, this.groups);

  /// The first one is the primary language.
  final List<String> languages;
  final List<TranslationGroup> groups;

  TranslatedText? text(String key) {
    for (final g in groups) {
      for (final t in g.texts) {
        if (t.key == key) return t;
      }
    }
    return null;
  }

  /// key → language → text (for the preview).
  Map<String, Map<String, String>> get map => {
    for (final g in groups)
      for (final t in g.texts) t.key: t.values,
  };

  /// The group of [name], added when missing.
  TranslationGroup group(String name) {
    final g = groups.where((g) => g.name == name).firstOrNull;
    if (g != null) return g;
    final n = TranslationGroup(name, const []);
    groups.add(n);
    return n;
  }
}

/// Reads [source] (the translations file), or null when it isn't one.
Translations? parseTranslations(String source) {
  final langs = RegExp(r'languages\(\)\s*=>\s*\[([^\]]*)\]').firstMatch(source);
  if (langs == null) return null;
  final languages = [for (final m in RegExp(r"'([^']*)'").allMatches(langs[1]!)) m[1]!];
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  ListLiteral? list;
  for (final d in unit.declarations) {
    if (d is! TopLevelVariableDeclaration) continue;
    for (final v in d.variables.variables) {
      if (v.name.lexeme != 'kTranslationsMap') continue;
      Expression? e = v.initializer;
      while (e is MethodInvocation) {
        e = e.target;
      }
      if (e is ListLiteral) list = e;
    }
  }
  final groups = <TranslationGroup>[];
  for (final el in list?.elements ?? const <CollectionElement>[]) {
    if (el is! SetOrMapLiteral) continue;
    var name = '';
    Token? c = el.beginToken.precedingComments;
    while (c != null) {
      final t = c.lexeme.replaceFirst(RegExp(r'^//+\s*'), '').trim();
      if (t.isNotEmpty) name = t;
      c = c.next;
    }
    final texts = <TranslatedText>[];
    for (final entry in el.elements) {
      if (entry is! MapLiteralEntry || entry.key is! SimpleStringLiteral) continue;
      final values = <String, String>{};
      final inner = entry.value;
      if (inner is SetOrMapLiteral) {
        for (final x in inner.elements) {
          if (x is MapLiteralEntry && x.key is SimpleStringLiteral) {
            final v = x.value;
            values[(x.key as SimpleStringLiteral).value] = v is SimpleStringLiteral
                ? v.value
                : v is AdjacentStrings
                ? v.strings.whereType<SimpleStringLiteral>().map((s) => s.value).join()
                : v.toSource();
          }
        }
      }
      texts.add(TranslatedText((entry.key as SimpleStringLiteral).value, values));
    }
    groups.add(TranslationGroup(name, texts));
  }
  return Translations(languages, groups);
}

String _q(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$').replaceAll('\n', r'\n')}'";

/// The `kTranslationsMap` declaration for [t].
String translationsMapCode(Translations t, {bool reduce = false}) {
  final b = StringBuffer('final kTranslationsMap = <Map<String, Map<String, String>>>[\n');
  for (final g in t.groups) {
    if (g.texts.isEmpty) continue;
    b.writeln('  // ${g.name}');
    b.writeln('  {');
    for (final x in g.texts) {
      b.writeln('    ${_q(x.key)}: {');
      for (final l in t.languages) {
        b.writeln('      ${_q(l)}: ${_q(x.values[l] ?? '')},');
      }
      b.writeln('    },');
    }
    b.writeln('  },');
  }
  // FlutterFlow's `.reduce` fails on an empty list: `.fold` is used then.
  final any = t.groups.any((g) => g.texts.isNotEmpty);
  b.write(
    reduce && any
        ? '].reduce((a, b) => a..addAll(b));'
        : '].fold(<String, Map<String, String>>{}, (a, b) => a..addAll(b));',
  );
  return b.toString();
}

/// [source] with the languages and texts of [t] (the map and `languages()`
/// rewritten; FlutterFlow's `getVariableText` follows the languages).
String writeTranslations(String source, Translations t) {
  var out = source.replaceFirst(
    RegExp(r'languages\(\)\s*=>\s*\[[^\]]*\]'),
    'languages() => [${t.languages.map(_q).join(', ')}]',
  );
  // getVariableText({String? ptText = '', String? enText = ''}) => [ptText, enText][…]
  out = out.replaceFirstMapped(RegExp(r'String getVariableText\(\{[^}]*\}\)\s*=>\s*\[[^\]]*\]'), (
    _,
  ) {
    final names = [for (final l in t.languages) '${l.replaceAll('_', '')}Text'];
    return 'String getVariableText({${names.map((n) => "String? $n = ''").join(', ')}}) => '
        '[${names.join(', ')}]';
  });
  final start = out.indexOf('final kTranslationsMap');
  if (start < 0) return '$out\n${translationsMapCode(t)}\n';
  // The declaration ends at the `;` after the list's closing `]`.
  var depth = 0, i = out.indexOf('[', start), end = out.length;
  for (; i < out.length; i++) {
    final ch = out[i];
    if (ch == "'") {
      i = _skipString(out, i);
      continue;
    }
    if (ch == '[') depth++;
    if (ch == ']') {
      depth--;
      if (depth == 0) {
        end = out.indexOf(';', i) + 1;
        break;
      }
    }
  }
  final reduce = out.substring(start, end).contains('.reduce(');
  return out.replaceRange(start, end, translationsMapCode(t, reduce: reduce));
}

int _skipString(String s, int i) {
  for (var j = i + 1; j < s.length; j++) {
    if (s[j] == r'\') {
      j++;
    } else if (s[j] == "'") {
      return j;
    }
  }
  return s.length;
}

/// A new text key (FlutterFlow-like: 8 letters and digits) not in [taken].
String newTextKey(Set<String> taken, [math.Random? r]) {
  final rnd = r ?? math.Random();
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  while (true) {
    final k = List.generate(8, (_) => chars[rnd.nextInt(chars.length)]).join();
    if (!taken.contains(k) && RegExp('[a-z]').hasMatch(k[0])) return k;
  }
}

/// The key of a text read through the translations
/// (`FFLocalizations.of(context).getText('k1' /* Olá */)`), or null.
String? translatedKeyOf(String code) =>
    RegExp(r"""^\s*\w+\.of\(\s*context\s*\)\s*\.getText\(\s*'([^']+)'""").firstMatch(code)?[1];

/// The code that reads text [key] ([original] as FlutterFlow's comment).
String translatedTextCode(String key, String original, {required bool ff}) {
  final cls = ff ? 'FFLocalizations' : 'AppTranslations';
  final note = original.replaceAll('*/', '* /').replaceAll('\n', ' ');
  return "$cls.of(context).getText('$key' /* $note */)";
}

/// The Flutteryx translations file for [languages] (first = primary).
String appTranslationsSource(List<String> languages) {
  final t = Translations(languages, []);
  return '''
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Languages and texts of the app (written by Flutteryx; edit them in
/// Configurações do app › Idiomas). Plain Flutter, no package.
class AppTranslations {
  AppTranslations(this.locale);

  final Locale locale;

  static AppTranslations of(BuildContext context) =>
      Localizations.of<AppTranslations>(context, AppTranslations)!;

  static List<String> languages() => [${languages.map(_q).join(', ')}];

  String get languageCode => locale.toString();
  int get languageIndex =>
      languages().contains(languageCode) ? languages().indexOf(languageCode) : 0;

  String getText(String key) =>
      (kTranslationsMap[key] ?? {})[locale.toString()] ??
      (kTranslationsMap[key] ?? {})[languages().first] ??
      '';
}

/// The language the app shows now; the action "Trocar idioma" calls
/// `AppLanguage.set('en')`.
class AppLanguage {
  AppLanguage._();

  static final locale = ValueNotifier<Locale>(createLocale(AppTranslations.languages().first));

  static void set(String language) => locale.value = createLocale(language);
}

Locale createLocale(String language) => language.contains('_')
    ? Locale.fromSubtags(
        languageCode: language.split('_').first,
        scriptCode: language.split('_').last,
      )
    : Locale(language);

bool _isSupportedLocale(Locale locale) =>
    AppTranslations.languages().contains(locale.toString()) ||
    AppTranslations.languages().contains(locale.languageCode);

class AppTranslationsDelegate extends LocalizationsDelegate<AppTranslations> {
  const AppTranslationsDelegate();

  @override
  bool isSupported(Locale locale) => _isSupportedLocale(locale);

  @override
  Future<AppTranslations> load(Locale locale) =>
      SynchronousFuture<AppTranslations>(AppTranslations(locale));

  @override
  bool shouldReload(AppTranslationsDelegate old) => false;
}

/// Material texts (date pickers, tooltips…) for any of the app's languages.
class FallbackMaterialLocalizationDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const FallbackMaterialLocalizationDelegate();

  @override
  bool isSupported(Locale locale) => _isSupportedLocale(locale);

  @override
  Future<MaterialLocalizations> load(Locale locale) async =>
      SynchronousFuture<MaterialLocalizations>(const DefaultMaterialLocalizations());

  @override
  bool shouldReload(FallbackMaterialLocalizationDelegate old) => false;
}

class FallbackCupertinoLocalizationDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const FallbackCupertinoLocalizationDelegate();

  @override
  bool isSupported(Locale locale) => _isSupportedLocale(locale);

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      SynchronousFuture<CupertinoLocalizations>(const DefaultCupertinoLocalizations());

  @override
  bool shouldReload(FallbackCupertinoLocalizationDelegate old) => false;
}

class FallbackWidgetsLocalizationDelegate extends LocalizationsDelegate<WidgetsLocalizations> {
  const FallbackWidgetsLocalizationDelegate();

  @override
  bool isSupported(Locale locale) => _isSupportedLocale(locale);

  @override
  Future<WidgetsLocalizations> load(Locale locale) =>
      SynchronousFuture<WidgetsLocalizations>(const DefaultWidgetsLocalizations());

  @override
  bool shouldReload(FallbackWidgetsLocalizationDelegate old) => false;
}

${translationsMapCode(t)}
''';
}

/// Named arguments main.dart's MaterialApp gets in a Flutteryx app with
/// languages (inside a `ValueListenableBuilder` on `AppLanguage.locale`).
const appLanguageMaterialArgs =
    'locale: locale, '
    'supportedLocales: [for (final l in AppTranslations.languages()) createLocale(l)], '
    'localizationsDelegates: const [AppTranslationsDelegate(), $globalDelegates'
    'FallbackMaterialLocalizationDelegate(), FallbackCupertinoLocalizationDelegate(), '
    'FallbackWidgetsLocalizationDelegate()], ';

/// Flutter's own texts for widgets (calendar, date and time pickers, "OK",
/// "Cancel"…) in the app's language; needs `flutter_localizations` (part of
/// the Flutter SDK).
const globalDelegates =
    'GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, '
    'GlobalCupertinoLocalizations.delegate, ';

const flutterLocalizationsImport = 'package:flutter_localizations/flutter_localizations.dart';

/// main.dart of an app wired before [globalDelegates] existed gets them (its
/// calendar was in English whatever the language); null when nothing changes.
String? addGlobalDelegates(String main) {
  const marker = 'AppTranslationsDelegate(), ';
  if (!main.contains(marker) || main.contains('GlobalMaterialLocalizations')) return null;
  return main.replaceFirst(marker, marker + globalDelegates);
}

/// main.dart of a Flutteryx app with its MaterialApp following
/// `AppLanguage.locale` (unchanged when already wired or without one).
String? wireLanguagesInMain(String main) {
  if (main.contains('AppLanguage.locale')) return null;
  final unit = parseString(content: main, throwIfDiagnostics: false).unit;
  final found = <(int, int, int)>[];
  void visit(AstNode n) {
    if (n is InstanceCreationExpression && n.constructorName.type.name.lexeme == 'MaterialApp') {
      found.add((n.offset, n.end, n.argumentList.leftParenthesis.end));
      return;
    }
    if (n is MethodInvocation && n.target == null && n.methodName.name == 'MaterialApp') {
      found.add((n.offset, n.end, n.argumentList.leftParenthesis.end));
      return;
    }
    for (final c in n.childEntities) {
      if (c is AstNode) visit(c);
    }
  }

  visit(unit);
  if (found.isEmpty) return null;
  final (s, e, open) = found.first;
  final app = main.substring(s, open) + appLanguageMaterialArgs + main.substring(open, e);
  final wrapped =
      'ValueListenableBuilder<Locale>(valueListenable: AppLanguage.locale, '
      'builder: (context, locale, _) => $app,)';
  return main.replaceRange(s, e, wrapped);
}

/// main.dart with the supported locales FlutterFlow lists
/// (`supportedLocales: const [Locale('pt'), Locale('en')]`) set to [languages].
String ffSetSupportedLocales(String main, List<String> languages) => main.replaceFirstMapped(
  RegExp(r'supportedLocales:\s*const\s*\[[^\]]*\]'),
  (_) =>
      'supportedLocales: const [${languages.map((l) => "Locale('${l.split('_').first}')").join(', ')}]',
);

/// The name of language [code] in the user's language (`en` → "Inglês").
String languageName(String code) {
  final n = knownLanguages[code];
  return n == null ? code : tr(n);
}
