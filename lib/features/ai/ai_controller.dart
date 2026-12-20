import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../core/ai/agent_tools.dart';
import '../../core/ai/cli_agent.dart';
import '../../core/ai/model_router.dart';
import '../../core/ai/openrouter.dart';
import '../../core/ai/sandbox.dart';
import '../console/console_model.dart';
import '../editor/editor_controller.dart';
import '../flutter_sdk/project_sdk.dart';
import '../settings/settings_controller.dart';
import 'ai_account.dart';
import 'api_keys.dart';
import 'ai_entries.dart';

enum AiStatus { idle, working, waiting, done, failed, stopped }

class AiChatState {
  const AiChatState({
    this.entries = const [],
    this.status = AiStatus.idle,
    this.statusText,
    this.unseen = false,
    this.finishCount = 0,
    this.lastCost,
  });

  final List<AiEntry> entries;
  final AiStatus status;

  /// "Lendo lib/main.dart" while working.
  final String? statusText;

  /// A task ended while another tab was open (dot on the rail item).
  final bool unseen;

  /// Grows each time a task ends (the "IA terminou" notice listens to it).
  final int finishCount;
  final double? lastCost;

  bool get busy => status == AiStatus.working || status == AiStatus.waiting;

  AiChatState copyWith({
    List<AiEntry>? entries,
    AiStatus? status,
    String? statusText,
    bool clearStatusText = false,
    bool? unseen,
    int? finishCount,
    double? lastCost,
  }) => AiChatState(
    entries: entries ?? this.entries,
    status: status ?? this.status,
    statusText: clearStatusText ? null : statusText ?? this.statusText,
    unseen: unseen ?? this.unseen,
    finishCount: finishCount ?? this.finishCount,
    lastCost: lastCost ?? this.lastCost,
  );
}

/// Agent limits (Eterna Code's `agent.json`).
const _maxSteps = 30;
const _maxTokensPerReply = 8192;

/// Tool outputs of earlier requests are cut to this (spends less).
const _oldToolOutputChars = 300;

/// The chat of the open project: OpenRouter agent (automatic model, effort
/// and token filters) or Claude Code / Codex on the command line. The
/// conversation is saved in `<project>/.flutteryx/ai/chat.json`.
class AiController extends Notifier<AiChatState> {
  String? _root;
  var _messages = <ChatMessage>[];
  String? _claudeSession;
  String? _lastPrompt;
  ModelTier? _lastTier;
  var _cancelled = false;
  OpenRouterClient? _client;
  AgentToolbox? _toolbox;
  CliRun? _cli;
  final _approvals = <String, Completer<bool>>{};

  /// Files as they were before each task (Desfazer), this session only.
  final _checkpoints = <String, Map<String, List<int>?>>{};
  var _ids = 0;

  @override
  AiChatState build() {
    ref.listen(editorProvider.select((s) => s.root), (_, root) => _open(root));
    ref.listen(editorProvider.select((s) => s.view), (_, v) {
      if (v == EditorView.ai && state.unseen) state = state.copyWith(unseen: false);
    });
    ref.onDispose(stop);
    return _load(ref.read(editorProvider).root);
  }

  // ------------------------------------------------------------ storage

  static File _file(String root) => File(p.join(root, '.flutteryx', 'ai', 'chat.json'));

  AiChatState _load(String? root) {
    _root = root;
    _messages = [];
    _claudeSession = null;
    _lastPrompt = null;
    _checkpoints.clear();
    if (root == null) return const AiChatState();
    try {
      final f = _file(root);
      if (!f.existsSync()) return const AiChatState();
      final j = jsonDecode(f.readAsStringSync()) as Map;
      _messages = [
        for (final m in (j['messages'] as List?) ?? const [])
          ChatMessage.fromJson((m as Map).cast<String, Object?>()),
      ];
      final session = j['claudeSession'];
      _claudeSession = session is String && isCliSessionId(session) ? session : null;
      return AiChatState(
        entries: [for (final e in (j['entries'] as List?) ?? const []) ?AiEntry.fromJson(e)],
      );
    } catch (_) {
      return const AiChatState();
    }
  }

  void _open(String? root) {
    if (root != null && _root != null && p.equals(root, _root!)) return;
    stop();
    state = _load(root);
  }

