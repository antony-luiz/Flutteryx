/// One undoable step: the text of each affected file before and after.
class HistoryEntry {
  HistoryEntry({
    required this.label,
    required this.before,
    required this.after,
    this.selectionBefore,
    this.selectionAfter,
    this.coalesceKey,
  });

  final String label;
  final Map<String, String> before;
  Map<String, String> after;
  final String? selectionBefore;
  String? selectionAfter;

  /// Consecutive entries with the same key (e.g. typing into one property)
  /// merge into a single step.
  final String? coalesceKey;
  DateTime at = DateTime.now();

  int get size =>
      before.values.fold(0, (a, s) => a + s.length) + after.values.fold(0, (a, s) => a + s.length);
}

/// Snapshot-based undo/redo. No fixed step limit; bounded by memory.
class UndoStack {
  UndoStack({this.maxChars = 64 * 1024 * 1024});

  /// Upper bound of stored characters (~2 bytes each).
  final int maxChars;
  final _undo = <HistoryEntry>[];
  final _redo = <HistoryEntry>[];
  int _chars = 0;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  String? get undoLabel => _undo.isEmpty ? null : _undo.last.label;
  String? get redoLabel => _redo.isEmpty ? null : _redo.last.label;
  int get length => _undo.length;

  void push(HistoryEntry e) {
    _redo.clear();
    final last = _undo.isEmpty ? null : _undo.last;
    if (e.coalesceKey != null &&
        last != null &&
        last.coalesceKey == e.coalesceKey &&
        e.at.difference(last.at).inMilliseconds < 1500 &&
        last.after.keys.toSet().containsAll(e.after.keys)) {
      _chars -= last.size;
      last.after = {...last.after, ...e.after};
      last.selectionAfter = e.selectionAfter;
      last.at = e.at;
      _chars += last.size;
      return;
    }
    _undo.add(e);
    _chars += e.size;
    while (_chars > maxChars && _undo.length > 1) {
      _chars -= _undo.removeAt(0).size;
    }
  }

  /// Swaps [from] by [to] in the newest entry's "after" snapshot of [file]
  /// (background formatting must not create a separate undo step).
  void replaceLastAfter(String file, String from, String to) {
    if (_undo.isEmpty || _undo.last.after[file] != from) return;
    _chars -= _undo.last.size;
    _undo.last.after = {..._undo.last.after, file: to};
    _chars += _undo.last.size;
  }

  HistoryEntry? undo() {
    if (_undo.isEmpty) return null;
    final e = _undo.removeLast();
    _chars -= e.size;
    _redo.add(e);
    return e;
  }

  HistoryEntry? redo() {
    if (_redo.isEmpty) return null;
    final e = _redo.removeLast();
    _undo.add(e);
    _chars += e.size;
    return e;
  }

  /// Follows files renamed on disk: the entries name [rename]'s new paths.
  void renamePaths(String Function(String path) rename) {
    HistoryEntry move(HistoryEntry e) => HistoryEntry(
      label: e.label,
      before: {for (final x in e.before.entries) rename(x.key): x.value},
      after: {for (final x in e.after.entries) rename(x.key): x.value},
      selectionBefore: e.selectionBefore,
      selectionAfter: e.selectionAfter,
      coalesceKey: e.coalesceKey,
    )..at = e.at;
    for (final list in [_undo, _redo]) {
      for (var i = 0; i < list.length; i++) {
        list[i] = move(list[i]);
      }
    }
  }

  void clear() {
    _undo.clear();
    _redo.clear();
    _chars = 0;
  }
}
