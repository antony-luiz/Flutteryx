import 'dart:io';

/// Sends a file or folder to the Windows Recycle Bin, so a deletion made by
/// mistake can be undone there. Returns false when it is still in place.
/// Replaced in tests, which must not touch the real Recycle Bin.
Future<bool> Function(String path) moveToRecycleBin = _sendToRecycleBin;

Future<bool> _sendToRecycleBin(String path) async {
  const script =
      r"$ErrorActionPreference = 'Stop'; "
      r'try { '
      r'Add-Type -AssemblyName Microsoft.VisualBasic; '
      r'$fs = [Microsoft.VisualBasic.FileIO.FileSystem]; '
      r"if (Test-Path -LiteralPath $env:FX_DELETE -PathType Container) { "
      r"$fs::DeleteDirectory($env:FX_DELETE, 'OnlyErrorDialogs', 'SendToRecycleBin') "
      r"} else { $fs::DeleteFile($env:FX_DELETE, 'OnlyErrorDialogs', 'SendToRecycleBin') } "
      r'} catch { exit 1 }';
  try {
    await Process.run(
      'powershell',
      ['-NoProfile', '-NonInteractive', '-Command', script],
      environment: {'FX_DELETE': path},
    );
  } on ProcessException {
    return false;
  }
  return FileSystemEntity.typeSync(path, followLinks: false) == FileSystemEntityType.notFound;
}
