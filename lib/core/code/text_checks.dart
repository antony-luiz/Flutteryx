import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

import '../../app/i18n.dart';

/// A problem found while typing in a file that is not Dart (0-based lines
/// and columns, the end exclusive).
class TextIssue {
  const TextIssue(
    this.line,
    this.column,
    this.endLine,
    this.endColumn,
    this.message, {
    this.error = true,
  });
  final int line;
  final int column;
  final int endLine;
  final int endColumn;
  final String message;

  /// false: a warning.
  final bool error;

  @override
  String toString() => '${line + 1}:${column + 1} $message';
}

/// (line, column) of [offset] in [text].
(int, int) _lc(String text, int offset) {
  offset = offset.clamp(0, text.length);
  final before = text.substring(0, offset);
  final line = '\n'.allMatches(before).length;
  return (line, offset - (before.lastIndexOf('\n') + 1));
}

TextIssue _at(String text, int start, int end, String msg, {bool error = true}) {
  final (l, c) = _lc(text, start);
  var (el, ec) = _lc(text, end <= start ? start + 1 : end);
  if (el != l) (el, ec) = (l, c + 1);
  return TextIssue(l, c, el, ec, msg, error: error);
}

/// What is wrong in [text] of [path] (syntax of YAML, JSON, XML/HTML and
/// brackets of Gradle/Kotlin/Swift…; for `pubspec.yaml` also versions,
/// package names and assets). [root]: the project folder, for paths.
List<TextIssue> checkFileText(String path, String text, {String? root}) {
  final name = p.basename(path).toLowerCase();
  final ext = p.extension(name);
  try {
    return switch (ext) {
      '.yaml' ||
      '.yml' => _yaml(text, pubspec: name == 'pubspec.yaml', dir: root ?? p.dirname(path)),
      '.json' || '.arb' => _json(text),
      '.xml' || '.plist' || '.entitlements' || '.storyboard' || '.xib' => _xml(text, html: false),
      '.html' || '.htm' => _xml(text, html: true),
      '.gradle' ||
      '.kts' ||
      '.kt' ||
      '.java' ||
      '.swift' ||
      '.js' ||
      '.c' ||
      '.cc' ||
      '.cpp' ||
      '.h' ||
      '.css' ||
      '.rc' => _brackets(text),
      '.properties' => _properties(text),
      '.xcconfig' => _xcconfig(text),
      '.pro' || '.cmake' => _brackets(text, hashComments: true),
      _ when name == 'podfile' || name == 'cmakelists.txt' => _brackets(text, hashComments: true),
      _ => const [],
    };
  } catch (_) {
    return const [];
  }
}

// ---------------------------------------------------------------- YAML

