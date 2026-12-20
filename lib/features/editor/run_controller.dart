import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../core/app_state/app_state_codec.dart';
import '../../core/flutter_cli/debug_entry.dart';
import '../../core/flutter_cli/flutter_process.dart';
import '../../core/project/app_config.dart';
import '../../core/project/build_options.dart';
import '../../core/toolchain/toolchain.dart' show ensureAdb;
import '../console/console_model.dart';
import '../flutter_sdk/project_sdk.dart';
import 'editor_controller.dart';

class RunUiState {
  const RunUiState({
    this.devices = const [],
    this.device,
    this.state = RunState.idle,
    this.busy,
    this.lastBuildDir,
    this.loadingDevices = false,
    this.buildCount = 0,
    this.lastBuildOk = false,
    this.lastBuildTarget,
    this.embedded = true,
    this.runInside = true,
    this.webUrl,
    this.reloads = 0,
    this.appLog = const [],
    this.emulators = const [],
    this.startFailed = false,
    this.vmServiceUri,
    this.devToolsUrl,
  });

  /// The running app's Dart VM Service (debugger), when `flutter run` gave one.
  final String? vmServiceUri;

  /// The running app's DevTools page.
  final String? devToolsUrl;

  /// The last run stopped before the app opened, even after one retry
  /// (why is in the log).
  final bool startFailed;

  /// Android emulators installed on this computer.
  final List<FlutterEmulator> emulators;

  /// The app runs inside the editor (Depurar tab) as a web page.
  final bool embedded;

  /// "Onde" of the Depurar tab: inside the editor, or [device] outside.
  final bool runInside;

  /// Where that page is served, once `flutter run` says so.
  final String? webUrl;

  /// Reloads and restarts finished (the embedded page refreshes on each).
  final int reloads;

  /// What the running app printed (the Depurar tab's side panel).
  final List<LogLine> appLog;

  /// Builds that ended (the "build pronto" notice listens to it).
  final int buildCount;
  final bool lastBuildOk;
  final String? lastBuildTarget;

  final List<FlutterDevice> devices;
  final FlutterDevice? device;
  final RunState state;

  /// Label of a running one-shot command (build, pub get...).
  final String? busy;
  final String? lastBuildDir;
  final bool loadingDevices;

  RunUiState copyWith({
    List<FlutterDevice>? devices,
    FlutterDevice? device,
    RunState? state,
    String? busy,
    bool clearBusy = false,
    String? lastBuildDir,
    bool? loadingDevices,
    int? buildCount,
    bool? lastBuildOk,
    String? lastBuildTarget,
    bool? embedded,
    bool? runInside,
    String? webUrl,
    bool clearWebUrl = false,
    int? reloads,
    List<LogLine>? appLog,
    List<FlutterEmulator>? emulators,
    bool? startFailed,
    String? vmServiceUri,
    String? devToolsUrl,
    bool clearDebug = false,
  }) => RunUiState(
    vmServiceUri: clearDebug ? null : (vmServiceUri ?? this.vmServiceUri),
    devToolsUrl: clearDebug ? null : (devToolsUrl ?? this.devToolsUrl),
    startFailed: startFailed ?? this.startFailed,
    emulators: emulators ?? this.emulators,
    embedded: embedded ?? this.embedded,
    runInside: runInside ?? this.runInside,
    webUrl: clearWebUrl ? null : (webUrl ?? this.webUrl),
    reloads: reloads ?? this.reloads,
    appLog: appLog ?? this.appLog,
    buildCount: buildCount ?? this.buildCount,
    lastBuildOk: lastBuildOk ?? this.lastBuildOk,
    lastBuildTarget: lastBuildTarget ?? this.lastBuildTarget,
    devices: devices ?? this.devices,
    device: device ?? this.device,
    state: state ?? this.state,
    busy: clearBusy ? null : (busy ?? this.busy),
    lastBuildDir: lastBuildDir ?? this.lastBuildDir,
    loadingDevices: loadingDevices ?? this.loadingDevices,
  );
}

class RunController extends Notifier<RunUiState> {
  RunSession? _session;

  ConsoleModel get _console => ref.read(consoleProvider);

  @override
  RunUiState build() {
    ref.onDispose(() => _session?.stop());
    // Hot reload after each save while the app is running.
    ref.read(editorProvider.notifier).onSaved = () async {
      if (_session?.state == RunState.running) _session!.hotReload();
    };
    return const RunUiState();
  }

  Future<FlutterCli?> _cli() async {
    final sdk = await ref.read(projectSdkProvider.future);
    final root = ref.read(editorProvider).root;
    if (sdk == null) {
      _console.error(S.sdkNotFound);
      return null;
    }
    if (root == null) return null;
    return FlutterCli(sdk, root);
  }

  Future<void> refreshDevices() async {
    final cli = await _cli();
    if (cli == null) return;
    state = state.copyWith(loadingDevices: true);
    final list = await cli.devices();
    final keep = state.device != null && list.any((d) => d.id == state.device!.id)
        ? list.firstWhere((d) => d.id == state.device!.id)
        : list.firstWhere(
            (d) => d.id == 'windows' && _allowed(d),
            orElse: () => list.firstWhere(_allowed, orElse: () => list.first),
          );
    state = state.copyWith(devices: list, device: keep, loadingDevices: false);
  }

