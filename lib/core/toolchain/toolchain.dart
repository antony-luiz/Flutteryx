import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import 'elevation.dart';

/// What a Flutter developer needs on Windows, per build target.
enum ToolId { flutter, git, windows, web, android }

final toolLabels = {
  ToolId.flutter: 'Flutter SDK',
  ToolId.git: 'Git',
  ToolId.windows: tr('Apps para Windows'),
  ToolId.web: tr('Apps para Web'),
  ToolId.android: tr('Apps para Android'),
};

final toolHints = {
  ToolId.flutter: tr('Necessário para rodar e compilar os apps.'),
  ToolId.git: tr('O Flutter precisa do Git para funcionar.'),
  ToolId.windows: tr('Visual Studio Build Tools com C++ (~6 GB, pede permissão de administrador).'),
  ToolId.web: tr('Um navegador para rodar o app: Chrome ou Edge.'),
  ToolId.android: tr('Android Studio com o SDK do Android (~3 GB).'),
};

/// Packages installed with winget (Windows Package Manager).
const wingetIds = {
  ToolId.git: 'Git.Git',
  ToolId.windows: 'Microsoft.VisualStudio.2022.BuildTools',
  ToolId.web: 'Google.Chrome',
  ToolId.android: 'Google.AndroidStudio',
};

/// Extra winget arguments: only the C++ desktop workload of Visual Studio.
const wingetExtra = {
  ToolId.windows: [
    '--override',
    '--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended',
  ],
};

class ToolStatus {
  const ToolStatus(this.id, {required this.installed, this.detail, this.warning});
  final ToolId id;
  final bool installed;

  /// Version or path when installed.
  final String? detail;

  /// Installed but something is still missing (e.g. Developer Mode).
  final String? warning;
}

String? _firstExisting(Iterable<String?> paths) {
  for (final x in paths) {
    if (x != null && File(x).existsSync()) return x;
  }
  return null;
}

String? get _pf => Platform.environment['ProgramFiles'];
String? get _pf86 => Platform.environment['ProgramFiles(x86)'];
String? get _local => Platform.environment['LOCALAPPDATA'];

/// Folders where tools land after an install while the app is open (its
/// PATH is the one it started with).
List<String> knownToolDirs() => [
  if (_pf != null) p.join(_pf!, 'Git', 'cmd'),
  if (_local != null) p.join(_local!, 'Programs', 'Git', 'cmd'),
];

/// Environment for child processes: PATH plus tools installed since the app
/// started, so `flutter` finds Git without restarting Flutteryx.
Map<String, String> toolEnvironment({Map<String, String>? extra}) {
  final path = Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
  final parts = path.split(';').map((e) => e.toLowerCase()).toSet();
  final add = [
    for (final d in knownToolDirs())
      if (!parts.contains(d.toLowerCase()) && Directory(d).existsSync()) d,
  ];
  // No Android SDK: Flutteryx's own adb, so `flutter devices` finds a
  // phone plugged in by USB.
  final own = findAndroidSdk() == null ? ownAndroidSdk() : null;
  if (own != null) add.add(p.join(own, 'platform-tools'));
  return {
    if (add.isNotEmpty) 'PATH': [path, ...add].join(';'),
    if (own != null) ...{'ANDROID_HOME': own, 'ANDROID_SDK_ROOT': own},
    ...?extra,
  };
}

/// Where Flutteryx keeps its own adb (Android's platform-tools) when the
/// computer has no Android SDK: `%LOCALAPPDATA%\Flutteryx\android-sdk`.
String? get ownAndroidSdkDir => _local == null ? null : p.join(_local!, 'Flutteryx', 'android-sdk');

/// [ownAndroidSdkDir] once its adb is there, else null.
String? ownAndroidSdk() {
  final d = ownAndroidSdkDir;
  if (d == null || !File(p.join(d, 'platform-tools', 'adb.exe')).existsSync()) return null;
  return d;
}

/// The adb that finds phones: the Android SDK's, or Flutteryx's own.
String? findAdb() {
  final sdk = findAndroidSdk() ?? ownAndroidSdk();
  if (sdk == null) return null;
  final adb = p.join(sdk, 'platform-tools', 'adb.exe');
  return File(adb).existsSync() ? adb : null;
}

/// Google's official download of Android's platform-tools (adb).
const platformToolsUrl =
    'https://dl.google.com/android/repository/platform-tools-latest-windows.zip';

