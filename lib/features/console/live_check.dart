import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/lsp/dart_lsp.dart';
import '../code/lsp_controller.dart';
import '../editor/editor_controller.dart';
import '../settings/settings_controller.dart';
import 'console_model.dart';

/// Problems while editing (Configurações › Editor › "Verificar erros
/// enquanto edita"): the Dart analysis server stays open with the project
/// analyzed in memory; each change is analyzed again (the file first, then
/// the files that use it), so an error shows in under a second. Unsaved
/// edits of the visual and code editors go to the server too. The problems
/// are the same `dart analyze lib` reports, which still runs when the
/// server can't start, on "Verificar tudo de novo" and with the switch off.
class LiveCheck {
  LiveCheck(this._ref);
  final Ref _ref;

  DartLsp? _lsp;
  String? _root;
  Timer? _startTimer;
  Timer? _publishTimer;
  Timer? _syncTimer;
  Timer? _initialTimeout;

  /// Unsaved Dart files sent to the server (open until saved or deleted).
  final _opened = <String>{};

  int _lastErrors = 0;
  bool _edited = false;

  /// How long the server waits after the project opens (the editor first).
  static const startDelay = Duration(seconds: 2);

  EditorController get _ctrl => _ref.read(editorProvider.notifier);
  bool get _enabled => _ref.read(settingsProvider).liveCheck;

  /// The server publishes the problems of this project.
  bool get active => _lsp != null && _lsp!.isRunning;

  void _projectChanged(String? root) {
    stop();
    if (root == null || !_enabled) return;
    _ctrl.liveCheckPending = true;
    _ctrl.analyzing.value = true;
    _startTimer = Timer(startDelay, _start);
  }

  Future<void> _start() async {
    final root = _ref.read(editorProvider).root;
    if (root == null || !_enabled) return;
    final lsp = await _ref.read(dartLspProvider).server;
    if (_ref.read(editorProvider).root != root || !_enabled) return;
    if (lsp == null) {
      _fallback();
      return;
    }
    _lsp = lsp;
    _root = root;
    _ctrl
      ..liveCheckActive = true
      ..liveCheckPending = false;
    lsp.revision.addListener(_onServer);
    lsp.analyzing.addListener(_onBusy);
    _onBusy();
    _sync();
    // A server that never finishes its first analysis: the old check.
    _initialTimeout = Timer(const Duration(seconds: 90), () {
      if (identical(_lsp, lsp) && !lsp.initialDone) _fallback();
    });
    if (lsp.initialDone) _schedulePublish();
  }

  void _onBusy() {
    final lsp = _lsp;
    if (lsp == null) return;
    // Until the whole project was analyzed once, "no errors" would lie.
    _ctrl.analyzing.value = !lsp.initialDone || lsp.analyzing.value;
    if (!_ctrl.analyzing.value) _schedulePublish();
  }

  void _onServer() {
    final lsp = _lsp;
    if (lsp == null) return;
    if (!lsp.isRunning) {
      _fallback();
      return;
    }
    _schedulePublish();
  }

  /// Bursts of diagnostics (hundreds when a shared file changes) make one
  /// update of the badge.
  void _schedulePublish() {
    _publishTimer?.cancel();
    _publishTimer = Timer(const Duration(milliseconds: 150), _publish);
  }

  void _publish() {
    final lsp = _lsp;
    final root = _root;
    if (lsp == null || root == null || !lsp.initialDone) return;
    final problems = problemsOf(lsp, root);
    final errors = problems.where((x) => x.severity == 'error').length;
    // An edit that broke something offers "Desfazer", as after a save.
    final caused = _edited && errors > _lastErrors;
    _ref.read(consoleProvider).setAnalyzerProblems(problems, causedByEdit: caused);
    _lastErrors = errors;
    if (!lsp.analyzing.value) _edited = false;
    if (problems.any(EditorController.isMissingPackage)) {
      unawaited(_ctrl.fetchMissingPackages());
    }
  }

  /// The server's problems as `dart analyze lib` reports them: files of
  /// lib/ only, error / warning / info, the code in lower case.
  static List<Problem> problemsOf(DartLsp lsp, String root) {
    final lib = p.join(root, 'lib');
    final out = <Problem>[];
    lsp.diagnostics.forEach((key, list) {
      final path = lsp.diagnosticPaths[key] ?? key;
      if (!p.isWithin(lib, path)) return;
      for (final d in list) {
        out.add(
          Problem(
            file: path,
            line: d.range.start.line + 1,
            column: d.range.start.char + 1,
            message: d.message,
            severity: switch (d.severity) {
              1 => 'error',
              2 => 'warning',
              _ => 'info',
            },
            source: 'analyzer',
            code: d.code?.toLowerCase(),
          ),
        );
      }
    });
    out.sort((a, b) {
      final f = a.file.compareTo(b.file);
      return f != 0 ? f : a.line.compareTo(b.line);
    });
    return out;
  }

  void _buffersChanged() {
    if (_lsp == null) return;
    _edited = true;
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(milliseconds: 250), _sync);
  }

  /// Unsaved Dart files go to the server; saved ones are read from disk
  /// again (closed), deleted ones closed.
  void _sync() {
    final lsp = _lsp;
    if (lsp == null) return;
    final s = _ref.read(editorProvider);
    final seen = <String>{};
    for (final e in s.buffers.entries) {
      final path = e.key;
      if (!path.toLowerCase().endsWith('.dart')) continue;
      final dirty = e.value != deletedFile && e.value != s.disk[path];
      if (dirty) {
        seen.add(path);
        if (_opened.add(path)) {
          lsp.open(path, e.value);
        } else {
          lsp.change(path, e.value);
        }
      }
    }
    for (final path in _opened.difference(seen).toList()) {
      lsp.close(path);
      _opened.remove(path);
    }
  }

  /// The old check: `dart analyze` after each save.
  void _fallback() {
    stop();
    unawaited(_ctrl.analyzeProject());
  }

  void stop() {
    _startTimer?.cancel();
    _publishTimer?.cancel();
    _syncTimer?.cancel();
    _initialTimeout?.cancel();
    final lsp = _lsp;
    _lsp = null;
    _root = null;
    if (lsp != null) {
      lsp.revision.removeListener(_onServer);
      lsp.analyzing.removeListener(_onBusy);
      if (lsp.isRunning) {
        for (final path in _opened) {
          lsp.close(path);
        }
      }
    }
    _opened.clear();
    _lastErrors = 0;
    _edited = false;
    try {
      _ctrl
        ..liveCheckActive = false
        ..liveCheckPending = false;
      // dart analyze sets it again when it really runs (not without an SDK).
      _ctrl.analyzing.value = false;
    } catch (_) {}
  }
}

final liveCheckProvider = Provider<LiveCheck>((ref) {
  final c = LiveCheck(ref);
  ref.listen(
    editorProvider.select((s) => s.root),
    (_, root) => c._projectChanged(root),
    fireImmediately: true,
  );
  ref.listen(editorProvider.select((s) => s.buffers), (_, _) => c._buffersChanged());
  ref.listen(settingsProvider.select((s) => s.liveCheck), (_, on) {
    final root = ref.read(editorProvider).root;
    if (on) {
      c._projectChanged(root);
    } else {
      // Off: the old check, right away; the server's memory goes back
      // unless a code editor still uses it.
      c.stop();
      final lsp = ref.read(dartLspProvider);
      if (!(lsp.current?.hasOpenDocuments ?? true)) unawaited(lsp.stop());
      if (root != null) unawaited(c._ctrl.analyzeProject());
    }
  });
  ref.onDispose(c.stop);
  return c;
});
