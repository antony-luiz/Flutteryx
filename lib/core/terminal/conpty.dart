import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// Windows pseudo console (ConPTY): a real console for PowerShell, whose
// output (with colors and cursor moves) is drawn by the terminal panel.

const _procThreadAttributePseudoConsole = 0x00020016;
const _extendedStartupInfoPresent = 0x00080000;
const _createUnicodeEnvironment = 0x00000400;
const _infinite = 0xFFFFFFFF;

final class _StartupInfoEx extends Struct {
  @Uint32()
  external int cb;
  external Pointer<Utf16> lpReserved;
  external Pointer<Utf16> lpDesktop;
  external Pointer<Utf16> lpTitle;
  @Uint32()
  external int dwX;
  @Uint32()
  external int dwY;
  @Uint32()
  external int dwXSize;
  @Uint32()
  external int dwYSize;
  @Uint32()
  external int dwXCountChars;
  @Uint32()
  external int dwYCountChars;
  @Uint32()
  external int dwFillAttribute;
  @Uint32()
  external int dwFlags;
  @Uint16()
  external int wShowWindow;
  @Uint16()
  external int cbReserved2;
  external Pointer<Uint8> lpReserved2;
  @IntPtr()
  external int hStdInput;
  @IntPtr()
  external int hStdOutput;
  @IntPtr()
  external int hStdError;
  external Pointer<Void> lpAttributeList;
}

final class _ProcessInformation extends Struct {
  @IntPtr()
  external int hProcess;
  @IntPtr()
  external int hThread;
  @Uint32()
  external int dwProcessId;
  @Uint32()
  external int dwThreadId;
}

DynamicLibrary get _k32 => DynamicLibrary.open('kernel32.dll');

final _createPipe = _k32
    .lookupFunction<
      Int32 Function(Pointer<IntPtr>, Pointer<IntPtr>, Pointer<Void>, Uint32),
      int Function(Pointer<IntPtr>, Pointer<IntPtr>, Pointer<Void>, int)
    >('CreatePipe');
final _createPseudoConsole = _k32
    .lookupFunction<
      Int32 Function(Uint32, IntPtr, IntPtr, Uint32, Pointer<IntPtr>),
      int Function(int, int, int, int, Pointer<IntPtr>)
    >('CreatePseudoConsole');
final _resizePseudoConsole = _k32
    .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>('ResizePseudoConsole');
final _closePseudoConsole = _k32.lookupFunction<Void Function(IntPtr), void Function(int)>(
  'ClosePseudoConsole',
);
final _initAttrList = _k32
    .lookupFunction<
      Int32 Function(Pointer<Void>, Uint32, Uint32, Pointer<IntPtr>),
      int Function(Pointer<Void>, int, int, Pointer<IntPtr>)
    >('InitializeProcThreadAttributeList');
final _updateAttr = _k32
    .lookupFunction<
      Int32 Function(Pointer<Void>, Uint32, IntPtr, IntPtr, IntPtr, Pointer<Void>, Pointer<Void>),
      int Function(Pointer<Void>, int, int, int, int, Pointer<Void>, Pointer<Void>)
    >('UpdateProcThreadAttribute');
final _deleteAttrList = _k32
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'DeleteProcThreadAttributeList',
    );
final _createProcess = _k32
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<Void>,
        Int32,
        Uint32,
        Pointer<Void>,
        Pointer<Utf16>,
        Pointer<_StartupInfoEx>,
        Pointer<_ProcessInformation>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<Void>,
        int,
        int,
        Pointer<Void>,
        Pointer<Utf16>,
        Pointer<_StartupInfoEx>,
        Pointer<_ProcessInformation>,
      )
    >('CreateProcessW');
final _writeFile = _k32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
      int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)
    >('WriteFile');
final _closeHandle = _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
final _terminateProcess = _k32
    .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>('TerminateProcess');

int _coord(int cols, int rows) => (cols & 0xFFFF) | ((rows & 0xFFFF) << 16);

