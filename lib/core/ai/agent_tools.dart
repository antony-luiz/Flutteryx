import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../check/project_check.dart';
import 'openrouter.dart';
import 'sandbox.dart';

/// A file change the AI wants to make ([before] null = new file).
class AiEdit {
  const AiEdit(this.path, this.before, this.after);

  /// Relative to the project, with `/`.
  final String path;
  final String? before;
  final String after;
}

/// PowerShell commands the AI may run without asking even in "Editar
/// direto": one read-only command inside the project (no `;`, `|`, `&`, `$`,
/// redirection or path outside the project), such as listing or reading
/// files, `git status`/`diff` or `flutter analyze`. Anything else (a project
/// or web page could tell the AI to run it) is asked first.
bool isSafeShellCommand(String command) {
  final c = command.trim();
  if (c.isEmpty || RegExp(r'[;|&<>`$\r\n]').hasMatch(c)) return false;
  final words = c.split(RegExp(r'\s+'));
  // No drive, UNC, home or parent paths: the AI reads only the project.
  if (words.skip(1).any((w) => RegExp(r'''^["']?([a-zA-Z]:|\\\\|~)|\.\.''').hasMatch(w))) {
    return false;
  }
  final first = words.first.toLowerCase().replaceAll(RegExp(r'\.(exe|bat|cmd)$'), '');
  final second = words.length > 1 ? words[1].toLowerCase() : '';
  const readOnly = {
    'get-childitem',
    'ls',
    'dir',
    'gci',
    'get-content',
    'cat',
    'type',
    'gc',
    'select-string',
    'sls',
    'test-path',
    'get-location',
    'pwd',
    'get-item',
    'resolve-path',
  };
  if (readOnly.contains(first)) return true;
  if (first == 'git') return const {'status', 'diff', 'log', 'show', 'branch'}.contains(second);
  if (first == 'flutter' || first == 'dart') {
    return const {'analyze', '--version', 'doctor', 'devices'}.contains(second) ||
        (second == 'pub' && words.length > 2 && const {'deps', 'outdated'}.contains(words[2]));
  }
  return false;
}

/// Result of one tool call: the text for the model and whether it failed.
typedef ToolResult = ({String output, bool failed});

/// The tools the OpenRouter agent can call. Everything stays inside the
/// project folder ([Sandbox]); writes go through [approveEdit] and the
/// previous contents are kept in [originals] (Desfazer).
class AgentToolbox {
  AgentToolbox({
    required String root,
    required this.approveEdit,
    this.approveCommand,
    this.askEveryCommand = true,
    this.flutterExecutable,
    this.readConsole,
    this.maxOutputTokens = 2000,
    this.commandTimeout = const Duration(minutes: 3),
    this.buildTimeout = const Duration(minutes: 15),
  }) : sandbox = Sandbox(root);

  /// The editor's console (build, run and analyzer output), latest last.
  final String Function()? readConsole;
  final Duration buildTimeout;

  final Sandbox sandbox;

  /// Asks the user (or accepts at once in "Editar direto").
  final Future<bool> Function(AiEdit edit) approveEdit;

  /// Asks before a command that changes files (format, pub get); null = allow.
  final Future<bool> Function(String command)? approveCommand;

  /// false ("Editar direto"): only PowerShell commands that are not
  /// [isSafeShellCommand] are asked; true: every command is asked.
  final bool askEveryCommand;

  /// `flutter(.bat)` of the located SDK (commands are off without it).
  final String? flutterExecutable;
  final int maxOutputTokens;
  final Duration commandTimeout;

  /// Absolute path → contents before this task wrote it (null = did not exist).
  final originals = <String, String?>{};

  /// Files written in this task (relative), in order.
  final written = <String>[];

  Process? _running;
  bool _cancelled = false;

  int get _maxChars => maxOutputTokens * 4;

  void cancel() {
    _cancelled = true;
    _running?.kill();
  }

