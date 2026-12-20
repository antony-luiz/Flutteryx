import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/pick_folder.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/flutter_versions.dart';
import '../../core/toolchain/elevation.dart';
import '../../core/toolchain/toolchain.dart';
import '../flutter_sdk/project_sdk.dart';
import '../settings/settings_controller.dart';

import '../../app/i18n.dart';

class ToolchainState {
  const ToolchainState({
    this.tools,
    this.busy,
    this.progress,
    this.received,
    this.total,
    this.downloadStart,
    this.log = const [],
    this.error,
  });

  /// Null while detecting.
  final Map<ToolId, ToolStatus>? tools;

  /// Component being installed.
  final ToolId? busy;
  final double? progress;

  /// The download under way: bytes so far, size (null when unknown) and start.
  final int? received;
  final int? total;
  final DateTime? downloadStart;
  final List<String> log;
  final String? error;

  ToolchainState copyWith({
    Map<ToolId, ToolStatus>? tools,
    ToolId? busy,
    bool clearBusy = false,
    double? progress,
    bool clearProgress = false,
    int? received,
    int? total,
    DateTime? downloadStart,
    List<String>? log,
    String? error,
    bool clearError = false,
  }) => ToolchainState(
    tools: tools ?? this.tools,
    busy: clearBusy ? null : (busy ?? this.busy),
    progress: clearProgress ? null : (progress ?? this.progress),
    received: clearProgress ? null : (received ?? this.received),
    total: clearProgress ? null : (total ?? this.total),
    downloadStart: clearProgress ? null : (downloadStart ?? this.downloadStart),
    log: log ?? this.log,
    error: clearError ? null : (error ?? this.error),
  );
}

/// The bar of what is being installed: how much was downloaded and how much
/// is left, or the current step when the amount is unknown.
class ToolchainProgress extends ConsumerWidget {
  const ToolchainProgress({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(toolchainProvider);
    if (st.busy == null) return const SizedBox.shrink();
    final received = st.received;
    final start = st.downloadStart;
    final downloading = received != null && start != null;
    return LoomProgress(
      title: downloading
          ? tr('Baixando o Flutter…')
          : (st.log.isEmpty ? tr('Iniciando…') : st.log.last),
      value: st.progress,
      trailing: st.progress == null ? null : '${(st.progress! * 100).round()}%',
      detail: downloading
          ? downloadDetail(received, st.total, DateTime.now().difference(start))
          : null,
    );
  }
}

/// How components are detected (replaced in screenshots/tests).
final toolDetectorProvider = Provider<Map<ToolId, ToolStatus> Function()>((ref) => detectTools);

final toolchainProvider = NotifierProvider<ToolchainController, ToolchainState>(
  ToolchainController.new,
);

/// Detects and installs what Flutter needs on this computer.
class ToolchainController extends Notifier<ToolchainState> {
  @override
  ToolchainState build() {
    Future.microtask(refresh);
    return const ToolchainState();
  }

  Future<void> refresh() async {
    final detect = ref.read(toolDetectorProvider);
    final tools = identical(detect, detectTools) ? await Isolate.run(detectTools) : detect();
    if (ref.mounted) state = state.copyWith(tools: tools);
  }

  void _log(String l) {
    if (!ref.mounted) return;
    final log = [...state.log, l];
    state = state.copyWith(log: log.length > 300 ? log.sublist(log.length - 300) : log);
  }

  Future<bool> _winget(ToolId id) async {
    if (!await hasWinget()) {
      throw ToolchainException(
        tr(
          'O instalador de pacotes do Windows (winget) não foi encontrado. Atualize o '
          '"Instalador de Aplicativo" pela Microsoft Store e tente de novo.',
        ),
      );
    }
    _log('> winget install ${wingetIds[id]}');
    _log(
      tr(
        'Aceite a permissão de administrador do Windows. Se ela não aparecer, clique no ícone '
        'piscando na barra de tarefas.',
      ),
    );
    var code = await wingetInstallElevated(id, _log);
    // An administrator account of another user may not have winget.
    if (code == commandNotFound) code = await wingetInstall(id, _log);
    // 1602: the installer was cancelled, which is what an unanswered prompt gives.
    final denied =
        code == shellRefused ||
        (code != 0 &&
            (ref.mounted ? state.log : const <String>[]).any(RegExp(r'\b1602\b').hasMatch));
    if (denied) {
      throw ToolchainException(
        tr(
          'A permissão de administrador foi recusada ou expirou. Clique em Instalar de novo e '
          'aceite a janela do Windows.',
        ),
      );
    }
    // -1978335189: already installed.
    if (code != 0 && code != -1978335189) {
      throw ToolchainException(
        trf('A instalação terminou com erro (código {0}). Veja os detalhes.', [code]),
      );
    }
    return true;
  }

