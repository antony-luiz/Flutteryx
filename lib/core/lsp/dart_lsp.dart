import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../flutter_cli/flutter_process.dart' show ProcessRegistry;
import 'lsp_client.dart';

/// A line/character position (0-based, UTF-16 like Dart strings).
@immutable
class LspPos {
  const LspPos(this.line, this.char);
  final int line;
  final int char;

  static LspPos of(dynamic j) => LspPos((j?['line'] as int?) ?? 0, (j?['character'] as int?) ?? 0);
  Map<String, int> toJson() => {'line': line, 'character': char};

  bool operator <(LspPos o) => line < o.line || (line == o.line && char < o.char);
  bool operator <=(LspPos o) => this < o || this == o;

  @override
  bool operator ==(Object other) => other is LspPos && other.line == line && other.char == char;

  @override
  int get hashCode => Object.hash(line, char);

  @override
  String toString() => '${line + 1}:${char + 1}';
}

@immutable
class LspRange {
  const LspRange(this.start, this.end);
  final LspPos start;
  final LspPos end;

  static LspRange of(dynamic j) => LspRange(LspPos.of(j?['start']), LspPos.of(j?['end']));
  Map<String, Object> toJson() => {'start': start.toJson(), 'end': end.toJson()};

  bool contains(LspPos x) => start <= x && x <= end;
}

class LspTextEdit {
  const LspTextEdit(this.range, this.newText);
  final LspRange range;
  final String newText;

  static LspTextEdit of(dynamic j) => LspTextEdit(LspRange.of(j['range']), '${j['newText']}');
}

class LspDiagnostic {
  const LspDiagnostic({
    required this.range,
    required this.severity,
    required this.message,
    this.code,
    this.raw,
  });
  final LspRange range;

  /// 1 error, 2 warning, 3 information, 4 hint.
  final int severity;
  final String message;
  final String? code;
  final Map? raw;

  bool get isError => severity == 1;
  bool get isWarning => severity == 2;
}

class LspCompletion {
  const LspCompletion({
    required this.label,
    required this.insert,
    this.detail = '',
    this.kind = 0,
    this.sortText = '',
    this.filterText = '',
    this.raw,
  });
  final String label;

  /// Text that goes in place of the word being typed.
  final String insert;
  final String detail;

  /// LSP CompletionItemKind (2 method, 3 function, 5 field, 6 variable,
  /// 7 class, 14 keyword...).
  final int kind;
  final String sortText;
  final String filterText;
  final Map? raw;
}

class LspLocation {
  const LspLocation(this.path, this.range);
  final String path;
  final LspRange range;
}

class LspCodeAction {
  const LspCodeAction(this.title, this.kind, this.raw);
  final String title;
  final String kind;
  final Map raw;
}

/// Text edits per file, ready to write.
typedef LspWorkspaceEdit = Map<String, List<LspTextEdit>>;

/// Offset in [text] of [pos] (clamped to the text).
int offsetOf(String text, LspPos pos) {
  var line = 0;
  var i = 0;
  while (line < pos.line) {
    final nl = text.indexOf('\n', i);
    if (nl < 0) return text.length;
    i = nl + 1;
    line++;
  }
  final end = text.indexOf('\n', i);
  final lineEnd = end < 0 ? text.length : end;
  return (i + pos.char).clamp(i, lineEnd);
}

/// Position of [offset] in [text].
LspPos posOf(String text, int offset) {
  offset = offset.clamp(0, text.length);
  var line = 0;
  var lineStart = 0;
  for (var i = 0; i < offset; i++) {
    if (text.codeUnitAt(i) == 10) {
      line++;
      lineStart = i + 1;
    }
  }
  return LspPos(line, offset - lineStart);
}

/// [text] with [edits] applied (ranges refer to the original text).
String applyTextEdits(String text, List<LspTextEdit> edits) {
  final sorted = [...edits]
    ..sort((a, b) => offsetOf(text, b.range.start).compareTo(offsetOf(text, a.range.start)));
  var out = text;
  for (final e in sorted) {
    final s = offsetOf(text, e.range.start);
    final en = offsetOf(text, e.range.end);
    out = out.replaceRange(s, en, e.newText);
  }
  return out;
}