  bool _allowed(FlutterDevice d) {
    final pl = platformOfDevice(d.platform);
    return pl == null || ref.read(editorProvider.notifier).hasPlatform(pl);
  }

  void chooseDevice(FlutterDevice d) => state = state.copyWith(device: d, runInside: false);

  /// "Onde: Aqui dentro" (the app inside the editor).
  void chooseInside() => state = state.copyWith(runInside: true);

  /// "Executar" of the Depurar tab: where "Onde" says.
  Future<void> execute() {
    final d = state.device;
    return state.runInside || d == null ? runEmbedded() : runOn(d);
  }

  /// "Executar" (F5): the app in debug inside the editor (Depurar tab); a
  /// running app restarts.
  Future<void> run() async {
    ref.read(editorProvider.notifier).setView(EditorView.preview);
    if (_session?.isActive ?? false) {
      _session!.hotRestart();
      return;
    }
    await execute();
  }

  /// The app as a web page served on this computer and shown inside the
  /// editor, in a phone or desktop frame.
  Future<void> runEmbedded() => _runEmbedded();

  Future<void> _runEmbedded({bool retried = false}) async {
    state = state.copyWith(runInside: true);
    if (_session?.isActive ?? false) await stop();
    if (!ref.read(editorProvider.notifier).hasPlatform('web')) {
      _console.error(
        tr('O app não tem a plataforma Web: ative em Configurações do app › Plataformas.'),
      );
      return;
    }
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    await _start(
      FlutterDevice.webServer,
      embedded: true,
      args: ['--web-hostname=127.0.0.1', '--web-port=$port'],
      retried: retried,
    );
  }

  /// The app outside the editor: Chrome, Edge, a Windows window, a phone…
  Future<void> runOn(FlutterDevice device) async {
    if (_session?.isActive ?? false) await stop();
    if (!_platformOk(platformOfDevice(device.platform))) return;
    chooseDevice(device);
    await _start(device, embedded: false);
  }

  Future<void> _start(
    FlutterDevice device, {
    required bool embedded,
    List<String> args = const [],
    bool retried = false,
  }) async {
    final cli = await _cli();
    if (cli == null) return;
    await ref.read(editorProvider.notifier).save();
    state = state.copyWith(
      embedded: embedded,
      clearWebUrl: true,
      clearDebug: true,
      startFailed: false,
      // A retry keeps why the first try stopped.
      appLog: retried ? null : const [],
    );
    final entry = _writeDebugEntry();
    late final RunSession session;
    session = RunSession(
      cli,
      device,
      addAppLog,
      (s) {
        state = state.copyWith(state: s);
        if (s != RunState.idle) return;
        state = state.copyWith(clearWebUrl: true, clearDebug: true);
        // Stopped before it ever ran (and not by "Parar"): `flutter run`
        // sometimes fails on its first start (another flutter command
        // holding the project, a busy port); tried once more by itself.
        if (session.stopRequested || session.everRunning || !identical(_session, session)) {
          return;
        }
        if (!retried) {
          addAppLog(LogLine(tr('O app parou ao iniciar; tentando de novo…'), LogLevel.warning));
          unawaited(
            embedded
                ? _runEmbedded(retried: true)
                : _start(device, embedded: false, args: args, retried: true),
          );
        } else {
          state = state.copyWith(startFailed: true);
        }
      },
      extraArgs: [
        ...args,
        if (entry != null) ...['-t', entry],
      ],
      onUrl: (u) => state = state.copyWith(webUrl: u),
      onReloaded: () => state = state.copyWith(reloads: state.reloads + 1),
      onVmService: (u) => state = state.copyWith(vmServiceUri: u),
      onDevTools: (u) => state = state.copyWith(devToolsUrl: u),
    );
    _session = session;
    await session.start();
  }

  /// "Procurar aparelhos": phones plugged in by USB and emulators. With no
  /// Android SDK, Flutteryx first gets its own adb (once).
  Future<void> findPhones() async {
    state = state.copyWith(loadingDevices: true);
    final adb = await ensureAdb(log: _console.info);
    if (adb == null) {
      _console.warn(
        tr(
          'Não consegui baixar o adb para procurar celulares (sem internet?). '
          'Os emuladores e o navegador continuam disponíveis.',
        ),
      );
    }
    await Future.wait([refreshDevices(), refreshEmulators()]);
    state = state.copyWith(loadingDevices: false);
  }

  Future<void> refreshEmulators() async {
    final cli = await _cli();
    if (cli == null) return;
    state = state.copyWith(emulators: await cli.emulators());
  }