  DateTime? _lastBytes;

  /// Download progress, at most a few updates per second.
  void _onBytes(int received, int size) {
    if (!ref.mounted) return;
    final now = DateTime.now();
    final last = _lastBytes;
    if (last != null && now.difference(last).inMilliseconds < 150) return;
    _lastBytes = now;
    state = state.copyWith(
      progress: size > 0 ? received / size : null,
      received: received,
      total: size > 0 ? size : null,
      downloadStart: state.downloadStart ?? now,
    );
  }

  void _onDownloaded() {
    if (ref.mounted) state = state.copyWith(clearProgress: true);
  }

  Future<void> _ensureGit() async {
    if (findGit() != null) return;
    _log(tr('O Flutter precisa do Git: instalando o Git primeiro.'));
    await _winget(ToolId.git);
  }

  Future<FlutterRelease> _findRelease(String version) async {
    _log(trf('Procurando o Flutter {0}…', [version]));
    final r = await stableFlutterRelease(version, onLine: _log);
    if (r == null) throw ToolchainException(tr('Sem conexão com o site do Flutter.'));
    return r;
  }

  Future<void> _certificates() async {
    _log(tr('Preparando os certificados do Windows…'));
    await primeWindowsCertificates();
  }

  /// `flutter --version` the first time, with its output in the details, so a
  /// long step shows what it is doing.
  Future<void> _firstRun(String root) async {
    _log(tr('Preparando o Flutter (primeira execução)…'));
    final proc = await Process.start(
      p.join(root, 'bin', 'flutter.bat'),
      ['--version'],
      runInShell: true,
      environment: toolEnvironment(),
    );
    unawaited(proc.stdin.close());
    Future<void> pipe(Stream<List<int>> s) => s
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .forEach(_log);
    await Future.wait([pipe(proc.stdout), pipe(proc.stderr), proc.exitCode]);
  }

  /// Installs [version] under [base] for a project to pin, next to the general
  /// SDK. True when it is ready.
  Future<bool> installFlutterVersion(String version, String base) async {
    if (state.busy != null) return false;
    state = state.copyWith(
      busy: ToolId.flutter,
      clearError: true,
      clearProgress: true,
      log: const [],
    );
    try {
      await _certificates();
      await _ensureGit();
      final r = await _findRelease(version);
      final root = await installManagedFlutter(
        r,
        base,
        onBytes: _onBytes,
        onDownloaded: _onDownloaded,
        onLine: _log,
      );
      await _firstRun(root);
      return true;
    } on ToolchainException catch (e) {
      state = state.copyWith(error: e.message);
    } catch (e) {
      state = state.copyWith(error: '$e');
    } finally {
      if (ref.mounted) state = state.copyWith(clearBusy: true, clearProgress: true);
    }
    return false;
  }

  /// Installs [id]; [flutterParent] is the folder for the Flutter SDK.
  Future<void> install(ToolId id, {String? flutterParent}) async {
    if (state.busy != null) return;
    state = state.copyWith(busy: id, clearError: true, clearProgress: true, log: const []);
    try {
      await _certificates();
      switch (id) {
        case ToolId.flutter:
          await _ensureGit();
          final r = await _findRelease(recommendedFlutterVersion);
          final root = await installFlutterSdk(
            r,
            flutterParent ?? defaultFlutterParent,
            onBytes: _onBytes,
            onDownloaded: _onDownloaded,
            onLine: _log,
          );
          ref.read(settingsProvider.notifier).update((s) => s.copyWith(flutterSdkPath: root));
          await _firstRun(root);
          ref.invalidate(sdkProvider);
        case ToolId.git || ToolId.windows || ToolId.web || ToolId.android:
          await _winget(id);
      }
      _log(tr('Concluído.'));
    } on ToolchainException catch (e) {
      state = state.copyWith(error: e.message);
    } catch (e) {
      state = state.copyWith(error: '$e');
    } finally {
      if (ref.mounted) {
        state = state.copyWith(clearBusy: true, clearProgress: true);
        await refresh();
      }
    }
  }

