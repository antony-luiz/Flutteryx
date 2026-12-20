import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/flutter_cli/flutter_process.dart';

/// A problem shown in the "Problemas" tab.
class Problem {
  const Problem({
    required this.file,
    required this.line,
    required this.column,
    required this.message,
    this.severity = 'error',
    this.source = 'sintaxe',
    this.offset,
    this.code,
  });

  final String file;
  final int line;
  final int column;
  final String message;

  /// `error` | `warning` | `info`.
  final String severity;

  /// `sintaxe` | `analyzer`.
  final String source;
  final int? offset;

  /// Analyzer diagnostic code (`unused_import`…); null for syntax problems.
  final String? code;
}

/// Console output and problems; a ChangeNotifier so frequent appends don't
/// copy lists through the provider system.
class ConsoleModel extends ChangeNotifier {
  static const maxLines = 5000;
  final lines = <LogLine>[];
  List<Problem> analyzerProblems = const [];

  /// Set when the last save produced compile errors (offers "Desfazer").
  bool editCausedErrors = false;

  /// Also list the warnings of generated code (hidden by default).
  bool showGeneratedWarnings = false;

  void setShowGeneratedWarnings(bool v) {
    showGeneratedWarnings = v;
    notifyListeners();
  }

  void add(LogLine l) {
    lines.add(l);
    if (lines.length > maxLines) lines.removeRange(0, lines.length - maxLines);
    _schedule();
  }

  void info(String text) => add(LogLine(text, LogLevel.info));
  void error(String text) => add(LogLine(text, LogLevel.error));
  void success(String text) => add(LogLine(text, LogLevel.success));
  void warn(String text) => add(LogLine(text, LogLevel.warning));

  void clear() {
    lines.clear();
    notifyListeners();
  }

  void setAnalyzerProblems(List<Problem> p, {bool causedByEdit = false}) {
    analyzerProblems = p;
    editCausedErrors = causedByEdit && p.any((x) => x.severity == 'error');
    notifyListeners();
  }

  bool _pending = false;
  bool _disposed = false;

  /// Batches bursts of log lines into one notification per frame-ish.
  void _schedule() {
    if (_pending || _disposed) return;
    _pending = true;
    Future<void>.delayed(const Duration(milliseconds: 50), () {
      _pending = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

final consoleProvider = Provider<ConsoleModel>((ref) {
  final m = ConsoleModel();
  ref.onDispose(m.dispose);
  return m;
});
