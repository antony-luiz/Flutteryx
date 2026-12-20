import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/net/bundled_certificates.dart';

/// A test-only authority (test/core/tls) that Windows does not know, like the
/// roots a freshly installed Windows is missing.
void main() {
  late HttpServer server;
  final dir = '${Directory.current.path}/test/core/tls';
  final ca = File('$dir/ca.pem').readAsStringSync();

  setUp(() async {
    final ctx = SecurityContext()
      ..useCertificateChain('$dir/server.pem')
      ..usePrivateKey('$dir/server.key');
    server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, ctx);
    server.listen(
      (r) => r.response
        ..write('ok')
        ..close(),
    );
  });
  tearDown(() => server.close(force: true));

  Future<String> get(SecurityContext ctx) async {
    final client = HttpClient(context: ctx);
    try {
      final res = await (await client.getUrl(Uri.parse('https://localhost:${server.port}/')))
          .close();
      return await res.transform(const SystemEncoding().decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  test('Windows has root certificates to add', () {
    expect(windowsStoreCertificates('ROOT').length, greaterThan(5));
  });

  test('the shipped list counts together with the Windows roots', () async {
    expect(await get(trustedContext(extraPem: ca)), 'ok');
    expect(await get(trustedContext(extraPem: ca, windowsRoots: false)), 'ok');
  });

  test('an authority in neither list is refused', () async {
    await expectLater(get(trustedContext(extraPem: '')), throwsA(isA<HandshakeException>()));
  });
}