  /// `flutter doctor --android-licenses`, answering yes to each license.
  Future<void> acceptAndroidLicenses(String flutterExe) async {
    if (state.busy != null) return;
    state = state.copyWith(busy: ToolId.android, clearError: true, log: const []);
    try {
      final proc = await Process.start(
        flutterExe,
        ['doctor', '--android-licenses'],
        runInShell: true,
        environment: toolEnvironment(),
      );
      for (var i = 0; i < 20; i++) {
        proc.stdin.writeln('y');
      }
      await proc.stdin.close();
      proc.stdout.transform(const SystemEncoding().decoder).listen((t) {
        for (final l in t.split('\n')) {
          if (l.trim().isNotEmpty) _log(l.trim());
        }
      });
      await proc.exitCode;
      _log(tr('Concluído.'));
    } catch (e) {
      state = state.copyWith(error: '$e');
    } finally {
      if (ref.mounted) {
        state = state.copyWith(clearBusy: true);
        await refresh();
      }
    }
  }
}

/// Status of each component with install buttons; [targets] lists the build
/// targets shown (all by default).
class ToolchainPanel extends ConsumerStatefulWidget {
  const ToolchainPanel({super.key});

  @override
  ConsumerState<ToolchainPanel> createState() => _ToolchainPanelState();
}

class _ToolchainPanelState extends ConsumerState<ToolchainPanel> {
  String _flutterParent = defaultFlutterParent;
  bool _showLog = false;

