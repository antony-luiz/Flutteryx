import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// JSON-RPC 2.0 over a process's stdin/stdout with `Content-Length`
/// framing, as the Language Server Protocol speaks it.
class LspConnection {
  LspConnection(this._proc, {this.onNotification, this.onRequest, this.onClosed}) {
    _sub = _proc.stdout.listen(_onBytes, onDone: _onDone);
    _proc.stderr.listen((_) {});
  }

  final Process _proc;

  /// Notifications sent by the server (`textDocument/publishDiagnostics`).
  final void Function(String method, dynamic params)? onNotification;

  /// Requests sent by the server (`workspace/applyEdit`); the result is sent
  /// back (null when not handled).
  final Future<dynamic> Function(String method, dynamic params)? onRequest;

  /// The server's process ended (it crashed or was closed).
  final void Function()? onClosed;

  late final StreamSubscription<List<int>> _sub;
  final _buffer = BytesBuilder(copy: false);
  final _pending = <int, Completer<dynamic>>{};
  int _nextId = 1;
  bool _closed = false;

  bool get isClosed => _closed;

  /// Sends a request; completes with its `result` (throws its `error`).
  Future<dynamic> request(String method, [Object? params]) {
    if (_closed) return Future.error(StateError('closed'));
    final id = _nextId++;
    final c = Completer<dynamic>();
    _pending[id] = c;
    _send({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': ?params});
    return c.future;
  }

  void notify(String method, [Object? params]) {
    if (_closed) return;
    _send({'jsonrpc': '2.0', 'method': method, 'params': ?params});
  }

  void _send(Map<String, Object?> msg) {
    final body = utf8.encode(jsonEncode(msg));
    try {
      _proc.stdin.add(ascii.encode('Content-Length: ${body.length}\r\n\r\n'));
      _proc.stdin.add(body);
    } catch (_) {}
  }

  void _onBytes(List<int> data) {
    _buffer.add(data);
    var bytes = _buffer.takeBytes();
    while (true) {
      final headerEnd = _indexOf(bytes, const [13, 10, 13, 10]);
      if (headerEnd < 0) break;
      final header = ascii.decode(bytes.sublist(0, headerEnd), allowInvalid: true);
      final m = RegExp(r'Content-Length:\s*(\d+)', caseSensitive: false).firstMatch(header);
      if (m == null) {
        bytes = bytes.sublist(headerEnd + 4);
        continue;
      }
      final len = int.parse(m.group(1)!);
      final start = headerEnd + 4;
      if (bytes.length < start + len) break;
      final body = utf8.decode(bytes.sublist(start, start + len), allowMalformed: true);
      bytes = bytes.sublist(start + len);
      try {
        _dispatch(jsonDecode(body));
      } catch (_) {}
    }
    _buffer.add(bytes);
  }

  static int _indexOf(List<int> data, List<int> pattern) {
    outer:
    for (var i = 0; i <= data.length - pattern.length; i++) {
      for (var j = 0; j < pattern.length; j++) {
        if (data[i + j] != pattern[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  Future<void> _dispatch(dynamic msg) async {
    if (msg is! Map) return;
    final id = msg['id'];
    final method = msg['method'];
    if (method is String) {
      if (id == null) {
        onNotification?.call(method, msg['params']);
        return;
      }
      dynamic result;
      try {
        result = await onRequest?.call(method, msg['params']);
      } catch (_) {}
      _send({'jsonrpc': '2.0', 'id': id, 'result': result});
      return;
    }
    if (id is int) {
      final c = _pending.remove(id);
      if (c == null) return;
      if (msg['error'] != null) {
        c.completeError(LspError(msg['error']));
      } else {
        c.complete(msg['result']);
      }
    }
  }

  void _onDone() {
    final was = _closed;
    _closed = true;
    if (!was) onClosed?.call();
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('closed'));
    }
    _pending.clear();
  }

  Future<void> close() async {
    if (_closed) return;
    try {
      await request('shutdown').timeout(const Duration(seconds: 2));
      notify('exit');
    } catch (_) {}
    _closed = true;
    await _sub.cancel();
    _proc.kill();
  }
}

class LspError implements Exception {
  LspError(this.data);
  final dynamic data;

  String get message => data is Map ? '${data['message']}' : '$data';

  @override
  String toString() => 'LspError: $message';
}
