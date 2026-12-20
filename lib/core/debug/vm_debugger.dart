import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// A line of the call stack where the app stopped.
class DebugFrame {
  const DebugFrame({
    required this.name,
    required this.path,
    required this.line,
    required this.column,
    required this.vars,
    required this.index,
  });

  /// `HomePage.build`.
  final String name;

  /// Local file (null for SDK code that has none).
  final String? path;
  final int line;
  final int column;
  final List<DebugVar> vars;
  final int index;
}

/// A variable (or a field / item of one), expanded on demand.
class DebugVar {
  const DebugVar(this.name, this.value, {this.type = '', this.objectId, this.expandable = false});
  final String name;
  final String value;
  final String type;
  final String? objectId;
  final bool expandable;
}

/// Why and where the app is paused.
class DebugPause {
  const DebugPause(this.reason, this.frames, {this.exception});

  /// `PauseBreakpoint`, `PauseException`, `PauseInterrupted`...
  final String reason;
  final List<DebugFrame> frames;
  final String? exception;
}

/// `http://127.0.0.1:1234/abc=/` → `ws://127.0.0.1:1234/abc=/ws`.
String wsUriOf(String httpUri) {
  final u = Uri.parse(httpUri.trim());
  var path = u.path.endsWith('/') ? u.path : '${u.path}/';
  if (!path.endsWith('/ws/')) path = '${path}ws';
  return u
      .replace(scheme: u.scheme == 'https' ? 'wss' : 'ws', path: path.replaceAll(RegExp(r'/$'), ''))
      .toString();
}

/// Talks to the Dart VM Service of a running app (`flutter run` prints its
/// address): breakpoints, pause, step, call stack and variables.
class VmDebugger {
  VmDebugger._(this._ws, this.root, this.packageName);

  final WebSocket _ws;
  final String root;
  final String packageName;
  final _pending = <String, Completer<dynamic>>{};
  int _id = 0;
  String? _isolate;

  /// Breakpoints the VM knows: `path:line` → breakpoint id.
  final _bps = <String, String>{};

  /// Wanted breakpoints: path → lines (1-based).
  final wanted = <String, Set<int>>{};

  final _paused = StreamController<DebugPause?>.broadcast();

  /// A pause (null: running again).
  Stream<DebugPause?> get pauses => _paused.stream;

  /// The connection ended (the app stopped).
  final closed = Completer<void>();

  static Future<VmDebugger?> connect(String httpUri, String root, String packageName) async {
    try {
      final ws = await WebSocket.connect(wsUriOf(httpUri)).timeout(const Duration(seconds: 10));
      final d = VmDebugger._(ws, root, packageName);
      ws.listen(d._onMessage, onDone: d._onDone, onError: (_) => d._onDone());
      await d._init();
      return d;
    } catch (_) {
      return null;
    }
  }

  Future<dynamic> call(String method, [Map<String, Object?> params = const {}]) {
    final id = '${++_id}';
    final c = Completer<dynamic>();
    _pending[id] = c;
    _ws.add(jsonEncode({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}));
    return c.future.timeout(const Duration(seconds: 20));
  }

  void _onMessage(dynamic data) {
    final Map msg;
    try {
      msg = jsonDecode('$data') as Map;
    } catch (_) {
      return;
    }
    if (msg['id'] != null) {
      final c = _pending.remove('${msg['id']}');
      if (c == null) return;
      if (msg['error'] != null) {
        c.completeError(StateError('${msg['error']['message']}'));
      } else {
        c.complete(msg['result']);
      }
      return;
    }
    if (msg['method'] == 'streamNotify') {
      final event = msg['params']?['event'];
      if (event is Map) _onEvent(event);
    }
  }