  Future<void> _pickParent() async {
    final d = await pickFolder(dialogTitle: tr('Pasta onde instalar o Flutter'));
    if (d != null) setState(() => _flutterParent = d);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final st = ref.watch(toolchainProvider);
    final ctrl = ref.read(toolchainProvider.notifier);
    final sdk = ref.watch(sdkProvider);
    final tools = st.tools;
    final flutter = sdk.value;
    final busy = st.busy != null;

    Widget row({
      required ToolId id,
      required bool? installed,
      String? detail,
      String? warning,
      List<Widget> extra = const [],
      VoidCallback? onInstall,
    }) {
      final installing = st.busy == id;
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.border)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: installed == null
                      ? c.textDim
                      : installed
                      ? (warning == null ? Loom.success : Loom.warning)
                      : c.textDim,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(toolLabels[id]!, style: TextStyle(color: c.textStrong)),
                  const SizedBox(height: 2),
                  Text(
                    installed == true && detail != null ? detail : toolHints[id]!,
                    style: installed == true
                        ? monoStyle(size: 11.5, color: c.textMuted)
                        : TextStyle(fontSize: 12, color: c.textMuted),
                  ),
                  if (warning != null) ...[
                    const SizedBox(height: 4),
                    Text(warning, style: const TextStyle(fontSize: 12, color: Loom.warning)),
                  ],
                  if (extra.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 6, children: extra),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (installed == null)
              const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
            else if (installing)
              const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
            else if (installed)
              Text(tr('Instalado'), style: TextStyle(fontSize: 12, color: c.textMuted))
            else
              OutlinedButton(
                onPressed: busy || onInstall == null ? null : onInstall,
                child: Text(tr('Instalar')),
              ),
          ],
        ),
      );
    }

    final android = tools?[ToolId.android];
    final androidSdk = android?.detail;
    final licensesMissing =
        android?.installed == true &&
        androidSdk != null &&
        !File(p.join(androidSdk, 'licenses', 'android-sdk-license')).existsSync();
    final studio = findAndroidStudio();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          id: ToolId.flutter,
          installed: sdk.isLoading ? null : flutter != null,
          detail: flutter == null
              ? null
              : 'Flutter ${flutter.version ?? ''} · ${flutter.root}'.replaceAll('  ', ' '),
          warning: flutter == null || flutterCompat(flutter.version) == FlutterCompat.tested
              ? null
              : flutterCompatLabel(flutterCompat(flutter.version)),
          extra: flutter == null && !sdk.isLoading
              ? [
                  Text(
                    trf('Versão recomendada: {0}', [recommendedFlutterVersion]),
                    style: monoStyle(size: 11.5, color: c.text2),
                  ),
                  Text(
                    trf('Instalar em: {0}', [p.join(_flutterParent, 'flutter')]),
                    style: monoStyle(size: 11.5, color: c.text2),
                  ),
                  TextButton(onPressed: busy ? null : _pickParent, child: Text(tr('Mudar pasta'))),
                ]
              : const [],
          onInstall: () => ctrl.install(ToolId.flutter, flutterParent: _flutterParent),
        ),
        row(
          id: ToolId.git,
          installed: tools == null ? null : tools[ToolId.git]!.installed,
          detail: tools?[ToolId.git]?.detail,
          onInstall: () => ctrl.install(ToolId.git),
        ),
        const SizedBox(height: 14),
        Text(tr('O QUE VOCÊ VAI CRIAR? INSTALE SÓ O QUE FOR USAR'), style: sectionHeaderStyle(c)),
        const SizedBox(height: 2),
        row(
          id: ToolId.windows,
          installed: tools == null ? null : tools[ToolId.windows]!.installed,
          detail: tools?[ToolId.windows]?.detail,
          warning: tools?[ToolId.windows]?.warning,
          extra: tools?[ToolId.windows]?.warning != null
              ? [
                  TextButton(
                    onPressed: openDeveloperSettings,
                    child: Text(tr('Abrir Modo de desenvolvedor')),
                  ),
                ]
              : const [],
          onInstall: () => ctrl.install(ToolId.windows),
        ),
        row(
          id: ToolId.web,
          installed: tools == null ? null : tools[ToolId.web]!.installed,
          detail: tools?[ToolId.web]?.detail,
          onInstall: () => ctrl.install(ToolId.web),
        ),
        row(
          id: ToolId.android,
          installed: android?.installed,
          detail: androidSdk,
          warning:
              android?.warning ??
              (licensesMissing ? tr('Falta aceitar as licenças do SDK do Android.') : null),
          extra: [
            if (android?.installed == false && studio != null)
              TextButton(
                onPressed: () => Process.start(studio, [], mode: ProcessStartMode.detached),
                child: Text(tr('Abrir Android Studio')),
              ),
            if (licensesMissing && flutter != null)
              TextButton(
                onPressed: busy
                    ? null
                    : () => ctrl.acceptAndroidLicenses(flutter.flutterExecutable),
                child: Text(tr('Aceitar licenças')),
              ),
          ],
          onInstall: () => ctrl.install(ToolId.android),
        ),
        if (st.busy != null || st.log.isNotEmpty || st.error != null) ...[
          const SizedBox(height: 12),
          const ToolchainProgress(),
          Row(
            children: [
              Expanded(
                child: st.busy != null
                    ? const SizedBox.shrink()
                    : Text(
                        st.log.isEmpty ? '' : st.log.last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(size: 11.5, color: c.text2),
                      ),
              ),
              TextButton(
                onPressed: () => setState(() => _showLog = !_showLog),
                child: Text(_showLog ? tr('Ocultar detalhes') : tr('Detalhes')),
              ),
            ],
          ),
          if (_showLog)
            Container(
              height: 140,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.surface2,
                border: Border.all(color: c.border),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                reverse: true,
                child: SelectableText(
                  st.log.join('\n'),
                  style: monoStyle(size: 11, color: c.text2),
                ),
              ),
            ),
          if (st.error != null) ...[
            const SizedBox(height: 8),
            Text(st.error!, style: const TextStyle(color: Loom.error, fontSize: 12.5)),
          ],
        ],
        const SizedBox(height: 8),
        Text(
          tr(
            'Instalações grandes podem levar vários minutos. O Windows pode pedir permissão '
            'de administrador.',
          ),
          style: TextStyle(fontSize: 11.5, color: c.textDim),
        ),
      ],
    );
  }
}