/// Makes sure there is an adb to find phones: with no Android SDK, Google's
/// platform-tools are downloaded once (~7 MB) into [ownAndroidSdkDir]. The
/// adb path, or null when it couldn't be had (offline…).
Future<String?> ensureAdb({void Function(String)? log}) async {
  final found = findAdb();
  if (found != null) return found;
  final dir = ownAndroidSdkDir;
  if (dir == null) return null;
  final tmp = Directory.systemTemp.createTempSync('fx-adb');
  try {
    log?.call(tr('Baixando o adb (ferramentas do Android, ~7 MB) para procurar celulares…'));
    final zip = File(p.join(tmp.path, 'platform-tools.zip'));
    var downloaded = false;
    final client = HttpClient();
    try {
      final res = await openDirect(client, Uri.parse(platformToolsUrl));
      if (res.statusCode == 200) {
        await res.pipe(zip.openWrite());
        downloaded = true;
      }
    } catch (_) {
    } finally {
      client.close();
    }
    if (!downloaded) await downloadWithWindows(platformToolsUrl, zip);
    Directory(dir).createSync(recursive: true);
    // Windows' own tar (10+) unpacks zip files; Git's tar, earlier in the
    // PATH on some computers, does not. PowerShell when there is no tar.
    final tar = _system32('tar.exe');
    final r = File(tar).existsSync()
        ? await Process.run(tar, ['-xf', zip.path, '-C', dir])
        : await Process.run('powershell', [
            '-NoProfile',
            '-Command',
            'Expand-Archive -Force -LiteralPath "${zip.path}" -DestinationPath "$dir"',
          ]);
    if (r.exitCode != 0) return null;
    return findAdb();
  } catch (_) {
    return null;
  } finally {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// Whether `flutter emulators --create` can make an Android emulator here:
/// the SDK has the emulator and at least one system image.
bool canCreateEmulator() {
  final sdk = findAndroidSdk();
  if (sdk == null) return false;
  final images = Directory(p.join(sdk, 'system-images'));
  return File(p.join(sdk, 'emulator', 'emulator.exe')).existsSync() &&
      images.existsSync() &&
      images.listSync().isNotEmpty;
}

String? findGit() {
  final known = _firstExisting([for (final d in knownToolDirs()) p.join(d, 'git.exe')]);
  if (known != null) return known;
  try {
    final r = Process.runSync('where', ['git'], runInShell: true);
    if (r.exitCode == 0) return LineSplitter.split('${r.stdout}').first.trim();
  } catch (_) {}
  return null;
}

/// Visual Studio (or Build Tools) with the C++ desktop tools, via vswhere.
String? findVisualStudioCpp() {
  final vswhere = _pf86 == null
      ? null
      : p.join(_pf86!, 'Microsoft Visual Studio', 'Installer', 'vswhere.exe');
  if (vswhere == null || !File(vswhere).existsSync()) return null;
  try {
    final r = Process.runSync(vswhere, [
      '-products',
      '*',
      '-requires',
      'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
      '-latest',
      '-property',
      'displayName',
    ]);
    final name = '${r.stdout}'.trim();
    return name.isEmpty ? null : name;
  } catch (_) {
    return null;
  }
}

/// Windows needs Developer Mode to build apps with plugins (symlinks).
bool developerModeOn() {
  try {
    final r = Process.runSync('reg', [
      'query',
      r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock',
      '/v',
      'AllowDevelopmentWithoutDevLicense',
    ]);
    return RegExp(r'AllowDevelopmentWithoutDevLicense\s+REG_DWORD\s+0x1').hasMatch('${r.stdout}');
  } catch (_) {
    return false;
  }
}

String? findChrome() => _firstExisting([
  if (_pf != null) p.join(_pf!, 'Google', 'Chrome', 'Application', 'chrome.exe'),
  if (_pf86 != null) p.join(_pf86!, 'Google', 'Chrome', 'Application', 'chrome.exe'),
  if (_local != null) p.join(_local!, 'Google', 'Chrome', 'Application', 'chrome.exe'),
]);

String? findEdge() => _firstExisting([
  if (_pf86 != null) p.join(_pf86!, 'Microsoft', 'Edge', 'Application', 'msedge.exe'),
  if (_pf != null) p.join(_pf!, 'Microsoft', 'Edge', 'Application', 'msedge.exe'),
]);

/// The Android SDK (env vars or Android Studio's default folder).
String? findAndroidSdk() {
  for (final d in [
    Platform.environment['ANDROID_HOME'],
    Platform.environment['ANDROID_SDK_ROOT'],
    if (_local != null) p.join(_local!, 'Android', 'Sdk'),
  ]) {
    if (d != null && Directory(p.join(d, 'platform-tools')).existsSync()) return d;
  }
  return null;
}

String? findAndroidStudio() => _firstExisting([
  if (_pf != null) p.join(_pf!, 'Android', 'Android Studio', 'bin', 'studio64.exe'),
  if (_local != null) p.join(_local!, 'Programs', 'Android Studio', 'bin', 'studio64.exe'),
]);

/// Everything except Flutter itself (located elsewhere, see sdkProvider).
Map<ToolId, ToolStatus> detectTools() {
  final git = findGit();
  final vs = findVisualStudioCpp();
  final chrome = findChrome(), edge = findEdge();
  final sdk = findAndroidSdk();
  final studio = findAndroidStudio();
  return {
    ToolId.git: ToolStatus(ToolId.git, installed: git != null, detail: git),
    ToolId.windows: ToolStatus(
      ToolId.windows,
      installed: vs != null,
      detail: vs,
      warning: vs != null && !developerModeOn()
          ? tr('Ative o Modo de desenvolvedor do Windows para compilar apps com plugins.')
          : null,
    ),
    ToolId.web: ToolStatus(
      ToolId.web,
      installed: chrome != null || edge != null,
      detail: chrome != null ? tr('Google Chrome') : (edge != null ? tr('Microsoft Edge') : null),
    ),
    ToolId.android: ToolStatus(
      ToolId.android,
      installed: sdk != null,
      detail: sdk,
      warning: sdk == null && studio != null
          ? tr('Android Studio instalado: abra-o uma vez para baixar o SDK do Android.')
          : null,
    ),
  };
}

Future<bool> hasWinget() async {
  try {
    return (await Process.run('winget', ['--version'], runInShell: true)).exitCode == 0;
  } catch (_) {
    return false;
  }
}

List<String> _wingetArgs(ToolId id) => [
  'install',
  '--id',
  wingetIds[id]!,
  '--exact',
  '--source',
  'winget',
  '--accept-package-agreements',
  '--accept-source-agreements',
  ...?wingetExtra[id],
];

/// A line of winget's output, or null for its spinner/progress-bar frames.
String? _wingetLine(String line) {
  final l = line.replaceAll(RegExp(r'[\r\u0008]'), '').trim();
  return l.length > 2 && !RegExp(r'^[-\\|/█▒ ]+$').hasMatch(l) ? l : null;
}

/// Runs `winget install` for [id], streaming its output; returns the exit code.
Future<int> wingetInstall(ToolId id, void Function(String line) onLine) async {
  final proc = await Process.start('winget', _wingetArgs(id), runInShell: true);
  void pipe(Stream<List<int>> s) => s
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .map(_wingetLine)
      .where((l) => l != null)
      .listen((l) => onLine(l!));
  pipe(proc.stdout);
  pipe(proc.stderr);
  return proc.exitCode;
}

/// `cmd` parameters that run winget for [id] with its output in [logPath].
String wingetElevatedParams(ToolId id, String logPath) {
  final args = [for (final a in _wingetArgs(id)) a.contains(' ') ? '"$a"' : a];
  return '/d /s /c "winget ${args.join(' ')} > "$logPath" 2>&1"';
}

/// [wingetInstall] asking for administrator permission up front, so the
/// Windows prompt opens at the click and not when the installer gets to it.
/// The exit code, [shellRefused] or [commandNotFound].
Future<int> wingetInstallElevated(ToolId id, void Function(String line) onLine) async {
  final dir = Directory.systemTemp.createTempSync('fx-winget');
  final log = File(p.join(dir.path, 'winget.log'))..writeAsStringSync('');
  var read = 0;
  var rest = '';
  var reading = false;
  Future<void> drain({bool last = false}) async {
    if (reading) return;
    reading = true;
    try {
      final size = log.lengthSync();
      if (size > read) {
        final bytes = await log.openRead(read, size).expand((b) => b).toList();
        read = size;
        final parts = (rest + utf8.decode(bytes, allowMalformed: true)).split(RegExp(r'[\r\n]+'));
        rest = parts.removeLast();
        parts.map(_wingetLine).whereType<String>().forEach(onLine);
      }
      if (last && rest.isNotEmpty) {
        final l = _wingetLine(rest);
        if (l != null) onLine(l);
        rest = '';
      }
    } on FileSystemException {
      // Still being created by the elevated process.
    } finally {
      reading = false;
    }
  }

  final timer = Timer.periodic(const Duration(milliseconds: 400), (_) => drain());
  try {
    final code = await shellRun(_system32('cmd.exe'), wingetElevatedParams(id, log.path));
    timer.cancel();
    while (reading) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await drain(last: true);
    return code;
  } finally {
    timer.cancel();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// Opens Windows settings for Developer Mode.
Future<void> openDeveloperSettings() =>
    Process.run('cmd', ['/c', 'start', 'ms-settings:developers']);

// ------------------------------------------------------------ Flutter SDK

const flutterReleasesUrl =
    'https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json';

class FlutterRelease {
  const FlutterRelease({required this.version, required this.url, required this.sha256});
  final String version;
  final String url;
  final String sha256;

  /// The current stable release from Flutter's releases_windows.json.
  static FlutterRelease? stableFrom(Object? j) {
    if (j is! Map) return null;
    final base = j['base_url'], cur = j['current_release'], list = j['releases'];
    if (base is! String || cur is! Map || list is! List) return null;
    final hash = cur['stable'];
    for (final r in list.whereType<Map>()) {
      if (r['hash'] == hash && r['channel'] == 'stable') {
        return FlutterRelease(
          version: '${r['version']}',
          url: '$base/${r['archive']}',
          sha256: '${r['sha256']}'.toLowerCase(),
        );
      }
    }
    return null;
  }

  /// The stable release [version] from Flutter's releases_windows.json.
  static FlutterRelease? stableNamed(Object? j, String version) {
    if (j is! Map) return null;
    final base = j['base_url'], list = j['releases'];
    if (base is! String || list is! List) return null;
    for (final r in list.whereType<Map>()) {
      if (r['version'] == version && r['channel'] == 'stable') {
        return FlutterRelease(
          version: version,
          url: '$base/${r['archive']}',
          sha256: '${r['sha256']}'.toLowerCase(),
        );
      }
    }
    return null;
  }
}

String _system32(String exe) =>
    p.join(Platform.environment['SystemRoot'] ?? r'C:\Windows', 'System32', exe);

Future<HttpClientResponse> _openDirect(HttpClient client, Uri url) async =>
    (await client.getUrl(url)).close();

/// Opens [url] with the app's own HTTP client (replaced in tests).
///
/// A freshly installed Windows has few root certificates and fetches the others
/// only for programs using its own connection, so this client may be refused
/// there. Everything needed to set the computer up falls back to
/// [fetchTextWithWindows] and [downloadWithWindows], which use Windows' curl.
Future<HttpClientResponse> Function(HttpClient client, Uri url) openDirect = _openDirect;

/// The text at [url], through Windows' own connection.
Future<String> fetchTextWithWindows(String url) async {
  final r = await Process.run(_system32('curl.exe'), [
    '-fsSL',
    '--connect-timeout',
    '20',
    '--max-time',
    '120',
    url,
  ], stdoutEncoding: utf8);
  if (r.exitCode != 0) throw HttpException('${r.stderr}'.trim());
  return r.stdout as String;
}

/// Downloads [url] to [dest] through Windows' own connection.
Future<void> downloadWithWindows(
  String url,
  File dest, {
  void Function(int received, int total)? onBytes,
}) async {
  final curl = _system32('curl.exe');
  var total = -1;
  final head = await Process.run(curl, ['-fsSIL', '--connect-timeout', '20', url]);
  if (head.exitCode == 0) {
    final sizes = RegExp(
      r'^content-length:\s*(\d+)',
      caseSensitive: false,
      multiLine: true,
    ).allMatches('${head.stdout}');
    if (sizes.isNotEmpty) total = int.parse(sizes.last.group(1)!);
  }
  final proc = await Process.start(curl, [
    '-fsSL',
    '--connect-timeout',
    '20',
    '--retry',
    '3',
    '-o',
    dest.path,
    url,
  ]);
  final errors = StringBuffer();
  final err = proc.stderr.transform(systemEncoding.decoder).listen(errors.write);
  unawaited(proc.stdout.drain<void>());
  void report() {
    if (dest.existsSync()) onBytes?.call(dest.lengthSync(), total);
  }

  final timer = Timer.periodic(const Duration(milliseconds: 400), (_) => report());
  final code = await proc.exitCode;
  timer.cancel();
  await err.cancel();
  if (code != 0) throw HttpException(errors.toString().trim());
  report();
}

/// Sites the setup and Flutter itself use (pub.dev, downloads, Git, the app's
/// services).
const certificateHosts = [
  'storage.googleapis.com',
  'pub.dev',
  'dl.google.com',
  'github.com',
  'objects.githubusercontent.com',
  'api.supabase.com',
  'openrouter.ai',
  // Publicar (lib/core/project/web_deploy.dart).
  'api.vercel.com',
  'api.netlify.com',
  'oauth2.googleapis.com',
  'firebasehosting.googleapis.com',
  'upload-firebasehosting.googleapis.com',
];

Future<void>? _priming;

/// Lets Windows fetch the root certificates it is missing, once per run: it
/// does that by itself while it checks a connection, so each site is opened
/// once through its own connection (curl). Afterwards Flutter, pub and the
/// other programs find them too. Nothing is installed by hand and nothing is
/// asked; failures are ignored.
Future<void> primeWindowsCertificates() => _priming ??= () async {
  if (!Platform.isWindows) return;
  final curl = _system32('curl.exe');
  if (!File(curl).existsSync()) return;
  await Future.wait([
    for (final host in certificateHosts)
      Process.run(curl, [
        '-sS',
        '-o',
        'NUL',
        '-I',
        '--max-time',
        '20',
        'https://$host/',
      ]).catchError((_) => ProcessResult(0, 1, '', '')),
  ]);
}();

/// Flutter's list of releases: directly, else through Windows' connection.
/// What went wrong goes to [onLine]; null when neither worked.
Future<Object?> _releasesJson(String url, void Function(String line)? onLine) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final res = await openDirect(client, Uri.parse(url));
    if (res.statusCode == 200) return jsonDecode(await res.transform(utf8.decoder).join());
    onLine?.call(trf('A conexão direta falhou: {0}', ['HTTP ${res.statusCode}']));
  } catch (e) {
    onLine?.call(trf('A conexão direta falhou: {0}', [e]));
  } finally {
    client.close(force: true);
  }
  try {
    onLine?.call(tr('Tentando pela conexão do Windows…'));
    return jsonDecode(await fetchTextWithWindows(url));
  } catch (e) {
    onLine?.call(trf('A conexão do Windows também falhou: {0}', [e]));
    return null;
  }
}

/// Finds the stable release [version] (null when offline or unknown).
Future<FlutterRelease?> stableFlutterRelease(
  String version, {
  String url = flutterReleasesUrl,
  void Function(String line)? onLine,
}) async => FlutterRelease.stableNamed(await _releasesJson(url, onLine), version);

Future<FlutterRelease?> latestStableFlutter({String url = flutterReleasesUrl}) async =>
    FlutterRelease.stableFrom(await _releasesJson(url, null));

String _decimal(double v) {
  final s = v.toStringAsFixed(1);
  return appLanguage == AppLanguage.pt ? s.replaceAll('.', ',') : s;
}

String formatBytes(int bytes) {
  const mb = 1024 * 1024, gb = 1024 * mb;
  return bytes >= gb ? '${_decimal(bytes / gb)} GB' : '${(bytes / mb).round()} MB';
}

/// Time left at the average speed so far; null until there is enough to tell.
Duration? downloadRemaining(int received, int total, Duration elapsed) {
  if (received <= 0 || total <= received || elapsed < const Duration(seconds: 3)) return null;
  return Duration(seconds: (elapsed.inMilliseconds * (total - received) / received / 1000).ceil());
}

/// "512 MB de 1,4 GB · faltam cerca de 3 min".
String downloadDetail(int received, int? total, Duration elapsed) {
  if (total == null) return trf('{0} baixados', [formatBytes(received)]);
  final amount = trf('{0} de {1}', [formatBytes(received), formatBytes(total)]);
  final left = downloadRemaining(received, total, elapsed);
  if (left == null) return '$amount · ${tr('calculando o tempo restante…')}';
  final minutes = (left.inSeconds / 60).ceil();
  final time = left.inSeconds < 60
      ? tr('menos de 1 min')
      : minutes < 60
      ? '$minutes min'
      : '${minutes ~/ 60} h ${minutes % 60} min';
  return '$amount · ${trf('faltam cerca de {0}', [time])}';
}

/// Default install folder (the one Flutter's docs suggest; no spaces).
String get defaultFlutterParent => r'C:\src';

class ToolchainException implements Exception {
  ToolchainException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Downloads [r], checks its SHA-256 and extracts it into [parentDir]
/// (the zip holds a `flutter/` folder). Returns the SDK root.
Future<String> installFlutterSdk(
  FlutterRelease r,
  String parentDir, {
  void Function(double progress)? onProgress,
  void Function(int received, int total)? onBytes,
  void Function()? onDownloaded,
  void Function(String line)? onLine,
  bool addToPath = true,
}) async {
  final root = p.join(parentDir, 'flutter');
  if (File(p.join(root, 'bin', 'flutter.bat')).existsSync()) {
    onLine?.call(trf('Já existe um Flutter em {0}.', [root]));
    return root;
  }
  if (Directory(root).existsSync() && Directory(root).listSync().isNotEmpty) {
    throw ToolchainException(
      trf('A pasta {0} já existe e não está vazia. Escolha outra pasta.', [root]),
    );
  }
  await Directory(parentDir).create(recursive: true);
  final zip = File(p.join(Directory.systemTemp.path, p.basename(Uri.parse(r.url).path)));
  onLine?.call('Baixando Flutter ${r.version}…');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    HttpClientResponse? res;
    try {
      res = await openDirect(client, Uri.parse(r.url));
    } catch (e) {
      onLine?.call(trf('A conexão direta falhou: {0}', [e]));
    }
    final String hash;
    if (res == null) {
      onLine?.call(tr('Baixando pela conexão do Windows…'));
      await downloadWithWindows(
        r.url,
        zip,
        onBytes: (got, total) {
          if (total > 0) onProgress?.call(got / total);
          onBytes?.call(got, total);
        },
      );
      hash = (await sha256.bind(zip.openRead()).first).toString();
    } else {
      if (res.statusCode != 200) {
        throw ToolchainException(trf('Download do Flutter falhou (HTTP {0}).', [res.statusCode]));
      }
      final total = res.contentLength;
      final sink = zip.openWrite();
      final digest = _DigestSink();
      final hasher = sha256.startChunkedConversion(digest);
      var got = 0;
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          hasher.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress?.call(got / total);
          onBytes?.call(got, total);
        }
      } finally {
        await sink.close();
        hasher.close();
      }
      hash = digest.value.toString();
    }
    if (hash != r.sha256) {
      await zip.delete();
      throw ToolchainException(tr('O arquivo do Flutter veio corrompido. Tente de novo.'));
    }
  } on ToolchainException {
    rethrow;
  } catch (e) {
    throw ToolchainException(trf('Não foi possível baixar o Flutter: {0}', [e]));
  } finally {
    client.close(force: true);
  }
  onProgress?.call(1);
  onDownloaded?.call();
  onLine?.call(trf('Extraindo em {0}…', [parentDir]));
  // Windows 10+ ships bsdtar, which extracts zips much faster than PowerShell.
  final tar = _system32('tar.exe');
  final x = await Process.run(File(tar).existsSync() ? tar : 'tar', [
    '-xf',
    zip.path,
    '-C',
    parentDir,
  ]);
  await zip.delete().catchError((_) => zip);
  if (x.exitCode != 0 || !File(p.join(root, 'bin', 'flutter.bat')).existsSync()) {
    throw ToolchainException(trf('Não foi possível extrair o Flutter: {0}', [x.stderr]));
  }
  if (addToPath) await addToUserPath(p.join(root, 'bin'));
  onLine?.call(
    trf('Flutter instalado em {0}{1}.', [
      root,
      addToPath ? tr(' (adicionado ao PATH do usuário)') : '',
    ]),
  );
  return root;
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Appends [dir] to the user's PATH (no admin), if missing.
Future<void> addToUserPath(String dir) async {
  await Process.run(
    'powershell',
    [
      '-NoProfile',
      '-Command',
      r"$p = [Environment]::GetEnvironmentVariable('Path', 'User'); "
          r"if (-not (($p -split ';') -contains $env:FX_ADD)) { "
          r"[Environment]::SetEnvironmentVariable('Path', (($p.TrimEnd(';') + ';' + $env:FX_ADD).TrimStart(';')), 'User') }",
    ],
    environment: {'FX_ADD': dir},
  );
}
