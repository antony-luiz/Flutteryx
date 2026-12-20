import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/toolchain/toolchain.dart';
import 'package:path/path.dart' as p;

void main() {
  test('detects every build component', () {
    final t = detectTools();
    expect(t.keys, containsAll([ToolId.git, ToolId.windows, ToolId.web, ToolId.android]));
    for (final s in t.values) {
      // Installed tools always say where/which.
      if (s.installed) expect(s.detail, isNotNull, reason: '${s.id}');
    }
  });

  test('stable Flutter release is read from the official manifest', () {
    final r = FlutterRelease.stableFrom({
      'base_url': 'https://storage.googleapis.com/flutter_infra_release/releases',
      'current_release': {'stable': 'bbb', 'beta': 'aaa'},
      'releases': [
        {'hash': 'aaa', 'channel': 'beta', 'version': '3.50.0-pre', 'archive': 'beta/x.zip'},
        {
          'hash': 'bbb',
          'channel': 'stable',
          'version': '3.47.1',
          'archive': 'stable/windows/flutter_windows_3.47.1-stable.zip',
          'sha256': 'ABC',
        },
      ],
    })!;
    expect(r.version, '3.47.1');
    expect(r.url, endsWith('/stable/windows/flutter_windows_3.47.1-stable.zip'));
    expect(r.sha256, 'abc');
    expect(FlutterRelease.stableFrom({'releases': []}), isNull);
  });

  test('live manifest has a stable release', () async {
    final r = await latestStableFlutter();
    expect(r, isNotNull);
    expect(r!.url, startsWith('https://storage.googleapis.com/'));
    expect(r.sha256, hasLength(64));
  });

  test('winget commands: only the C++ workload of Visual Studio', () {
    expect(wingetIds[ToolId.windows], 'Microsoft.VisualStudio.2022.BuildTools');
    expect(wingetExtra[ToolId.windows]!.last, contains('Microsoft.VisualStudio.Workload.VCTools'));
    expect(wingetIds[ToolId.git], 'Git.Git');
  });

  group('installing the SDK', () {
    late Directory work;
    late HttpServer server;
    late List<int> zip;

    setUpAll(() async {
      // A tiny zip shaped like Flutter's: flutter/bin/flutter.bat.
      work = Directory.systemTemp.createTempSync('fx_tool');
      final src = Directory(p.join(work.path, 'src', 'flutter', 'bin'))
        ..createSync(recursive: true);
      File(p.join(src.path, 'flutter.bat')).writeAsStringSync('@echo flutter');
      final zipPath = p.join(work.path, 'flutter_windows_test.zip');
      final r = await Process.run('tar', [
        '-a',
        '-cf',
        zipPath,
        '-C',
        p.join(work.path, 'src'),
        'flutter',
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      zip = File(zipPath).readAsBytesSync();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.contentLength = zip.length;
        req.response.add(zip);
        await req.response.close();
      });
    });
    tearDownAll(() async {
      await server.close(force: true);
      work.deleteSync(recursive: true);
    });

    FlutterRelease rel(String sha) => FlutterRelease(
      version: 'teste',
      url: 'http://127.0.0.1:${server.port}/flutter_windows_test.zip',
      sha256: sha,
    );

    test('downloads, checks and extracts (PATH untouched in tests)', () async {
      final parent = p.join(work.path, 'dest');
      final lines = <String>[];
      final progress = <double>[];
      final root = await installFlutterSdk(
        rel(sha256.convert(zip).toString()),
        parent,
        onLine: lines.add,
        onProgress: progress.add,
        addToPath: false,
      );
      expect(root, p.join(parent, 'flutter'));
      expect(File(p.join(root, 'bin', 'flutter.bat')).readAsStringSync(), '@echo flutter');
      expect(progress.last, 1.0);
      expect(lines.last, isNot(contains('PATH')));
      // Running it again just reuses the SDK.
      expect(await installFlutterSdk(rel('x'), parent, addToPath: false), root);
    });

    test('a corrupted download is refused', () async {
      await expectLater(
        installFlutterSdk(rel('0' * 64), p.join(work.path, 'dest2'), addToPath: false),
        throwsA(isA<ToolchainException>()),
      );
      expect(
        File(p.join(work.path, 'dest2', 'flutter', 'bin', 'flutter.bat')).existsSync(),
        isFalse,
      );
    });

    test('a non-empty target folder is not overwritten', () async {
      final parent = p.join(work.path, 'dest3');
      File(p.join(parent, 'flutter', 'meu-arquivo.txt'))
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
      await expectLater(
        installFlutterSdk(rel(sha256.convert(zip).toString()), parent, addToPath: false),
        throwsA(isA<ToolchainException>()),
      );
    });
  });

  test('child processes see tools installed after the app started', () {
    final env = toolEnvironment(extra: {'X': '1'});
    expect(env['X'], '1');
    final path = env['PATH'];
    if (path != null) {
      for (final d in knownToolDirs()) {
        if (Directory(d).existsSync()) expect(path.toLowerCase(), contains(d.toLowerCase()));
      }
    }
    expect(jsonEncode(env), isNotEmpty);
  });
}
