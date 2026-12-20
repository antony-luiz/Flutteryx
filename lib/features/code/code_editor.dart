import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/cpp.dart';
import 'package:re_highlight/languages/dart.dart';
import 'package:re_highlight/languages/gradle.dart';
import 'package:re_highlight/languages/ini.dart';
import 'package:re_highlight/languages/java.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/kotlin.dart';
import 'package:re_highlight/languages/markdown.dart';
import 'package:re_highlight/languages/plaintext.dart';
import 'package:re_highlight/languages/swift.dart';
import 'package:re_highlight/languages/xml.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/re_highlight.dart' show Mode;

import '../../app/analyzer_pt.dart';
import '../../app/code_theme.dart';
import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../core/code/multi_cursor.dart';
import '../../core/code/text_checks.dart';
import '../../core/code/text_completion.dart';
import '../../core/lsp/dart_lsp.dart';
import '../debug/debug_controller.dart';
import '../editor/editor_controller.dart';
import 'lsp_controller.dart';

/// An error or warning of the text shown by [LoomCodeEditor] (1-based line).
typedef CodeProblem = ({int line, String message, bool error});

/// "2 erro(s) — linha 9: …" for a header, or nothing when all is fine.
class CodeProblemsSummary extends StatelessWidget {
  const CodeProblemsSummary({super.key, required this.problems});
  final List<CodeProblem> problems;

  @override
  Widget build(BuildContext context) {
    if (problems.isEmpty) return const SizedBox.shrink();
    final errors = problems.where((x) => x.error).toList();
    final first = errors.isNotEmpty ? errors.first : problems.first;
    final text = errors.isNotEmpty
        ? trf('{0} erro(s) — linha {1}: {2}', [errors.length, first.line, first.message])
        : trf('{0} aviso(s) — linha {1}: {2}', [problems.length, first.line, first.message]);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: [for (final x in problems.take(12)) '${x.line}: ${x.message}'].join('\n'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: errors.isNotEmpty ? Loom.error : Loom.warning),
          ),
        ),
      ),
    );
  }
}

/// Language of a file for the highlighting and the comment shortcut:
/// (highlight name, mode, line comment).
(String, Mode, String) codeLanguageOf(String? path) {
  final ext = path == null ? '.dart' : p.extension(path).toLowerCase();
  final name = path == null ? '' : p.basename(path).toLowerCase();
  return switch (ext) {
    '.dart' => ('dart', langDart, '//'),
    '.yaml' || '.yml' => ('yaml', langYaml, '#'),
    '.json' || '.arb' => ('json', langJson, '//'),
    '.xml' || '.plist' || '.html' => ('xml', langXml, ''),
    '.kt' || '.kts' => ('kotlin', langKotlin, '//'),
    '.gradle' => ('gradle', langGradle, '//'),
    '.java' => ('java', langJava, '//'),
    '.swift' => ('swift', langSwift, '//'),
    '.js' => ('javascript', langJavascript, '//'),
    '.cpp' || '.cc' || '.h' || '.c' => ('cpp', langCpp, '//'),
    '.md' => ('markdown', langMarkdown, ''),
    '.properties' || '.ini' || '.toml' => ('ini', langIni, '#'),
    _ when name == 'cmakelists.txt' => ('plaintext', langPlaintext, '#'),
    _ => ('plaintext', langPlaintext, ''),
  };
}

/// Lets an editor that shows part of a file (a widget's code) use the
/// analysis server on the whole file: the snippet sits between [prefix] and
/// [suffix], and its lines after the first are indented by [indent].
class LspDocMap {
  const LspDocMap({
    required this.path,
    required this.prefix,
    required this.suffix,
    this.indent = '',
  });
  final String path;
  final String prefix;
  final String suffix;
  final String indent;

  int get _startLine => '\n'.allMatches(prefix).length;
  int get _startCol => prefix.length - prefix.lastIndexOf('\n') - 1;

  String full(String snippet) => '$prefix${snippet.replaceAll('\n', '\n$indent')}$suffix';

  LspPos toDoc(LspPos x) => x.line == 0
      ? LspPos(_startLine, _startCol + x.char)
      : LspPos(_startLine + x.line, indent.length + x.char);

  /// The snippet position of a file position, or null when it is outside.
  LspPos? fromDoc(LspPos x, String snippet) {
    final line = x.line - _startLine;
    final lines = '\n'.allMatches(snippet).length;
    if (line < 0 || line > lines) return null;
    final char = line == 0 ? x.char - _startCol : x.char - indent.length;
    if (char < 0) return null;
    return LspPos(line, char);
  }
}

/// The code editor used everywhere code is edited (Código tab
/// and Arquivos): highlighting, line numbers, folding, find/replace, several
/// cursors, line moves and comments; for Dart files, the analysis server's
/// completion, errors underlined while typing, hover, go to definition (F12),
/// references (Shift+F12) and quick fixes (Ctrl+.); and breakpoints in the
/// gutter.
class LoomCodeEditor extends ConsumerStatefulWidget {
  const LoomCodeEditor({
    super.key,
    required this.text,
    this.path,
    this.onChanged,
    this.onSave,
    this.readOnly = false,
    this.autofocus = false,
    this.selection,
    this.docMap,
    this.lsp = true,
    this.onProblems,
  });

  /// Errors and warnings of the text (analysis server or the file's own
  /// checks), for a summary in the header.
  final ValueChanged<List<CodeProblem>>? onProblems;

  /// The text; a different value from outside (undo, a quick fix, reload)
  /// replaces what the editor shows.
  final String text;

  /// The file shown (language, analysis, breakpoints, reveal requests).
  final String? path;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSave;
  final bool readOnly;
  final bool autofocus;

  /// Initial selection (start, end offsets).
  final (int, int)? selection;

  /// For a part of a file (see [LspDocMap]).
  final LspDocMap? docMap;

  /// Use the Dart analysis server (Dart files only).
  final bool lsp;

  @override
  ConsumerState<LoomCodeEditor> createState() => LoomCodeEditorState();
}

class LoomCodeEditorState extends ConsumerState<LoomCodeEditor> {
  late final CodeLineEditingController _c;
  late final CodeFindController _find;
  final _scroll = CodeScrollController();
  final _focus = FocusNode();
  late final DartLspController _lspCtrl = ref.read(dartLspProvider);
  late final DebugController _debug = ref.read(debugProvider);

  String _prevText = '';
  (int, int) _prevSel = (0, 0);
  String _emitted = '';
  bool _applying = false;

  /// Extra cursors / selections (start, end offsets).
  List<(int, int)> _extras = [];

  DartLsp? _lsp;
  bool _opened = false;
  Timer? _changeTimer;

  /// Diagnostics by line of this editor: (start, end, severity).
  Map<int, List<(int, int, int, String)>> _diags = {};

  /// Checks of files that are not Dart (YAML, JSON, XML…), while typing.
  Timer? _checkTimer;

  /// Line paused at by the debugger (0-based), or -1.
  int _pausedLine = -1;

  /// Line flashed after a reveal (0-based), or -1.
  int _flashLine = -1;

