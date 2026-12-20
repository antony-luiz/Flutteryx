import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/debug/breakpoint_lines.dart';
import '../../core/debug/vm_debugger.dart';
import '../code/lsp_controller.dart';
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';
import '../../app/links.dart';

/// Breakpoints, the paused app and stepping (the Depurar tab), through the VM Service of the app `flutter run` started.
class DebugController extends ChangeNotifier {
  DebugController(this._ref);
  final Ref _ref;

  VmDebugger? _vm;
  StreamSubscription<DebugPause?>? _sub;
  String? _connectedTo;

  /// Lines with a breakpoint (1-based), by lower-case path.
  final _breakpoints = <String, Set<int>>{};

  /// The path as written (lower-case key → path).
  final _paths = <String, String>{};

  /// Where the app is paused, or null.
  DebugPause? pause;

  /// The frame shown (variables, line highlighted).
  int frame = 0;

  bool get connected => _vm != null || _shownConnected;
  bool _shownConnected = false;

  /// Shows [p] as if the app had stopped there (screenshots and tests).
  @visibleForTesting
  void debugShowPause(DebugPause? p) {
    _shownConnected = p != null;
    pause = p;
    frame = 0;
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  static String _k(String path) => p.normalize(path).toLowerCase();

  Set<int> breakpointsOf(String path) => _breakpoints[_k(path)] ?? const {};

  /// Every breakpoint: path → lines.
  Map<String, Set<int>> get breakpoints => {
    for (final e in _breakpoints.entries) _paths[e.key] ?? e.key: e.value,
  };

  void toggleBreakpoint(String path, int line) {
    _paths[_k(path)] = path;
    final set = _breakpoints.putIfAbsent(_k(path), () => <int>{});
    if (!set.remove(line)) set.add(line);
    if (set.isEmpty) _breakpoints.remove(_k(path));
    notifyListeners();
    _save();
    unawaited(_vm?.setBreakpoints(path, breakpointsOf(path)));
  }

  /// Whether [path] has a breakpoint inside the lines of an action.
  bool hasBreakpointIn(String path, ActionLines lines) =>
      breakpointsOf(path).any((l) => l >= lines.first && l <= lines.last);

  /// "Parar aqui ao depurar" of an action: removes its breakpoints, or puts
  /// one on its first statement.
  void toggleActionBreakpoint(String path, ActionLines lines) {
    _paths[_k(path)] = path;
    final set = _breakpoints.putIfAbsent(_k(path), () => <int>{});
    if (hasBreakpointIn(path, lines)) {
      set.removeWhere((l) => l >= lines.first && l <= lines.last);
    } else {
      set.add(lines.stop);
    }
    if (set.isEmpty) _breakpoints.remove(_k(path));
    notifyListeners();
    _save();
    unawaited(_vm?.setBreakpoints(path, breakpointsOf(path)));
  }

  void clearBreakpoints() {
    final paths = [for (final k in _breakpoints.keys) _paths[k] ?? k];
    _breakpoints.clear();
    notifyListeners();
    _save();
    for (final path in paths) {
      unawaited(_vm?.setBreakpoints(path, const {}));
    }
  }

  /// The project whose breakpoints are kept (`.flutteryx/breakpoints.json`).
  String? _root;

  /// Shows the breakpoints saved in the project at [root] (none for null).
  void loadProject(String? root) {
    _root = root;
    _breakpoints.clear();
    _paths.clear();
    if (root != null) {
      for (final e in readBreakpoints(root).entries) {
        _paths[_k(e.key)] = e.key;
        _breakpoints[_k(e.key)] = {...e.value};
      }
    }
    notifyListeners();
  }

  void _save() {
    final root = _root;
    if (root != null) writeBreakpoints(root, breakpoints);
  }

  /// The frame being shown, when paused.
  DebugFrame? get currentFrame {
    final f = pause?.frames;
    if (f == null || f.isEmpty) return null;
    return f[frame.clamp(0, f.length - 1)];
  }

  Future<void> attach(String? vmUri) async {
    if (vmUri == _connectedTo) return;
    await detach();
    if (vmUri == null) return;
    final s = _ref.read(editorProvider);
    final root = s.root;
    if (root == null) return;
    _connectedTo = vmUri;
    final vm = await VmDebugger.connect(vmUri, root, s.projectName);
    if (vm == null || _connectedTo != vmUri) {
      await vm?.close();
      return;
    }
    _vm = vm;
    for (final e in breakpoints.entries) {
      await vm.setBreakpoints(e.key, e.value);
    }
    _sub = vm.pauses.listen(_onPause);
    notifyListeners();
  }

  Future<void> detach() async {
    _connectedTo = null;
    await _sub?.cancel();
    _sub = null;
    final vm = _vm;
    _vm = null;
    pause = null;
    await vm?.close();
    notifyListeners();
  }

  void _onPause(DebugPause? p) {
    pause = p;
    frame = 0;
    // The first frame with a file of the project is where the user looks.
    final root = _ref.read(editorProvider).root;
    final frames = p?.frames ?? const <DebugFrame>[];
    final own = frames.indexWhere(
      (f) => f.path != null && root != null && f.path!.toLowerCase().startsWith(root.toLowerCase()),
    );
    if (own > 0) frame = own;
    notifyListeners();
    // The Depurar tab shows where it stopped (code, call stack, variables).
    if (p != null) _ref.read(editorProvider.notifier).setView(EditorView.preview);
  }

  void selectFrame(int i) {
    frame = i;
    notifyListeners();
  }

  /// Opens the shown frame's file at its line in the code editor.
  void revealFrame() {
    final f = currentFrame;
    if (f == null || f.path == null) return;
    _ref.read(editorProvider.notifier).openCodeFile(f.path!);
    codeRevealRequest.value = (path: f.path!, line: f.line, column: f.column);
  }

  Future<List<DebugVar>> children(String objectId) async =>
      await _vm?.children(objectId) ?? const [];

  Future<void> resume() async => _vm?.resume();
  Future<void> stepOver() async => _vm?.stepOver();
  Future<void> stepInto() async => _vm?.stepInto();
  Future<void> stepOut() async => _vm?.stepOut();
  Future<void> pauseApp() async => _vm?.pause();

  /// DevTools of the running app at [page] (`inspector`, `performance`,
  /// `memory`...), in the browser.
  Future<void> openDevTools([String page = '']) async {
    final url = _ref.read(runProvider).devToolsUrl;
    if (url == null) return;
    await openUrl(devToolsPageUrl(url, page));
  }
}

/// [url] (`http://127.0.0.1:9100?uri=…`) opened at [page].
String devToolsPageUrl(String url, String page) {
  if (page.isEmpty) return url;
  final u = Uri.parse(url);
  final path = u.path.endsWith('/') ? u.path : '${u.path}/';
  return u.replace(path: '$path$page').toString();
}

final debugProvider = Provider<DebugController>((ref) {
  final c = DebugController(ref);
  ref.onDispose(() {
    c.detach();
    c.dispose();
  });
  ref.listen(runProvider.select((s) => s.vmServiceUri), (_, uri) => c.attach(uri));
  // Each project keeps its own breakpoints.
  c.loadProject(ref.read(editorProvider).root);
  ref.listen(editorProvider.select((s) => s.root), (prev, next) {
    if (prev != next) {
      c.detach();
      c.loadProject(next);
    }
  });
  return c;
});

/// `.flutteryx/breakpoints.json` of the project at [root].
File breakpointsFile(String root) => File(p.join(root, '.flutteryx', 'breakpoints.json'));

/// The breakpoints saved in the project: absolute path → lines (1-based).
/// The file keeps paths relative to the project (`lib/main.dart`).
Map<String, Set<int>> readBreakpoints(String root) {
  try {
    final m = jsonDecode(breakpointsFile(root).readAsStringSync());
    if (m is! Map) return {};
    return {
      for (final e in m.entries)
        if (e.value is List)
          p.normalize(p.join(root, '${e.key}')): {
            for (final l in e.value as List)
              if (l is int && l > 0) l,
          },
    }..removeWhere((_, v) => v.isEmpty);
  } catch (_) {
    return {};
  }
}

/// Saves [breakpoints] (absolute path → lines) in the project; no file when
/// there are none.
void writeBreakpoints(String root, Map<String, Set<int>> breakpoints) {
  final f = breakpointsFile(root);
  try {
    final data = <String, List<int>>{
      for (final e in breakpoints.entries)
        if (e.value.isNotEmpty)
          p.relative(e.key, from: root).replaceAll(r'\', '/'): e.value.toList()..sort(),
    };
    if (data.isEmpty) {
      if (f.existsSync()) f.deleteSync();
      return;
    }
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
  } catch (_) {}
}