/// Quotes [arg] for a Windows command line (CommandLineToArgvW rules).
String quoteWindowsArg(String arg) {
  if (arg.isNotEmpty && !arg.contains(RegExp(r'[\s"]'))) return arg;
  final b = StringBuffer('"');
  var slashes = 0;
  for (final ch in arg.split('')) {
    if (ch == r'\') {
      slashes++;
      continue;
    }
    if (ch == '"') {
      b.write(r'\' * (slashes * 2 + 1));
    } else {
      b.write(r'\' * slashes);
    }
    slashes = 0;
    b.write(ch);
  }
  b.write(r'\' * (slashes * 2));
  b.write('"');
  return b.toString();
}

/// A program running in a Windows pseudo console.
class PtyProcess {
  PtyProcess._(this._hpc, this._process, this._thread, this._inWrite, this._outRead);

  final int _hpc;
  final int _process;
  final int _thread;
  final int _inWrite;
  final int _outRead;
  bool _closed = false;

  final _output = StreamController<String>.broadcast();
  final _exit = Completer<int>();

  /// Consoles still open. Their reader and exit waiter block inside Windows
  /// until the program ends, and a blocked isolate keeps Flutteryx's process
  /// alive after its window closes: [killAll] ends them on exit.
  static final _live = <PtyProcess>{};

  /// Consoles not ended yet.
  static int get openCount => _live.length;

  /// Ends every open console (Flutteryx is closing).
  static void killAll() {
    for (final pty in _live.toList()) {
      pty.kill();
    }
  }

  /// What the program writes (VT text: colors, cursor moves).
  Stream<String> get output => _output.stream;

  /// Ends with the exit code.
  Future<int> get exitCode => _exit.future;

  /// Whether Windows has pseudo consoles (Windows 10 1809+).
  static bool get supported {
    if (!Platform.isWindows) return false;
    try {
      _k32.lookup('CreatePseudoConsole');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Starts [executable] with [arguments] in a [columns]×[rows] console, in
  /// [workingDirectory], with [environment] (the whole block; null: this
  /// process's). Null when it could not start.
  static PtyProcess? start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    int columns = 120,
    int rows = 30,
  }) {
    if (!supported) return null;
    return using((arena) {
      final inRead = arena<IntPtr>();
      final inWrite = arena<IntPtr>();
      final outRead = arena<IntPtr>();
      final outWrite = arena<IntPtr>();
      if (_createPipe(inRead, inWrite, nullptr, 0) == 0) return null;
      if (_createPipe(outRead, outWrite, nullptr, 0) == 0) {
        _closeHandle(inRead.value);
        _closeHandle(inWrite.value);
        return null;
      }
      final hpc = arena<IntPtr>();
      final hr = _createPseudoConsole(_coord(columns, rows), inRead.value, outWrite.value, 0, hpc);
      // The console has its own copies of these ends.
      _closeHandle(inRead.value);
      _closeHandle(outWrite.value);
      if (hr != 0) {
        _closeHandle(inWrite.value);
        _closeHandle(outRead.value);
        return null;
      }
      final size = arena<IntPtr>();
      _initAttrList(nullptr, 1, 0, size);
      final attrs = arena<Uint8>(size.value).cast<Void>();
      if (_initAttrList(attrs, 1, 0, size) == 0 ||
          _updateAttr(
                attrs,
                0,
                _procThreadAttributePseudoConsole,
                hpc.value,
                sizeOf<IntPtr>(),
                nullptr,
                nullptr,
              ) ==
              0) {
        _closePseudoConsole(hpc.value);
        _closeHandle(inWrite.value);
        _closeHandle(outRead.value);
        return null;
      }
      final si = arena<_StartupInfoEx>();
      si.ref.cb = sizeOf<_StartupInfoEx>();
      si.ref.lpAttributeList = attrs;
      // No std handles of this process: the child talks only to the console
      // (otherwise it writes to this process's redirected output).
      si.ref.dwFlags = 0x00000100; // STARTF_USESTDHANDLES
      final pi = arena<_ProcessInformation>();
      final cmd = [executable, ...arguments].map(quoteWindowsArg).join(' ');
      Pointer<Void> env = nullptr;
      if (environment != null) {
        final block =
            '${environment.entries.map((e) => '${e.key}=${e.value}').join('\u0000')}'
            '\u0000\u0000';
        env = block.toNativeUtf16(allocator: arena).cast();
      }
      final ok = _createProcess(
        nullptr,
        cmd.toNativeUtf16(allocator: arena),
        nullptr,
        nullptr,
        0,
        _extendedStartupInfoPresent | (environment != null ? _createUnicodeEnvironment : 0),
        env,
        workingDirectory == null ? nullptr : workingDirectory.toNativeUtf16(allocator: arena),
        si,
        pi,
      );
      _deleteAttrList(attrs);
      if (ok == 0) {
        _closePseudoConsole(hpc.value);
        _closeHandle(inWrite.value);
        _closeHandle(outRead.value);
        return null;
      }
      final pty = PtyProcess._(
        hpc.value,
        pi.ref.hProcess,
        pi.ref.hThread,
        inWrite.value,
        outRead.value,
      );
      _live.add(pty);
      pty._listen();
      return pty;
    });
  }

  void _listen() {
    final port = ReceivePort();
    final decoder = const Utf8Decoder(allowMalformed: true)
        .startChunkedConversion(_SinkFn(_output.add));
    port.listen((msg) {
      if (msg is Uint8List) {
        decoder.add(msg);
      } else {
        port.close();
        decoder.close();
      }
    });
    Isolate.spawn(_readLoop, (_outRead, port.sendPort));
    final exitPort = ReceivePort();
    exitPort.first.then((code) {
      // Ending the console makes the reader see the end of its pipe.
      _shutdown();
      if (!_exit.isCompleted) _exit.complete(code as int);
    });
    Isolate.spawn(_waitExit, (_process, exitPort.sendPort));
  }

  /// Sends what the user typed (keys as VT sequences).
  void write(String data) {
    if (_closed) return;
    final bytes = utf8.encode(data);
    using((arena) {
      final buf = arena<Uint8>(bytes.length);
      buf.asTypedList(bytes.length).setAll(0, bytes);
      final written = arena<Uint32>();
      _writeFile(_inWrite, buf, bytes.length, written, nullptr);
    });
  }

  void resize(int columns, int rows) {
    if (_closed || columns <= 0 || rows <= 0) return;
    _resizePseudoConsole(_hpc, _coord(columns, rows));
  }

  /// Ends the program and its console.
  void kill() {
    if (_closed) return;
    _terminateProcess(_process, 1);
    _shutdown();
  }

  void _shutdown() {
    if (_closed) return;
    _closed = true;
    _live.remove(this);
    _closePseudoConsole(_hpc);
    _closeHandle(_inWrite);
    _closeHandle(_thread);
    _closeHandle(_process);
  }
}

class _SinkFn implements Sink<String> {
  _SinkFn(this._f);
  final void Function(String) _f;
  @override
  void add(String data) {
    if (data.isNotEmpty) _f(data);
  }

  @override
  void close() {}
}

void _readLoop((int, SendPort) args) {
  final (handle, port) = args;
  final read = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
        int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)
      >('ReadFile');
  final close = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  final buf = calloc<Uint8>(8192);
  final got = calloc<Uint32>();
  while (true) {
    final ok = read(handle, buf, 8192, got, nullptr);
    if (ok == 0 || got.value == 0) break;
    port.send(Uint8List.fromList(buf.asTypedList(got.value)));
  }
  calloc.free(buf);
  calloc.free(got);
  close(handle);
  port.send(null);
}

void _waitExit((int, SendPort) args) {
  final (process, port) = args;
  final k = DynamicLibrary.open('kernel32.dll');
  final wait = k.lookupFunction<Uint32 Function(IntPtr, Uint32), int Function(int, int)>(
    'WaitForSingleObject',
  );
  final code = k
      .lookupFunction<Int32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>(
        'GetExitCodeProcess',
      );
  wait(process, _infinite);
  final out = calloc<Uint32>();
  code(process, out);
  final c = out.value;
  calloc.free(out);
  port.send(c);
}
