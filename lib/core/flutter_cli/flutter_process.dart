import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../terminal/conpty.dart' show PtyProcess;
import '../toolchain/toolchain.dart';
import 'flutter_sdk.dart';

import '../../app/i18n.dart';

enum LogLevel { info, warning, error, success, command }

/// A console line, with an optional `file.dart:line` link.
class LogLine {
  LogLine(this.text, this.level, {this.fromApp = false}) : at = DateTime.now() {
    final m = _fileRef.firstMatch(text);
    if (m != null) {
      fileRef = m.group(1);
      line = int.tryParse(m.group(2)!);
      column = m.group(3) == null ? null : int.tryParse(m.group(3)!);
    }
  }

  final String text;
  final LogLevel level;

  /// Printed by the running app itself (not by the Flutter tool).
  final bool fromApp;
  final DateTime at;
  String? fileRef;
  int? line;
  int? column;

  static final _fileRef = RegExp(r'((?:[A-Za-z]:)?[\w\\/.\-À-ÿ ]*?[\w\-]+\.dart):(\d+)(?::(\d+))?');

  static LogLevel classify(String line) {
    final l = line.toLowerCase();
    if (l.contains('error') ||
        l.contains('exception') ||
        l.contains('failed') ||
        l.startsWith('e/')) {
      return LogLevel.error;
    }
    if (l.contains('warning') || l.contains('warn ') || l.startsWith('w/')) {
      return LogLevel.warning;
    }
    if (l.contains('reloaded') ||
        l.contains('restarted') ||
        l.startsWith('√') ||
        l.contains('built ') ||
        l.contains('✓')) {
      return LogLevel.success;
    }
    return LogLevel.info;
  }
}

/// Translates common failures into a clear pt-BR hint.
String? friendlyError(String text) {
  final l = text.toLowerCase();
  if (l.contains('unable to locate android sdk') ||
      l.contains('no android sdk found') ||
      l.contains('android_home')) {
    return tr('Android SDK não encontrado. Instale o Android Studio ou configure ANDROID_HOME.');
  }
  if (l.contains('unable to find suitable visual studio') ||
      l.contains('visual studio toolchain')) {
    return tr(
      'Visual Studio (C++ desktop) não encontrado — necessário para compilar para Windows.',
    );
  }
  if (l.contains('no supported devices') || l.contains('no devices found')) {
    return tr('Nenhum dispositivo disponível. Conecte um aparelho ou escolha Windows/Chrome.');
  }
  if (l.contains('license') && l.contains('android sdk')) {
    return tr('Aceite as licenças do Android com: flutter doctor --android-licenses');
  }
  if (l.contains('pub get failed') || l.contains('version solving failed')) {
    return tr('Falha ao resolver dependências (pub get). Veja o pubspec.yaml.');
  }
  return null;
}

/// Device reported by `flutter devices --machine`.
class FlutterDevice {
  const FlutterDevice(this.id, this.name, this.platform, {this.emulator = false});
  final String id;
  final String name;
  final String platform;
  final bool emulator;

  static const webServer = FlutterDevice('web-server', 'Web Server', 'web-javascript');
}

/// Tracks every child process so they can be killed on exit.
class ProcessRegistry {
  ProcessRegistry._();
  static final instance = ProcessRegistry._();
  final _pids = <int>{};

  void add(int pid) => _pids.add(pid);
  void remove(int pid) => _pids.remove(pid);
  Set<int> get pids => {..._pids};

  /// Kills the whole tree of every tracked process (so no `dart` orphans),
  /// and the terminal's consoles.
  Future<void> killAll() async {
    if (Platform.isWindows) PtyProcess.killAll();
    for (final pid in pids) {
      await killTree(pid);
    }
    _pids.clear();
  }
}

Future<void> killTree(int pid) async {
  try {
    if (Platform.isWindows) {
      await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
    } else {
      Process.killPid(pid, ProcessSignal.sigkill);
    }
  } catch (_) {}
  ProcessRegistry.instance.remove(pid);
}

/// All descendant process ids of [pid] (Windows), via CIM.
Future<List<int>> descendantPids(int pid) async {
  if (!Platform.isWindows) return const [];
  try {
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      'Get-CimInstance Win32_Process | ForEach-Object { "\$(\$_.ProcessId) \$(\$_.ParentProcessId)" }',
    ]);
    final children = <int, List<int>>{};
    for (final line in LineSplitter.split(r.stdout as String)) {
      final parts = line.trim().split(' ');
      if (parts.length != 2) continue;
      final id = int.tryParse(parts[0]), parent = int.tryParse(parts[1]);
      if (id == null || parent == null || id == parent) continue;
      (children[parent] ??= []).add(id);
    }
    final out = <int>[];
    void walk(int p) {
      for (final c in children[p] ?? const <int>[]) {
        if (out.contains(c)) continue;
        out.add(c);
        walk(c);
      }
    }

    walk(pid);
    return out;
  } catch (_) {
    return const [];
  }
}