  Future<void> _save() async {
    final root = _root;
    if (root == null) return;
    try {
      final f = _file(root);
      await f.parent.create(recursive: true);
      // The chat is private to this computer: never committed.
      final ignore = File(p.join(f.parent.path, '.gitignore'));
      if (!ignore.existsSync()) await ignore.writeAsString('*\n');
      await f.writeAsString(
        jsonEncode({
          'entries': [for (final e in state.entries) e.toJson()],
          'messages': [for (final m in _messages) m.toStorageJson()],
          'claudeSession': ?_claudeSession,
        }),
      );
    } catch (_) {
      // Best effort: the chat must never break the editor.
    }
  }

  // ------------------------------------------------------------ actions

  /// The engine that answers (see [effectiveEngine]).
  AiEngine get engine => effectiveEngine(
    AiEngine.tryId(ref.read(settingsProvider).aiEngine),
    ref.read(aiEnginesProvider).value,
  );

  void newConversation() {
    if (state.busy) return;
    _messages = [];
    _claudeSession = null;
    _lastPrompt = null;
    state = AiChatState(finishCount: state.finishCount);
    unawaited(_save());
  }

  /// The context of the last message (mentions, selected widget), for retry.
  String _lastContext = '';

  /// Files attached to the next message (copied into the project).
  List<String> _attachments = const [];

  /// [context]: what goes to the AI after [text] without showing in the
  /// chat (the files of the `@` mentions, the selected widget's code).
  Future<void> send(
    String text, {
    ModelTier? forceTier,
    List<String> attachments = const [],
    String context = '',
  }) async {
    _attachments = attachments;
    final shown = text.trim();
    final root = _root;
    if (shown.isEmpty || state.busy || root == null) return;
    final prompt = context.isEmpty ? shown : '$shown$context';
    _cancelled = false;
    _lastPrompt = shown;
    _lastContext = context;
    _add(AiUserEntry(shown), status: AiStatus.working, statusText: tr('Pensando…'));

    // Unsaved editor changes would conflict with the AI's: save them first.
    final editor = ref.read(editorProvider.notifier);
    if (ref.read(editorProvider).isDirty) {
      if (await editor.save()) {
        _add(AiNoticeEntry(tr('Suas edições foram salvas antes de a IA começar.')));
      }
    }

    final taskId = '${DateTime.now().millisecondsSinceEpoch}';
    final eng = engine;
    final changedBefore = _checkpoints.length;
    try {
      if (eng == AiEngine.openRouter || eng == AiEngine.api) {
        await _runOpenRouter(
          root,
          prompt,
          taskId,
          forceTier: forceTier,
          useApi: eng == AiEngine.api,
        );
      } else {
        await _runCli(eng, root, prompt, taskId);
      }
    } catch (e) {
      // Never leave the tab "working" after an unexpected failure.
      _add(AiErrorEntry(tr('Algo deu errado.'), detail: '$e'), status: AiStatus.failed);
    } finally {
      _toolbox = null;
      _client = null;
      _cli = null;
      for (final c in _approvals.values) {
        if (!c.isCompleted) c.complete(false);
      }
      _approvals.clear();
      final onTab = ref.read(editorProvider).view == EditorView.ai;
      state = state.copyWith(
        clearStatusText: true,
        unseen: !onTab,
        finishCount: state.finishCount + 1,
      );
      await _save();
      if (_checkpoints.length != changedBefore) unawaited(_afterAiEdits());
    }
  }

