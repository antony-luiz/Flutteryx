import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/settings.dart';
import 'package:flutterloom/core/toolchain/elevation.dart';
import 'package:flutterloom/core/toolchain/toolchain.dart';
import 'package:path/path.dart' as p;

/// What a freshly installed Windows does to the app's own HTTP client.
Future<HttpClientResponse> _refused(HttpClient client, Uri url) async =>
    throw const HandshakeException('CERTIFICATE_VERIFY_FAILED');

void main() {
  final original = openDirect;
  late Directory tmp;
  late HttpServer server;
  late Map<String, List<int>> files;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('fx clean');
    files = {};
    openDirect = _refused;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final body = files[req.uri.path];
      if (body == null) {
        req.response.statusCode = 404;
      } else {
        req.response.contentLength = body.length;
        if (req.method != 'HEAD') req.response.add(body);
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    openDirect = original;
    await server.close(force: true);
    tmp.deleteSync(recursive: true);
  });

  String url(String path) => 'http://127.0.0.1:${server.port}$path';

  List<int> flutterZip() {
    final src = Directory(p.join(tmp.path, 'src', 'flutter', 'bin'))..createSync(recursive: true);
    File(p.join(src.path, 'flutter.bat')).writeAsStringSync('@echo off\n');
    final zip = p.join(tmp.path, 'flutter.zip');
    final tar = p.join(Platform.environment['SystemRoot']!, 'System32', 'tar.exe');
    final r = Process.runSync(tar, ['-a', '-cf', zip, '-C', p.join(tmp.path, 'src'), 'flutter']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return File(zip).readAsBytesSync();
  }

  test('the list of releases comes through Windows when the app is refused', () async {
    files['/releases.json'] = utf8.encode(
      jsonEncode({
        'base_url': 'https://x',
        'releases': [
          {'version': '3.47.9', 'channel': 'stable', 'archive': 'f.zip', 'sha256': 'AB'},
        ],
      }),
    );
    final log = <String>[];
    final r = await stableFlutterRelease('3.47.9', url: url('/releases.json'), onLine: log.add);
    expect(r?.url, 'https://x/f.zip');
    expect(log.first, contains('CERTIFICATE_VERIFY_FAILED'));
  });

  test('when both fail, the reason is in the details', () async {
    final log = <String>[];
    expect(await stableFlutterRelease('3.47.9', url: url('/nada'), onLine: log.add), isNull);
    expect(log, hasLength(3));
  });

  test('Flutter is downloaded through Windows, with progress and checksum', () async {
    final zip = flutterZip();
    files['/f.zip'] = zip;
    final seen = <int>[];
    final root = await installFlutterSdk(
      FlutterRelease(version: '3.47.9', url: url('/f.zip'), sha256: sha256.convert(zip).toString()),
      p.join(tmp.path, 'out'),
      addToPath: false,
      onBytes: (got, total) {
        expect(total, zip.length);
        seen.add(got);
      },
    );
    expect(File(p.join(root, 'bin', 'flutter.bat')).existsSync(), isTrue);
    expect(seen.last, zip.length);

    await expectLater(
      installFlutterSdk(
        FlutterRelease(version: '3.47.9', url: url('/f.zip'), sha256: 'errado'),
        p.join(tmp.path, 'other'),
        addToPath: false,
      ),
      throwsA(isA<ToolchainException>()),
    );
  });

  test('the Windows shell runs a command and gives its exit code', () async {
    final cmd = p.join(Platform.environment['SystemRoot']!, 'System32', 'cmd.exe');
    expect(await shellRun(cmd, '/d /s /c "exit 7"', verb: 'open'), 7);
    final log = p.join(tmp.path, 'saida.log');
    expect(await shellRun(cmd, '/d /s /c "echo funcionou > "$log" 2>&1"', verb: 'open'), 0);
    expect(File(log).readAsStringSync(), contains('funcionou'));
    expect(await shellRun(p.join(tmp.path, 'nao-existe.exe'), '', verb: 'open'), shellRefused);
  });

  test('winget parameters keep the Visual Studio options together', () {
    final params = wingetElevatedParams(ToolId.windows, r'C:\a b\w.log');
    expect(params, startsWith('/d /s /c "winget install --id '));
    expect(params, contains('--override "--wait --passive --add '));
    expect(params, endsWith(r'> "C:\a b\w.log" 2>&1"'));
  });

  test('the default projects folder is in the user folder', () {
    expect(
      defaultProjectsRoot(),
      p.join(Platform.environment['USERPROFILE']!, 'FlutteryxProjects'),
    );
  });
}
