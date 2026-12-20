import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

/// [shellRun] result when the administrator permission was refused, expired or
/// the program could not be started.
const shellRefused = -1223;

/// `cmd` exit code for a command it cannot find.
const commandNotFound = 9009;

final class _ShellExecuteInfo extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int fMask;
  @IntPtr()
  external int hwnd;
  external Pointer<Utf16> lpVerb;
  external Pointer<Utf16> lpFile;
  external Pointer<Utf16> lpParameters;
  external Pointer<Utf16> lpDirectory;
  @Int32()
  external int nShow;
  @IntPtr()
  external int hInstApp;
  external Pointer<Void> lpIDList;
  external Pointer<Utf16> lpClass;
  @IntPtr()
  external int hkeyClass;
  @Uint32()
  external int dwHotKey;
  @IntPtr()
  external int hIcon;
  @IntPtr()
  external int hProcess;
}

/// Starts [file] hidden through the Windows shell and waits for it; its exit
/// code, or [shellRefused]. With the `runas` verb Windows asks for permission
/// right away, on top of the window the user just clicked: an installer that
/// asks later, from the background, only blinks in the taskbar.
Future<int> shellRun(String file, String parameters, {String verb = 'runas'}) {
  final getForeground = DynamicLibrary.open('user32.dll')
      .lookupFunction<IntPtr Function(), int Function()>('GetForegroundWindow');
  final hwnd = getForeground();
  return Isolate.run(() => _shellRun(file, parameters, verb, hwnd));
}

int _shellRun(String file, String parameters, String verb, int hwnd) {
  final shell32 = DynamicLibrary.open('shell32.dll');
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final ole32 = DynamicLibrary.open('ole32.dll');
  final execute = shell32
      .lookupFunction<
        Int32 Function(Pointer<_ShellExecuteInfo>),
        int Function(Pointer<_ShellExecuteInfo>)
      >('ShellExecuteExW');
  final wait = kernel32.lookupFunction<Uint32 Function(IntPtr, Uint32), int Function(int, int)>(
    'WaitForSingleObject',
  );
  final exitCode = kernel32
      .lookupFunction<Int32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>(
        'GetExitCodeProcess',
      );
  final close = kernel32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  final coInit = ole32
      .lookupFunction<Int32 Function(Pointer<Void>, Uint32), int Function(Pointer<Void>, int)>(
        'CoInitializeEx',
      );
  final coUninit = ole32.lookupFunction<Void Function(), void Function()>('CoUninitialize');

  const apartmentThreaded = 0x2, disableOle1Dde = 0x4;
  // No error dialog: it would wait, hidden, for a click nobody can give.
  const noCloseProcess = 0x40, noAsync = 0x100, noErrorUi = 0x400;
  const hidden = 0, forever = 0xFFFFFFFF;

  final com = coInit(nullptr, apartmentThreaded | disableOle1Dde);
  final info = calloc<_ShellExecuteInfo>();
  final code = calloc<Uint32>();
  final verbPtr = verb.toNativeUtf16();
  final filePtr = file.toNativeUtf16();
  final paramsPtr = parameters.toNativeUtf16();
  try {
    info.ref
      ..cbSize = sizeOf<_ShellExecuteInfo>()
      ..fMask = noCloseProcess | noAsync | noErrorUi
      ..hwnd = hwnd
      ..lpVerb = verbPtr
      ..lpFile = filePtr
      ..lpParameters = paramsPtr
      ..nShow = hidden;
    if (execute(info) == 0 || info.ref.hProcess == 0) return shellRefused;
    final process = info.ref.hProcess;
    wait(process, forever);
    final ok = exitCode(process, code) != 0;
    close(process);
    return ok ? code.value.toSigned(32) : shellRefused;
  } finally {
    calloc.free(info);
    calloc.free(code);
    calloc.free(verbPtr);
    calloc.free(filePtr);
    calloc.free(paramsPtr);
    if (com >= 0) coUninit();
  }
}