  /// After the AI changed files: once the editor has reloaded them, the
  /// calendars and text fields it wrote get their widget state, and the
  /// project is checked again right away.
  Future<void> _afterAiEdits() async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    try {
      final editor = ref.read(editorProvider.notifier);
      final dirty = ref.read(editorProvider).isDirty;
      final rev = ref.read(editorProvider).revision;
      editor.ensureWidgetStates();
      if (!dirty && ref.read(editorProvider).revision != rev) await editor.save();
      editor.scheduleAnalyze(delay: Duration.zero);
    } catch (_) {}
  }

  /// "Tentar de novo": the last request one tier up (OpenRouter).
  Future<void> retry() async {
    final prompt = _lastPrompt ?? state.entries.whereType<AiUserEntry>().lastOrNull?.text;
    if (prompt == null || state.busy) return;
    // The chat shows what was typed; the context goes again to the AI.
    await send(prompt, forceTier: (_lastTier ?? ModelTier.cheap).up, context: _lastContext);
  }

  void stop() {
    _cancelled = true;
    _client?.cancel();
    _toolbox?.cancel();
    _cli?.stop();
    for (final c in _approvals.values) {
      if (!c.isCompleted) c.complete(false);
    }
  }

  /// Aplicar / Recusar on an edit or command card.
  void decide(String id, bool accept) {
    final c = _approvals.remove(id);
    if (c == null || c.isCompleted) return;
    _replace(
      (e) => switch (e) {
        AiEditEntry() when e.id == id => e.withStatus(
          accept ? AiDecision.accepted : AiDecision.rejected,
        ),
        AiCommandEntry() when e.id == id => e.withStatus(
          accept ? AiDecision.accepted : AiDecision.rejected,
        ),
        _ => e,
      },
    );
    state = state.copyWith(
      status: _approvals.isEmpty ? AiStatus.working : AiStatus.waiting,
      statusText: tr('Trabalhando…'),
    );
    c.complete(accept);
  }

  /// Desfazer: every file of the task back as it was.
  void undo(String taskId) {
    final files = _checkpoints.remove(taskId);
    if (files == null) return;
    restoreFiles(files);
    _replace(
      (e) => e is AiDoneEntry && e.taskId == taskId
          ? e.copyWith(undone: true, review: false, canUndo: false)
          : e,
    );
    unawaited(_save());
  }

  /// Manter (review of a command-line task): keeps the changes.
  void keep(String taskId) =>
      _replace((e) => e is AiDoneEntry && e.taskId == taskId ? e.copyWith(review: false) : e);

  void markSeen() {
    if (state.unseen) state = state.copyWith(unseen: false);
  }

  // ------------------------------------------------------------ helpers

  void _add(AiEntry e, {AiStatus? status, String? statusText}) => state = state.copyWith(
    entries: [...state.entries, e],
    status: status,
    statusText: statusText,
  );

  void _replace(AiEntry Function(AiEntry) f) =>
      state = state.copyWith(entries: [for (final e in state.entries) f(e)]);

  /// Appends streamed text to the reply being written (or starts one).
  void _appendReply(String text, {bool newParagraph = false}) {
    final list = [...state.entries];
    if (list.isNotEmpty && list.last is AiReplyEntry) {
      final old = (list.last as AiReplyEntry).text;
      list[list.length - 1] = AiReplyEntry(
        newParagraph && old.isNotEmpty ? '$old\n\n$text' : '$old$text',
      );
    } else {
      list.add(AiReplyEntry(text));
    }
    state = state.copyWith(entries: list);
  }

  String _id() => 'a${_ids++}';

  bool get _ask => ref.read(settingsProvider).aiAskBeforeEdit;

  Future<bool> _askEdit(AiEdit edit) async {
    final id = _id();
    if (!_ask) {
      _add(AiEditEntry(id, edit.path, edit.before, edit.after, status: AiDecision.accepted));
      return true;
    }
    final c = _approvals[id] = Completer<bool>();
    _add(
      AiEditEntry(id, edit.path, edit.before, edit.after),
      status: AiStatus.waiting,
      statusText: tr('Esperando sua aprovação'),
    );
    return c.future;
  }

  Future<bool> _askCommand(String command) async {
    final id = _id();
    final c = _approvals[id] = Completer<bool>();
    _add(
      AiCommandEntry(id, command),
      status: AiStatus.waiting,
      statusText: tr('Esperando sua aprovação'),
    );
    return c.future;
  }

  void _status(String text) => state = state.copyWith(statusText: text);

  static String stepText(String kind, String target) => switch (kind) {
    'read' || 'read_file' => trf('Lendo {0}', [target]),
    'list' || 'list_files' => trf('Olhando {0}', [target.isEmpty ? '/' : target]),
    'search' => trf('Procurando "{0}"', [target]),
    'edit' || 'edit_file' || 'create_file' => trf('Editando {0}', [target]),
    'check' || 'check_project' => tr('Conferindo se tudo abre no editor'),
    'command' || 'run_command' => trf('Rodando {0}', [target]),
    'replace_in_files' => trf('Trocando "{0}" em vários arquivos', [target]),
    'run_shell' => trf('PowerShell: {0}', [target]),
    'read_terminal' => tr('Lendo o console'),
    _ => target.isEmpty ? tr('Trabalhando…') : target,
  };

  /// Context of this request: the page/component open in the editor.
  String _context() {
    final s = ref.read(editorProvider);
    final cls = s.currentClass;
    if (cls == null) return '';
    final info = s.classes[cls];
    final file = info == null ? '' : ' (${Sandbox(s.root!).relative(info.file)})';
    final sel = s.selectedId != null && s.selectedId != cls
        ? ', selected node ${s.selectedId}'
        : '';
    return '[Open in the editor: $cls$file$sel]\n';
  }

  void _finishTask(
    String taskId,
    Map<String, List<int>?> before, {
    double? cost,
    String? detail,
    bool review = false,
  }) {
    // A failed task that cost and changed nothing needs no summary line.
    if (state.status != AiStatus.done && before.isEmpty && (cost ?? 0) == 0) return;
    if (before.isNotEmpty) _checkpoints[taskId] = before;
    final root = _root!;
    _add(
      AiDoneEntry(
        taskId: taskId,
        cost: cost,
        files: [for (final f in before.keys) Sandbox(root).relative(f)]..sort(),
        detail: detail,
        review: review && before.isNotEmpty,
        canUndo: before.isNotEmpty,
      ),
    );
  }

  // ------------------------------------------------------------ OpenRouter

  String _systemPrompt({required bool flutterFlow}) =>
      '''
You are the AI of Flutteryx, a visual editor for Flutter apps. You work with tools inside the user's project folder only.

# Project
- ${flutterFlow ? 'The project came from FlutterFlow: keep its conventions (FFAppState, FlutterFlowTheme, models).' : 'Flutter project edited by Flutteryx.'}
- Before changing pages or components under lib/, read .flutteryx/GUIDE.md once (only the parts you need): it says how code must look so the visual editor keeps opening it.
- After editing Dart files, call check_project; fix what it reports. run_command analyze when types may have broken; it lists every error first.
- To see if the app compiles, run_command build (target windows by default); read_terminal shows what the user saw in the editor's console (build, run, runtime errors).
- The same change in many places (colors, names, imports): replace_in_files (or edit_file with replace_all), never dozens of edit_file calls.
- run_shell runs PowerShell in the project (git, copying files, other flutter/dart flags).
- Files the user attached are already copied into the project (paths in the message); images are shown to you.
- Action flows: write conditions as plain if / else if / else with simple comparisons (==, !=, >, <, isEmpty, &&, ||) of variables and values, so the editor shows them as condition blocks. Never hide a condition inside custom code or a helper function.
- A calendar or text field you add needs its widget state (see GUIDE.md); the editor completes it after you finish.
- The user may have a page open in the editor; requests then refer to it.

# Tools
- Create or change files with the tools; never paste the code in the chat. New: create_file. Existing: read_file then edit_file only on the needed snippet.
- The user may review each change. Rejected: do not repeat it; ask what they prefer.
- Paths are relative to the project; nothing outside it exists for you.
- Never write tool names in the answer.

# Work
- Unknown code: search and list_files before guessing. Read parts (start_line/end_line), not whole files.
- Change the minimum. Do not rename, reorganize, delete comments or add what was not asked.
- After changing, verify with the smallest proof. Done: stop.

# Answers
- The user's language. Code, paths and errors exactly as they are.
- Answer first. No greeting, no repeating the question, no final summary, no offers of more help.
- Short: up to ~100 words unless code or detail was asked.
- No routine text between tools. At the end: what was done and how to see it.
- If you do not know or could not do it, say so.''';

  /// Old tool outputs get short (spends less on every next request).
  void _compactOldToolOutputs() {
    _messages = [
      for (final m in _messages)
        if (m.role == ChatRole.tool && m.content.length > _oldToolOutputChars)
          m.withContent('${m.content.substring(0, _oldToolOutputChars)}… [cut]')
        else
          m,
    ];
  }

  Future<void> _runOpenRouter(
    String root,
    String prompt,
    String taskId, {
    ModelTier? forceTier,
    bool useApi = false,
  }) async {
    final account = ref.read(aiAccountProvider);
    final api = useApi ? ref.read(apiKeysProvider).activeConnection : null;
    final key = account.key;
    if (useApi && api == null) {
      _add(
        AiErrorEntry(tr('Configure uma chave de API em Configurações › IA.')),
        status: AiStatus.failed,
      );
      return;
    }
    if (!useApi && key == null) {
      _add(
        AiErrorEntry(tr('Conecte sua conta do OpenRouter em Configurações › IA.')),
        status: AiStatus.failed,
      );
      return;
    }
    final client = _client = api?.client() ?? OpenRouterClient(key!);
    const models = ModelConfig();
    final flutterFlow = ref.read(editorProvider.notifier).isFlutterFlowProject;
    final sdk = await ref.read(projectSdkProvider.future);
    final hasHistory = _messages.isNotEmpty;
    _compactOldToolOutputs();
    _messages.add(
      ChatMessage.user(
        '${_context()}$prompt',
        images: [
          for (final a in _attachments)
            if (imageDataUrl(a) != null) a,
        ],
      ),
    );

    final toolbox = _toolbox = AgentToolbox(
      root: root,
      approveEdit: _askEdit,
      // "Editar direto" still asks before a PowerShell command that is not
      // a plain read-only one (isSafeShellCommand).
      approveCommand: _askCommand,
      askEveryCommand: _ask,
      flutterExecutable: sdk?.flutterExecutable,
      readConsole: () => [
        for (final l in ref.read(consoleProvider).lines) ...[l.text],
        // The analyzer's problems are in the console too.
        for (final x in ref.read(consoleProvider).analyzerProblems)
          '${x.severity} - ${x.file}:${x.line}:${x.column} - ${x.message}',
      ].join('\n'),
    );
    final system = _systemPrompt(flutterFlow: flutterFlow);
    var freeMode = api == null && shouldUseFreeMode(account.balance) && models.free.isNotEmpty;
    if (freeMode) _add(AiNoticeEntry(tr('Sem saldo no OpenRouter: usando modelos grátis.')));
    var cost = 0.0;
    var tier = forceTier ?? ModelTier.medium;
    var model = '';

    try {
      // Triage: the cheap model picks the tier (skipped in free mode and in
      // "Tentar de novo", which already knows it).
      if (forceTier == null && !freeMode && api == null) {
        try {
          final t = await _collect(client, triageRequest(models, prompt, hasHistory: hasHistory));
          cost += t.cost;
          tier = tierFromTriage(t.text);
        } on AiNoCreditsException {
          freeMode = true;
          _add(AiNoticeEntry(tr('Sem saldo no OpenRouter: usando modelos grátis.')));
        } on AiAuthException {
          rethrow;
        } on AiException {
          tier = ModelTier.medium; // triage failed: go on with medium
        }
      }
      if (_cancelled) throw const _Stopped();
      _lastTier = tier;

      var finished = false;
      var toolErrorsInRow = 0;
      var freeIndex = 0, freeTried = 0;
      var paidRetried = false;
      // API key: a model the account doesn't have is swapped once; a busy
      // model (503/429) is tried again, then swapped for this task.
      var busyRetries = 0;
      for (var step = 0; step < _maxSteps && !finished; step++) {
        model =
            api?.model ?? (freeMode ? models.free[freeIndex % models.free.length] : models[tier]);
        final ({String text, List<ToolCall> calls, double cost}) turn;
        try {
          turn = await _streamTurn(
            client,
            ChatRequest(
              model: model,
              maxTokens: _maxTokensPerReply,
              tools: AgentToolbox.specs,
              effort: freeMode || api != null ? null : tier.effort,
              messages: [ChatMessage.system(system), ..._messages],
            ),
          );
          freeTried = 0;
          paidRetried = false;
          busyRetries = 0;
        } on AiException catch (e) {
          if (_cancelled) throw const _Stopped();
          if (e is AiAuthException) rethrow;
          if (api != null) {
            // The model the user chose stays: only a busy moment (503, a
            // short rate limit) is tried again, never a used-up quota.
            if (isTransient(e) && !isQuotaExceeded(e) && busyRetries < 3) {
              busyRetries++;
              _status(trf('{0} ocupado; tentando de novo ({1}/3)…', [api.label, busyRetries]));
              await Future<void>.delayed(Duration(seconds: const [2, 5, 10][busyRetries - 1]));
            } else {
              rethrow;
            }
          } else if (!freeMode && e is AiNoCreditsException) {
            freeMode = true;
            _add(AiNoticeEntry(tr('Sem saldo no OpenRouter: usando modelos grátis.')));
          } else if (freeMode) {
            // Free model busy, limited or unavailable: try the next one.
            if (++freeTried >= models.free.length) rethrow;
            freeIndex++;
          } else if (isTransient(e) && !paidRetried) {
            paidRetried = true;
            await Future<void>.delayed(const Duration(seconds: 2));
          } else {
            rethrow;
          }
          step--;
          continue;
        }
        cost += turn.cost;
        _messages.add(ChatMessage.assistant(turn.text, toolCalls: turn.calls));
        if (turn.calls.isEmpty) {
          finished = true;
          continue;
        }
        var allFailed = true;
        for (final call in turn.calls) {
          if (_cancelled) {
            _messages.add(ChatMessage.tool(call.id, 'Stopped by the user.'));
            continue;
          }
          final d = AgentToolbox.describe(call);
          _status(stepText(d.kind, d.target));
          final r = await toolbox.run(call);
          if (!r.failed) allFailed = false;
          if (!const {'edit_file', 'create_file'}.contains(call.name) || r.failed) {
            _add(AiStepEntry(call.name, d.target, failed: r.failed));
          }
          _messages.add(ChatMessage.tool(call.id, r.output));
        }
        if (_cancelled) throw const _Stopped();
        toolErrorsInRow = allFailed ? toolErrorsInRow + 1 : 0;
        // Repeated tool errors: one tier up and go on.
        if (toolErrorsInRow >= models.escalateAfterToolErrors &&
            !freeMode &&
            tier != ModelTier.strong) {
          tier = tier.up;
          _lastTier = tier;
          toolErrorsInRow = 0;
        }
      }
      if (!finished) {
        _add(
          AiErrorEntry(tr('A tarefa passou do limite de passos. Peça de novo em partes menores.')),
          status: AiStatus.failed,
        );
      } else {
        state = state.copyWith(status: AiStatus.done, lastCost: cost);
      }
    } on _Stopped {
      _closeOpenToolCalls();
      _add(AiNoticeEntry(tr('Parado.')), status: AiStatus.stopped);
    } on AiException catch (e) {
      _closeOpenToolCalls();
      if (_cancelled) {
        _add(AiNoticeEntry(tr('Parado.')), status: AiStatus.stopped);
      } else {
        final who = api?.label ?? 'OpenRouter';
        _add(
          AiErrorEntry(switch (e) {
            AiHttpException(:final statusCode)
                when api != null &&
                    (statusCode == 404 ||
                        (statusCode == 400 && e.message.toLowerCase().contains('model'))) =>
              trf(
                'O modelo {0} não existe ou não está liberado para a sua chave. Escolha outro em '
                'Configurações › IA (o botão "Buscar na conta" mostra os da sua conta).',
                [api.model],
              ),
            AiException() when api != null && isQuotaExceeded(e) => trf(
              'A cota do modelo {0} acabou ou ele não faz parte do plano grátis da sua chave. '
              'Escolha outro modelo em Configurações › IA ou espere a cota renovar.',
              [api.model],
            ),
            AiAuthException() when api != null => trf(
              'A chave de API de {0} foi recusada. Confira em Configurações › IA.',
              [who],
            ),
            AiNoCreditsException() when api != null => trf(
              'Sem créditos ou cota em {0}. Confira sua conta.',
              [who],
            ),
            AiNetworkException() when api != null => trf(
              'Sem conexão com {0}. Confira a internet.',
              [who],
            ),
            AiHttpException() when api != null => trf('{0} não respondeu como esperado.', [who]),
            AiAuthException() => tr('A conexão com o OpenRouter expirou. Conecte de novo.'),
            AiNoCreditsException() => tr(
              'Sem créditos no OpenRouter. Adicione créditos e tente de novo.',
            ),
            AiRateLimitException() => tr('Muitos pedidos agora. Espere um pouco e tente de novo.'),
            AiNetworkException() => tr('Sem conexão com o OpenRouter. Confira a internet.'),
            AiHttpException() => tr('O OpenRouter não respondeu como esperado.'),
          }, detail: e.message),
          status: AiStatus.failed,
        );
        if (e is AiAuthException && api == null) {
          ref.read(aiAccountProvider.notifier).disconnect();
        }
      }
    } finally {
      final before = {
        for (final e in toolbox.originals.entries)
          e.key: e.value == null ? null : utf8.encode(e.value!),
      };
      _finishTask(
        taskId,
        before,
        cost: cost,
        detail: model.isEmpty
            ? null
            : api != null
            ? '${api.label} · $model'
            : '$model · ${_tierLabel(freeMode ? null : tier)}',
      );
      state = state.copyWith(lastCost: cost);
      if (api == null) unawaited(ref.read(aiAccountProvider.notifier).refreshBalance());
    }
  }

  static String _tierLabel(ModelTier? t) => switch (t) {
    null => tr('grátis'),
    ModelTier.cheap => tr('simples · esforço baixo'),
    ModelTier.medium => tr('médio · esforço médio'),
    ModelTier.strong => tr('complexo · esforço alto'),
  };

  /// Tool calls without an answer (stopped mid-way) get one, or the next
  /// request would be refused.
  void _closeOpenToolCalls() {
    final answered = {for (final m in _messages) ?m.toolCallId};
    final last = _messages.lastWhere(
      (m) => m.role == ChatRole.assistant,
      orElse: () => const ChatMessage.user(''),
    );
    for (final c in last.toolCalls) {
      if (!answered.contains(c.id)) _messages.add(ChatMessage.tool(c.id, 'Stopped by the user.'));
    }
  }

  Future<({String text, double cost})> _collect(OpenRouterClient client, ChatRequest r) async {
    final text = StringBuffer();
    var cost = 0.0;
    await for (final e in client.chat(r)) {
      if (e is TextDelta) text.write(e.text);
      if (e is UsageReport) cost += e.usage.cost;
    }
    return (text: '$text', cost: cost);
  }

  Future<({String text, List<ToolCall> calls, double cost})> _streamTurn(
    OpenRouterClient client,
    ChatRequest r,
  ) async {
    final text = StringBuffer();
    var calls = <ToolCall>[];
    var cost = 0.0;
    var started = false;
    await for (final e in client.chat(r)) {
      if (_cancelled) throw const _Stopped();
      switch (e) {
        case TextDelta():
          text.write(e.text);
          _appendReply(e.text, newParagraph: !started);
          started = true;
        case ToolCallsReady():
          calls = e.calls;
        case UsageReport():
          cost += e.usage.cost;
        case ChatDone():
          break;
      }
    }
    return (text: '$text', calls: calls, cost: cost);
  }

  // ------------------------------------------------------------ CLI

  Future<void> _runCli(AiEngine eng, String root, String prompt, String taskId) async {
    final exe = await ref.read(cliPathProvider(eng).future);
    final name = eng.label;
    if (exe == null) {
      _add(
        AiErrorEntry(
          trf('{0} não está instalado neste computador.', [name]),
          detail: eng.installCommand,
        ),
        status: AiStatus.failed,
      );
      return;
    }
    _status(tr('Guardando como os arquivos estão (para Desfazer)…'));
    final snapshot = await Isolate.run(() => ProjectSnapshot.take(root));
    if (_cancelled) {
      _add(AiNoticeEntry(tr('Parado.')), status: AiStatus.stopped);
      return;
    }
    // Codex starts fresh each time: the last exchanges go along (short).
    final full = eng == AiEngine.codex
        ? '${_codexHistory()}${_context()}$prompt'
        : '${_context()}$prompt';
    _messages.add(ChatMessage.user(prompt));
    _status(tr('Pensando…'));
    double? cost;
    String? error;
    final reply = StringBuffer();
    try {
      final run = _cli = await CliRun.start(
        engine: eng,
        executable: exe,
        root: root,
        prompt: full,
        flutterFlow: ref.read(editorProvider.notifier).isFlutterFlowProject,
        resume: eng == AiEngine.claudeCode ? _claudeSession : null,
        model: ref.read(settingsProvider).aiCliModels[eng.id],
        effort: ref.read(settingsProvider).aiCliEfforts[eng.id],
      );
      await for (final e in run.events) {
        switch (e) {
          case CliText():
            if (e.delta) {
              _appendReply(e.text);
              reply.write(e.text);
            } else {
              _appendReply(e.text.trim(), newParagraph: true);
              reply.writeln(e.text.trim());
            }
            _status(tr('Pensando…'));
          case CliTool():
            final target = _relativeTarget(root, e.target);
            _add(AiStepEntry(e.kind, target));
            _status(stepText(e.kind, target));
          case CliFinished():
            cost = e.cost ?? cost;
            if (e.sessionId != null) _claudeSession = e.sessionId;
            error = e.error ?? error;
        }
      }
    } on ProcessException catch (e) {
      error = e.message;
    }
    _messages.add(ChatMessage.assistant('$reply'.trim()));
    final changes = await Isolate.run(snapshot.changes);
    if (_cancelled) {
      _add(AiNoticeEntry(tr('Parado.')), status: AiStatus.stopped);
    } else if (error != null) {
      final login = RegExp(r'not logged in|/login|log in|sign in', caseSensitive: false);
      _add(
        AiErrorEntry(
          login.hasMatch(error)
              ? trf('O {0} não está conectado. Use o botão Entrar acima.', [name])
              : trf('{0} parou com erro.', [name]),
          detail: error,
        ),
        status: AiStatus.failed,
      );
      // Shows the "Entrar" card again when the sign-in is gone.
      if (login.hasMatch(error)) ref.invalidate(cliLoginProvider(eng));
      // A dead session id makes every next request fail: start over.
      if (eng == AiEngine.claudeCode && error.contains('session')) _claudeSession = null;
    } else {
      state = state.copyWith(status: AiStatus.done, lastCost: cost);
    }
    _finishTask(taskId, changes, cost: cost, detail: name, review: _ask);
  }

  String _relativeTarget(String root, String target) {
    if (target.isEmpty || !p.isAbsolute(target)) return target;
    return p.isWithin(root, target) ? Sandbox(root).relative(target) : target;
  }

  String _codexHistory() {
    final turns = _messages.where((m) => m.role != ChatRole.tool && m.content.isNotEmpty).toList();
    if (turns.isEmpty) return '';
    final last = turns.length > 6 ? turns.sublist(turns.length - 6) : turns;
    String cut(String s) => s.length > 600 ? '${s.substring(0, 600)}…' : s;
    return '[Earlier in this conversation]\n'
        '${last.map((m) => '${m.role.name}: ${cut(m.content)}').join('\n')}\n[Now]\n';
  }
}

