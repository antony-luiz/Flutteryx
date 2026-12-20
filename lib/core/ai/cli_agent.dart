import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'sandbox.dart';

/// Who answers in the AI tab.
enum AiEngine {
  /// The user's own API key (Google Gemini, OpenAI, Anthropic…).
  api('api'),
  openRouter('openrouter'),
  claudeCode('claude'),
  codex('codex'),
  gemini('gemini');

  const AiEngine(this.id);
  final String id;

  static AiEngine byId(String? id) => tryId(id) ?? AiEngine.openRouter;

  /// The engine with [id]; null for empty (automatic) or unknown ids.
  static AiEngine? tryId(String? id) => values.where((e) => e.id == id).firstOrNull;

  String get label => switch (this) {
    api => 'API',
    openRouter => 'OpenRouter',
    claudeCode => 'Claude Code',
    codex => 'Codex',
    gemini => 'Gemini CLI',
  };

  /// Command-line program (null for OpenRouter).
  String? get program => switch (this) {
    api || openRouter => null,
    claudeCode => 'claude',
    codex => 'codex',
    gemini => 'gemini',
  };

  String get installCommand => switch (this) {
    api || openRouter => '',
    claudeCode => 'npm install -g @anthropic-ai/claude-code',
    codex => 'npm install -g @openai/codex',
    gemini => 'npm install -g @google/gemini-cli',
  };

  /// Models the CLI accepts in `--model` / `-m` (aliases where it has
  /// them); empty = the account's default. Any other name can be typed.
  List<String> get models => switch (this) {
    claudeCode => const ['fable', 'opus', 'sonnet', 'haiku'],
    codex => const ['gpt-5.5', 'gpt-5.4', 'gpt-5-codex'],
    gemini => const ['auto', 'pro', 'flash', 'flash-lite'],
    api || openRouter => const [],
  };

  /// Reasoning effort levels the CLI accepts (none = no effort option).
  List<String> get efforts => switch (this) {
    claudeCode => const ['low', 'medium', 'high', 'xhigh', 'max'],
    codex => const ['minimal', 'low', 'medium', 'high', 'xhigh'],
    _ => const [],
  };

  /// Arguments that sign in (in a console window the user sees).
  List<String> get loginArguments => switch (this) {
    claudeCode => const ['auth', 'login'],
    codex => const ['login'],
    // Gemini CLI asks how to sign in on its first interactive start.
    _ => const [],
  };
}

/// Whether [engine] (at [executable]) is signed in; null = unknown.
Future<bool?> cliLoggedIn(
  AiEngine engine,
  String executable, {
  Map<String, String>? environment,
}) async {
  try {
    switch (engine) {
      case AiEngine.claudeCode:
        final r = await _run(executable, ['auth', 'status', '--json']);
        final j = jsonDecode('${r.stdout}'.trim());
        return j is Map ? j['loggedIn'] == true : null;
      case AiEngine.codex:
        // `codex login status` exits 0 only when signed in.
        return (await _run(executable, ['login', 'status'])).exitCode == 0;
      case AiEngine.gemini:
        final env = environment ?? Platform.environment;
        if ((env['GEMINI_API_KEY'] ?? env['GOOGLE_API_KEY'] ?? '').isNotEmpty) return true;
        final home = env['USERPROFILE'] ?? env['HOME'];
        if (home == null) return null;
        return File(p.join(home, '.gemini', 'oauth_creds.json')).existsSync() ||
            (File(p.join(home, '.gemini', 'settings.json')).existsSync() &&
                File(p.join(home, '.gemini', 'settings.json'))
                    .readAsStringSync()
                    .contains('apiKey'));
      case AiEngine.openRouter || AiEngine.api:
        return null;
    }
  } catch (_) {
    return null;
  }
}

Future<ProcessResult> _run(String exe, List<String> args) => Process.run(
  exe,
  args,
  runInShell: Platform.isWindows && p.extension(exe).toLowerCase() != '.exe',
  // A copy started from inside another Claude Code session must not
  // inherit that session's account.
  environment: const {'CLAUDECODE': ''},
).timeout(const Duration(seconds: 20));

/// Opens a console window that signs [engine] in (browser flow inside).
Future<void> openCliLogin(AiEngine engine, String executable) async {
  if (Platform.isWindows) {
    // `start "<title>" <exe> <args>` gives the program its own window.
    await Process.start('cmd', [
      '/c',
      'start',
      '${engine.label} login',
      executable,
      ...engine.loginArguments,
    ], mode: ProcessStartMode.detached);
  } else {
    await Process.start(executable, engine.loginArguments, mode: ProcessStartMode.detached);
  }
}

