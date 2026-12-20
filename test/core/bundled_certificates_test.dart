import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/net/bundled_certificates.dart';
import 'package:flutterloom/core/net/ca_bundle.dart';

void main() {
  test('the shipped list is valid', () {
    expect(RegExp('BEGIN CERTIFICATE').allMatches(caBundlePem).length, greaterThan(100));
    expect(() => trustedContext(windowsRoots: false), returnsNormally);
    expect(() => trustedContext(), returnsNormally);
    expect(DateTime.parse(caBundleNextReview).isAfter(DateTime.parse(caBundleDate)), isTrue);
  });

  group('live services, trusting only the shipped list', () {
    const hosts = ['api.supabase.com', 'openrouter.ai', 'storage.googleapis.com', 'curl.se'];

    Future<int> status(String host) async {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final res = await (await client.getUrl(Uri.https(host))).close();
        await res.drain<void>();
        return res.statusCode;
      } finally {
        client.close(force: true);
      }
    }

    for (final host in hosts) {
      test(host, () async {
        final code = await HttpOverrides.runWithHttpOverrides(
          () => status(host),
          BundledCertificates(windowsRoots: false),
        );
        expect(code, greaterThan(0));
      }, tags: 'cli');
      test('$host, with the Windows roots too', () async {
        final code = await HttpOverrides.runWithHttpOverrides(
          () => status(host),
          BundledCertificates(),
        );
        expect(code, greaterThan(0));
      }, tags: 'cli');
    }

    test('with no certificates at all the connection is refused', () async {
      await expectLater(
        HttpOverrides.runWithHttpOverrides(() => status(hosts.first), _NoCertificates()),
        throwsA(isA<HandshakeException>()),
      );
    }, tags: 'cli');
  });
}

class _NoCertificates extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(SecurityContext(withTrustedRoots: false));
}
