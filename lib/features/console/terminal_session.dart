import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:xterm/xterm.dart';

import '../../app/i18n.dart';
import '../../core/terminal/conpty.dart';
import '../editor/editor_controller.dart';
import '../flutter_sdk/project_sdk.dart';

/// The Terminal tab: PowerShell in a Windows pseudo console, in the project
/// folder, with the project's Flutter and Dart first in the PATH. It keeps
/// running while the panel is closed.
class TerminalSession extends ChangeNotifier {
  TerminalSession(this._ref);
  final Ref _ref;

  Terminal terminal = Terminal(maxLines: 5000);
  PtyProcess? _pty;
  StreamSubscription<String>? _sub;
  String? _cwd;

  bool get running => _pty != null;

  /// Whether this Windows has pseudo consoles (Windows 10 1809+).
  bool get supported => PtyProcess.supported;

  /// Starts the shell when it isn't running (or the project changed).
  Future<void> ensureStarted() async {
    final root = _ref.read(editorProvider).root;
    if (_pty != null && _cwd == root) return;
    // Asked again by every rebuild while the shell starts: one start only.
    if (_starting != null) return _starting;
    await restart();
  }

  Future<void>? _starting;

  Future<void> restart() {
    final f = _restart();
    _starting = f;
    return f.whenComplete(() {
      if (identical(_starting, f)) _starting = null;
    });
  }

  /// Bumped by each start: an older start that resumes late gives up.
  int _generation = 0;

  Future<void> _restart() async {
    final gen = ++_generation;
    _stop();
    final root = _ref.read(editorProvider).root;
    _cwd = root;
    terminal = Terminal(maxLines: 5000);
    notifyListeners();
    final env = Map<String, String>.of(Platform.environment);
    final sdk = await _ref.read(projectSdkProvider.future);
    if (gen != _generation) return;
    if (sdk != null) {
      final key = env.keys.firstWhere((k) => k.toUpperCase() == 'PATH', orElse: () => 'PATH');
      env[key] = [p.join(sdk.root, 'bin'), p.join(sdk.dartSdk, 'bin'), env[key] ?? ''].join(';');
    }
    final pty = PtyProcess.start(
      'powershell.exe',
      ['-NoLogo'],
      workingDirectory: root != null && Directory(root).existsSync() ? root : null,
      environment: env,
      columns: terminal.viewWidth,
      rows: terminal.viewHeight,
    );
    if (pty == null) {
      terminal.write(tr('Não foi possível abrir o terminal neste Windows.'));
      notifyListeners();
      return;
    }
    _pty = pty;
    _sub = pty.output.listen(terminal.write);
    terminal.onOutput = pty.write;
    terminal.onResize = (w, h, _, _) => pty.resize(w, h);
    unawaited(
      pty.exitCode.then((code) {
        if (!identical(_pty, pty)) return;
        terminal.write('\r\n${trf('[processo encerrado — código {0}]', [code])}\r\n');
        _pty = null;
        notifyListeners();
      }),
    );
    notifyListeners();
  }

  /// Types [text] into the shell (a command from a button).
  void send(String text) => _pty?.write(text);

  void _stop() {
    _sub?.cancel();
    _sub = null;
    _pty?.kill();
    _pty = null;
  }

  void kill() {
    _stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}

final terminalProvider = Provider<TerminalSession>((ref) {
  final t = TerminalSession(ref);
  ref.onDispose(t.dispose);
  return t;
});
