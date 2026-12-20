import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../core/flutter_cli/flutter_process.dart' show LogLevel, LogLine;
import '../../core/lsp/dart_lsp.dart';
import '../console/console_model.dart';
import '../editor/editor_controller.dart';
import '../flutter_sdk/project_sdk.dart';

/// Where a code editor should jump: a file, a line and a column (1-based).
typedef CodeReveal = ({String path, int line, int column});

/// Set to make the code editor showing that file move its cursor there.
final codeRevealRequest = ValueNotifier<CodeReveal?>(null);

/// Set to show a file selected (its folders open) in the Arquivos tab.
final filesRevealRequest = ValueNotifier<String?>(null);

/// Opens [path] at [line]:[column] (1-based): in Código do projeto when the
/// file is listed there, otherwise selected in the Arquivos tab.
void revealProjectFile(WidgetRef ref, String path, int line, [int column = 1]) {
  final ctrl = ref.read(editorProvider.notifier);
  final listed = ref
      .read(editorProvider)
      .codeFiles
      .values
      .expand((f) => f)
      .where((f) => p.equals(f, path))
      .firstOrNull;
  if (listed != null) {
    ctrl.openCodeFile(listed);
    codeRevealRequest.value = (path: listed, line: line, column: column);
    return;
  }
  ctrl.setView(EditorView.files);
  filesRevealRequest.value = path;
  codeRevealRequest.value = (path: path, line: line, column: column);
}

/// The Dart analysis server of the open project, started on first use and
/// stopped when the project closes.
class DartLspController {
  DartLspController(this._ref);
  final Ref _ref;

  DartLsp? _lsp;
  String? _root;
  Future<DartLsp?>? _starting;

  /// Bumped when the server starts, stops or its diagnostics change.
  final revision = ValueNotifier<int>(0);

  DartLsp? get current => _lsp != null && _lsp!.root == _root ? _lsp : null;

  /// The server for the open project (starting it when needed); null when
  /// no project is open or the Dart SDK is missing.
  Future<DartLsp?> get server async {
    final root = _ref.read(editorProvider).root;
    if (root == null) return null;
    if (_lsp != null && _root == root && _lsp!.isRunning) return _lsp;
    if (_starting != null && _root == root) return _starting;
    await stop();
    _root = root;
    final f = _start(root);
    _starting = f;
    final lsp = await f;
    _starting = null;
    return lsp;
  }

  Future<DartLsp?> _start(String root) async {
    final sdk = await _ref.read(projectSdkProvider.future);
    if (sdk == null) return null;
    final lsp = await DartLsp.start(sdk.dartSdk, root);
    if (lsp == null) return null;
    if (_root != root) {
      await lsp.dispose();
      return null;
    }
    lsp.onApplyEdit = applyEdit;
    lsp.revision.addListener(_bump);
    _lsp = lsp;
    _bump();
    return lsp;
  }

  void _bump() => revision.value++;

  Future<void> stop() async {
    final l = _lsp;
    _lsp = null;
    _root = null;
    if (l != null) {
      l.revision.removeListener(_bump);
      await l.dispose();
      _bump();
    }
  }

  /// Writes a WorkspaceEdit: files the editor tracks go through its buffers
  /// (undo, the open code editor updates), others to disk after a backup.
  Future<bool> applyEdit(LspWorkspaceEdit edit) async {
    final ctrl = _ref.read(editorProvider.notifier);
    final s = _ref.read(editorProvider);
    for (final e in edit.entries) {
      final key = s.buffers.keys.where((k) => p.equals(k, e.key)).firstOrNull;
      final old = key != null ? s.buffers[key]! : _read(e.key);
      if (old == null) continue;
      final text = applyTextEdits(old, e.value);
      if (key != null) {
        ctrl.setFileText(key, text);
      } else {
        await ctrl.writeProjectFile(e.key, text);
      }
      openTexts[p.normalize(e.key).toLowerCase()]?.call(text);
    }
    return true;
  }

  /// Editors showing a file that is not in the editor's buffers (keyed by the
  /// lower-case path), told when an edit changes it.
  final openTexts = <String, void Function(String text)>{};

  static String? _read(String path) {
    final f = File(path);
    return f.existsSync() ? f.readAsStringSync() : null;
  }

  /// `dart fix --apply` on the whole project, then reopens it.
  Future<void> dartFixProject() async {
    final root = _ref.read(editorProvider).root;
    if (root == null) return;
    final sdk = await _ref.read(projectSdkProvider.future);
    if (sdk == null) return;
    final console = _ref.read(consoleProvider);
    final ctrl = _ref.read(editorProvider.notifier);
    await ctrl.save();
    final exe = p.join(sdk.dartSdk, 'bin', Platform.isWindows ? 'dart.exe' : 'dart');
    console.add(LogLine('> dart fix --apply', LogLevel.command));
    try {
      final r = await Process.run(exe, ['fix', '--apply'], workingDirectory: root);
      for (final l in '${r.stdout}\n${r.stderr}'.split('\n')) {
        if (l.trim().isNotEmpty) console.info(l.trimRight());
      }
      if (r.exitCode == 0) {
        console.success(tr('dart fix terminou.'));
      } else {
        console.error(trf('dart fix terminou com erro (código {0}).', [r.exitCode]));
      }
    } catch (e) {
      console.error('$e');
    }
    final view = _ref.read(editorProvider).view;
    await ctrl.openProject(root);
    ctrl.setView(view);
  }
}

final dartLspProvider = Provider<DartLspController>((ref) {
  final c = DartLspController(ref);
  // A different project (or none): the old server stops.
  ref.listen(editorProvider.select((s) => s.root), (prev, next) {
    if (prev != next) c.stop();
  });
  ref.onDispose(() {
    c.stop();
    c.revision.dispose();
  });
  return c;
});