  /// The file used Windows line ends (CRLF): kept when the text goes out.
  late final bool _crlf = widget.text.contains('\r\n');

  /// Text of the editor (with the file's line ends).
  String get text => _out(_c.text);

  static String _in(String t) => t.replaceAll('\r\n', '\n');
  String _out(String t) => _crlf ? t.replaceAll('\n', '\r\n') : t;

  /// Replaces the whole text as if typed (one undo step; [LoomCodeEditor.onChanged]
  /// is called).
  void setText(String t) {
    _c.runRevocableOp(() {
      _c.value = CodeLineEditingValue(codeLines: CodeLines.fromText(_in(t)));
    });
  }

  String? get _docPath => widget.docMap?.path ?? widget.path;
  bool get _dart => (_docPath ?? '').toLowerCase().endsWith('.dart');
  bool get _lspOn => widget.lsp && _dart && _docPath != null;

  @override
  void initState() {
    super.initState();
    _c = CodeLineEditingController(
      codeLines: CodeLines.fromText(_in(widget.text)),
      spanBuilder: _buildSpan,
    );
    _find = CodeFindController(_c);
    final sel = widget.selection;
    if (sel != null) _c.selection = _selOf(sel.$1, sel.$2);
    _prevText = _emitted = _c.text;
    _prevSel = _selOffsets();
    _c.addListener(_onChanged);
    _lspCtrl.revision.addListener(_onDiagnostics);
    _debug.addListener(_onDebug);
    codeRevealRequest.addListener(_onReveal);
    if (_lspOn) {
      unawaited(_openLsp());
    } else {
      _scheduleLocalCheck(Duration.zero);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _onReveal();
      _onDebug();
      if (widget.autofocus) _focus.requestFocus();
      if (sel != null) _c.makeCursorCenterIfInvisible();
    });
  }

  @override
  void didUpdateWidget(covariant LoomCodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text && _in(widget.text) != _c.text) {
      _replaceText(_in(widget.text));
    }
  }

  @override
  void dispose() {
    _changeTimer?.cancel();
    _checkTimer?.cancel();
    _hideHover();
    _c.removeListener(_onChanged);
    _lspCtrl.revision.removeListener(_onDiagnostics);
    _debug.removeListener(_onDebug);
    codeRevealRequest.removeListener(_onReveal);
    final path = _docPath;
    if (_opened && path != null) {
      _lsp?.close(path);
      _lspCtrl.openTexts.remove(p.normalize(path).toLowerCase());
    }
    _find.dispose();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ text

  /// The document the server sees (the whole file for a snippet).
  String _docText([String? t]) => widget.docMap?.full(t ?? _c.text) ?? (t ?? _c.text);

  Future<void> _openLsp() async {
    final lsp = await _lspCtrl.server;
    if (!mounted || lsp == null) return;
    _lsp = lsp;
    lsp.open(_docPath!, _docText());
    _opened = true;
    if (widget.docMap == null && widget.path != null) {
      _lspCtrl.openTexts[p.normalize(widget.path!).toLowerCase()] = (t) {
        if (mounted && _in(t) != _c.text) _replaceText(_in(t));
      };
    }
    _onDiagnostics();
  }

  void _replaceText(String t) {
    final (s, _) = _selOffsets();
    _applying = true;
    _c.runRevocableOp(() {
      _c.value = CodeLineEditingValue(
        codeLines: CodeLines.fromText(t),
        selection: _selOf(s.clamp(0, t.length), s.clamp(0, t.length)),
      );
    });
    _applying = false;
    _extras = [];
    _prevText = _emitted = _c.text;
    _prevSel = _selOffsets();
    _scheduleLspChange();
    // The owner learns of a change made from outside (a quick fix).
    if (_out(t) != widget.text) widget.onChanged?.call(_out(t));
  }

  void _onChanged() {
    final t = _c.text;
    if (t != _prevText) {
      if (_extras.isNotEmpty && !_applying) {
        final delta = diffText(_prevText, t);
        final r = delta == null ? null : replicateEdit(_prevText, _prevSel, delta, _extras);
        if (r != null) {
          _applying = true;
          _c.value = CodeLineEditingValue(
            codeLines: CodeLines.fromText(r.text),
            selection: _selOf(r.primary, r.primary),
          );
          _applying = false;
          _extras = r.extras;
        } else {
          _extras = [];
        }
        _c.forceRepaint();
      }
      final now = _c.text;
      if (now != _emitted) {
        _emitted = now;
        widget.onChanged?.call(_out(now));
      }
      _scheduleLspChange();
    }
    _prevText = _c.text;
    _prevSel = _selOffsets();
    _refresh();
  }

  /// setState, or after the frame when the editor notifies while building.
  void _refresh() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle || phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  void _scheduleLspChange() {
    if (!_lspOn) {
      _scheduleLocalCheck(const Duration(milliseconds: 300));
      return;
    }
    if (!_opened) return;
    _changeTimer?.cancel();
    _changeTimer = Timer(const Duration(milliseconds: 150), () {
      if (mounted && _opened) _lsp?.change(_docPath!, _docText());
    });
  }

  // ------------------------------------------------- offsets / lines

  List<int> _lineStarts(String t) {
    final out = [0];
    for (var i = 0; i < t.length; i++) {
      if (t.codeUnitAt(i) == 10) out.add(i + 1);
    }
    return out;
  }

  /// Real line of a visible line index (folded blocks hide lines).
  int _realLine(int index) {
    try {
      return _c.index2lineIndex(index);
    } catch (_) {
      return index;
    }
  }

  /// Visible index of a real line, unfolding the block that hides it.
  int _visibleIndex(int line) {
    try {
      var idx = _c.lineIndex2Index(line);
      if (idx.chunkIndex >= 0) {
        _c.expandChunk(idx.index);
        idx = _c.lineIndex2Index(line);
      }
      return idx.index;
    } catch (_) {
      return line;
    }
  }

  CodeLinePosition _posOf(int offset) {
    final t = _c.text;
    final starts = _lineStarts(t);
    offset = offset.clamp(0, t.length);
    var line = starts.length - 1;
    while (line > 0 && starts[line] > offset) {
      line--;
    }
    return CodeLinePosition(index: _visibleIndex(line), offset: offset - starts[line]);
  }

  CodeLineSelection _selOf(int start, int end) {
    final a = _posOf(start);
    final b = _posOf(end);
    return CodeLineSelection(
      baseIndex: a.index,
      baseOffset: a.offset,
      extentIndex: b.index,
      extentOffset: b.offset,
    );
  }

  int _offsetOf(int realLine, int col) {
    final starts = _lineStarts(_c.text);
    if (realLine >= starts.length) return _c.text.length;
    return (starts[realLine] + col).clamp(0, _c.text.length);
  }

  /// Primary selection as offsets (start, end).
  (int, int) _selOffsets() {
    final s = _c.selection;
    final a = _offsetOf(_realLine(s.start.index), s.start.offset);
    final b = _offsetOf(_realLine(s.end.index), s.end.offset);
    return (a, b);
  }

  /// The cursor as a position in the document the server sees.
  LspPos _cursorDocPos() {
    final s = _c.selection;
    final pos = LspPos(_realLine(s.extentIndex), s.extentOffset);
    return widget.docMap?.toDoc(pos) ?? pos;
  }

  // ------------------------------------------------------ decorations

  void _scheduleLocalCheck(Duration wait) {
    final path = widget.path;
    if (path == null || widget.readOnly) return;
    _checkTimer?.cancel();
    _checkTimer = Timer(wait, () {
      if (!mounted) return;
      final issues = checkFileText(path, _c.text, root: ref.read(editorProvider).root);
      final map = <int, List<(int, int, int, String)>>{};
      for (final i in issues) {
        for (var l = i.line; l <= i.endLine; l++) {
          final s = l == i.line ? i.column : 0;
          final e = l == i.endLine ? i.endColumn : 1 << 20;
          (map[l] ??= []).add((s, e <= s ? s + 1 : e, i.error ? 1 : 2, i.message));
        }
      }
      _diags = map;
      _emitProblems([
        for (final i in issues) (line: i.line + 1, message: i.message, error: i.error),
      ]);
      _c.forceRepaint();
      _refresh();
    });
  }

  void _onDiagnostics() {
    final lsp = _lsp ?? _lspCtrl.current;
    final path = _docPath;
    if (lsp == null || path == null || !_lspOn) return;
    final map = <int, List<(int, int, int, String)>>{};
    final t = _c.text;
    for (final d in lsp.diagnosticsOf(path)) {
      if (d.severity > 3) continue;
      var a = d.range.start;
      var b = d.range.end;
      final m = widget.docMap;
      if (m != null) {
        final ma = m.fromDoc(a, t);
        final mb = m.fromDoc(b, t);
        if (ma == null || mb == null) continue;
        a = ma;
        b = mb;
      }
      for (var l = a.line; l <= b.line; l++) {
        final s = l == a.line ? a.char : 0;
        final e = l == b.line ? b.char : 1 << 20;
        (map[l] ??= []).add((s, e == s ? s + 1 : e, d.severity, trAnalyzer(d.message)));
      }
    }
    _diags = map;
    _emitProblems([
      for (final d in lsp.diagnosticsOf(path))
        if (d.severity <= 2)
          (line: d.range.start.line + 1, message: trAnalyzer(d.message), error: d.isError),
    ]);
    if (mounted) {
      _c.forceRepaint();
      _refresh();
    }
  }

  List<CodeProblem> _problems = const [];

  void _emitProblems(List<CodeProblem> list) {
    // Errors first, then by line.
    list.sort((a, b) => a.error != b.error ? (a.error ? -1 : 1) : a.line.compareTo(b.line));
    if (_sameProblems(list, _problems)) return;
    _problems = list;
    final cb = widget.onProblems;
    if (cb == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) cb(list);
    });
  }

  static bool _sameProblems(List<CodeProblem> a, List<CodeProblem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onDebug() {
    final f = _debug.currentFrame;
    final path = widget.path;
    var line = -1;
    if (f != null && f.path != null && path != null && p.equals(f.path!, path)) {
      line = f.line - 1;
    }
    if (line != _pausedLine) {
      _pausedLine = line;
      if (mounted) _c.forceRepaint();
    }
    _refresh();
  }

  void _onReveal() {
    final r = codeRevealRequest.value;
    final path = widget.path;
    if (r == null || path == null || !p.equals(r.path, path) || !mounted) return;
    codeRevealRequest.value = null;
    revealLine(r.line, r.column);
  }

  /// Ctrl+F / Ctrl+H from a button.
  void openFind() => _find.findMode();
  void openReplace() => _find.replaceMode();

  /// Moves the cursor to [line]:[column] (1-based) and shows it.
  void revealLine(int line, [int column = 1]) {
    final o = _offsetOf(line - 1, column - 1);
    _c.selection = _selOf(o, o);
    _flashLine = line - 1;
    _c.makeCursorCenterIfInvisible();
    _c.forceRepaint();
    _focus.requestFocus();
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      _flashLine = -1;
      _c.forceRepaint();
    });
  }

  static final _wordRe = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

  TextSpan _buildSpan({
    required BuildContext context,
    required int index,
    required CodeLine codeLine,
    required TextSpan textSpan,
    required TextStyle style,
  }) {
    final line = _realLine(index);
    final lineText = codeLine.text;
    final diags = _diags[line] ?? const [];
    final c = LoomColors.of(context);
    // Extra cursors and selections on this line (columns).
    final extraSel = <(int, int)>[];
    if (_extras.isNotEmpty) {
      final starts = _lineStarts(_c.text);
      if (line < starts.length) {
        final ls = starts[line];
        final le = ls + lineText.length;
        for (final (s, e) in _extras) {
          if (e < ls || s > le) continue;
          final a = (s - ls).clamp(0, lineText.length);
          var b = (e - ls).clamp(0, lineText.length);
          // A cursor marks the character after it (or the last one).
          if (a == b) {
            if (lineText.isEmpty) continue;
            b = a < lineText.length ? a + 1 : a;
            extraSel.add((b == a ? a - 1 : a, b));
          } else {
            extraSel.add((a, b));
          }
        }
      }
    }
    final whole = line == _pausedLine || line == _flashLine;
    if (diags.isEmpty && extraSel.isEmpty && !whole && !_lspOn) return textSpan;

    // Leaves of the highlighted span with their merged styles.
    final leaves = <(String, TextStyle?)>[];
    void walk(InlineSpan s, TextStyle? parent) {
      if (s is! TextSpan) return;
      final st = parent == null ? s.style : parent.merge(s.style);
      if (s.text != null && s.text!.isNotEmpty) leaves.add((s.text!, st));
      for (final ch in s.children ?? const <InlineSpan>[]) {
        walk(ch, st);
      }
    }

    walk(textSpan, null);
    final cuts = <int>{0, lineText.length};
    for (final (s, e, _, _) in diags) {
      cuts
        ..add(s.clamp(0, lineText.length))
        ..add(e.clamp(0, lineText.length));
    }
    for (final (s, e) in extraSel) {
      cuts
        ..add(s)
        ..add(e);
    }
    final words = _lspOn ? _wordRe.allMatches(lineText).toList() : const <RegExpMatch>[];
    for (final w in words) {
      cuts
        ..add(w.start)
        ..add(w.end);
    }
    var at = 0;
    for (final (t, _) in leaves) {
      at += t.length;
      cuts.add(at);
    }
    final sortedCuts = cuts.toList()..sort();
    final paused = line == _pausedLine;
    final lineBg = paused
        ? Loom.warning.withValues(alpha: 0.22)
        : line == _flashLine
        ? c.accent.withValues(alpha: 0.16)
        : null;

    TextStyle? styleAt(int o) {
      var pos = 0;
      for (final (t, st) in leaves) {
        if (o < pos + t.length) return st;
        pos += t.length;
      }
      return leaves.isEmpty ? null : leaves.last.$2;
    }

    final out = <InlineSpan>[];
    for (var i = 0; i + 1 < sortedCuts.length; i++) {
      final a = sortedCuts[i];
      final b = sortedCuts[i + 1];
      if (b <= a) continue;
      var st = styleAt(a) ?? const TextStyle();
      final sev = diags
          .where((d) => d.$1 < b && a < d.$2)
          .fold<int>(9, (m, d) => d.$3 < m ? d.$3 : m);
      if (sev != 9) {
        st = st.copyWith(
          decoration: TextDecoration.underline,
          decorationStyle: TextDecorationStyle.wavy,
          decorationColor: sev == 1 ? Loom.error : (sev == 2 ? Loom.warning : c.textMuted),
          decorationThickness: 1.4,
        );
      }
      if (extraSel.any((x) => x.$1 < b && a < x.$2)) {
        st = st.copyWith(backgroundColor: c.accent.withValues(alpha: 0.35));
      } else if (lineBg != null) {
        st = st.copyWith(backgroundColor: lineBg);
      }
      final piece = lineText.substring(a, b);
      final word = words.where((w) => w.start <= a && b <= w.end).firstOrNull;
      // Words (server hover) and underlined text (its message) show a tip.
      if (word != null || sev != 9) {
        final col = word?.start ?? a;
        out.add(
          MouseTrackerAnnotationTextSpan(
            text: piece,
            style: st,
            onEnterWithRect: (_, _, rects) => _hoverEnter(line, col, rects),
            onExitWithRect: (_, _, _) => _hoverExit(),
          ),
        );
      } else {
        out.add(TextSpan(text: piece, style: st));
      }
    }
    return TextSpan(style: textSpan.style ?? style, children: out);
  }

  // ------------------------------------------------------------ hover

  Timer? _hoverTimer;
  OverlayEntry? _hoverEntry;
  bool _overTip = false;

  void _hoverEnter(int line, int col, List<Rect> rects) {
    _hoverTimer?.cancel();
    if (rects.isEmpty) return;
    final rect = rects.first;
    _hoverTimer = Timer(const Duration(milliseconds: 550), () async {
      // The problems under the mouse first, then what the server says.
      final problems = [
        for (final d in _diags[line] ?? const <(int, int, int, String)>[])
          if (d.$1 <= col && col < d.$2) '${d.$3 == 1 ? tr('Erro') : tr('Aviso')}: ${d.$4}',
      ];
      final lsp = _lsp;
      final path = _docPath;
      String? info;
      if (lsp != null && path != null && _lspOn) {
        final pos = widget.docMap?.toDoc(LspPos(line, col)) ?? LspPos(line, col);
        info = await lsp.hover(path, pos);
      }
      if (!mounted) return;
      final text = [...problems, ?info].join('\n\n');
      if (text.isEmpty) return;
      _showHover(text, rect);
    });
  }

  void _hoverExit() {
    _hoverTimer?.cancel();
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      if (!_overTip) _hideHover();
    });
  }

  void _hideHover() {
    _hoverEntry?.remove();
    _hoverEntry = null;
  }

  void _showHover(String text, Rect rect) {
    _hideHover();
    final overlay = Overlay.of(context, rootOverlay: true);
    final box = overlay.context.findRenderObject() as RenderBox?;
    final size = box?.size ?? MediaQuery.sizeOf(context);
    final below = rect.bottom + 220 < size.height;
    _hoverEntry = OverlayEntry(
      builder: (ctx) {
        final c = LoomColors.of(ctx);
        return Positioned(
          left: rect.left.clamp(8, size.width - 520).toDouble(),
          top: below ? rect.bottom + 4 : null,
          bottom: below ? null : size.height - rect.top + 4,
          child: MouseRegion(
            onEnter: (_) => _overTip = true,
            onExit: (_) {
              _overTip = false;
              _hideHover();
            },
            child: Material(
              color: c.surface2,
              elevation: 8,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 520, maxHeight: 220),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  border: Border.all(color: c.borderStrong),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(text, style: monoStyle(size: 12, color: c.text)),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_hoverEntry!);
  }

  // ------------------------------------------------- multi-cursor keys

  /// Ctrl+D: selects the word at the cursor, then adds the next place it
  /// appears as another selection.
  void addNextOccurrence() {
    final (s, e) = _selOffsets();
    final t = _c.text;
    if (s == e) {
      final (a, b) = wordAt(t, s);
      if (a == b) return;
      _c.selection = _selOf(a, b);
      return;
    }
    final word = t.substring(s, e);
    final next = nextOccurrence(t, word, e, [(s, e), ..._extras]);
    if (next == null) return;
    _extras = [..._extras, (s, e)];
    _c.selection = _selOf(next.$1, next.$2);
    _c.makeCursorVisible();
    _c.forceRepaint();
  }

  /// Ctrl+Alt+↑/↓: another cursor on the line above or below.
  void addCursor(bool down) {
    final (s, e) = _selOffsets();
    _extras = [..._extras, (s, e)];
    _c.moveCursor(down ? AxisDirection.down : AxisDirection.up);
    _c.forceRepaint();
  }

  void _clearExtras() {
    if (_extras.isEmpty) return;
    _extras = [];
    _c.forceRepaint();
  }

  // -------------------------------------------------- language server

  Future<void> goToDefinition() async {
    final lsp = _lsp;
    if (lsp == null) return;
    final locs = await lsp.definition(_docPath!, _cursorDocPos());
    if (locs.isEmpty || !mounted) {
      _snack(tr('Definição não encontrada.'));
      return;
    }
    _openLocation(locs.first);
  }

  void _openLocation(LspLocation loc) {
    final line = loc.range.start.line + 1;
    final col = loc.range.start.char + 1;
    final here = _docPath;
    if (here != null && p.equals(loc.path, here)) {
      final m = widget.docMap;
      if (m != null) {
        final x = m.fromDoc(loc.range.start, _c.text);
        if (x != null) revealLine(x.line + 1, x.char + 1);
        return;
      }
      revealLine(line, col);
      return;
    }
    openCodeLocation(context, ref, loc.path, line, col);
  }

  Future<void> findReferences() async {
    final lsp = _lsp;
    if (lsp == null) return;
    final refs = await lsp.references(_docPath!, _cursorDocPos());
    if (!mounted) return;
    if (refs.isEmpty) {
      _snack(tr('Nenhuma referência encontrada.'));
      return;
    }
    final chosen = await showDialog<LspLocation>(
      context: context,
      builder: (_) => _ReferencesDialog(refs: refs, root: ref.read(editorProvider).root ?? ''),
    );
    if (chosen != null && mounted) _openLocation(chosen);
  }

  /// Ctrl+.: quick fixes at the cursor, plus organize imports, fix all and
  /// `dart fix`.
  Future<void> quickFix({Offset? at}) async {
    final lsp = _lsp;
    if (lsp == null || widget.docMap != null) return;
    final pos = _cursorDocPos();
    final (s, e) = _selOffsets();
    final range = LspRange(posOf(_c.text, s), posOf(_c.text, e));
    final actions = await lsp.codeActions(
      _docPath!,
      range.start == range.end ? LspRange(pos, pos) : range,
    );
    if (!mounted) return;
    final fixes = actions.where((a) => !a.kind.startsWith('source')).toList();
    final box = context.findRenderObject() as RenderBox?;
    final origin = at ?? box?.localToGlobal(const Offset(40, 40)) ?? Offset.zero;
    final size = MediaQuery.sizeOf(context);
    final choice = await showMenu<Object>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      position: RelativeRect.fromLTRB(origin.dx, origin.dy, size.width - origin.dx, 0),
      items: [
        if (fixes.isEmpty)
          PopupMenuItem(enabled: false, height: 30, child: Text(tr('Nenhuma correção aqui'))),
        for (final a in fixes.take(20))
          PopupMenuItem(
            value: a,
            height: 32,
            child: Row(
              children: [
                const Icon(TablerIcons.bulb, size: 15, color: Loom.warning),
                const SizedBox(width: 8),
                Flexible(child: Text(trAnalyzer(a.title), style: const TextStyle(fontSize: 12.5))),
              ],
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(value: 'organize', height: 32, child: Text(tr('Organizar imports'))),
        PopupMenuItem(value: 'fixAll', height: 32, child: Text(tr('Corrigir tudo neste arquivo'))),
        PopupMenuItem(value: 'dartFix', height: 32, child: Text(tr('dart fix no projeto inteiro'))),
      ],
    );
    if (choice is LspCodeAction) {
      await lsp.run(choice);
    } else if (choice == 'organize') {
      await organizeImports();
    } else if (choice == 'fixAll') {
      await _sourceAction('source.fixAll');
    } else if (choice == 'dartFix') {
      await _lspCtrl.dartFixProject();
    }
  }

  Future<void> _sourceAction(String kind) async {
    final lsp = _lsp;
    if (lsp == null || widget.docMap != null) return;
    // The server must have the latest text first.
    _changeTimer?.cancel();
    lsp.change(_docPath!, _docText());
    final start = const LspPos(0, 0);
    final actions = await lsp.codeActions(_docPath!, LspRange(start, start), only: [kind]);
    final a = actions.where((x) => x.kind.startsWith(kind)).firstOrNull;
    if (a == null) {
      _snack(tr('Nada a mudar.'));
      return;
    }
    await lsp.run(a);
  }

  /// Shift+Alt+O: sorts the imports and removes the unused ones.
  Future<void> organizeImports() => _sourceAction('source.organizeImports');

  void _snack(String t) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  // ------------------------------------------------------ completion

  List<LspCompletion> _compItems = const [];
  String _compKey = '';
  String _compPending = '';
  ValueNotifier<CodeAutocompleteEditingValue>? _compNotifier;
  String _compInput = '';

  CodeAutocompleteEditingValue? _prompts(CodeLine codeLine, CodeLineSelection selection) {
    if (widget.readOnly) return null;
    if (!_lspOn) return _localPrompts(codeLine, selection);
    if (_lsp == null) return null;
    final line = codeLine.text;
    final col = selection.extentOffset.clamp(0, line.length);
    var s = col;
    bool isWord(int ch) =>
        (ch >= 48 && ch <= 57) ||
        (ch >= 65 && ch <= 90) ||
        (ch >= 97 && ch <= 122) ||
        ch == 95 ||
        ch == 36;
    while (s > 0 && isWord(line.codeUnitAt(s - 1))) {
      s--;
    }
    final input = line.substring(s, col);
    final afterDot = s > 0 && line.codeUnitAt(s - 1) == 46;
    if (input.isEmpty && !afterDot) return null;
    // Inside a string or a comment: no completion.
    final before = line.substring(0, s);
    if (before.contains('//') || "'".allMatches(before).length.isOdd) return null;
    final realLine = _realLine(selection.extentIndex);
    final key = '$realLine:$s:$before';
    _compInput = input;
    if (key == _compKey) return _value(input);
    if (_compPending != key) {
      _compPending = key;
      final pos = widget.docMap?.toDoc(LspPos(realLine, col)) ?? LspPos(realLine, col);
      _changeTimer?.cancel();
      _lsp!.change(_docPath!, _docText());
      _lsp!.completion(_docPath!, pos).then((items) {
        if (_compPending != key || !mounted) return;
        _compKey = key;
        _compItems = [...items]..sort((a, b) => a.sortText.compareTo(b.sortText));
        final n = _compNotifier;
        final v = _value(_compInput);
        if (n != null && v != null) n.value = v;
      });
    }
    // Shown at once; the list fills when the server answers.
    return CodeAutocompleteEditingValue(input: input, prompts: const [], index: 0);
  }

  /// Suggestions for a file that is not Dart: its known keys and words.
  CodeAutocompleteEditingValue? _localPrompts(CodeLine codeLine, CodeLineSelection selection) {
    final path = widget.path;
    if (path == null) return null;
    final line = codeLine.text;
    final col = selection.extentOffset.clamp(0, line.length);
    var s = col;
    while (s > 0 && isCompletionChar(path, line.codeUnitAt(s - 1))) {
      s--;
    }
    final input = line.substring(s, col);
    if (input.isEmpty) return null;
    final list = textSuggestions(
      path,
      _c.text,
      _realLine(selection.extentIndex),
      input,
      root: ref.read(editorProvider).root,
    );
    if (list.isEmpty) return null;
    return CodeAutocompleteEditingValue(
      input: input,
      prompts: [
        for (final x in list.take(60))
          _LspPrompt(
            LspCompletion(label: x.label, insert: x.label, detail: x.detail, filterText: x.label),
            this,
          ),
      ],
      index: 0,
    );
  }

  CodeAutocompleteEditingValue? _value(String input) {
    final lower = input.toLowerCase();
    final list = [
      for (final i in _compItems)
        if (i.filterText.toLowerCase().startsWith(lower)) _LspPrompt(i, this),
    ].take(60).toList();
    if (list.isEmpty) return null;
    return CodeAutocompleteEditingValue(input: input, prompts: list, index: 0);
  }

  void _afterCompletion(LspCompletion item) {
    final lsp = _lsp;
    if (lsp == null || widget.docMap != null) return;
    lsp.additionalEdits(item).then((edits) {
      if (edits.isEmpty || !mounted) return;
      final t = _c.text;
      final (s, _) = _selOffsets();
      var shift = 0;
      for (final e in edits) {
        if (offsetOf(t, e.range.start) <= s) {
          shift += e.newText.length - (offsetOf(t, e.range.end) - offsetOf(t, e.range.start));
        }
      }
      final out = applyTextEdits(t, edits);
      _c.runRevocableOp(() {
        _c.value = CodeLineEditingValue(
          codeLines: CodeLines.fromText(out),
          selection: _selOf(s + shift, s + shift),
        );
      });
    });
  }

  PreferredSizeWidget _completionView(
    BuildContext context,
    ValueNotifier<CodeAutocompleteEditingValue> notifier,
    ValueChanged<CodeAutocompleteResult> onSelected,
  ) {
    _compNotifier = notifier;
    return _CompletionList(notifier: notifier, onSelected: onSelected);
  }

  // ------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (lang, mode, comment) = codeLanguageOf(widget.path ?? widget.docMap?.path);
    final cursorLine = _realLine(_c.selection.extentIndex);
    final hasFix = _lspOn && widget.docMap == null && (_diags[cursorLine]?.isNotEmpty ?? false);
    final editor = CodeEditor(
      controller: _c,
      findController: _find,
      scrollController: _scroll,
      focusNode: _focus,
      readOnly: widget.readOnly,
      autofocus: widget.autofocus,
      wordWrap: false,
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 40),
      style: CodeEditorStyle(
        fontSize: 13,
        fontFamily: loomMono,
        fontFamilyFallback: loomMonoFallback,
        fontHeight: 1.35,
        textColor: c.text,
        backgroundColor: c.code,
        selectionColor: c.accent.withValues(alpha: 0.25),
        highlightColor: c.accent.withValues(alpha: 0.18),
        cursorColor: c.accent,
        cursorLineColor: c.hover,
        chunkIndicatorColor: c.textMuted,
        codeTheme: CodeHighlightTheme(
          languages: {lang: CodeHighlightThemeMode(mode: mode)},
          theme: loomCodeTheme(dark: dark),
        ),
      ),
      commentFormatter: comment.isEmpty
          ? null
          : DefaultCodeCommentFormatter(
              singleLinePrefix: comment,
              multiLinePrefix: comment == '//' ? '/*' : null,
              multiLineSuffix: comment == '//' ? '*/' : null,
            ),
      shortcutsActivatorsBuilder: const _LoomShortcuts(),
      shortcutOverrideActions: {
        CodeShortcutSaveIntent: CallbackAction<CodeShortcutSaveIntent>(
          onInvoke: (_) {
            widget.onSave?.call();
            return null;
          },
        ),
        CodeShortcutEscIntent: CallbackAction<CodeShortcutEscIntent>(
          onInvoke: (_) {
            _hideHover();
            if (_extras.isNotEmpty) {
              _clearExtras();
            } else if (_find.value != null) {
              _find.close();
            } else {
              Actions.maybeInvoke(context, const DismissIntent());
            }
            return null;
          },
        ),
      },
      findBuilder: (context, controller, readOnly) =>
          _FindBar(controller: controller, readOnly: readOnly),
      indicatorBuilder: (context, editing, chunks, notifier) => Row(
        children: [
          if (_canBreak)
            _BreakpointGutter(
              notifier: notifier,
              path: widget.path!,
              realLine: _realLine,
              pausedLine: _pausedLine,
            ),
          DefaultCodeLineNumber(
            controller: editing,
            notifier: notifier,
            textStyle: monoStyle(size: 11.5, color: c.textDim),
            focusedTextStyle: monoStyle(size: 11.5, color: c.text2),
          ),
          DefaultCodeChunkIndicator(width: 18, controller: chunks, notifier: notifier),
        ],
      ),
    );
    final field = !widget.readOnly && (_lspOn || widget.path != null)
        ? CodeAutocomplete(
            viewBuilder: _completionView,
            promptsBuilder: _LspPromptsBuilder(this),
            child: editor,
          )
        : editor;
    return CallbackShortcuts(
      bindings: {
        if (_canBreak) const SingleActivator(LogicalKeyboardKey.f9): _toggleBreakpointAtCursor,
        const SingleActivator(LogicalKeyboardKey.f12): goToDefinition,
        const SingleActivator(LogicalKeyboardKey.f12, shift: true): findReferences,
        const SingleActivator(LogicalKeyboardKey.period, control: true): quickFix,
        const SingleActivator(LogicalKeyboardKey.keyO, shift: true, alt: true): organizeImports,
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): addNextOccurrence,
        const SingleActivator(LogicalKeyboardKey.arrowDown, control: true, alt: true): () =>
            addCursor(true),
        const SingleActivator(LogicalKeyboardKey.arrowUp, control: true, alt: true): () =>
            addCursor(false),
      },
      child: Listener(
        onPointerDown: _onPointerDown,
        child: Stack(
          children: [
            Positioned.fill(child: field),
            if (hasFix)
              Positioned(
                right: 18,
                top: 6,
                child: Tooltip(
                  message: tr('Correções rápidas (Ctrl+.)'),
                  child: InkWell(
                    key: const ValueKey('code-lightbulb'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => quickFix(),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(TablerIcons.bulb, size: 18, color: Loom.warning),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _onPointerDown(PointerDownEvent e) {
    final keys = HardwareKeyboard.instance;
    if (e.buttons == kSecondaryMouseButton) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _contextMenu(e.position));
      return;
    }
    if (keys.isControlPressed && _lspOn) {
      // Ctrl+click: the cursor goes there first, then to the definition.
      WidgetsBinding.instance.addPostFrameCallback((_) => goToDefinition());
    } else if (keys.isAltPressed) {
      // Alt+click: one more cursor where the old one was.
      final old = _selOffsets();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _selOffsets() == old) return;
        _extras = [..._extras, old];
        _c.forceRepaint();
      });
    } else if (_extras.isNotEmpty) {
      _clearExtras();
    }
  }

  /// Breakpoints go on the project's Dart files (not on read-only docs).
  bool get _canBreak => _dart && widget.path != null && widget.docMap == null;

  /// F9 / "Pôr ponto de parada": the line of the cursor.
  void _toggleBreakpointAtCursor() =>
      _debug.toggleBreakpoint(widget.path!, _realLine(_c.selection.extentIndex) + 1);

  Future<void> _contextMenu(Offset at) async {
    final size = MediaQuery.sizeOf(context);
    final cursorLine = _realLine(_c.selection.extentIndex) + 1;
    final hasBreak = _canBreak && _debug.breakpointsOf(widget.path!).contains(cursorLine);
    final lsp = _lspOn && _lsp != null;
    PopupMenuItem<String> item(String v, String label, String keys, {bool enabled = true}) =>
        PopupMenuItem(
          value: v,
          enabled: enabled,
          height: 32,
          child: Row(
            children: [
              Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
              const SizedBox(width: 24),
              Text(keys, style: monoStyle(size: 11, color: LoomColors.of(context).textMuted)),
            ],
          ),
        );
    final choice = await showMenu<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
      items: [
        if (lsp) ...[
          item('def', tr('Ir para a definição'), 'F12'),
          item('refs', tr('Ver referências'), 'Shift+F12'),
          if (widget.docMap == null) ...[
            item('fix', tr('Correções rápidas'), 'Ctrl+.'),
            item('organize', tr('Organizar imports'), 'Shift+Alt+O'),
          ],
          const PopupMenuDivider(),
        ],
        if (_canBreak) ...[
          item(
            'break',
            hasBreak ? tr('Tirar o ponto de parada') : tr('Pôr ponto de parada nesta linha'),
            'F9',
          ),
          const PopupMenuDivider(),
        ],
        item('next', tr('Selecionar a próxima ocorrência'), 'Ctrl+D'),
        item('find', tr('Buscar'), 'Ctrl+F'),
        item('replace', tr('Substituir'), 'Ctrl+H', enabled: !widget.readOnly),
        item('comment', tr('Comentar linha'), 'Ctrl+/', enabled: !widget.readOnly),
        const PopupMenuDivider(),
        item('cut', tr('Recortar'), 'Ctrl+X', enabled: !widget.readOnly),
        item('copy', tr('Copiar'), 'Ctrl+C'),
        item('paste', tr('Colar'), 'Ctrl+V', enabled: !widget.readOnly),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'def':
        await goToDefinition();
      case 'refs':
        await findReferences();
      case 'fix':
        await quickFix(at: at);
      case 'organize':
        await organizeImports();
      case 'break':
        _toggleBreakpointAtCursor();
      case 'next':
        addNextOccurrence();
      case 'find':
        _find.findMode();
      case 'replace':
        _find.replaceMode();
      case 'comment':
        Actions.maybeInvoke(_focus.context ?? context, const CodeShortcutCommentIntent(true));
      case 'cut':
        _c.cut();
      case 'copy':
        await _c.copy();
      case 'paste':
        _c.paste();
    }
  }
}

/// Windows shortcuts: Ctrl+H replaces, Ctrl+Shift+K deletes the line (Ctrl+D
/// adds the next occurrence, as in VS Code).
class _LoomShortcuts extends CodeShortcutsActivatorsBuilder {
  const _LoomShortcuts();

  @override
  List<ShortcutActivator>? build(CodeShortcutType type) => switch (type) {
    CodeShortcutType.replace => const [SingleActivator(LogicalKeyboardKey.keyH, control: true)],
    CodeShortcutType.lineDelete => const [
      SingleActivator(LogicalKeyboardKey.keyK, control: true, shift: true),
    ],
    _ => const DefaultCodeShortcutsActivatorsBuilder().build(type),
  };
}

class _LspPrompt extends CodePrompt {
  _LspPrompt(this.item, this.state) : super(word: item.insert);
  final LspCompletion item;
  final LoomCodeEditorState state;

  @override
  CodeAutocompleteResult get autocomplete {
    // Read when the item is chosen: the import it needs comes after.
    WidgetsBinding.instance.addPostFrameCallback((_) => state._afterCompletion(item));
    return CodeAutocompleteResult.fromWord(item.insert);
  }

  @override
  bool match(String input) => item.filterText.toLowerCase().startsWith(input.toLowerCase());
}

class _LspPromptsBuilder implements CodeAutocompletePromptsBuilder {
  _LspPromptsBuilder(this.state);
  final LoomCodeEditorState state;

  @override
  CodeAutocompleteEditingValue? build(
    BuildContext context,
    CodeLine codeLine,
    CodeLineSelection selection,
  ) => state._prompts(codeLine, selection);
}

class _CompletionList extends StatelessWidget implements PreferredSizeWidget {
  const _CompletionList({required this.notifier, required this.onSelected});
  final ValueNotifier<CodeAutocompleteEditingValue> notifier;
  final ValueChanged<CodeAutocompleteResult> onSelected;

  static const _row = 24.0;

  @override
  Size get preferredSize => const Size(420, _row * 9 + 2);

  static IconData _icon(int kind) => switch (kind) {
    2 || 3 || 4 => TablerIcons.math_function,
    5 || 10 => TablerIcons.tag,
    6 || 21 => TablerIcons.braces,
    7 || 8 || 22 => TablerIcons.components,
    13 || 20 => TablerIcons.list,
    14 => TablerIcons.key,
    9 => TablerIcons.package,
    _ => TablerIcons.circle,
  };

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return ValueListenableBuilder(
      valueListenable: notifier,
      builder: (context, v, _) {
        if (v.prompts.isEmpty) return const SizedBox.shrink();
        return Container(
          width: preferredSize.width,
          constraints: BoxConstraints(maxHeight: preferredSize.height),
          decoration: BoxDecoration(
            color: c.surface2,
            border: Border.all(color: c.borderStrong),
            borderRadius: BorderRadius.circular(6),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 10)],
          ),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: v.prompts.length,
            itemExtent: _row,
            itemBuilder: (context, i) {
              final pr = v.prompts[i];
              final item = pr is _LspPrompt ? pr.item : null;
              final active = i == v.index;
              return InkWell(
                onTap: () => onSelected(v.copyWith(index: i).autocomplete),
                child: Container(
                  color: active ? c.selected : null,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Icon(
                        _icon(item?.kind ?? 0),
                        size: 13,
                        color: active ? c.accent : c.textMuted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          item?.label ?? pr.word,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(size: 12, color: active ? c.textStrong : c.text),
                        ),
                      ),
                      if (item != null && item.detail.isNotEmpty)
                        Flexible(
                          child: Text(
                            item.detail,
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(size: 11, color: c.textMuted),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Find (Ctrl+F) and replace (Ctrl+H) bar over the editor.
class _FindBar extends StatelessWidget implements PreferredSizeWidget {
  const _FindBar({required this.controller, required this.readOnly});
  final CodeFindController controller;
  final bool readOnly;

  @override
  Size get preferredSize =>
      Size.fromHeight(controller.value == null ? 0 : (controller.value!.replaceMode ? 72 : 38));

  @override
  Widget build(BuildContext context) {
    final v = controller.value;
    if (v == null) return const SizedBox.shrink();
    final c = LoomColors.of(context);
    final result = v.result;
    final count = result == null || result.matches.isEmpty
        ? (v.option.pattern.isEmpty ? '' : tr('Nenhum'))
        : '${result.index + 1}/${result.matches.length}';
    Widget toggle(String label, bool on, VoidCallback onTap, String tip) => Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: on ? c.accent.withValues(alpha: 0.2) : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(label, style: monoStyle(size: 11.5, color: on ? c.accent : c.textMuted)),
        ),
      ),
    );
    Widget field(
      TextEditingController ctl,
      FocusNode focus,
      String hint, {
      VoidCallback? onSubmit,
    }) => SizedBox(
      width: 260,
      height: 28,
      child: TextField(
        controller: ctl,
        focusNode: focus,
        style: monoStyle(size: 12.5),
        decoration: InputDecoration(isDense: true, hintText: hint),
        onSubmitted: (_) {
          onSubmit?.call();
          focus.requestFocus();
        },
      ),
    );
    return Container(
      color: c.surface2,
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!readOnly)
                InkWell(
                  onTap: controller.toggleMode,
                  borderRadius: BorderRadius.circular(6),
                  child: Icon(
                    v.replaceMode ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                    size: 16,
                    color: c.textMuted,
                  ),
                ),
              const SizedBox(width: 4),
              field(
                controller.findInputController,
                controller.findInputFocusNode,
                tr('Buscar'),
                onSubmit: controller.nextMatch,
              ),
              const SizedBox(width: 6),
              toggle(
                'Aa',
                v.option.caseSensitive,
                controller.toggleCaseSensitive,
                tr('Maiúsculas e minúsculas'),
              ),
              toggle('.*', v.option.regex, controller.toggleRegex, tr('Expressão regular')),
              const SizedBox(width: 8),
              SizedBox(
                width: 64,
                child: Text(count, style: monoStyle(size: 11.5, color: c.textMuted)),
              ),
              IconButton(
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                tooltip: tr('Anterior (Shift+Enter)'),
                onPressed: controller.previousMatch,
                icon: const Icon(TablerIcons.arrow_up),
              ),
              IconButton(
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                tooltip: tr('Próximo (Enter)'),
                onPressed: controller.nextMatch,
                icon: const Icon(TablerIcons.arrow_down),
              ),
              IconButton(
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                tooltip: tr('Fechar (Esc)'),
                onPressed: controller.close,
                icon: const Icon(TablerIcons.x),
              ),
            ],
          ),
          if (v.replaceMode) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(width: 20),
                field(
                  controller.replaceInputController,
                  controller.replaceInputFocusNode,
                  tr('Substituir por'),
                  onSubmit: controller.replaceMatch,
                ),
                const SizedBox(width: 6),
                TextButton(onPressed: controller.replaceMatch, child: Text(tr('Substituir'))),
                TextButton(
                  onPressed: controller.replaceAllMatches,
                  child: Text(tr('Substituir tudo')),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The column left of the line numbers: a click toggles a breakpoint; the
/// line the debugger stopped at gets an arrow.
class _BreakpointGutter extends ConsumerStatefulWidget {
  const _BreakpointGutter({
    required this.notifier,
    required this.path,
    required this.realLine,
    required this.pausedLine,
  });
  final CodeIndicatorValueNotifier notifier;
  final String path;
  final int Function(int index) realLine;
  final int pausedLine;

  @override
  ConsumerState<_BreakpointGutter> createState() => _BreakpointGutterState();
}

class _BreakpointGutterState extends ConsumerState<_BreakpointGutter> {
  /// Line under the mouse: shows a faint dot where a click puts one.
  final _hover = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  int? _lineAt(double dy) {
    for (final para in widget.notifier.value?.paragraphs ?? const <CodeLineRenderParagraph>[]) {
      if (dy >= para.top && dy < para.bottom) return widget.realLine(para.index) + 1;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final debug = ref.watch(debugProvider);
    final notifier = widget.notifier;
    final path = widget.path;
    final realLine = widget.realLine;
    final pausedLine = widget.pausedLine;
    // Repaints (never rebuilds) when the lines move: the notifier changes
    // during layout.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final line = _lineAt(d.localPosition.dy);
        if (line != null) debug.toggleBreakpoint(path, line);
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onHover: (e) => _hover.value = _lineAt(e.localPosition.dy),
        onExit: (_) => _hover.value = null,
        child: Tooltip(
          message: tr('Clique para pôr ou tirar um ponto de parada (F9 na linha do cursor)'),
          waitDuration: const Duration(seconds: 1),
          child: CustomPaint(
            size: const Size(16, double.infinity),
            painter: _GutterPainter(
              notifier: notifier,
              debug: debug,
              path: path,
              realLine: realLine,
              paused: pausedLine + 1,
              dot: Loom.error,
              arrow: Loom.warning,
              hover: _hover,
            ),
          ),
        ),
      ),
    );
  }
}

class _GutterPainter extends CustomPainter {
  _GutterPainter({
    required this.notifier,
    required this.debug,
    required this.path,
    required this.realLine,
    required this.paused,
    required this.dot,
    required this.arrow,
    required this.hover,
  }) : super(repaint: Listenable.merge([notifier, debug, hover]));
  final CodeIndicatorValueNotifier notifier;
  final DebugController debug;
  final String path;
  final int Function(int index) realLine;
  final int paused;
  final Color dot;
  final Color arrow;
  final ValueNotifier<int?> hover;

  @override
  void paint(Canvas canvas, Size size) {
    final breakpoints = debug.breakpointsOf(path);
    for (final para in notifier.value?.paragraphs ?? const <CodeLineRenderParagraph>[]) {
      final line = realLine(para.index) + 1;
      final cy = para.top + para.preferredLineHeight / 2;
      if (breakpoints.contains(line)) {
        canvas.drawCircle(Offset(size.width / 2, cy), 4.5, Paint()..color = dot);
      } else if (line == hover.value) {
        canvas.drawCircle(
          Offset(size.width / 2, cy),
          4.5,
          Paint()..color = dot.withValues(alpha: 0.35),
        );
      }
      if (line == paused) {
        final arrowPath = Path()
          ..moveTo(3, cy - 5)
          ..lineTo(size.width - 2, cy)
          ..lineTo(3, cy + 5)
          ..close();
        canvas.drawPath(arrowPath, Paint()..color = arrow);
      }
    }
  }

  @override
  bool shouldRepaint(_GutterPainter old) => old.paused != paused || old.path != path;
}

/// "Ver referências": every place a name is used; a click opens it.
class _ReferencesDialog extends StatelessWidget {
  const _ReferencesDialog({required this.refs, required this.root});
  final List<LspLocation> refs;
  final String root;

  String _rel(String path) =>
      root.isNotEmpty && p.isWithin(root, path) ? p.relative(path, from: root) : path;

  String _lineText(LspLocation l) {
    try {
      final lines = File(l.path).readAsLinesSync();
      return l.range.start.line < lines.length ? lines[l.range.start.line].trim() : '';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Dialog(
      child: SizedBox(
        width: 640,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  Text(
                    trf('Referências ({0})', [refs.length]),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(TablerIcons.x, size: 18),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: refs.length,
                itemBuilder: (context, i) {
                  final r = refs[i];
                  return InkWell(
                    onTap: () => Navigator.pop(context, r),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_rel(r.path)}:${r.range.start.line + 1}',
                            style: monoStyle(size: 11.5, color: c.accent),
                          ),
                          Text(
                            _lineText(r),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(size: 12, color: c.text),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [path] at [line]:[column]: in the Código tab when it belongs to the
/// project, otherwise (Flutter or a package) in a read-only window.
void openCodeLocation(BuildContext context, WidgetRef ref, String path, int line, int column) {
  final root = ref.read(editorProvider).root;
  if (root != null && p.isWithin(root, path) && File(path).existsSync()) {
    // Leaves any dialog before switching tabs.
    Navigator.of(context).popUntil((r) => r.isFirst);
    revealProjectFile(ref, path, line, column);
    return;
  }
  if (!File(path).existsSync()) return;
  showDialog<void>(
    context: context,
    builder: (ctx) {
      final c = LoomColors.of(ctx);
      final size = MediaQuery.sizeOf(ctx);
      return Dialog(
        child: SizedBox(
          width: (size.width * 0.8).clamp(480, 1100).toDouble(),
          height: size.height * 0.8,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                color: c.surface,
                child: Row(
                  children: [
                    const Icon(TablerIcons.lock, size: 14),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$path:$line  ·  ${tr('somente leitura')}',
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(size: 12, color: c.text2),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(TablerIcons.x, size: 18),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _ReadOnlyAt(path: path, line: line, column: column),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ReadOnlyAt extends StatefulWidget {
  const _ReadOnlyAt({required this.path, required this.line, required this.column});
  final String path;
  final int line;
  final int column;

  @override
  State<_ReadOnlyAt> createState() => _ReadOnlyAtState();
}

class _ReadOnlyAtState extends State<_ReadOnlyAt> {
  final _key = GlobalKey<LoomCodeEditorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _key.currentState?.revealLine(widget.line, widget.column),
    );
  }

  @override
  Widget build(BuildContext context) => LoomCodeEditor(
    key: _key,
    text: File(widget.path).readAsStringSync(),
    path: widget.path,
    readOnly: true,
    lsp: false,
  );
}