/// Full path of [program], or null. A real `.exe` wins over a `.cmd` shim
/// (no shell quoting); Claude Code is also looked up where the Claude
/// desktop app keeps its bundled copy, which is not on PATH.
Future<String?> findProgram(String program) async {
  final found = await _where(program);
  final exe = found.where((f) => p.extension(f).toLowerCase() == '.exe').firstOrNull;
  if (exe != null || !Platform.isWindows) return exe ?? found.firstOrNull;
  if (program == 'claude') {
    final bundled = bundledClaudeCode();
    if (bundled != null) return bundled;
  }
  return found
      .where((f) => const ['.cmd', '.bat'].contains(p.extension(f).toLowerCase()))
      .firstOrNull;
}

Future<List<String>> _where(String program) async {
  try {
    final r = await Process.run(Platform.isWindows ? 'where' : 'which', [program]);
    if (r.exitCode != 0) return const [];
    return [
      for (final l in '${r.stdout}'.split(RegExp(r'\r?\n')))
        if (l.trim().isNotEmpty) l.trim(),
    ];
  } catch (_) {
    return const [];
  }
}

/// Newest `claude.exe` the Claude desktop app installed
/// (`%LOCALAPPDATA%\Claude-Data\claude_*\claude-code\<version>\…`,
/// `%APPDATA%\Claude\claude-code\<version>\`), or null.
String? bundledClaudeCode({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final roots = <Directory>[
    if (env['LOCALAPPDATA'] case final local?)
      for (final d in _dirs(Directory(p.join(local, 'Claude-Data'))))
        Directory(p.join(d.path, 'claude-code')),
    if (env['APPDATA'] case final roaming?) Directory(p.join(roaming, 'Claude', 'claude-code')),
  ];
  File? best;
  for (final root in roots) {
    for (final version in _dirs(root)) {
      for (final dir in [version, ..._dirs(version)]) {
        final f = File(p.join(dir.path, 'claude.exe'));
        if (!f.existsSync()) continue;
        if (best == null || f.statSync().modified.isAfter(best.statSync().modified)) best = f;
      }
    }
  }
  return best?.path;
}

List<Directory> _dirs(Directory d) {
  try {
    return d.listSync().whereType<Directory>().toList();
  } catch (_) {
    return const [];
  }
}

/// What a command-line agent reports while it works.
sealed class CliEvent {
  const CliEvent();
}

class CliText extends CliEvent {
  const CliText(this.text, {this.delta = false});
  final String text;

  /// A piece of the same message (streamed), not a new paragraph.
  final bool delta;
}

/// A tool step (`Read lib/main.dart`, `Bash flutter analyze`).
class CliTool extends CliEvent {
  const CliTool(this.kind, this.target);

  /// `read` | `edit` | `search` | `command` | `other`.
  final String kind;
  final String target;
}

class CliFinished extends CliEvent {
  const CliFinished({this.cost, this.sessionId, this.error});
  final double? cost;
  final String? sessionId;
  final String? error;
}

/// Extra instructions for the command-line agents (kept short: tokens).
String cliSystemPrompt({required bool flutterFlow}) =>
    'You are editing a Flutter project open in the Flutteryx visual editor. '
    'Work only inside the current folder; never read or write outside it. '
    'Keep pages and components editable: follow .flutteryx/GUIDE.md (or CLAUDE.md/AGENTS.md) '
    'and run .flutteryx/check.cmd after changing Dart files under lib/. '
    '${flutterFlow ? 'This project came from FlutterFlow; keep its conventions. ' : ''}'
    'Answer in the language the user writes in, briefly.';

/// True when [id] looks like a CLI session id (a UUID). The id is stored in
/// the project's chat.json, so anything else is dropped: on Windows a .cmd
/// shim runs through cmd.exe, where & or | would start another command.
bool isCliSessionId(String id) =>
    RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(id);

/// Command line for [engine]; the prompt goes on stdin (no shell quoting).
List<String> cliArguments(
  AiEngine engine, {
  required String root,
  required bool flutterFlow,
  String? resume,
  String? model,
  String? effort,
}) {
  final m = (model ?? '').trim(), e = (effort ?? '').trim();
  return switch (engine) {
    AiEngine.claudeCode => [
      if (m.isNotEmpty) ...['--model', m],
      if (e.isNotEmpty) ...['--effort', e],
      '-p',
      '--output-format',
      'stream-json',
      '--verbose',
      '--permission-mode',
      'acceptEdits',
      '--allowedTools',
      'Read,Edit,MultiEdit,Write,Glob,Grep,LS,TodoWrite,'
          'Bash(flutter analyze:*),Bash(dart format:*),Bash(flutter pub get:*),'
          r'Bash(.flutteryx\check.cmd:*),Bash(.flutteryx/check.cmd:*)',
      '--disallowedTools',
      'WebFetch,WebSearch',
      '--append-system-prompt',
      cliSystemPrompt(flutterFlow: flutterFlow),
      if (resume != null && isCliSessionId(resume)) ...['--resume', resume],
    ],
    AiEngine.codex => [
      'exec',
      if (m.isNotEmpty) ...['-m', m],
      if (e.isNotEmpty) ...['-c', 'model_reasoning_effort=$e'],
      '--json',
      '--sandbox',
      'workspace-write',
      '--skip-git-repo-check',
      // No `-C root`: the process already runs in root, and a folder name
      // with & or | would reach cmd.exe unescaped through a .cmd shim.
      '-',
    ],
    // Prompt on stdin; edits approved, other tools follow the CLI's policy.
    AiEngine.gemini => [
      if (m.isNotEmpty) ...['-m', m],
      '--output-format',
      'stream-json',
      '--approval-mode',
      'auto_edit',
    ],
    AiEngine.openRouter || AiEngine.api => const [],
  };
}

/// Parses one stdout line of [engine] (stream-json / --json). Unknown or
/// non-JSON lines give nothing.
List<CliEvent> parseCliLine(AiEngine engine, String line) {
  final Object? json;
  try {
    json = jsonDecode(line);
  } on FormatException {
    return const [];
  }
  if (json is! Map) return const [];
  return switch (engine) {
    AiEngine.claudeCode => _claude(json),
    AiEngine.gemini => _gemini(json),
    _ => _codex(json),
  };
}

List<CliEvent> _claude(Map json) {
  switch (json['type']) {
    case 'assistant':
      final content = (json['message'] as Map?)?['content'];
      if (content is! List) return const [];
      return [
        for (final c in content.whereType<Map>())
          if (c['type'] == 'text' && '${c['text'] ?? ''}'.trim().isNotEmpty)
            CliText('${c['text']}')
          else if (c['type'] == 'tool_use')
            _claudeTool('${c['name']}', (c['input'] as Map?) ?? const {}),
      ];
    case 'result':
      final error = json['is_error'] == true || '${json['subtype']}'.startsWith('error');
      return [
        CliFinished(
          cost: (json['total_cost_usd'] as num?)?.toDouble(),
          sessionId: json['session_id'] as String?,
          error: error ? '${json['result'] ?? json['subtype']}' : null,
        ),
      ];
  }
  return const [];
}

CliTool _claudeTool(String name, Map input) {
  final target =
      '${input['file_path'] ?? input['path'] ?? input['pattern'] ?? input['command'] ?? ''}';
  return CliTool(switch (name) {
    'Read' || 'LS' => 'read',
    'Edit' || 'MultiEdit' || 'Write' => 'edit',
    'Glob' || 'Grep' => 'search',
    'Bash' => 'command',
    _ => 'other',
  }, target);
}

List<CliEvent> _gemini(Map json) {
  switch (json['type']) {
    case 'message' when json['role'] == 'assistant':
      final text = '${json['content'] ?? ''}';
      return text.isEmpty ? const [] : [CliText(text, delta: json['delta'] == true)];
    case 'tool_use':
      final params = (json['parameters'] as Map?) ?? const {};
      final target =
          '${params['file_path'] ?? params['absolute_path'] ?? params['path'] ?? params['pattern'] ?? params['command'] ?? ''}';
      final name = '${json['tool_name'] ?? ''}';
      return [
        CliTool(switch (name) {
          'read_file' || 'read_many_files' || 'list_directory' => 'read',
          'write_file' || 'replace' || 'edit' => 'edit',
          'glob' || 'search_file_content' || 'grep' => 'search',
          'run_shell_command' => 'command',
          _ => 'other',
        }, target),
      ];
    case 'result':
      final ok = json['status'] == null || json['status'] == 'success';
      return [
        CliFinished(error: ok ? null : '${(json['error'] as Map?)?['message'] ?? json['status']}'),
      ];
    case 'error':
      return [CliFinished(error: '${json['message'] ?? 'error'}')];
  }
  return const [];
}

List<CliEvent> _codex(Map json) {
  // Older builds wrap everything in {"msg": {...}}.
  final msg = json['msg'];
  if (msg is Map) {
    return switch (msg['type']) {
      'agent_message' => [CliText('${msg['message'] ?? ''}')],
      'exec_command_begin' => [CliTool('command', (msg['command'] as List?)?.join(' ') ?? '')],
      'task_complete' => [const CliFinished()],
      'error' => [CliFinished(error: '${msg['message'] ?? 'error'}')],
      _ => const [],
    };
  }
  switch (json['type']) {
    case 'item.completed' || 'item.started':
      final item = json['item'];
      if (item is! Map) return const [];
      final started = json['type'] == 'item.started';
      return switch (item['type']) {
        'agent_message' when !started => [CliText('${item['text'] ?? ''}')],
        'command_execution' when started => [CliTool('command', '${item['command'] ?? ''}')],
        'file_change' when !started => [
          for (final c in (item['changes'] as List?)?.whereType<Map>() ?? const <Map>[])
            CliTool('edit', '${c['path'] ?? ''}'),
        ],
        _ => const [],
      };
    case 'thread.started':
      return const [];
    case 'turn.completed':
      return [const CliFinished()];
    case 'turn.failed':
      return [CliFinished(error: '${(json['error'] as Map?)?['message'] ?? 'error'}')];
    case 'error':
      return [CliFinished(error: '${json['message'] ?? 'error'}')];
  }
  return const [];
}

/// Runs one request through a command-line agent in the project folder.
class CliRun {
  CliRun._(this._process, this.events);

  final Process _process;
  final Stream<CliEvent> events;

  static Future<CliRun> start({
    required AiEngine engine,
    required String executable,
    required String root,
    required String prompt,
    required bool flutterFlow,
    String? resume,
    String? model,
    String? effort,
  }) async {
    final process = await Process.start(
      executable,
      cliArguments(
        engine,
        root: root,
        flutterFlow: flutterFlow,
        resume: resume,
        model: model,
        effort: effort,
      ),
      workingDirectory: root,
      runInShell: Platform.isWindows && p.extension(executable).toLowerCase() != '.exe',
      environment: const {'NO_COLOR': '1'},
    );
    process.stdin.add(utf8.encode(prompt));
    await process.stdin.close();
    final controller = StreamController<CliEvent>();
    final err = StringBuffer();
    var finished = false;
    process.stderr.transform(utf8.decoder).listen(err.write);
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            for (final e in parseCliLine(engine, line)) {
              if (e is CliFinished) finished = true;
              controller.add(e);
            }
          },
          onDone: () async {
            final code = await process.exitCode;
            if (!finished) {
              final tail = '$err'.trim();
              controller.add(
                CliFinished(
                  error: code == 0
                      ? null
                      : (tail.isEmpty ? 'exit code $code' : trimOutput(tail, maxChars: 1500)),
                ),
              );
            }
            await controller.close();
          },
        );
    return CliRun._(process, controller.stream);
  }

  /// Stops the agent and everything it started.
  void stop() {
    if (Platform.isWindows) {
      Process.runSync('taskkill', ['/PID', '${_process.pid}', '/T', '/F']);
    } else {
      _process.kill();
    }
  }
}

