import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/flutter_cli/flutter_process.dart';
import '../editor/editor_controller.dart';

/// Saves open edits, stops running apps and starts Flutteryx again (e.g. to
/// apply a new interface language).
Future<void> restartApp(WidgetRef ref) async {
  await ref.read(editorProvider.notifier).save();
  await ProcessRegistry.instance.killAll();
  // The new process can't start while this one holds the single-instance mutex.
  try {
    await const MethodChannel('flutteryx/splash').invokeMethod<void>('releaseInstance');
  } on MissingPluginException {
    // Not the Windows runner.
  }
  await Process.start(Platform.resolvedExecutable, const [], mode: ProcessStartMode.detached);
  exit(0);
}
