import 'dart:io';

import 'package:path/path.dart' as p;

/// One match of a project search.
class SearchHit {
  const SearchHit({
    required this.path,
    required this.line,
    required this.column,
    required this.length,
    required this.lineText,
    required this.offset,
  });
  final String path;

  /// 1-based.
  final int line;

  /// 1-based.
  final int column;
  final int length;
  final String lineText;

  /// Offset in the file.
  final int offset;
}

/// How to search.
class SearchQuery {
  const SearchQuery(
    this.text, {
    this.caseSensitive = false,
    this.regex = false,
    this.wholeWord = false,
  });
  final String text;
  final bool caseSensitive;
  final bool regex;
  final bool wholeWord;

  /// The pattern, or null when [text] is empty or not a valid expression.
  RegExp? get pattern {
    if (text.isEmpty) return null;
    var src = regex ? text : RegExp.escape(text);
    if (wholeWord) src = '\\b$src\\b';
    try {
      return RegExp(src, caseSensitive: caseSensitive, multiLine: true);
    } on FormatException {
      return null;
    }
  }
}

/// Folders never searched.
const _skipDirs = {
  'build',
  '.dart_tool',
  '.git',
  '.idea',
  '.gradle',
  'Pods',
  '.flutteryx',
  'node_modules',
};

/// Text files searched.
const searchedExtensions = {
  '.dart', '.yaml', '.yml', '.json', '.arb', '.md', '.txt', '.xml', '.html', '.js', '.css', //
  '.gradle', '.kts', '.kt', '.java', '.swift', '.plist', '.properties', '.cmake', '.cc', '.cpp',
  '.h', '.xcconfig',
};

/// The project's text files (relative paths skipped as [_skipDirs]), with the
/// editor's unsaved [buffers] in place of what is on disk.
Map<String, String> projectTextFiles(String root, Map<String, String> buffers) {
  final out = <String, String>{};
  void walk(Directory d) {
    List<FileSystemEntity> list;
    try {
      list = d.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final e in list) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (_skipDirs.contains(name) || name.startsWith('.')) continue;
        walk(e);
      } else if (e is File && searchedExtensions.contains(p.extension(name).toLowerCase())) {
        try {
          if (e.lengthSync() > 2 * 1024 * 1024) continue;
          out[p.normalize(e.path)] = e.readAsStringSync();
        } catch (_) {}
      }
    }
  }

  walk(Directory(root));
  for (final b in buffers.entries) {
    final key = out.keys.where((k) => p.equals(k, b.key)).firstOrNull ?? p.normalize(b.key);
    out[key] = b.value;
  }
  return out;
}

/// Every match of [q] in [files] (path → text), at most [limit].
List<SearchHit> searchFiles(Map<String, String> files, SearchQuery q, {int limit = 5000}) {
  final re = q.pattern;
  if (re == null) return const [];
  final hits = <SearchHit>[];
  final paths = files.keys.toList()..sort();
  for (final path in paths) {
    final text = files[path]!;
    for (final m in re.allMatches(text)) {
      if (m.end == m.start) continue;
      final lineStart = text.lastIndexOf('\n', m.start - 1) + 1;
      var lineEnd = text.indexOf('\n', m.start);
      if (lineEnd < 0) lineEnd = text.length;
      final line = '\n'.allMatches(text.substring(0, lineStart)).length + 1;
      hits.add(
        SearchHit(
          path: path,
          line: line,
          column: m.start - lineStart + 1,
          length: m.end - m.start,
          lineText: text.substring(lineStart, lineEnd).replaceAll('\r', ''),
          offset: m.start,
        ),
      );
      if (hits.length >= limit) return hits;
    }
  }
  return hits;
}

/// [text] with every match of [q] replaced by [replacement] (`$1` groups
/// work with a regular expression).
String replaceAllIn(String text, SearchQuery q, String replacement) {
  final re = q.pattern;
  if (re == null) return text;
  return text.replaceAllMapped(re, (m) {
    if (!q.regex) return replacement;
    return replacement.replaceAllMapped(RegExp(r'\$(\d+)'), (g) {
      final i = int.parse(g.group(1)!);
      return i <= m.groupCount ? (m.group(i) ?? '') : g.group(0)!;
    });
  });
}