/// Edits of a WorkspaceEdit (`changes` or `documentChanges`), by file path.
LspWorkspaceEdit parseWorkspaceEdit(dynamic j) {
  final out = <String, List<LspTextEdit>>{};
  if (j is! Map) return out;
  final changes = j['changes'];
  if (changes is Map) {
    changes.forEach((uri, edits) {
      final path = pathOfUri('$uri');
      for (final e in edits as List) {
        (out[path] ??= []).add(LspTextEdit.of(e));
      }
    });
  }
  final docs = j['documentChanges'];
  if (docs is List) {
    for (final d in docs) {
      if (d is! Map || d['textDocument'] is! Map) continue;
      final path = pathOfUri('${d['textDocument']['uri']}');
      for (final e in (d['edits'] as List? ?? const [])) {
        (out[path] ??= []).add(LspTextEdit.of(e));
      }
    }
  }
  return out;
}

String uriOfPath(String path) => Uri.file(path, windows: Platform.isWindows).toString();

String pathOfUri(String uri) {
  try {
    return p.normalize(Uri.parse(uri).toFilePath(windows: Platform.isWindows));
  } catch (_) {
    return uri;
  }
}

/// The Dart analysis server (`dart language-server`) for one project:
/// diagnostics while typing, completion, hover, go to definition, references
/// and quick fixes.
class DartLsp {
  DartLsp._(this.root);

  final String root;
  late final LspConnection _conn;

  /// Called to write a WorkspaceEdit (quick fixes, organize imports).
  Future<bool> Function(LspWorkspaceEdit edit)? onApplyEdit;

  /// Diagnostics per file path (normalized).
  final diagnostics = <String, List<LspDiagnostic>>{};

  /// Bumped when [diagnostics] change.
  final revision = ValueNotifier<int>(0);

  final _versions = <String, int>{};
  final _open = <String, int>{};

  static String _key(String path) => p.normalize(path).toLowerCase();

  List<LspDiagnostic> diagnosticsOf(String path) => diagnostics[_key(path)] ?? const [];

  /// Starts `dart language-server` from [dartSdk] for [root]; null when it
  /// can't start.
  static Future<DartLsp?> start(String dartSdk, String root) async {
    final exe = p.join(dartSdk, 'bin', Platform.isWindows ? 'dart.exe' : 'dart');
    if (!File(exe).existsSync()) return null;
    final Process proc;
    try {
      proc = await Process.start(exe, [
        'language-server',
        '--protocol=lsp',
        '--client-id=flutteryx',
        '--client-version=1',
      ], workingDirectory: root);
    } catch (_) {
      return null;
    }
    // Ended with the other tools when Flutteryx closes.
    ProcessRegistry.instance.add(proc.pid);
    unawaited(proc.exitCode.then((_) => ProcessRegistry.instance.remove(proc.pid)));
    final lsp = DartLsp._(root);
    lsp._conn = LspConnection(
      proc,
      onNotification: lsp._onNotification,
      onRequest: lsp._onRequest,
      // A server that dies is noticed (the live check falls back).
      onClosed: () {
        if (!lsp._disposed) lsp.revision.value++;
      },
    );
    try {
      await lsp._conn
          .request('initialize', {
            'processId': pid,
            'rootUri': uriOfPath(root),
            'workspaceFolders': [
              {'uri': uriOfPath(root), 'name': p.basename(root)},
            ],
            'capabilities': {
              'workspace': {
                'applyEdit': true,
                'workspaceEdit': {'documentChanges': true},
                'configuration': true,
              },
              'textDocument': {
                'synchronization': {'didSave': true},
                'completion': {
                  'completionItem': {
                    'snippetSupport': false,
                    'documentationFormat': ['plaintext'],
                  },
                },
                'hover': {
                  'contentFormat': ['plaintext', 'markdown'],
                },
                'publishDiagnostics': {'relatedInformation': false},
                'codeAction': {
                  'codeActionLiteralSupport': {
                    'codeActionKind': {
                      'valueSet': [
                        'quickfix',
                        'refactor',
                        'source',
                        'source.organizeImports',
                        'source.fixAll',
                      ],
                    },
                  },
                },
              },
            },
            'initializationOptions': {
              'suggestFromUnimportedLibraries': true,
              'closingLabels': false,
              'outline': false,
              'flutterOutline': false,
            },
          })
          .timeout(const Duration(seconds: 60));
      lsp._conn.notify('initialized', {});
    } catch (_) {
      await lsp._conn.close();
      return null;
    }
    return lsp;
  }