/// Whether [pid] still runs. Asynchronous: a synchronous `tasklist` froze
/// the editor while "Parar" waited for the app to close.
Future<bool> _alive(int pid) async {
  try {
    final r = await Process.run('tasklist', ['/FI', 'PID eq $pid', '/NH']);
    return (r.stdout as String).contains(' $pid ');
  } catch (_) {
    return false;
  }
}

/// Runs flutter commands for one project.
class FlutterCli {
  FlutterCli(this.sdk, this.projectRoot);

  final FlutterSdk sdk;
  final String projectRoot;

  /// Starts `flutter <args>` (or `dart <args>` when [dart]) streaming merged
  /// output lines to [onLine].
  Future<Process> start(
    List<String> args,
    void Function(LogLine) onLine, {
    String? workingDirectory,
    bool dart = false,
    String? executable,
  }) async {
    final name = executable ?? (dart ? 'dart' : 'flutter');
    onLine(LogLine('> $name ${args.join(' ')}', LogLevel.command));
    final proc = await Process.start(
      executable ??
          (dart
              ? p.join(sdk.root, 'bin', Platform.isWindows ? 'dart.bat' : 'dart')
              : sdk.flutterExecutable),
      args,
      workingDirectory: workingDirectory ?? projectRoot,
      runInShell: true,
      environment: toolEnvironment(extra: const {'PUB_ENVIRONMENT': 'flutteryx'}),
    );
    ProcessRegistry.instance.add(proc.pid);
    void pipe(Stream<List<int>> s) {
      s.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen((
        l,
      ) {
        if (l.trim().isEmpty) return;
        onLine(LogLine(l, LogLine.classify(l)));
        final hint = friendlyError(l);
        if (hint != null) onLine(LogLine('⚠ $hint', LogLevel.warning));
      });
    }

    pipe(proc.stdout);
    pipe(proc.stderr);
    unawaited(proc.exitCode.then((_) => ProcessRegistry.instance.remove(proc.pid)));
    return proc;
  }

  /// Runs a command to completion; returns the exit code.
  Future<int> run(
    List<String> args,
    void Function(LogLine) onLine, {
    String? workingDirectory,
    bool dart = false,
    String? executable,
  }) async {
    final proc = await start(
      args,
      onLine,
      workingDirectory: workingDirectory,
      dart: dart,
      executable: executable,
    );
    final code = await proc.exitCode;
    onLine(
      LogLine(
        code == 0
            ? trf('✓ Concluído ({0} {1})', [executable ?? (dart ? 'dart' : 'flutter'), args.first])
            : trf('✗ Falhou (código {0})', [code]),
        code == 0 ? LogLevel.success : LogLevel.error,
      ),
    );
    return code;
  }

  Future<List<FlutterDevice>> devices() async {
    try {
      final r = await Process.run(
        sdk.flutterExecutable,
        ['devices', '--machine'],
        workingDirectory: projectRoot,
        runInShell: true,
        environment: toolEnvironment(),
        stdoutEncoding: utf8,
      );
      final out = r.stdout as String;
      final start = out.indexOf('[');
      if (start < 0) return [FlutterDevice.webServer];
      final list = jsonDecode(out.substring(start)) as List;
      return [
        for (final d in list.whereType<Map>())
          FlutterDevice(
            d['id'] as String,
            d['name'] as String,
            d['targetPlatform'] as String? ?? '',
            emulator: d['emulator'] == true,
          ),
        FlutterDevice.webServer,
      ];
    } catch (_) {
      return [FlutterDevice.webServer];
    }
  }

  /// Android emulators installed (`flutter emulators`).
  Future<List<FlutterEmulator>> emulators() async {
    try {
      final r = await Process.run(
        sdk.flutterExecutable,
        ['emulators'],
        workingDirectory: projectRoot,
        runInShell: true,
        environment: toolEnvironment(),
      );
      return parseEmulators('${r.stdout}');
    } catch (_) {
      return const [];
    }
  }

  static const builds = <String, List<String>>{
    'apk': ['build', 'apk', '--release'],
    'appbundle': ['build', 'appbundle', '--release'],
    'windows': ['build', 'windows', '--release'],
    'web': ['build', 'web', '--release'],
  };

  String buildOutputDir(String target) => switch (target) {
    'apk' => p.join(projectRoot, 'build', 'app', 'outputs', 'flutter-apk'),
    'appbundle' => p.join(projectRoot, 'build', 'app', 'outputs', 'bundle', 'release'),
    'windows' => p.join(projectRoot, 'build', 'windows', 'x64', 'runner', 'Release'),
    'web' => p.join(projectRoot, 'build', 'web'),
    _ => p.join(projectRoot, 'build'),
  };
}

enum RunState { idle, starting, running, reloading, stopping }

/// A `flutter run` session with hot reload / restart via stdin.
class RunSession {
  RunSession(
    this.cli,
    this.device,
    this.onLine,
    this.onState, {
    this.extraArgs = const [],
    this.onUrl,
    this.onReloaded,
    this.onVmService,
    this.onDevTools,
  });

