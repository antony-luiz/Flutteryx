import 'dart:io';

import 'package:path/path.dart' as p;

/// A path outside the project folder (the AI never leaves it).
class OutsideProjectException implements Exception {
  const OutsideProjectException(this.path);
  final String path;

  @override
  String toString() => 'Path outside the project folder: $path';
}

/// Folders the AI never lists, searches or snapshots (generated or private).
const aiIgnoredDirs = {
  '.git',
  '.dart_tool',
  'build',
  '.idea',
  '.vscode',
  'node_modules',
  'ephemeral',
  '.symlinks',
  'Pods',
  '.gradle',
};

/// `.flutteryx/ai` holds the chat itself: hidden from the AI too.
bool isAiPrivate(String relative) {
  final r = relative.replaceAll(r'\', '/');
  return r == '.flutteryx/ai' || r.startsWith('.flutteryx/ai/');
}

/// Resolves the paths the model sends and keeps them inside the root.
class Sandbox {
  Sandbox(String root) : root = p.normalize(p.absolute(root));

  final String root;

  /// Absolute path inside the project. Throws [OutsideProjectException].
  /// Accepts relative (`lib/a.dart`) or absolute paths inside the root, and
  /// follows links/junctions that already exist.
  String resolve(String input) {
    final raw = input.trim().replaceAll('/', p.separator);
    if (raw.isEmpty || raw == '.') return root;
    final candidate = p.normalize(p.isAbsolute(raw) ? raw : p.join(root, raw));
    if (!_inside(candidate)) throw OutsideProjectException(input);
    if (isAiPrivate(relative(candidate))) throw OutsideProjectException(input);

    // A link inside the project may point outside: check the real target of
    // the part of the path that exists.
    var existing = candidate;
    while (!FileSystemEntity.isDirectorySync(existing) && !File(existing).existsSync()) {
      final parent = p.dirname(existing);
      if (parent == existing) break;
      existing = parent;
    }
    if (_inside(existing)) {
      final real = p.normalize(
        FileSystemEntity.isDirectorySync(existing)
            ? Directory(existing).resolveSymbolicLinksSync()
            : File(existing).resolveSymbolicLinksSync(),
      );
      final realRoot = p.normalize(Directory(root).resolveSymbolicLinksSync());
      if (!(p.equals(real, realRoot) || p.isWithin(realRoot, real))) {
        throw OutsideProjectException(input);
      }
    }
    return candidate;
  }

  /// Path relative to the root with `/` (to show and to send to the model).
  String relative(String absolute) {
    final rel = p.relative(absolute, from: root).replaceAll(r'\', '/');
    return rel == '.' ? '' : rel;
  }

  bool _inside(String path) => p.equals(path, root) || p.isWithin(root, path);

  /// Files under [dir] (recursive), skipping [aiIgnoredDirs] and `.flutteryx/ai`.
  Iterable<File> files(String dir) sync* {
    final pending = [Directory(dir)];
    while (pending.isNotEmpty) {
      final d = pending.removeLast();
      List<FileSystemEntity> list;
      try {
        list = d.listSync(followLinks: false);
      } catch (_) {
        continue;
      }
      for (final e in list) {
        final name = p.basename(e.path);
        if (e is Directory) {
          if (aiIgnoredDirs.contains(name) || isAiPrivate(relative(e.path))) continue;
          pending.add(e);
        } else if (e is File) {
          yield e;
        }
      }
    }
  }
}

/// "Read less": cuts big outputs before they go to the AI. Keeps the first
/// error (with a little context), the last lines and a size summary.
/// [maxChars] ≈ 4 × the token budget.
String trimOutput(String text, {required int maxChars}) {
  if (text.length <= maxChars) return text;
  final lines = text.split(RegExp(r'\r?\n'));
  final summary = '[output cut: ${lines.length} lines, ${text.length} characters]';
  final budget = maxChars - summary.length - 40;
  final parts = <String>[];
  var used = 0;

  // First error, with 2 lines before and 6 after.
  final errorAt = lines.indexWhere(_looksLikeError);
  var tailFrom = lines.length;
  if (errorAt != -1) {
    final from = (errorAt - 2).clamp(0, lines.length);
    final to = (errorAt + 7).clamp(0, lines.length);
    final block = _fit(lines.sublist(from, to), budget ~/ 2);
    parts.add(block);
    used += block.length;
    tailFrom = to;
  }

  // Last lines, in what is left of the budget.
  final tail = <String>[];
  var tailLen = 0;
  for (var i = lines.length - 1; i >= 0 && i >= tailFrom; i--) {
    final line = _clip(lines[i]);
    if (used + tailLen + line.length + 1 > budget) break;
    tail.insert(0, line);
    tailLen += line.length + 1;
  }
  return [
    summary,
    if (parts.isNotEmpty) ...['--- first error ---', ...parts],
    '--- last lines ---',
    ...tail,
  ].join('\n');
}

bool _looksLikeError(String line) => RegExp(
  r'(\berror\b|\berro\b|exception|failed|falhou|traceback|fatal|cannot find|not found|denied)',
  caseSensitive: false,
).hasMatch(line);

String _clip(String line) => line.length > 400 ? '${line.substring(0, 400)}…' : line;

String _fit(List<String> lines, int max) {
  final out = StringBuffer();
  for (final l in lines.map(_clip)) {
    if (out.length + l.length + 1 > max) break;
    out.writeln(l);
  }
  return out.toString().trimRight();
}

/// One line of a diff: ' ' same, '-' removed, '+' added.
typedef DiffLine = ({String kind, String text});

/// Line diff of [before] → [after] (common prefix/suffix trimmed, LCS in
/// the middle; very large middles fall back to remove-all/add-all).
List<DiffLine> lineDiff(String before, String after, {int context = 3}) {
  final a = before.isEmpty ? <String>[] : before.split(RegExp(r'\r?\n'));
  final b = after.isEmpty ? <String>[] : after.split(RegExp(r'\r?\n'));
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final midA = a.sublist(start, endA), midB = b.sublist(start, endB);
  final middle = <DiffLine>[];
  if (midA.length * midB.length > 4000000) {
    middle
      ..addAll([for (final l in midA) (kind: '-', text: l)])
      ..addAll([for (final l in midB) (kind: '+', text: l)]);
  } else {
    final n = midA.length, m = midB.length;
    final lcs = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        lcs[i][j] = midA[i] == midB[j]
            ? lcs[i + 1][j + 1] + 1
            : (lcs[i + 1][j] >= lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
      }
    }
    var i = 0, j = 0;
    while (i < n || j < m) {
      if (i < n && j < m && midA[i] == midB[j]) {
        middle.add((kind: ' ', text: midA[i]));
        i++;
        j++;
      } else if (i < n && (j == m || lcs[i + 1][j] >= lcs[i][j + 1])) {
        middle.add((kind: '-', text: midA[i++]));
      } else {
        middle.add((kind: '+', text: midB[j++]));
      }
    }
  }
  return [
    for (var k = (start - context).clamp(0, start); k < start; k++) (kind: ' ', text: a[k]),
    ...middle,
    for (var k = endA; k < (endA + context).clamp(0, a.length); k++) (kind: ' ', text: a[k]),
  ];
}