List<TextIssue> _yaml(String text, {required bool pubspec, required String dir}) {
  final YamlNode doc;
  try {
    doc = loadYamlNode(text);
  } on YamlException catch (e) {
    final s = e.span;
    if (s == null) {
      return [
        TextIssue(0, 0, 0, 1, trf('YAML inválido: {0}', [e.message])),
      ];
    }
    return [
      _at(text, s.start.offset, s.end.offset, trf('YAML inválido: {0}', [_yamlMessage(e.message)])),
    ];
  }
  if (!pubspec || doc is! YamlMap) return const [];
  final out = <TextIssue>[];
  TextIssue issue(YamlNode n, String msg, {bool error = true}) =>
      _at(text, n.span.start.offset, n.span.end.offset, msg, error: error);

  final env = doc.nodes['environment'];
  if (env is YamlMap) {
    for (final k in ['sdk', 'flutter']) {
      final v = env.nodes[k];
      if (v is YamlScalar && v.value is String) {
        try {
          VersionConstraint.parse(v.value as String);
        } on FormatException {
          out.add(issue(v, trf('Versão inválida: "{0}" (ex.: ^3.5.0).', [v.value])));
        }
      }
    }
  }
  final name = doc.nodes['name'];
  if (name is YamlScalar && !RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch('${name.value}')) {
    out.add(issue(name, tr('O nome do pacote usa só letras minúsculas, números e _.')));
  }
  for (final section in ['dependencies', 'dev_dependencies', 'dependency_overrides']) {
    final deps = doc.nodes[section];
    if (deps is! YamlMap) continue;
    for (final e in deps.nodes.entries) {
      final key = e.key as YamlNode;
      final pkg = '${(key as YamlScalar).value}';
      if (!RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(pkg)) {
        out.add(issue(key, trf('"{0}" não é um nome de pacote válido.', [pkg])));
      }
      final v = e.value;
      if (v is YamlScalar && v.value is String) {
        try {
          VersionConstraint.parse(v.value as String);
        } on FormatException {
          out.add(issue(v, trf('Versão inválida: "{0}" (ex.: ^1.2.0 ou any).', [v.value])));
        }
      } else if (v is YamlMap) {
        const known = {'sdk', 'path', 'git', 'hosted', 'version'};
        for (final k in v.nodes.keys) {
          final kn = k as YamlScalar;
          if (!known.contains('${kn.value}')) {
            out.add(
              issue(
                kn,
                trf('Chave desconhecida "{0}" (use sdk, path, git, hosted ou version).', [
                  kn.value,
                ]),
                error: false,
              ),
            );
          }
        }
        final path = v.nodes['path'];
        if (path is YamlScalar && !Directory(p.join(dir, '${path.value}')).existsSync()) {
          out.add(issue(path, trf('Pasta não encontrada: {0}', [path.value]), error: false));
        }
        final ver = v.nodes['version'];
        if (ver is YamlScalar && ver.value is String) {
          try {
            VersionConstraint.parse(ver.value as String);
          } on FormatException {
            out.add(issue(ver, trf('Versão inválida: "{0}" (ex.: ^1.2.0 ou any).', [ver.value])));
          }
        }
      }
    }
  }
  final flutter = doc.nodes['flutter'];
  if (flutter is YamlMap) {
    final assets = flutter.nodes['assets'];
    if (assets is YamlList) {
      for (final a in assets.nodes) {
        final rel = a is YamlScalar ? a.value : (a is YamlMap ? a.nodes['path']?.value : null);
        if (rel is! String) continue;
        final full = p.join(dir, rel);
        final ok = rel.endsWith('/')
            ? Directory(full).existsSync()
            : File(full).existsSync() || Directory(full).existsSync();
        if (!ok) out.add(issue(a, trf('Asset não encontrado: {0}', [rel]), error: false));
      }
    }
    final fonts = flutter.nodes['fonts'];
    if (fonts is YamlList) {
      for (final f in fonts.nodes) {
        final list = f is YamlMap ? f.nodes['fonts'] : null;
        if (list is! YamlList) continue;
        for (final ff in list.nodes) {
          final asset = ff is YamlMap ? ff.nodes['asset'] : null;
          if (asset is YamlScalar && !File(p.join(dir, '${asset.value}')).existsSync()) {
            out.add(issue(asset, trf('Fonte não encontrada: {0}', [asset.value]), error: false));
          }
        }
      }
    }
  }
  return out;
}

String _yamlMessage(String m) {
  if (appLanguage != AppLanguage.pt) return m;
  return switch (m) {
    "Expected ':'." => "falta ':'.",
    'Expected a key while parsing a block mapping.' => 'era esperada uma chave (nome: valor).',
    'Mapping values are not allowed here. Did you miss a colon earlier?' =>
      "valor no lugar errado (falta ':' antes ou a indentação está errada).",
    'Duplicate mapping key.' => 'chave repetida.',
    "Expected a single-quoted string" ||
    'Expected a double-quoted string' => 'aspas sem fechamento.',
    _ when m.startsWith('Unexpected character') => 'caractere inesperado.',
    _ when m.contains('indent') => 'indentação errada.',
    _ => m,
  };
}

// ---------------------------------------------------------------- JSON

List<TextIssue> _json(String text) {
  if (text.trim().isEmpty) return const [];
  try {
    jsonDecode(text);
    return const [];
  } on FormatException catch (e) {
    final off = (e.offset ?? 0).clamp(0, text.length);
    final msg = e.message.startsWith('Unexpected end of input')
        ? tr('JSON inválido: o arquivo termina antes de fechar { ou [.')
        : e.message.startsWith('Unexpected character')
        ? tr('JSON inválido: caractere inesperado (vírgula, aspas ou chave fora do lugar?).')
        : trf('JSON inválido: {0}', [e.message]);
    return [_at(text, off, off + 1, msg)];
  }
}

// ----------------------------------------------------------- XML / HTML