class _Stopped implements Exception {
  const _Stopped();
}

final aiProvider = NotifierProvider<AiController, AiChatState>(AiController.new);

/// What another screen hands to the IA tab ("Nova página" › a model, the
/// Figma import, a description): the tab opens and runs it.
class AiRequest {
  const AiRequest.figma({this.name = '', this.component = false})
    : kind = AiRequestKind.figma,
      text = '',
      attachments = const [];
  const AiRequest.image({this.name = '', this.component = false})
    : kind = AiRequestKind.image,
      text = '',
      attachments = const [];
  const AiRequest.send(this.text, {this.attachments = const []})
    : kind = AiRequestKind.send,
      name = '',
      component = false;
  const AiRequest.draft(this.text)
    : kind = AiRequestKind.draft,
      name = '',
      component = false,
      attachments = const [];

  final AiRequestKind kind;

  /// The message sent, or the text left in the box to complete.
  final String text;
  final List<String> attachments;

  /// Figma: the name of the page or component made, and which of them.
  final String name;
  final bool component;
}

enum AiRequestKind { figma, image, send, draft }

class AiRequestNotifier extends Notifier<AiRequest?> {
  @override
  AiRequest? build() => null;

  void set(AiRequest? r) => state = r;

  /// The request, once (null when there is none).
  AiRequest? take() {
    final r = state;
    state = null;
    return r;
  }
}

final aiRequestProvider = NotifierProvider<AiRequestNotifier, AiRequest?>(AiRequestNotifier.new);
