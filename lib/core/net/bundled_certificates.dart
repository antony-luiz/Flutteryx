import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'ca_bundle.dart';

final _pemBlock = RegExp(r'-----BEGIN CERTIFICATE-----([\s\S]*?)-----END CERTIFICATE-----');

/// The certificates of a PEM text, as DER.
Iterable<Uint8List> derOfPem(String pem) =>
    _pemBlock.allMatches(pem).map((m) => base64Decode(m.group(1)!.replaceAll(RegExp(r'\s'), '')));

String _pemOf(Uint8List der) {
  final b64 = base64Encode(der);
  final lines = [
    for (var i = 0; i < b64.length; i += 64) b64.substring(i, (i + 64).clamp(0, b64.length)),
  ];
  return '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n-----END CERTIFICATE-----\n';
}

final class _CertContext extends Struct {
  @Uint32()
  external int encodingType;
  external Pointer<Uint8> encoded;
  @Uint32()
  external int encodedLength;
  external Pointer<Void> info;
  external Pointer<Void> store;
}

/// The certificates of a Windows system store (`ROOT`, `Disallowed`…) of the
/// current user, which also shows the computer's and the company's ones.
List<Uint8List> windowsStoreCertificates(String store) {
  if (!Platform.isWindows) return const [];
  final crypt32 = DynamicLibrary.open('crypt32.dll');
  final open = crypt32
      .lookupFunction<
        Pointer<Void> Function(IntPtr, Pointer<Utf16>),
        Pointer<Void> Function(int, Pointer<Utf16>)
      >('CertOpenSystemStoreW');
  final next = crypt32
      .lookupFunction<
        Pointer<_CertContext> Function(Pointer<Void>, Pointer<_CertContext>),
        Pointer<_CertContext> Function(Pointer<Void>, Pointer<_CertContext>)
      >('CertEnumCertificatesInStore');
  final close = crypt32
      .lookupFunction<Int32 Function(Pointer<Void>, Uint32), int Function(Pointer<Void>, int)>(
        'CertCloseStore',
      );
  final name = store.toNativeUtf16();
  final out = <Uint8List>[];
  try {
    final handle = open(0, name);
    if (handle == nullptr) return out;
    var cert = next(handle, nullptr);
    while (cert != nullptr) {
      final c = cert.ref;
      out.add(Uint8List.fromList(c.encoded.asTypedList(c.encodedLength)));
      cert = next(handle, cert);
    }
    close(handle, 0);
  } finally {
    calloc.free(name);
  }
  return out;
}

/// Trusts [extraPem] (the shipped list) and, on Windows, the computer's own
/// root certificates, all checked the same way by the app. Certificates that
/// Windows marks as not trusted (`Disallowed`) are left out of both.
SecurityContext trustedContext({String extraPem = caBundlePem, bool windowsRoots = true}) {
  if (!Platform.isWindows) {
    return SecurityContext(withTrustedRoots: windowsRoots)
      ..setTrustedCertificatesBytes(utf8.encode(extraPem));
  }
  final ctx = SecurityContext(withTrustedRoots: false);
  final blocked = {for (final d in windowsStoreCertificates('Disallowed')) base64Encode(d)};
  final seen = <String>{};
  for (final der in [
    ...derOfPem(extraPem),
    if (windowsRoots) ...windowsStoreCertificates('ROOT'),
  ]) {
    final key = base64Encode(der);
    if (blocked.contains(key) || !seen.add(key)) continue;
    try {
      ctx.setTrustedCertificatesBytes(utf8.encode(_pemOf(der)));
    } on TlsException {
      // A certificate the app's TLS library cannot read: the others still count.
    }
  }
  return ctx;
}

/// Makes every [HttpClient] trust the shipped list and the Windows roots. A
/// freshly installed Windows has few root certificates and fetches the others
/// only while it checks a connection itself, so the app's connections would be
/// refused there. Nothing is less verified: this only adds trusted roots.
class BundledCertificates extends HttpOverrides {
  BundledCertificates({this.windowsRoots = true});

  final bool windowsRoots;

  // Built on the first connection, so it costs nothing at startup.
  late final SecurityContext? _context = () {
    try {
      return trustedContext(windowsRoots: windowsRoots);
    } on Object {
      return null;
    }
  }();

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context ?? _context);
}
