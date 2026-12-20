import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// Keeps the OpenRouter key in `<app data>\ai\openrouter.key`, encrypted
/// with Windows data protection (DPAPI: only this Windows user can read it).
/// Never in plain text, in the project or in a log.
class AiKeyStore {
  AiKeyStore(String appDataDir) : file = File(p.join(appDataDir, 'ai', 'openrouter.key'));

  /// The key of another AI ([name]: `google`, `openai`…), kept the same way.
  AiKeyStore.named(String appDataDir, String name)
    : file = File(p.join(appDataDir, 'ai', 'keys', '$name.key'));

  /// Any other secret kept at [path] the same way (e.g. Supabase tokens).
  AiKeyStore.at(String path) : file = File(path);

  final File file;

  String? read() {
    try {
      if (!file.existsSync()) return null;
      final bytes = file.readAsBytesSync();
      final plain = Platform.isWindows ? _dpapi(bytes, protect: false) : bytes;
      if (plain == null) return null;
      final key = String.fromCharCodes(plain).trim();
      return key.isEmpty ? null : key;
    } catch (_) {
      return null;
    }
  }

  void write(String key) {
    final plain = Uint8List.fromList(key.codeUnits);
    final data = Platform.isWindows ? _dpapi(plain, protect: true) : plain;
    if (data == null) throw StateError('DPAPI failed');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(data, flush: true);
  }

  void delete() {
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }
}

final class _Blob extends Struct {
  @Uint32()
  external int cbData;
  external Pointer<Uint8> pbData;
}

typedef _CryptNative = Int32 Function(
  Pointer<_Blob>,
  Pointer<Utf16>,
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_Blob>,
);
typedef _CryptDart = int Function(
  Pointer<_Blob>,
  Pointer<Utf16>,
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_Blob>,
);
typedef _CryptUnprotectNative = Int32 Function(
  Pointer<_Blob>,
  Pointer<Pointer<Utf16>>,
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_Blob>,
);
typedef _CryptUnprotectDart = int Function(
  Pointer<_Blob>,
  Pointer<Pointer<Utf16>>,
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_Blob>,
);

/// CryptProtectData / CryptUnprotectData for the current user.
Uint8List? _dpapi(Uint8List input, {required bool protect}) {
  const uiForbidden = 0x1;
  final crypt32 = DynamicLibrary.open('crypt32.dll');
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final localFree = kernel32
      .lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>(
        'LocalFree',
      );
  final inBlob = calloc<_Blob>();
  final outBlob = calloc<_Blob>();
  final buf = calloc<Uint8>(input.isEmpty ? 1 : input.length);
  try {
    buf.asTypedList(input.length).setAll(0, input);
    inBlob.ref
      ..cbData = input.length
      ..pbData = buf;
    final ok = protect
        ? crypt32.lookupFunction<_CryptNative, _CryptDart>('CryptProtectData')(
            inBlob,
            nullptr,
            nullptr,
            nullptr,
            nullptr,
            uiForbidden,
            outBlob,
          )
        : crypt32.lookupFunction<_CryptUnprotectNative, _CryptUnprotectDart>('CryptUnprotectData')(
            inBlob,
            nullptr,
            nullptr,
            nullptr,
            nullptr,
            uiForbidden,
            outBlob,
          );
    if (ok == 0) return null;
    final out = Uint8List.fromList(outBlob.ref.pbData.asTypedList(outBlob.ref.cbData));
    localFree(outBlob.ref.pbData.cast());
    return out;
  } finally {
    calloc.free(buf);
    calloc.free(inBlob);
    calloc.free(outBlob);
  }
}