/// Contents of the project's files before a command-line task, to find what
/// it changed and put it back (Desfazer). Generated folders are skipped and
/// files over 4 MB are not kept.
class ProjectSnapshot {
  ProjectSnapshot._(this.root, this._files);

  final String root;
  final Map<String, List<int>> _files;

  static ProjectSnapshot take(String root) {
    final box = Sandbox(root);
    final files = <String, List<int>>{};
    var total = 0;
    for (final f in box.files(box.root)) {
      try {
        final len = f.lengthSync();
        if (len > 4 << 20 || total + len > 300 << 20) continue;
        files[p.normalize(f.path)] = f.readAsBytesSync();
        total += len;
      } catch (_) {}
    }
    return ProjectSnapshot._(box.root, files);
  }

  /// Changed files: absolute path → contents before (null = new file).
  Map<String, List<int>?> changes() {
    final box = Sandbox(root);
    final out = <String, List<int>?>{};
    final seen = <String>{};
    for (final f in box.files(box.root)) {
      final path = p.normalize(f.path);
      seen.add(path);
      final before = _files[path];
      try {
        if (before == null) {
          if (f.lengthSync() <= 4 << 20) out[path] = null;
        } else if (!_same(before, f.readAsBytesSync())) {
          out[path] = before;
        }
      } catch (_) {}
    }
    for (final e in _files.entries) {
      if (!seen.contains(e.key)) out[e.key] = e.value; // deleted
    }
    return out;
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Puts files back as they were ([before] null = the file did not exist).
void restoreFiles(Map<String, List<int>?> before) {
  for (final e in before.entries) {
    final f = File(e.key);
    try {
      if (e.value == null) {
        if (f.existsSync()) f.deleteSync();
      } else {
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync(e.value!);
      }
    } catch (_) {}
  }
}