  static const specs = <ToolSpec>[
    ToolSpec(
      name: 'list_files',
      description: 'Lists files and folders of the project. Folders end with /.',
      parameters: {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Folder relative to the project. Default: root.',
          },
          'recursive': {'type': 'boolean', 'description': 'Include subfolders. Default: false.'},
        },
      },
    ),
    ToolSpec(
      name: 'read_file',
      description: 'Reads a text file. Use start_line/end_line to read only a part.',
      parameters: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'start_line': {'type': 'integer', 'description': 'First line (from 1).'},
          'end_line': {'type': 'integer', 'description': 'Last line (inclusive).'},
        },
        'required': ['path'],
      },
    ),
    ToolSpec(
      name: 'search',
      description: 'Searches text (or a regex) in the project files. Returns path:line: snippet.',
      parameters: {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
          'regex': {'type': 'boolean', 'description': 'Treat query as a regular expression.'},
          'path': {'type': 'string', 'description': 'Limit to a folder.'},
        },
        'required': ['query'],
      },
    ),
    ToolSpec(
      name: 'edit_file',
      description:
          'Replaces an exact snippet of an existing file. old_text must appear exactly once; '
          'include neighbouring lines to make it unique. The user may review the change.',
      parameters: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'old_text': {'type': 'string'},
          'new_text': {'type': 'string'},
          'replace_all': {
            'type': 'boolean',
            'description': 'Replace every occurrence of old_text in this file.',
          },
        },
        'required': ['path', 'old_text', 'new_text'],
      },
    ),
    ToolSpec(
      name: 'replace_in_files',
      description:
          'Mass edit: replaces every match of find (text, or a regex with regex: true) in the '
          'files under path (default lib), optionally only files whose name ends with '
          'file_suffix (e.g. ".dart"). Use it for the same change repeated in many places '
          '(colors, names, imports) instead of many edit_file calls. Returns how many changed.',
      parameters: {
        'type': 'object',
        'properties': {
          'find': {'type': 'string'},
          'replace': {
            'type': 'string',
            'description': r'Replacement; with regex, $1 $2 are the groups.',
          },
          'regex': {'type': 'boolean'},
          'path': {'type': 'string', 'description': 'File or folder. Default: lib.'},
          'file_suffix': {'type': 'string'},
        },
        'required': ['find', 'replace'],
      },
    ),
    ToolSpec(
      name: 'create_file',
      description:
          'Creates a file with its full content. Fails if it exists unless overwrite is true. '
          'The user may review the change.',
      parameters: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'content': {'type': 'string'},
          'overwrite': {'type': 'boolean'},
        },
        'required': ['path', 'content'],
      },
    ),
    ToolSpec(
      name: 'check_project',
      description:
          'Checks that pages and components still open in the Flutteryx visual editor '
          '(flutteryx-check). Run it after editing Dart files under lib/.',
      parameters: {
        'type': 'object',
        'properties': {
          'paths': {
            'type': 'array',
            'items': {'type': 'string'},
            'description': 'Files or folders. Default: lib.',
          },
        },
      },
    ),
    ToolSpec(
      name: 'run_command',
      description:
          'Runs a Flutter command in the project folder: analyze (flutter analyze: every '
          'error first, then warnings; infos only counted), format (dart format on a path, '
          'default lib), pub_get, build (flutter build for target: windows, apk, web; shows '
          'the errors of the build) or test (flutter test).',
      parameters: {
        'type': 'object',
        'properties': {
          'command': {
            'type': 'string',
            'enum': ['analyze', 'format', 'pub_get', 'build', 'test'],
          },
          'path': {'type': 'string', 'description': 'For format / test: file or folder.'},
          'target': {
            'type': 'string',
            'enum': ['windows', 'apk', 'web'],
            'description': 'For build. Default: windows.',
          },
        },
        'required': ['command'],
      },
    ),
    ToolSpec(
      name: 'run_shell',
      description:
          'Runs a PowerShell command in the project folder (git, dart, flutter with other '
          'flags, listing, copying files into the project). The user may be asked first. '
          'Output: stdout and stderr, errors first when long.',
      parameters: {
        'type': 'object',
        'properties': {
          'command': {'type': 'string'},
        },
        'required': ['command'],
      },
    ),
    ToolSpec(
      name: 'read_terminal',
      description:
          'Reads the console of the editor: the output of the last build, flutter run (with '
          'runtime errors and exceptions) and other commands the user ran in Flutteryx. Use it '
          'when the user mentions an error they saw.',
      parameters: {
        'type': 'object',
        'properties': {
          'lines': {'type': 'integer', 'description': 'Last lines to read. Default: 200.'},
        },
      },
    ),
  ];

  /// Short status for the chat ("Lendo lib/main.dart").
  static ({String kind, String target}) describe(ToolCall call) {
    Map<String, Object?> a;
    try {
      a = (jsonDecode(call.arguments) as Map).cast<String, Object?>();
    } catch (_) {
      a = const {};
    }
    final target = '${a['path'] ?? a['query'] ?? a['find'] ?? a['command'] ?? ''}';
    return (kind: call.name, target: target);
  }

  Future<ToolResult> run(ToolCall call) async {
    final Map<String, Object?> args;
    try {
      final decoded = jsonDecode(call.arguments.isEmpty ? '{}' : call.arguments);
      args = decoded is Map ? decoded.cast<String, Object?>() : const {};
    } on FormatException {
      return (output: 'Invalid JSON arguments.', failed: true);
    }
    try {
      final out = switch (call.name) {
        'list_files' => _list(args),
        'read_file' => _read(args),
        'search' => _search(args),
        'edit_file' => await _edit(args),
        'replace_in_files' => await _replaceAll(args),
        'run_shell' => await _shell(args),
        'read_terminal' => _terminal(args),
        'create_file' => await _create(args),
        'check_project' => _check(args),
        'run_command' => await _command(args),
        _ => throw _ToolError('Unknown tool ${call.name}.'),
      };
      return (output: trimOutput(out, maxChars: _maxChars), failed: false);
    } on OutsideProjectException catch (e) {
      return (output: '$e. Only the project folder is accessible.', failed: true);
    } on _ToolError catch (e) {
      return (output: e.message, failed: true);
    } on FileSystemException catch (e) {
      return (output: 'File error: ${e.message} ${e.path ?? ''}', failed: true);
    }
  }

  String _str(Map<String, Object?> a, String k) {
    final v = a[k];
    if (v is! String) throw _ToolError('Missing "$k".');
    return v;
  }

  String _list(Map<String, Object?> a) {
    final dir = sandbox.resolve('${a['path'] ?? ''}');
    if (!FileSystemEntity.isDirectorySync(dir)) throw _ToolError('Not a folder.');
    final out = <String>[];
    if (a['recursive'] == true) {
      for (final f in sandbox.files(dir)) {
        out.add(sandbox.relative(f.path));
        if (out.length >= 800) break;
      }
    } else {
      for (final e in Directory(dir).listSync()) {
        final name = p.basename(e.path);
        if (e is Directory) {
          if (aiIgnoredDirs.contains(name) || isAiPrivate(sandbox.relative(e.path))) continue;
          out.add('${sandbox.relative(e.path)}/');
        } else {
          out.add(sandbox.relative(e.path));
        }
      }
    }
    out.sort();
    return out.isEmpty ? '(empty)' : out.join('\n');
  }

  String _read(Map<String, Object?> a) {
    final path = sandbox.resolve(_str(a, 'path'));
    final file = File(path);
    if (!file.existsSync()) throw _ToolError('File not found.');
    final text = _readText(file) ?? (throw _ToolError('Not a text file.'));
    final lines = text.split('\n');
    final from = ((a['start_line'] as num?)?.toInt() ?? 1).clamp(1, lines.length);
    final to = ((a['end_line'] as num?)?.toInt() ?? lines.length).clamp(from, lines.length);
    final part = lines.sublist(from - 1, to).join('\n');
    // Whole files bigger than the budget: say how to read the rest.
    if (part.length > _maxChars && a['start_line'] == null) {
      final cut = part.substring(0, _maxChars - 200);
      final shown = '\n'.allMatches(cut).length + 1;
      return '$cut\n[file has ${lines.length} lines; showed 1-$shown. '
          'Use start_line/end_line for the rest.]';
    }
    return part;
  }

  String? _readText(File f) {
    final bytes = f.readAsBytesSync();
    if (bytes.take(8000).contains(0)) return null;
    try {
      return utf8.decode(bytes).replaceAll('\r\n', '\n');
    } on FormatException {
      return null;
    }
  }

  String _search(Map<String, Object?> a) {
    final query = _str(a, 'query');
    final RegExp re;
    try {
      re = a['regex'] == true
          ? RegExp(query, caseSensitive: false)
          : RegExp(RegExp.escape(query), caseSensitive: false);
    } on FormatException {
      throw _ToolError('Invalid regular expression.');
    }
    final hits = <String>[];
    for (final f in sandbox.files(sandbox.resolve('${a['path'] ?? ''}'))) {
      if (f.lengthSync() > 1 << 20) continue;
      final text = _readText(f);
      if (text == null) continue;
      final lines = text.split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (!re.hasMatch(lines[i])) continue;
        final l = lines[i].trim();
        hits.add(
          '${sandbox.relative(f.path)}:${i + 1}: ${l.length > 200 ? l.substring(0, 200) : l}',
        );
        if (hits.length >= 120) return '${hits.join('\n')}\n[more results cut; narrow the search]';
      }
    }
    return hits.isEmpty ? 'No results.' : hits.join('\n');
  }

  Future<String> _edit(Map<String, Object?> a) async {
    final path = sandbox.resolve(_str(a, 'path'));
    final file = File(path);
    if (!file.existsSync()) throw _ToolError('File not found; use create_file.');
    final raw = file.readAsStringSync();
    final crlf = raw.contains('\r\n');
    final text = raw.replaceAll('\r\n', '\n');
    final old = _str(a, 'old_text').replaceAll('\r\n', '\n');
    final neu = _str(a, 'new_text').replaceAll('\r\n', '\n');
    if (old.isEmpty) throw _ToolError('old_text is empty.');
    final count = old.allMatches(text).length;
    if (count == 0) {
      throw _ToolError('old_text not found. Read the file again and copy it exactly.');
    }
    final all = a['replace_all'] == true;
    if (count > 1 && !all) {
      throw _ToolError(
        'old_text appears $count times; include more lines, or set replace_all: true.',
      );
    }
    final after = all ? text.replaceAll(old, neu) : text.replaceFirst(old, neu);
    final saved = await _write(path, text, after, crlf: crlf);
    return all ? '$saved ($count replacements)' : saved;
  }

  Future<String> _replaceAll(Map<String, Object?> a) async {
    final find = _str(a, 'find');
    final replace = _str(a, 'replace');
    if (find.isEmpty) throw _ToolError('find is empty.');
    final RegExp re;
    try {
      re = a['regex'] == true ? RegExp(find, multiLine: true) : RegExp(RegExp.escape(find));
    } on FormatException {
      throw _ToolError('Invalid regular expression.');
    }
    final target = sandbox.resolve('${a['path'] ?? 'lib'}');
    final suffix = '${a['file_suffix'] ?? ''}';
    final files = FileSystemEntity.isFileSync(target) ? [File(target)] : sandbox.files(target);
    var total = 0;
    final changed = <String>[];
    for (final f in files) {
      if (suffix.isNotEmpty && !f.path.endsWith(suffix)) continue;
      if (f.lengthSync() > 2 << 20) continue;
      final text = _readText(f);
      if (text == null) continue;
      final crlf = f.readAsStringSync().contains('\r\n');
      final n = re.allMatches(text).length;
      if (n == 0) continue;
      final after = a['regex'] == true
          ? text.replaceAllMapped(
              re,
              (m) => replace.replaceAllMapped(
                RegExp(r'\$(\d+)'),
                (g) => m.group(int.parse(g[1]!)) ?? '',
              ),
            )
          : text.replaceAll(find, replace);
      if (after == text) continue;
      await _write(f.path, text, after, crlf: crlf);
      total += n;
      changed.add('${sandbox.relative(f.path)} ($n)');
    }
    if (changed.isEmpty) return 'No matches.';
    return 'Replaced $total in ${changed.length} file(s):\n${changed.join('\n')}';
  }

  /// flutter analyze output for the model: every error, then warnings, and
  /// infos only counted (thousands of lint hints would hide the errors).
  static String analyzeSummary(String out) {
    final lines = out.split('\n').map((l) => l.trimRight()).toList();
    bool sev(String l, String s) => l.trimLeft().startsWith('$s ') || l.contains(' $s - ');
    final errors = lines.where((l) => sev(l, 'error')).toList();
    final warnings = lines.where((l) => sev(l, 'warning')).toList();
    final infos = lines.where((l) => sev(l, 'info')).length;
    if (errors.isEmpty && warnings.isEmpty && infos == 0) return out;
    final b = StringBuffer(
      '${errors.length} error(s), ${warnings.length} warning(s), $infos info(s).\n',
    );
    if (errors.isNotEmpty) b.writeln('ERRORS:\n${errors.join('\n')}');
    if (warnings.isNotEmpty) {
      b.writeln('WARNINGS:\n${warnings.take(60).join('\n')}');
      if (warnings.length > 60) b.writeln('[${warnings.length - 60} more warnings]');
    }
    return b.toString();
  }

  /// Long output with its error lines kept (the end of a build is where
  /// they usually are).
  String _errorsFirst(String out) {
    if (out.length <= _maxChars) return out;
    final errs = out
        .split('\n')
        .where((l) => RegExp(r'error|exception|failed|FAILURE', caseSensitive: false).hasMatch(l))
        .take(120)
        .join('\n');
    final tail = out.substring(out.length - (_maxChars ~/ 2).clamp(0, out.length));
    return 'ERROR LINES:\n$errs\n\nEND OF OUTPUT:\n$tail';
  }

  Future<String> _shell(Map<String, Object?> a) async {
    final command = _str(a, 'command').trim();
    if (command.isEmpty) throw _ToolError('Empty command.');
    final ask = askEveryCommand || !isSafeShellCommand(command);
    if (ask && approveCommand != null && !await approveCommand!(command)) {
      throw _ToolError('The user declined "$command".');
    }
    final (code, out) = await _exec(
      Platform.isWindows ? 'powershell' : 'sh',
      Platform.isWindows ? ['-NoProfile', '-NonInteractive', '-Command', command] : ['-c', command],
      commandTimeout,
    );
    final text = _errorsFirst(out);
    return code == 0 ? text : 'Exited with $code:\n$text';
  }

  String _terminal(Map<String, Object?> a) {
    final read = readConsole;
    if (read == null) return 'The console is not available.';
    final n = ((a['lines'] as num?)?.toInt() ?? 200).clamp(1, 2000);
    final lines = read().split('\n');
    final tail = lines.skip(lines.length > n ? lines.length - n : 0).join('\n');
    return tail.trim().isEmpty ? '(console is empty)' : _errorsFirst(tail);
  }

  Future<(int, String)> _exec(String exe, List<String> args, Duration timeout) async {
    final proc = _running = await Process.start(
      exe,
      args,
      workingDirectory: sandbox.root,
      runInShell: Platform.isWindows,
    );
    final out = StringBuffer();
    final done = Future.wait([
      proc.stdout.transform(const Utf8Decoder(allowMalformed: true)).forEach(out.write),
      proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).forEach(out.write),
    ]);
    final code = await proc.exitCode.timeout(
      timeout,
      onTimeout: () {
        proc.kill();
        return -1;
      },
    );
    await done.timeout(const Duration(seconds: 2), onTimeout: () => []);
    _running = null;
    return (code, '$out');
  }

  Future<String> _create(Map<String, Object?> a) async {
    final path = sandbox.resolve(_str(a, 'path'));
    final file = File(path);
    final exists = file.existsSync();
    if (exists && a['overwrite'] != true) {
      throw _ToolError('File exists; use edit_file or overwrite: true.');
    }
    final before = exists ? file.readAsStringSync().replaceAll('\r\n', '\n') : null;
    return _write(path, before, _str(a, 'content').replaceAll('\r\n', '\n'));
  }

  Future<String> _write(String path, String? before, String after, {bool crlf = false}) async {
    final rel = sandbox.relative(path);
    if (_cancelled) throw _ToolError('Stopped by the user.');
    if (!await approveEdit(AiEdit(rel, before, after))) {
      throw _ToolError('The user rejected this change. Do not repeat it; ask what they prefer.');
    }
    final file = File(path);
    if (!originals.containsKey(path)) {
      originals[path] = file.existsSync() ? file.readAsStringSync() : null;
    }
    await file.parent.create(recursive: true);
    await file.writeAsString(crlf ? after.replaceAll('\n', '\r\n') : after);
    if (!written.contains(rel)) written.add(rel);
    return 'Saved $rel.';
  }

  String _check(Map<String, Object?> a) {
    final paths = [for (final x in (a['paths'] as List?) ?? const []) sandbox.resolve('$x')];
    final report = checkPaths(paths.isEmpty ? [p.join(sandbox.root, 'lib')] : paths);
    return report.summary();
  }

  Future<String> _command(Map<String, Object?> a) async {
    final flutter = flutterExecutable;
    if (flutter == null) throw _ToolError('Flutter SDK not found; commands are unavailable.');
    final command = _str(a, 'command');
    final dart = p.join(p.dirname(flutter), Platform.isWindows ? 'dart.bat' : 'dart');
    final target = '${a['target'] ?? 'windows'}';
    final (exe, args) = switch (command) {
      'analyze' => (flutter, ['analyze', '--no-pub']),
      'pub_get' => (flutter, ['pub', 'get']),
      'format' => (dart, ['format', sandbox.relative(sandbox.resolve('${a['path'] ?? 'lib'}'))]),
      'build' => (
        flutter,
        [
          'build',
          const {'windows', 'apk', 'web'}.contains(target) ? target : 'windows',
          '--debug',
        ],
      ),
      'test' => (
        flutter,
        ['test', if (a['path'] != null) sandbox.relative(sandbox.resolve('${a['path']}'))],
      ),
      _ => throw _ToolError('Unknown command; use analyze, format, pub_get, build or test.'),
    };
    final label = '${p.basenameWithoutExtension(exe)} ${args.join(' ')}';
    if (command != 'analyze' &&
        askEveryCommand &&
        approveCommand != null &&
        !await approveCommand!(label)) {
      throw _ToolError('The user declined "$label".');
    }
    final (code, out) = await _exec(
      exe,
      args,
      command == 'build' || command == 'test' ? buildTimeout : commandTimeout,
    );
    // Analyze: the errors whole, whatever the number of hints.
    final shown = command == 'analyze' ? analyzeSummary(out) : _errorsFirst(out);
    if (code != 0) throw _ToolError('$label exited with $code:\n$shown');
    return '$label: OK\n$shown';
  }

  /// Puts every file this task wrote back as it was (Desfazer).
  static void restore(Map<String, String?> originals) {
    for (final e in originals.entries) {
      final f = File(e.key);
      try {
        if (e.value == null) {
          if (f.existsSync()) f.deleteSync();
        } else {
          f.parent.createSync(recursive: true);
          f.writeAsStringSync(e.value!);
        }
      } catch (_) {}
    }
  }
}

class _ToolError implements Exception {
  _ToolError(this.message);
  final String message;
}