  /// The Dart VM Service address (`http://127.0.0.1:1234/abc=/`), for the
  /// debugger.
  final void Function(String uri)? onVmService;

  /// The DevTools page `flutter run` serves for the app.
  final void Function(String url)? onDevTools;

  final FlutterCli cli;
  final FlutterDevice device;
  final void Function(LogLine) onLine;
  final void Function(RunState) onState;

  /// More `flutter run` arguments (`--web-port=…`).
  final List<String> extraArgs;

  /// Where a web app is served (`http://127.0.0.1:5123`), once known.
  final void Function(String url)? onUrl;

  /// A reload or restart finished (a page showing the app may refresh).
  final void Function()? onReloaded;
  Process? _proc;
  RunState state = RunState.idle;

  /// The app got running at least once (it did not fail while starting).
  bool everRunning = false;

  /// [stop] was asked: the exit is not a failure.
  bool stopRequested = false;

  /// How `flutter run` ended (null while it runs).
  int? exitCode;

  void _set(RunState s) {
    state = s;
    if (s == RunState.running) everRunning = true;
    onState(s);
  }

  Future<void> start() async {
    _set(RunState.starting);
    _proc = await cli.start(['run', '-d', device.id, ...extraArgs], (l) {
      onLine(l);
      final t = l.text;
      final url = servedUrlOf(t);
      if (url != null) onUrl?.call(url);
      final vm = vmServiceUrlOf(t);
      if (vm != null) onVmService?.call(vm);
      final dt = devToolsUrlOf(t);
      if (dt != null) onDevTools?.call(dt);
      if (t.contains('Flutter run key commands') ||
          t.contains('is available at') ||
          t.contains('is being served at') ||
          t.contains('To hot reload')) {
        _set(RunState.running);
      } else if (t.contains('Reloaded') ||
          t.contains('Restarted') ||
          t.contains('Recompile complete')) {
        _set(RunState.running);
        // A web page with no debug connection is told to refresh itself.
        if (t.contains('Recompile complete') || t.contains('requires refresh')) {
          onReloaded?.call();
        }
      }
    });
    unawaited(
      _proc!.exitCode.then((code) {
        onLine(
          LogLine(
            trf('Aplicativo encerrado (código {0}).', [code]),
            code == 0 ? LogLevel.info : LogLevel.warning,
          ),
        );
        exitCode = code;
        _proc = null;
        _set(RunState.idle);
      }),
    );
  }

  bool get isActive => _proc != null;

  /// Types [text] into `flutter run` (its key commands, or input for the
  /// app), from the terminal panel.
  void send(String text) => _send(text);

  void _send(String key) {
    try {
      _proc?.stdin.write(key);
    } catch (_) {}
  }

  void hotReload() {
    if (state != RunState.running) return;
    _set(RunState.reloading);
    _send('r');
  }

  void hotRestart() {
    if (state != RunState.running) return;
    _set(RunState.reloading);
    _send('R');
  }

  /// `q`, then `taskkill /T /F` after 3 s. Descendants (the app itself,
  /// dart processes) are captured first and killed if they outlive the
  /// tool, so nothing is left behind.
  Future<void> stop() async {
    final proc = _proc;
    if (proc == null) return;
    stopRequested = true;
    _set(RunState.stopping);
    final tree = await descendantPids(proc.pid);
    _send('q');
    final done = await proc.exitCode.timeout(const Duration(seconds: 3), onTimeout: () => -999);
    if (done == -999) await killTree(proc.pid);
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    for (final pid in tree) {
      while (await _alive(pid) && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (await _alive(pid)) await killTree(pid);
    }
    _proc = null;
    _set(RunState.idle);
  }
}

/// The address `flutter run -d web-server` serves the app at, from one of
/// its lines (`lib/main.dart is being served at http://127.0.0.1:5123`).
String? servedUrlOf(String line) =>
    RegExp(r'is being served at (https?://\S+)').firstMatch(line)?[1];

/// An emulator `flutter emulators` lists.
class FlutterEmulator {
  const FlutterEmulator(this.id, this.name, this.platform);
  final String id;
  final String name;
  final String platform;
}

/// The emulators of `flutter emulators` output
/// (`Pixel_7_API_34 • Pixel 7 API 34 • Google • android`).
List<FlutterEmulator> parseEmulators(String output) => [
  for (final line in output.split('\n'))
    if (line.split('•').length >= 4)
      if (line.split('•').map((x) => x.trim()).toList() case final p when p.first != 'Id')
        FlutterEmulator(p[0], p[1], p[3]),
];

/// The VM Service address in a `flutter run` line.
String? vmServiceUrlOf(String line) {
  if (!line.contains('VM Service') || !line.contains('available at')) return null;
  return RegExp(r'(https?://\S+)').firstMatch(line)?.group(1);
}

/// The DevTools address in a `flutter run` line.
String? devToolsUrlOf(String line) {
  if (!line.contains('DevTools') || !line.contains('available at')) return null;
  return RegExp(r'(https?://\S+)').firstMatch(line)?.group(1);
}