const _voidTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', //
  'source', 'track', 'wbr', '!doctype',
};
const _optionalClose = {
  'p', 'li', 'td', 'tr', 'th', 'option', 'dt', 'dd', 'thead', 'tbody', 'tfoot', 'colgroup', //
  'html', 'head', 'body',
};

List<TextIssue> _xml(String text, {required bool html}) {
  final out = <TextIssue>[];
  final stack = <(String, int)>[];
  var i = 0;
  while (i < text.length) {
    final lt = text.indexOf('<', i);
    if (lt < 0) break;
    if (text.startsWith('<!--', lt)) {
      final end = text.indexOf('-->', lt + 4);
      if (end < 0) {
        out.add(_at(text, lt, lt + 4, tr('Comentário <!-- sem --> de fechamento.')));
        return out;
      }
      i = end + 3;
      continue;
    }
    if (text.startsWith('<![CDATA[', lt)) {
      final end = text.indexOf(']]>', lt);
      if (end < 0) {
        out.add(_at(text, lt, lt + 9, tr('CDATA sem ]]> de fechamento.')));
        return out;
      }
      i = end + 3;
      continue;
    }
    if (text.startsWith('<?', lt)) {
      final end = text.indexOf('?>', lt);
      i = end < 0 ? text.length : end + 2;
      continue;
    }
    // The tag: up to '>' outside quotes.
    var j = lt + 1;
    String? quote;
    var quoteAt = -1;
    while (j < text.length) {
      final ch = text[j];
      if (quote != null) {
        if (ch == quote) quote = null;
      } else if (ch == '"' || ch == "'") {
        quote = ch;
        quoteAt = j;
      } else if (ch == '>') {
        break;
      } else if (ch == '<') {
        break;
      }
      j++;
    }
    if (quote != null) {
      out.add(_at(text, quoteAt, quoteAt + 1, tr('Aspas sem fechamento no atributo.')));
      return out;
    }
    if (j >= text.length || text[j] == '<') {
      // A lone '<' in HTML text is allowed by browsers.
      if (!html) out.add(_at(text, lt, lt + 1, tr('Tag sem > de fechamento.')));
      i = j;
      if (!html) return out;
      continue;
    }
    final body = text.substring(lt + 1, j).trim();
    i = j + 1;
    if (body.isEmpty) continue;
    final closing = body.startsWith('/');
    final selfClosing = body.endsWith('/');
    final tagName = RegExp(r'^/?\s*([!\w:.-]+)').firstMatch(body)?.group(1) ?? '';
    final nameKey = html ? tagName.toLowerCase() : tagName;
    if (tagName.isEmpty) continue;
    if (!closing &&
        (selfClosing || (html && _voidTags.contains(nameKey)) || tagName.startsWith('!'))) {
      continue;
    }
    if (!closing) {
      stack.add((nameKey, lt));
      // Script and style content is not markup.
      if (html && (nameKey == 'script' || nameKey == 'style')) {
        final end = text.toLowerCase().indexOf('</$nameKey', i);
        i = end < 0 ? text.length : end;
      }
      continue;
    }
    final at = stack.lastIndexWhere((s) => s.$1 == nameKey);
    if (at < 0) {
      if (!(html && _voidTags.contains(nameKey))) {
        out.add(_at(text, lt, j + 1, trf('</{0}> fecha uma tag que não foi aberta.', [tagName])));
      }
      continue;
    }
    // Tags left open in between.
    for (final open in stack.sublist(at + 1)) {
      if (html && _optionalClose.contains(open.$1)) continue;
      out.add(
        _at(
          text,
          lt,
          j + 1,
          trf('</{0}> fecha antes de <{1}>, que ficou aberta.', [tagName, open.$1]),
        ),
      );
    }
    stack.removeRange(at, stack.length);
  }
  for (final open in stack) {
    if (html && _optionalClose.contains(open.$1)) continue;
    out.add(
      _at(text, open.$2, open.$2 + open.$1.length + 1, trf('<{0}> não foi fechada.', [open.$1])),
    );
  }
  return out;
}

// ------------------------------------------------------------ brackets

