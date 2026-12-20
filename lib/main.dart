import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'app/theme.dart';
import 'app/i18n.dart';
import 'core/flutter_cli/flutter_process.dart';
import 'core/net/bundled_certificates.dart';
import 'core/project/settings.dart';

/// Started at the very top of main (startup measurement).
final startupWatch = Stopwatch();

Future<void> main() async {
  startupWatch.start();
  WidgetsFlutterBinding.ensureInitialized();
  // Connections work on a freshly installed Windows too.
  HttpOverrides.global = BundledCertificates();
  // Interface language before the first text is built.
  appLanguage = resolveLanguage(SettingsStore().load().language);
  await windowManager.ensureInitialized();
  final options = WindowOptions(
    size: Size(1440, 900),
    minimumSize: Size(1200, 720),
    center: true,
    title: 'Flutteryx',
    titleBarStyle: TitleBarStyle.hidden,
    backgroundColor: Loom.bg,
  );
  unawaited(
    windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.maximize();
      await windowManager.setResizable(false);
      await windowManager.show();
      await windowManager.focus();
      // Close the native splash only after the maximized window has painted.
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      try {
        await const MethodChannel('flutteryx/splash').invokeMethod<void>('close');
      } on MissingPluginException {
        // Not the Windows runner (tests).
      }
    }),
  );
  await windowManager.setPreventClose(true);
  runApp(const ProviderScope(child: LoomApp()));
}

/// Kills every flutter/dart child process (no orphans) — used on exit.
Future<void> shutdownChildren() => ProcessRegistry.instance.killAll();