  void _onDone() {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('closed'));
    }
    _pending.clear();
    if (!closed.isCompleted) closed.complete();
    if (!_paused.isClosed) _paused.add(null);
  }

  Future<void> _init() async {
    for (final s in ['Debug', 'Isolate']) {
      try {
        await call('streamListen', {'streamId': s});
      } catch (_) {}
    }
    final vm = await call('getVM');
    final isolates = (vm['isolates'] as List? ?? const []).cast<Map>();
    final main =
        isolates.where((i) => '${i['name']}'.contains('main')).firstOrNull ?? isolates.firstOrNull;
    if (main != null) await _useIsolate('${main['id']}');
  }

  Future<void> _useIsolate(String id) async {
    _isolate = id;
    _bps.clear();
    try {
      await call('setIsolatePauseMode', {'isolateId': id, 'exceptionPauseMode': 'Unhandled'});
    } catch (_) {}
    for (final e in wanted.entries) {
      for (final l in e.value) {
        await _add(e.key, l);
      }
    }
  }

  Future<void> _onEvent(Map e) async {
    final kind = '${e['kind']}';
    final iso = '${e['isolate']?['id']}';
    switch (kind) {
      case 'IsolateRunnable':
        // A hot restart starts a new isolate: the breakpoints go to it.
        if (iso != _isolate) await _useIsolate(iso);
      case 'PauseBreakpoint' || 'PauseException' || 'PauseInterrupted' || 'PausePostRequest':
        if (iso != _isolate) return;
        final ex = e['exception'];
        final frames = await _stack();
        if (_paused.isClosed) return;
        _paused.add(
          DebugPause(
            kind,
            frames,
            exception: ex is Map ? '${className(ex)}: ${ex['valueAsString'] ?? ''}' : null,
          ),
        );
      case 'Resume' || 'IsolateExit':
        if (iso == _isolate && !_paused.isClosed) _paused.add(null);
    }
  }

  /// `package:app/x.dart` or a file uri for [path].
  String _scriptUri(String path) {
    final lib = p.join(root, 'lib');
    if (p.isWithin(lib, path)) {
      return 'package:$packageName/${p.relative(path, from: lib).replaceAll(r'\', '/')}';
    }
    return Uri.file(path, windows: Platform.isWindows).toString();
  }

  static String _key(String path, int line) => '${p.normalize(path).toLowerCase()}:$line';

  Future<void> _add(String path, int line) async {
    final iso = _isolate;
    if (iso == null) return;
    try {
      final r = await call('addBreakpointWithScriptUri', {
        'isolateId': iso,
        'scriptUri': _scriptUri(path),
        'line': line,
      });
      _bps[_key(path, line)] = '${r['id']}';
    } catch (_) {}
  }

  Future<void> setBreakpoints(String path, Set<int> lines) async {
    final k = p.normalize(path).toLowerCase();
    final old = wanted.entries.where((e) => p.normalize(e.key).toLowerCase() == k).firstOrNull;
    final before = old?.value ?? const <int>{};
    wanted.remove(old?.key);
    if (lines.isNotEmpty) wanted[path] = {...lines};
    for (final l in before.difference(lines)) {
      final id = _bps.remove(_key(path, l));
      if (id != null && _isolate != null) {
        try {
          await call('removeBreakpoint', {'isolateId': _isolate, 'breakpointId': id});
        } catch (_) {}
      }
    }
    for (final l in lines.difference(before)) {
      await _add(path, l);
    }
  }

  final _uriPaths = <String, String?>{};

  Future<String?> _pathOf(String uri) async {
    if (_uriPaths.containsKey(uri)) return _uriPaths[uri];
    String? path;
    if (uri.startsWith('package:$packageName/')) {
      path = p.join(root, 'lib', uri.substring('package:$packageName/'.length));
    } else if (uri.startsWith('file:')) {
      path = Uri.parse(uri).toFilePath(windows: Platform.isWindows);
    } else if (_isolate != null) {
      try {
        final r = await call('lookupResolvedPackageUris', {
          'isolateId': _isolate,
          'uris': [uri],
        });
        final f = (r['uris'] as List?)?.firstOrNull;
        if (f is String && f.startsWith('file:')) {
          path = Uri.parse(f).toFilePath(windows: Platform.isWindows);
        }
      } catch (_) {}
    }
    return _uriPaths[uri] = path == null ? null : p.normalize(path);
  }

  final _scriptLines = <String, Map<int, (int, int)>>{};

  /// Line/column of [tokenPos] in a script (older VMs send no line).
  Future<(int, int)> _lineOf(Map script, int tokenPos) async {
    final id = '${script['id']}';
    var table = _scriptLines[id];
    if (table == null) {
      table = {};
      try {
        final s = await call('getObject', {'isolateId': _isolate, 'objectId': id});
        for (final row in (s['tokenPosTable'] as List? ?? const [])) {
          final r = (row as List).cast<int>();
          for (var i = 1; i + 1 < r.length; i += 2) {
            table[r[i]] = (r[0], r[i + 1]);
          }
        }
      } catch (_) {}
      _scriptLines[id] = table;
    }
    return table[tokenPos] ?? (0, 0);
  }

  Future<List<DebugFrame>> _stack() async {
    final iso = _isolate;
    if (iso == null) return const [];
    try {
      final r = await call('getStack', {'isolateId': iso, 'limit': 40});
      final frames = <DebugFrame>[];
      var i = 0;
      for (final f in (r['frames'] as List? ?? const [])) {
        if (f is! Map || f['kind'] == 'AsyncSuspensionMarker') continue;
        final loc = f['location'] as Map?;
        final script = loc?['script'] as Map?;
        var line = (loc?['line'] as int?) ?? 0;
        var col = (loc?['column'] as int?) ?? 0;
        if (line == 0 && script != null && loc?['tokenPos'] is int) {
          (line, col) = await _lineOf(script, loc!['tokenPos'] as int);
        }
        final code = f['code'] as Map?;
        final owner = code?['owner'];
        final name = [
          if (owner is Map && owner['type'] == '@Class') owner['name'],
          code?['name'] ?? '?',
        ].join('.');
        frames.add(
          DebugFrame(
            name: name,
            path: script == null ? null : await _pathOf('${script['uri']}'),
            line: line,
            column: col,
            index: i++,
            vars: [
              for (final v in (f['vars'] as List? ?? const [])) _varOf('${v['name']}', v['value']),
            ],
          ),
        );
      }
      return frames;
    } catch (_) {
      return const [];
    }
  }

  /// The class of an instance: `classRef` in the Dart VM, `class` in a
  /// web app (DWDS).
  static String className(Map ref) => '${(ref['classRef'] ?? ref['class'])?['name'] ?? ''}';

  /// A variable as the debugger panel shows it (tests).
  static DebugVar varOf(String name, dynamic ref) => _varOf(name, ref);

  static DebugVar _varOf(String name, dynamic ref) {
    if (ref is! Map) return DebugVar(name, '$ref');
    final kind = '${ref['kind'] ?? ''}';
    final cls = className(ref);
    final simple = const {'Null', 'Bool', 'Double', 'Int', 'String'}.contains(kind);
    var value = '${ref['valueAsString'] ?? ''}';
    if (kind == 'String') value = '"$value${ref['valueAsStringIsTruncated'] == true ? '…' : ''}"';
    if (kind == 'Null') value = 'null';
    if (!simple) {
      // A web app (DWDS) gives plain objects a length too: their field count.
      final len = kind == 'PlainInstance' ? null : ref['length'];
      value = len != null ? '$cls ($len)' : (value.isEmpty ? cls : value);
    }
    return DebugVar(
      name,
      value,
      type: cls,
      objectId: ref['id']?.toString(),
      expandable: !simple && ref['id'] != null && ref['type'] != '@Sentinel',
    );
  }

  /// Fields, items or entries of a variable.
  Future<List<DebugVar>> children(String objectId) async {
    try {
      final o = await call('getObject', {
        'isolateId': _isolate,
        'objectId': objectId,
        'count': 100,
      });
      final out = <DebugVar>[];
      for (final f in (o['fields'] as List? ?? const [])) {
        final name = f['decl']?['name'] ?? f['name'] ?? '?';
        out.add(_varOf('$name', f['value']));
      }
      final elems = o['elements'] as List?;
      if (elems != null) {
        for (var i = 0; i < elems.length; i++) {
          out.add(_varOf('[$i]', elems[i]));
        }
      }
      for (final a in (o['associations'] as List? ?? const [])) {
        final k = _varOf('', a['key']).value;
        out.add(_varOf('[$k]', a['value']));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _resume([String? step]) async {
    if (_isolate == null) return;
    try {
      await call('resume', {'isolateId': _isolate, 'step': ?step});
    } catch (_) {}
  }

  Future<void> resume() => _resume();
  Future<void> stepOver() => _resume('Over');
  Future<void> stepInto() => _resume('Into');
  Future<void> stepOut() => _resume('Out');

  Future<void> pause() async {
    if (_isolate == null) return;
    try {
      await call('pause', {'isolateId': _isolate});
    } catch (_) {}
  }

  Future<void> close() async {
    try {
      await _ws.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    _onDone();
    if (!_paused.isClosed) await _paused.close();
  }
}