List<TextIssue> _brackets(String text, {bool hashComments = false}) {
  final out = <TextIssue>[];
  final stack = <(String, int)>[];
  const pairs = {')': '(', ']': '[', '}': '{'};
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if ((!hashComments && text.startsWith('//', i)) || (hashComments && ch == '#')) {
      final nl = text.indexOf('\n', i);
      i = nl < 0 ? text.length : nl;
      continue;
    }
    if (!hashComments && text.startsWith('/*', i)) {
      final end = text.indexOf('*/', i + 2);
      if (end < 0) {
        out.add(_at(text, i, i + 2, tr('Comentário /* sem */ de fechamento.')));
        return out;
      }
      i = end + 2;
      continue;
    }
    if (text.startsWith('"""', i)) {
      final end = text.indexOf('"""', i + 3);
      if (end < 0) {
        out.add(_at(text, i, i + 3, tr('Texto """ sem """ de fechamento.')));
        return out;
      }
      i = end + 3;
      continue;
    }
    if (ch == '"' || ch == "'" || ch == '`') {
      var j = i + 1;
      while (j < text.length && text[j] != ch && text[j] != '\n') {
        if (text[j] == r'\') j++;
        j++;
      }
      if (j >= text.length || text[j] == '\n') {
        // Apostrophes in Swift/Kotlin comments-free text are rare; JS
        // template strings may span lines.
        if (ch != '`') out.add(_at(text, i, i + 1, tr('Aspas sem fechamento nesta linha.')));
        i = j;
        continue;
      }
      i = j + 1;
      continue;
    }
    if (ch == '(' || ch == '[' || ch == '{') {
      stack.add((ch, i));
    } else if (pairs.containsKey(ch)) {
      if (stack.isEmpty || stack.last.$1 != pairs[ch]) {
        out.add(_at(text, i, i + 1, trf("'{0}' sem o '{1}' que abre.", [ch, pairs[ch]])));
        if (stack.isNotEmpty && stack.any((s) => s.$1 == pairs[ch])) {
          while (stack.isNotEmpty && stack.last.$1 != pairs[ch]) {
            stack.removeLast();
          }
          stack.removeLast();
        }
      } else {
        stack.removeLast();
      }
    }
    i++;
  }
  const close = {'(': ')', '[': ']', '{': '}'};
  for (final (open, at) in stack) {
    out.add(_at(text, at, at + 1, trf("'{0}' sem o '{1}' que fecha.", [open, close[open]])));
  }
  return out;
}

// ------------------------------------------------- key = value files

/// `gradle.properties`, `local.properties`: `key=value` lines (or `key:
/// value`), `#` / `!` comments, `\` continues a line; a key twice is a
/// warning.
List<TextIssue> _properties(String text) {
  final out = <TextIssue>[];
  final seen = <String, int>{};
  final lines = text.split('\n');
  var continued = false;
  for (var n = 0; n < lines.length; n++) {
    final raw = lines[n].replaceAll('\r', '');
    final t = raw.trim();
    final wasContinued = continued;
    continued = t.endsWith('\\');
    if (wasContinued || t.isEmpty || t.startsWith('#') || t.startsWith('!')) continue;
    final col = raw.length - raw.trimLeft().length;
    final sep = t.indexOf(RegExp(r'[=:]'));
    if (sep <= 0) {
      out.add(TextIssue(n, col, n, col + t.length, tr("Linha sem '=' (o formato é chave=valor).")));
      continue;
    }
    final key = t.substring(0, sep).trim();
    if (seen.containsKey(key)) {
      out.add(
        TextIssue(
          n,
          col,
          n,
          col + key.length,
          trf('Chave repetida: {0} (vale a última).', [key]),
          error: false,
        ),
      );
    }
    seen[key] = n;
  }
  return out;
}

/// Xcode `.xcconfig`: `KEY = value`, `#include "…"` and `//` comments.
List<TextIssue> _xcconfig(String text) {
  final out = <TextIssue>[];
  final lines = text.split('\n');
  for (var n = 0; n < lines.length; n++) {
    final raw = lines[n].replaceAll('\r', '');
    final t = raw.trim();
    if (t.isEmpty || t.startsWith('//')) continue;
    final col = raw.length - raw.trimLeft().length;
    if (t.startsWith('#include')) {
      if (!RegExp(r'^#include\??\s+"[^"]+"').hasMatch(t)) {
        out.add(
          TextIssue(n, col, n, col + t.length, tr('#include precisa do arquivo entre aspas.')),
        );
      }
      continue;
    }
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*(\[[^\]]*\])*\s*=').hasMatch(t)) {
      out.add(TextIssue(n, col, n, col + t.length, tr('Linha sem o formato CHAVE = valor.')));
    }
  }
  return out;
}