  bool get isRunning => !_conn.isClosed;

  /// A code editor (or the live check) still has a file open.
  bool get hasOpenDocuments => _open.isNotEmpty;

  bool _disposed = false;

  Future<void> dispose() async {
    // Notifications still come while the server shuts down: ignored.
    _disposed = true;
    await _conn.close();
    revision.dispose();
    analyzing.dispose();
  }

  /// True while the server analyzes (`$/analyzerStatus`); it starts true
  /// until the first analysis of the project ends.
  final analyzing = ValueNotifier<bool>(true);

  /// The first analysis of the whole project ended: before it, a file with
  /// no diagnostics may just not be analyzed yet.
  bool initialDone = false;

  /// The path as the server wrote it, by lower-case key.
  final diagnosticPaths = <String, String>{};

  void _onNotification(String method, dynamic params) {
    if (_disposed) return;
    if (method == r'$/analyzerStatus' && params is Map) {
      final busy = params['isAnalyzing'] == true;
      if (!busy) initialDone = true;
      analyzing.value = busy;
      revision.value++;
      return;
    }
    if (method != 'textDocument/publishDiagnostics' || params is! Map) return;
    final path = pathOfUri('${params['uri']}');
    diagnosticPaths[_key(path)] = path;
    diagnostics[_key(path)] = [
      for (final d in (params['diagnostics'] as List? ?? const []))
        LspDiagnostic(
          range: LspRange.of(d['range']),
          severity: (d['severity'] as int?) ?? 1,
          message: '${d['message']}',
          code: d['code']?.toString(),
          raw: d as Map,
        ),
    ];
    revision.value++;
  }

  Future<dynamic> _onRequest(String method, dynamic params) async {
    switch (method) {
      case 'workspace/applyEdit':
        final ok = await onApplyEdit?.call(parseWorkspaceEdit(params?['edit'])) ?? false;
        return {'applied': ok};
      case 'workspace/configuration':
        final items = (params?['items'] as List?) ?? const [];
        return [for (final _ in items) <String, Object>{}];
      default:
        return null;
    }
  }

  Map<String, String> _doc(String path) => {'uri': uriOfPath(path)};

  /// Opens [path] with [text] (counted: each open needs one [close]).
  void open(String path, String text) {
    final k = _key(path);
    final n = (_open[k] ?? 0) + 1;
    _open[k] = n;
    if (n > 1) {
      change(path, text);
      return;
    }
    final v = _versions[k] = (_versions[k] ?? 0) + 1;
    _conn.notify('textDocument/didOpen', {
      'textDocument': {'uri': uriOfPath(path), 'languageId': 'dart', 'version': v, 'text': text},
    });
  }

  void change(String path, String text) {
    final k = _key(path);
    if ((_open[k] ?? 0) == 0) return;
    final v = _versions[k] = (_versions[k] ?? 0) + 1;
    _conn.notify('textDocument/didChange', {
      'textDocument': {'uri': uriOfPath(path), 'version': v},
      'contentChanges': [
        {'text': text},
      ],
    });
  }

  void close(String path) {
    final k = _key(path);
    final n = (_open[k] ?? 0) - 1;
    if (n > 0) {
      _open[k] = n;
      return;
    }
    _open.remove(k);
    _conn.notify('textDocument/didClose', {'textDocument': _doc(path)});
  }

  Map<String, Object> _at(String path, LspPos pos) => {
    'textDocument': _doc(path),
    'position': pos.toJson(),
  };

  Future<List<LspCompletion>> completion(String path, LspPos pos) async {
    try {
      final r = await _conn.request('textDocument/completion', _at(path, pos));
      final items = r is Map ? (r['items'] as List? ?? const []) : (r as List? ?? const []);
      return [for (final i in items) _completionOf(i as Map)];
    } catch (_) {
      return const [];
    }
  }

