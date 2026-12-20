// The test mode of the canvas ("Testar"): the page is used like the app,
// with its buttons, fields and actions working on a simulated state. Pages
// are navigated, App State and page state change, texts and conditions
// follow them, dialogs and snack bars show. What needs the real device or
// a server (database, API, payments, camera…) is skipped and listed.

import 'dart:async';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/i18n.dart';
import '../codec/expr_eval.dart';
import '../edits/action_flow.dart';
import '../edits/actions_codec.dart';
import '../edits/app_widgets.dart' show valueFieldIn;
import '../model/loom_expr.dart';
import '../model/loom_node.dart';
import '../parser/dart_parser.dart';
import 'app_widgets/app_carousel.dart';
import 'app_widgets/app_signature.dart';
import 'app_widgets/app_tab_bar.dart';
import 'app_widgets/app_timer.dart';
import 'play_eval.dart';

/// One screen of the navigation stack.
class PlayPage {
  PlayPage(this.className, {Map<String, Object?>? params}) : params = params ?? {};
  final String className;

  /// Arguments it was opened with (`widget.id`).
  final Map<String, Object?> params;

  /// Its state variables (and widget state: typed texts, picked values).
  final Map<String, Object?> state = {};
}

/// What happened in the test, newest last.
class PlayLogEntry {
  const PlayLogEntry(this.text, {this.skipped = false, this.changes = const [], this.depth = 0});
  final String text;

  /// The action exists but can't run in the test (needs the real app).
  final bool skipped;

  /// What the block changed: `contador: 1 → 2` (debugger).
  final List<String> changes;

  /// How deep in conditions and loops the block is (debugger indent).
  final int depth;
}

/// A short, readable form of a test value (debugger).
String playValueText(Object? v) {
  if (v == null) return 'null';
  if (v is String) return "'${v.length > 40 ? '${v.substring(0, 38)}…' : v}'";
  if (v is TextEditingController) return playValueText(v.text);
  if (v is List) return '[${v.length}]';
  if (v is Map) return '{${v.length}}';
  if (v is PlayObject) return '${v.type}(…)';
  if (v is ChangeNotifier) return v.runtimeType.toString();
  final s = '$v';
  return s.length > 40 ? '${s.substring(0, 38)}…' : s;
}

/// Where an action runs: the values around the widget that fired it.
class PlayFrame {
  PlayFrame({this.env, Map<String, Object?>? locals}) : locals = locals ?? {};

  /// Variables of the canvas (loop items, parameters of a component).
  final EvalEnv? env;

  /// Parameters of the callback and loop items of the flow.
  final Map<String, Object?> locals;
}

class PlayRuntime extends ChangeNotifier {
  PlayRuntime({
    required this.classes,
    required this.sources,
    required String start,
    Map<String, Object?> startParams = const {},
  }) {
    _readAppState();
    _stack.add(_open(start, {...startParams}));
  }

  /// Widget classes of the project, by name.
  final Map<String, WidgetClassInfo> classes;

  /// Text of every Dart file of the project, by path.
  final Map<String, String> sources;

  final List<PlayPage> _stack = [];
  final Map<String, Object?> app = {};
  final List<PlayLogEntry> log = [];

  /// Set by the canvas: where dialogs, sheets and snack bars are shown.
  BuildContext? context;

  /// Set by the canvas: draws a component (for bottom sheets).
  Widget Function(String className, Map<String, Object?> params)? buildClass;

  /// Asked by "Modo claro / escuro" (null: the canvas keeps its own).
  bool? dark;

  bool _disposed = false;

  PlayPage get page => _stack.last;
  List<PlayPage> get stack => List.unmodifiable(_stack);
  bool get canGoBack => _stack.length > 1;

  @override
  void dispose() {
    _disposed = true;
    _gate?.complete();
    _gate = null;
    for (final p in _stack) {
      _release(p);
    }
    super.dispose();
  }