  /// Opens the emulator [id]; once it shows up as a device, it is listed
  /// (it takes a while to start).
  Future<void> launchEmulator(String id) async {
    final cli = await _cli();
    if (cli == null) return;
    _console.info(trf('Abrindo o emulador {0}…', [id]));
    await cli.run(['emulators', '--launch', id], _console.add);
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      await refreshDevices();
      if (state.devices.any((d) => d.emulator && d.platform.startsWith('android'))) return;
    }
  }

  /// Creates an Android emulator (needs a system image from Android Studio).
  Future<void> createEmulator() async {
    final cli = await _cli();
    if (cli == null) return;
    final code = await cli.run(['emulators', '--create', '--name', 'flutteryx'], _console.add);
    if (code != 0) {
      _console.error(
        tr(
          'Não consegui criar o emulador. No Android Studio, abra Device Manager e crie um '
          'aparelho (ele baixa a imagem do sistema); depois ele aparece aqui.',
        ),
      );
    }
    await refreshEmulators();
  }

  /// Builds the APK and installs it on [device] (a phone or an emulator):
  /// the app stays there, to open without the editor.
  Future<void> installOn(FlutterDevice device) async {
    if (!_platformOk('android')) return;
    await buildTarget('apk');
    if (!state.lastBuildOk) return;
    final cli = await _cli();
    if (cli == null) return;
    state = state.copyWith(busy: tr('Instalando no celular'));
    final code = await cli.run(['install', '-d', device.id], _console.add);
    state = state.copyWith(clearBusy: true);
    if (code == 0) {
      _console.success(trf('App instalado em {0}.', [device.name]));
    }
  }

  /// Writes the debug entry (pages and App State changes in the log) to the
  /// project's `.dart_tool`, outside the app's code; its path for
  /// `flutter run -t`, or null to start `lib/main.dart` as usual.
  String? _writeDebugEntry() {
    final ctrl = ref.read(editorProvider.notifier);
    final s = ref.read(editorProvider);
    final root = s.root;
    if (root == null) return null;
    final main = s.buffers.entries
        .where((e) => p.equals(e.key, p.join(root, 'lib', 'main.dart')))
        .firstOrNull;
    if (main == null) return null;
    final appState = ctrl.appState;
    final source = debugEntrySource(
      package: s.projectName,
      mainSource: main.value,
      pages: [for (final c in s.pages) c.name],
      appStateClass: appState?.className,
      appStateVars: [for (final v in appState?.vars ?? const <AppStateVar>[]) v.name],
    );
    if (source == null) return null;
    try {
      File(p.join(root, debugEntryPath))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(source);
      return debugEntryPath;
    } on FileSystemException {
      return null;
    }
  }

  void clearAppLog() => state = state.copyWith(appLog: const []);

  /// A line the app printed (the embedded page's console), for the side
  /// panel and the console.
  void addAppLog(LogLine l) {
    _console.add(l);
    final log = [...state.appLog, l];
    state = state.copyWith(appLog: log.length > 400 ? log.sublist(log.length - 400) : log);
  }

  void hotReload() => _session?.hotReload();
  void hotRestart() => _session?.hotRestart();

  /// Text typed in the terminal panel's "app" input, sent to `flutter run`.
  void sendToApp(String text) => _session?.send(text);

  Future<void> stop() async {
    await _session?.stop();
    _session = null;
    state = state.copyWith(clearWebUrl: true, clearDebug: true);
  }

  bool get isRunning => _session?.isActive ?? false;

  Future<void> runCommand(String label, List<String> args, {String? buildTarget}) async {
    if (state.busy != null) return;
    final cli = await _cli();
    if (cli == null) return;
    if (buildTarget != null) await ref.read(editorProvider.notifier).save();
    state = state.copyWith(busy: label);
    final code = await cli.run(args, _console.add);
    state = state.copyWith(
      clearBusy: true,
      lastBuildDir: code == 0 && buildTarget != null ? cli.buildOutputDir(buildTarget) : null,
      buildCount: buildTarget == null ? null : state.buildCount + 1,
      lastBuildOk: buildTarget == null ? null : code == 0,
      lastBuildTarget: buildTarget,
    );
    // pub get / clean / upgrade change the packages: check the project again.
    if (args.isNotEmpty && (args.first == 'pub' || args.first == 'clean')) {
      ref.read(editorProvider.notifier).scheduleAnalyze(delay: Duration.zero);
    }
  }

  Future<void> buildTarget(String target) async {
    if (!_platformOk(platformOfBuild(target))) return;
    final root = ref.read(editorProvider).root;
    // Production options of the project (Configurações do app › Build).
    final extra = root == null ? const <String>[] : BuildOptions.read(root).argsFor(target);
    await runCommand('Build $target', [
      ...FlutterCli.builds[target]!,
      ...extra,
    ], buildTarget: target);
  }

  /// Build and run need the platform folder; tells the user otherwise.
  bool _platformOk(String? platform) {
    if (platform == null || ref.read(editorProvider.notifier).hasPlatform(platform)) return true;
    _console.error('${S.platformMissing} ($platform)');
    return false;
  }

  Future<void> openBuildFolder() async {
    final dir = state.lastBuildDir;
    if (dir == null) return;
    if (Platform.isWindows) await Process.run('explorer', [dir]);
  }
}

final runProvider = NotifierProvider<RunController, RunUiState>(RunController.new);