  static LspCompletion _completionOf(Map i) {
    final edit = i['textEdit'];
    var insert = edit is Map && edit['newText'] != null
        ? '${edit['newText']}'
        : '${i['insertText'] ?? i['label']}';
    // No snippets were asked for, but strip tab stops if any come.
    insert = insert
        .replaceAll(RegExp(r'\$\{\d+:([^}]*)\}'), r'$1')
        .replaceAll(RegExp(r'\$\d+'), '');
    return LspCompletion(
      label: '${i['label']}',
      insert: insert,
      detail: '${i['detail'] ?? ''}',
      kind: (i['kind'] as int?) ?? 0,
      sortText: '${i['sortText'] ?? i['label']}',
      filterText: '${i['filterText'] ?? i['label']}',
      raw: i,
    );
  }

  /// Edits that come with [item] (the import of a class from another
  /// library), asked for when the item is chosen.
  Future<List<LspTextEdit>> additionalEdits(LspCompletion item) async {
    final raw = item.raw;
    if (raw == null) return const [];
    try {
      final r = raw['data'] != null ? await _conn.request('completionItem/resolve', raw) : raw;
      return [for (final e in (r?['additionalTextEdits'] as List? ?? const [])) LspTextEdit.of(e)];
    } catch (_) {
      return const [];
    }
  }

  Future<String?> hover(String path, LspPos pos) async {
    try {
      final r = await _conn.request('textDocument/hover', _at(path, pos));
      if (r is! Map) return null;
      final c = r['contents'];
      final text = c is Map
          ? '${c['value']}'
          : c is List
          ? c.map((x) => x is Map ? x['value'] : x).join('\n')
          : '$c';
      final clean = text.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      return clean.isEmpty ? null : clean;
    } catch (_) {
      return null;
    }
  }

  List<LspLocation> _locations(dynamic r) {
    final list = r is List
        ? r
        : r == null
        ? const []
        : [r];
    return [
      for (final l in list)
        if (l is Map)
          LspLocation(
            pathOfUri('${l['uri'] ?? l['targetUri']}'),
            LspRange.of(l['range'] ?? l['targetSelectionRange'] ?? l['targetRange']),
          ),
    ];
  }

  Future<List<LspLocation>> definition(String path, LspPos pos) async {
    try {
      return _locations(await _conn.request('textDocument/definition', _at(path, pos)));
    } catch (_) {
      return const [];
    }
  }

  Future<List<LspLocation>> references(String path, LspPos pos) async {
    try {
      return _locations(
        await _conn.request('textDocument/references', {
          ..._at(path, pos),
          'context': {'includeDeclaration': true},
        }),
      );
    } catch (_) {
      return const [];
    }
  }

  Future<List<LspCodeAction>> codeActions(String path, LspRange range, {List<String>? only}) async {
    final diags = [
      for (final d in diagnosticsOf(path))
        if (d.raw != null && d.range.start <= range.end && range.start <= d.range.end) d.raw,
    ];
    try {
      final r = await _conn.request('textDocument/codeAction', {
        'textDocument': _doc(path),
        'range': range.toJson(),
        'context': {'diagnostics': diags, 'only': ?only},
      });
      return [
        for (final a in (r as List? ?? const []))
          if (a is Map)
            LspCodeAction(
              '${a['title']}',
              '${a['kind'] ?? (a['command'] != null ? 'command' : '')}',
              a,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Applies [action]: its edit, then its command (which may send more edits
  /// through `workspace/applyEdit`).
  Future<void> run(LspCodeAction action) async {
    final raw = action.raw;
    if (raw['edit'] != null) await onApplyEdit?.call(parseWorkspaceEdit(raw['edit']));
    final cmd = raw['command'] is Map ? raw['command'] : (raw['command'] is String ? raw : null);
    if (cmd is Map && cmd['command'] is String) {
      try {
        await _conn.request('workspace/executeCommand', {
          'command': cmd['command'],
          'arguments': cmd['arguments'] ?? const [],
        });
      } catch (_) {}
    }
  }
}