  void _release(PlayPage p) {
    for (final v in p.state.values) {
      if (v is TextEditingController) v.dispose();
      if (v is ScrollController) v.dispose();
      if (v is AppTimerController) v.dispose();
      if (v is AppSignatureController) v.dispose();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _note(String text, {bool skipped = false, List<String> changes = const []}) {
    log.add(PlayLogEntry(text, skipped: skipped, changes: changes, depth: _depth));
    if (log.length > 300) log.removeRange(0, log.length - 300);
  }

  // -------------------------------------------------------------- debugger

  /// "Passo a passo": the flow stops before each block until [next].
  bool stepping = false;

  /// The block the flow is stopped at (null when it isn't).
  String? pausedAt;
  Completer<void>? _gate;
  int _depth = 0;

  void setStepping(bool on) {
    stepping = on;
    if (!on) next();
    _changed();
  }

  /// Runs the block the flow is stopped at.
  void next() {
    final g = _gate;
    _gate = null;
    pausedAt = null;
    g?.complete();
    _changed();
  }

  /// Runs to the end without stopping again.
  void resume() {
    stepping = false;
    next();
  }

  Future<void> _pause(FlowNode n) async {
    if (!stepping || _disposed) return;
    pausedAt = flowLabel(n);
    final g = _gate = Completer<void>();
    _changed();
    await g.future;
  }

  /// Values of the page and of the App State, for the debugger.
  Map<String, Object?> get variables => {
    for (final e in page.state.entries)
      if (e.value is! ScrollController && e.value is! ChangeNotifier ||
          e.value is TextEditingController)
        e.key: e.value,
    for (final e in app.entries) 'AppState.${e.key}': e.value,
  };

  Map<String, String> _snapshot() => {
    for (final e in variables.entries) e.key: playValueText(e.value),
  };

  static List<String> _diff(Map<String, String> before, Map<String, String> after) => [
    for (final k in {...before.keys, ...after.keys})
      if (before[k] != after[k]) '$k: ${before[k] ?? '—'} → ${after[k] ?? '—'}',
  ];

  // ----------------------------------------------------------------- state

  /// The initial value of a field: its initializer, or the object its type
  /// needs to work in the test (a text controller, a scroll controller…).
  Object? _initial(String? type, String? init, PlayFrame frame) {
    final t = type ?? '';
    final i = init?.trim() ?? '';
    bool made(String cls) => t.contains(cls) || i.startsWith('$cls(');
    if (made('TextEditingController')) {
      final text = RegExp(r'text:\s*(.+?)\)\s*$').firstMatch(i)?[1];
      final v = text == null ? null : _eval(text, frame);
      return TextEditingController(text: v is String ? v : '');
    }
    if (made('AppTimerController')) return AppTimerController();
    if (made('AppTabBarController')) return AppTabBarController();
    if (made('AppCarouselController')) return AppCarouselController();
    if (made('AppSignatureController')) return AppSignatureController();
    if (made('ScrollController')) return ScrollController();
    if (i.isEmpty) return null;
    final v = _eval(i, frame);
    return v == playUnknown ? null : v;
  }

  void _readFields(ClassDeclaration c, Map<String, Object?> into, {bool stripUnderscore = false}) {
    final frame = PlayFrame();
    for (final m in c.body.members) {
      if (m is! FieldDeclaration || m.isStatic) continue;
      final type = m.fields.type?.toSource();
      for (final v in m.fields.variables) {
        var name = v.name.lexeme;
        if (stripUnderscore) {
          if (!name.startsWith('_') || name == '_instance') continue;
          name = name.substring(1);
        } else if (name == '_model') {
          // The model itself: its fields are read from the model file.
          continue;
        }
        into[name] = _initial(type, v.initializer?.toSource(), frame);
      }
    }
  }

  CompilationUnit? _unitOf(String? path) {
    final src = path == null ? null : sources[path];
    return src == null ? null : parseString(content: src, throwIfDiagnostics: false).unit;
  }

  /// App State: the private fields behind its getters (`_userName`).
  void _readAppState() {
    for (final e in sources.entries) {
      if (!RegExp(r'class (FF)?AppState\b').hasMatch(e.value)) continue;
      for (final d in _unitOf(e.key)!.declarations.whereType<ClassDeclaration>()) {
        final n = d.namePart.typeName.lexeme;
        if (n == 'AppState' || n == 'FFAppState') {
          _readFields(d, app, stripUnderscore: true);
          return;
        }
      }
    }
  }

  PlayPage _open(String className, Map<String, Object?> params) {
    final p = PlayPage(className, params: params);
    final cls = classes[className];
    if (cls == null) return p;
    // Defaults of the parameters it wasn't given.
    for (final prm in cls.params) {
      if (prm.name == 'key' || p.params.containsKey(prm.name)) continue;
      final d = prm.defaultSource;
      final v = d == null ? null : _eval(d, PlayFrame());
      p.params[prm.name] = v == playUnknown ? null : v;
    }
    // Page state: the fields of its State, or of its model (FlutterFlow).
    final unit = _unitOf(cls.file);
    for (final d
        in unit?.declarations.whereType<ClassDeclaration>() ?? const <ClassDeclaration>[]) {
      if (d.extendsClause?.superclass.toSource() == 'State<$className>') {
        _readFields(d, p.state);
      }
    }
    final model = cls.file.replaceFirst(RegExp(r'_widget\.dart$'), '_model.dart');
    if (model != cls.file) {
      for (final d
          in _unitOf(model)?.declarations.whereType<ClassDeclaration>() ??
              const <ClassDeclaration>[]) {
        if (d.namePart.typeName.lexeme.endsWith('Model')) _readFields(d, p.state);
      }
    }
    return p;
  }

  // ------------------------------------------------------------ evaluation

  final _topLevel = <String, Object?>{};
  final _topLevelSeen = <String>{};

  /// A constant declared at the top of some file (`const sampleTasks = […]`).
  Object? _constant(String name) {
    if (_topLevel.containsKey(name)) return _topLevel[name];
    if (!_topLevelSeen.add(name)) return playUnknown;
    final decl = RegExp('^(?:const|final)\\s+[^=;\\n]*\\b$name\\s*=', multiLine: true);
    for (final e in sources.entries) {
      if (!decl.hasMatch(e.value)) continue;
      for (final d in _unitOf(e.key)!.declarations.whereType<TopLevelVariableDeclaration>()) {
        for (final v in d.variables.variables) {
          if (v.name.lexeme != name || v.initializer == null) continue;
          final value = _evaluator(PlayFrame()).eval(v.initializer!);
          return _topLevel[name] = value;
        }
      }
    }
    return playUnknown;
  }

  PlayEvaluator _evaluator(PlayFrame frame) => PlayEvaluator(
    resolve: (name) {
      if (frame.locals.containsKey(name)) return frame.locals[name];
      final env = frame.env;
      if (env != null && env.has(name)) {
        final v = env.lookup(name);
        if (v != unknown) return v;
      }
      if (page.state.containsKey(name)) return page.state[name];
      return _constant(name);
    },
    special: (owner, name) {
      if (owner == 'app') return app.containsKey(name) ? app[name] : playUnknown;
      if (owner == '_model') {
        return page.state.containsKey(name) ? page.state[name] : playUnknown;
      }
      // `widget.x`: a parameter of the component being drawn, else the page's.
      final env = frame.env;
      if (env != null && env.has(name)) {
        final v = env.lookup(name);
        if (v != unknown) return v;
      }
      return page.params.containsKey(name) ? page.params[name] : playUnknown;
    },
  );

  Object? _eval(String source, PlayFrame frame) => _evaluator(frame).evalSource(source);

  /// The value of [source] as the test sees it now ([playUnknown] when it
  /// can't be computed). [env]: the canvas variables around the widget.
  Object? eval(String source, {EvalEnv? env}) => _eval(source, PlayFrame(env: env));

  // ------------------------------------------------------------- targets

  /// Writes [value] where [target] names (`_model.x`, `x`, `AppState().x`).
  void _assign(String target, Object? value) {
    final t = target.trim();
    final appField = RegExp(r'^(?:FF)?AppState\(\)\.(\w+)$').firstMatch(t)?[1];
    if (appField != null) {
      app[appField] = value;
      return;
    }
    final field = RegExp(r'^(?:_model\.)?(\w+)$').firstMatch(t)?[1];
    if (field != null) page.state[field] = value;
  }

  /// Something the page shows changed (a text being typed).
  void touch() => _changed();

  /// The canvas evaluator's fallback: [unknown] when it can't be computed.
  Object? evalForCanvas(String source, EvalEnv env) {
    final v = _eval(source, PlayFrame(env: env));
    return v == playUnknown ? unknown : v;
  }

  /// A widget kept in the page changed (a typed text, a picked value).
  void setState(String field, Object? value) {
    page.state[field.replaceFirst('_model.', '')] = value;
    _changed();
  }

  /// The text controller behind [source] (`_model.emailTextController`),
  /// created the first time the field asks for it.
  TextEditingController? controllerOf(String source) {
    final name = RegExp(r'^(?:_model\.)?(\w+)!?$').firstMatch(source.trim())?[1];
    if (name == null) return null;
    final v = page.state[name];
    if (v is TextEditingController) return v;
    if (v != null) return null;
    return page.state[name] = TextEditingController();
  }

  /// An object of the page state by the code that names it (controllers of
  /// tabs, carousel, timer, scroll…).
  T? objectOf<T>(String? source) {
    final name = RegExp(r'^(?:_model\.)?(\w+)!?$').firstMatch(source?.trim() ?? '')?[1];
    final v = name == null ? null : page.state[name];
    return v is T ? v : null;
  }

  // ------------------------------------------------------------ navigation

  void back() {
    if (_stack.length < 2) {
      _note(tr('Já é a primeira tela.'));
    } else {
      _release(_stack.removeLast());
      _note(trf('Voltou para {0}', [page.className]));
    }
    _changed();
  }

  /// Starts again from the first screen, with the initial state.
  void restart() {
    final first = _stack.first.className;
    final params = {..._stack.first.params};
    for (final p in _stack) {
      _release(p);
    }
    _stack.clear();
    app.clear();
    log.clear();
    next();
    dark = null;
    _readAppState();
    _stack.add(_open(first, params));
    _changed();
  }

  // ---------------------------------------------------------------- running

  /// Runs the callback written as [source] (`() async { … }`), giving its
  /// parameters [args]. [env]: the canvas variables around the widget.
  Future<void> run(String source, {List<Object?> args = const [], EvalEnv? env}) async {
    final e = parseExpression(source);
    if (e is! ExprFunction) return;
    final frame = PlayFrame(env: env);
    for (var i = 0; i < e.params.length && i < args.length; i++) {
      frame.locals[e.params[i]] = args[i];
    }
    final flow = parseFlow(e);
    // A checkbox / switch / slider keeps its value first.
    final keeps = valueFieldIn(flow.valueState);
    if (keeps != null && args.isNotEmpty) {
      page.state[keeps.replaceFirst('_model.', '')] = args.first;
    }
    try {
      await _runNodes(flow.nodes, frame);
    } catch (err) {
      _note(trf('Erro ao simular a ação: {0}', ['$err']), skipped: true);
    }
    _changed();
  }

  /// False when the flow was stopped ("Parar").
  Future<bool> _runNodes(List<FlowNode> nodes, PlayFrame frame) async {
    for (final n in nodes) {
      if (_disposed) return false;
      switch (n) {
        case FlowStop():
          _note(tr('Parar'));
          return false;
        case FlowAction():
          await _pause(n);
          final before = _snapshot();
          final logged = log.length;
          await _step(n.step, frame);
          final changes = _diff(before, _snapshot());
          // Every block shows in the debugger, with what it changed.
          if (log.length == logged) {
            _note(n.step.label, changes: changes);
          } else if (changes.isNotEmpty) {
            final last = log.removeLast();
            log.add(
              PlayLogEntry(last.text, skipped: last.skipped, changes: changes, depth: last.depth),
            );
          }
        case FlowCondition():
          await _pause(n);
          final c = _eval(n.condition, frame);
          if (c is! bool) {
            _note(trf('Condição não simulada: {0}', [n.condition]), skipped: true);
          } else {
            _note(trf('Se {0} → {1}', [n.condition, c ? tr('sim') : tr('não')]));
          }
          _depth++;
          try {
            if (!await _runNodes(c == true ? n.then : n.otherwise, frame)) return false;
          } finally {
            _depth--;
          }
        case FlowLoop():
          await _pause(n);
          final list = _eval(n.list, frame);
          if (list is! List) {
            _note(trf('Lista não simulada: {0}', [n.list]), skipped: true);
            break;
          }
          _note(trf('Para cada item de {0} ({1} itens)', [n.list, list.length]));
          _depth++;
          try {
            for (final item in [...list]) {
              final inner = PlayFrame(env: frame.env, locals: {...frame.locals, n.item: item});
              if (!await _runNodes(n.body, inner)) return false;
            }
          } finally {
            _depth--;
          }
        case FlowParallel():
          for (final b in n.branches) {
            await _runNodes(b, frame);
          }
        case FlowPeriodic():
          _note(tr('Ação periódica: só roda no app.'), skipped: true);
      }
    }
    return true;
  }

  Map<String, Object?> _args(String code, PlayFrame frame) {
    final out = <String, Object?>{};
    var i = 0;
    for (final (name, value) in splitArgs(code)) {
      final v = _eval(value, frame);
      out[name ?? '#${i++}'] = v == playUnknown ? null : v;
    }
    return out;
  }

  void _update(StateUpdate u, Map<String, Object?> target, PlayFrame frame) {
    final cur = target[u.field];
    Object? value() {
      final v = u.value.trim().isEmpty ? null : _eval(u.value, frame);
      return v == playUnknown ? null : v;
    }

    switch (u.mode) {
      case UpdateMode.set:
        target[u.field] = value();
      case UpdateMode.toggle:
        target[u.field] = cur != true;
      case UpdateMode.increment:
      case UpdateMode.decrement:
        final by = u.value.trim().isEmpty ? 1 : value();
        if (by is num && (cur is num || cur == null)) {
          final c = (cur as num?) ?? 0;
          target[u.field] = u.mode == UpdateMode.increment ? c + by : c - by;
        } else if (cur is String && u.mode == UpdateMode.increment) {
          target[u.field] = '$cur$by';
        }
      case UpdateMode.addToList:
        target[u.field] = [...(cur is List ? cur : const []), value()];
      case UpdateMode.removeFromList:
        final v = value();
        target[u.field] = [...(cur is List ? cur : const [])]..remove(v);
      case UpdateMode.removeAtIndex:
        final i = value();
        final list = [...(cur is List ? cur : const [])];
        if (i is int && i >= 0 && i < list.length) list.removeAt(i);
        target[u.field] = list;
    }
  }

  Future<void> _step(ActionStep s, PlayFrame frame) async {
    final ctx = context;
    switch (s.kind) {
      case StepKind.navigate:
        final target = s.page;
        if (target == null || !classes.containsKey(target)) {
          return _note(trf('Página não encontrada: {0}', [target ?? '?']), skipped: true);
        }
        final next = _open(target, s.named ? {} : _args(s.code, frame));
        if (s.replace) _release(_stack.removeLast());
        _stack.add(next);
        _note(trf('Abriu {0}', [target]));
        _changed();
      case StepKind.back:
        // A dialog or sheet of the test is closed first.
        if (ctx != null && ctx.mounted && _overlays > 0) {
          Navigator.of(ctx).pop();
          return;
        }
        back();
      case StepKind.appState:
      case StepKind.pageState:
        final target = s.kind == StepKind.appState ? app : page.state;
        for (final u in s.allUpdates) {
          if (u.field.isNotEmpty) _update(u, target, frame);
        }
        _changed();
      case StepKind.rebuild:
      case StepKind.unfocus:
      case StepKind.validateForm:
      case StepKind.resetForm:
      case StepKind.focus:
        _changed();
      case StepKind.wait:
        final amount = _eval(s.value.trim().isEmpty ? '0' : s.value, frame);
        final n = amount is num ? amount.toInt() : 0;
        final ms = switch (s.title) {
          'seconds' => n * 1000,
          'minutes' => n * 60000,
          _ => n,
        };
        // Long waits are cut short: the test is to see what happens next.
        await Future<void>.delayed(Duration(milliseconds: ms.clamp(0, 3000)));
      case StepKind.snackbar:
        _note(trf('SnackBar: {0}', [s.text]));
        if (ctx != null && ctx.mounted) {
          ScaffoldMessenger.maybeOf(ctx)
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(s.text)));
        }
      case StepKind.hideSnackbar:
        if (ctx != null && ctx.mounted) ScaffoldMessenger.maybeOf(ctx)?.hideCurrentSnackBar();
      case StepKind.dialog:
        _note(trf('Diálogo: {0}', [s.title]));
        if (ctx != null && ctx.mounted) {
          await _overlay(
            () => showDialog<void>(
              context: ctx,
              useRootNavigator: false,
              builder: (d) => AlertDialog(
                title: Text(s.title),
                content: Text(s.text),
                actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
              ),
            ),
          );
        }
      case StepKind.confirmDialog:
        var answer = true;
        if (ctx != null && ctx.mounted) {
          answer =
              await _overlay(
                () => showDialog<bool>(
                  context: ctx,
                  useRootNavigator: false,
                  builder: (d) => AlertDialog(
                    title: Text(s.title),
                    content: Text(s.text),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(d, false),
                        child: Text(s.extra.isEmpty ? 'Cancelar' : s.extra),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: Text(s.code.isEmpty ? 'Confirmar' : s.code),
                      ),
                    ],
                  ),
                ),
              ) ??
              false;
        }
        _note(trf('Diálogo de confirmação: {0}', [answer ? tr('confirmou') : tr('cancelou')]));
        if (s.value.trim().isNotEmpty) _assign(s.value, answer);
        _changed();
      case StepKind.datePicker:
        Object? picked;
        if (ctx != null && ctx.mounted) {
          picked = s.title == 'time'
              ? await _overlay(
                  () => showTimePicker(
                    context: ctx,
                    useRootNavigator: false,
                    initialTime: TimeOfDay.now(),
                  ),
                )
              : await _overlay(
                  () => showDatePicker(
                    context: ctx,
                    useRootNavigator: false,
                    initialDate: DateTime.now(),
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2100),
                  ),
                );
        }
        if (s.value.trim().isNotEmpty) _assign(s.value, picked);
        _changed();
      case StepKind.bottomSheet:
        final builder = buildClass;
        final target = s.page;
        if (ctx == null || !ctx.mounted || builder == null || target == null) {
          return _note(trf('Bottom Sheet: {0}', [target ?? '?']));
        }
        _note(trf('Bottom Sheet: {0}', [target]));
        final params = _args(s.code, frame);
        await _overlay(
          () => showModalBottomSheet<void>(
            context: ctx,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => builder(target, params),
          ),
        );
        _changed();
      case StepKind.themeMode:
        dark = s.title == 'dark' ? true : (s.title == 'light' ? false : null);
        _changed();
      case StepKind.clipboard:
        final v = _eval(s.code.trim().isEmpty ? "''" : s.code, frame);
        if (v is String) await Clipboard.setData(ClipboardData(text: v));
        _note(tr('Copiou para a área de transferência'));
      case StepKind.fieldText:
        final c = controllerOf(s.field);
        if (c == null) break;
        if (s.title == 'clear') {
          c.clear();
        } else {
          final v = _eval(s.code.trim().isEmpty ? "''" : s.code, frame);
          c.text = v == playUnknown || v == null ? '' : '$v';
        }
        _changed();
      case StepKind.timer:
        final t = objectOf<AppTimerController>(s.field);
        switch (s.title) {
          case 'stop':
            t?.stop();
          case 'reset':
            t?.reset();
          default:
            t?.start();
        }
      case StepKind.goToIndex:
        final index = s.title == 'go' ? _eval(s.code.trim().isEmpty ? '0' : s.code, frame) : null;
        final tabs = objectOf<AppTabBarController>(s.field);
        final slides = objectOf<AppCarouselController>(s.field);
        if (s.title == 'next') {
          tabs?.next();
          slides?.next();
        } else if (s.title == 'previous') {
          tabs?.previous();
          slides?.previous();
        } else if (index is int) {
          tabs?.animateTo(index);
          slides?.animateTo(index);
        }
      case StepKind.scroll:
        final c = objectOf<ScrollController>(s.field);
        if (c != null && c.hasClients) {
          await c.animateTo(
            s.title == 'bottom' ? c.position.maxScrollExtent : 0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      case StepKind.signature:
        objectOf<AppSignatureController>(s.field)?.clear();
      case StepKind.custom:
        if (!_runCode(s.code, frame)) {
          _note(tr('Código personalizado: só roda no app.'), skipped: true);
        }
        _changed();
      // Needs the device, a server or an account: listed, not run.
      case StepKind.supabase:
      case StepKind.apiCall:
      case StepKind.auth:
      case StepKind.customAction:
      case StepKind.language:
      case StepKind.permission:
      case StepKind.cancelTimer:
      case StepKind.openUrl:
      case StepKind.print:
      case StepKind.haptic:
      case StepKind.drawer:
      case StepKind.contact:
      case StepKind.closeApp:
      case StepKind.stripe:
      case StepKind.push:
      case StepKind.share:
      case StepKind.pickImage:
      case StepKind.uploadFile:
      case StepKind.biometrics:
        // The editor has no fingerprint reader: confirmed, so the flow goes on.
        _note(tr('Biometria: no editor conta como confirmada (true).'));
        if (s.value.trim().isNotEmpty) _assign(s.value, true);
      case StepKind.sound:
      case StepKind.animate:
      case StepKind.downloadFile:
      case StepKind.localDb:
      case StepKind.location:
        _note(trf('{0}: só roda no app.', [s.label]), skipped: true);
        // Its output stays empty, so the blocks after it still run.
        if (s.value.trim().isNotEmpty) _assign(s.value, null);
    }
  }

  int _overlays = 0;

  Future<T?> _overlay<T>(Future<T?> Function() show) async {
    _overlays++;
    try {
      return await show();
    } finally {
      _overlays--;
    }
  }

  /// Simple statements of a custom code block: assignments to state
  /// (`_model.x = 1;`, `AppState().y = z;`) alone or inside `setState`.
  /// False when something else is there.
  bool _runCode(String code, PlayFrame frame) {
    final body = code
        .replaceAllMapped(
          RegExp(r'(?:safeSetState|setState)\(\s*\(\)\s*(?:=>\s*([^;]+?)|\{([\s\S]*?)\})\s*\)\s*;'),
          (m) => '${(m[1] ?? m[2] ?? '').trim()}${m[1] != null ? ';' : ''}',
        )
        .replaceAll(RegExp(r'(?:FF)?AppState\(\)\.update\(\s*\(\)\s*\{\s*\}\s*\)\s*;'), '');
    final statements = [
      for (final s in body.split(';'))
        if (s.trim().isNotEmpty) s.trim(),
    ];
    final assign = RegExp(r'^((?:_model\.|(?:FF)?AppState\(\)\.)?\w+)\s*=\s*([\s\S]+)$');
    final parsed = <(String, String)>[];
    for (final s in statements) {
      final m = assign.firstMatch(s);
      if (m == null || m[2]!.startsWith('=')) return false;
      parsed.add((m[1]!, m[2]!));
    }
    for (final (target, value) in parsed) {
      final v = _eval(value, frame);
      _assign(target, v == playUnknown ? null : v);
    }
    return parsed.isNotEmpty;
  }
}

/// The page of the test inside its own navigator, so dialogs, pickers and
/// sheets open in the device. The page reaches the route through an
/// inherited widget: the route is made once, the page changes every frame.
Widget playHost(PlayRuntime play, Widget page) => _PlayPage(
  page: page,
  child: Navigator(
    key: ValueKey(('play', play.page.className, play.stack.length)),
    onGenerateRoute: (_) => PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => Builder(
        builder: (context) {
          play.context = context;
          return context.dependOnInheritedWidgetOfExactType<_PlayPage>()!.page;
        },
      ),
    ),
  ),
);

class _PlayPage extends InheritedWidget {
  const _PlayPage({required this.page, required super.child});
  final Widget page;

  @override
  bool updateShouldNotify(_PlayPage old) => !identical(old.page, page);
}
