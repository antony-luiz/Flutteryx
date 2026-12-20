import 'package:flutter/material.dart';

/// Light / dark mode of the app (written by Flutteryx). Change it with
/// `AppThemeMode.set(ThemeMode.dark)`; the app is rebuilt with it.
class AppThemeMode {
  AppThemeMode._();

  static final mode = ValueNotifier<ThemeMode>(ThemeMode.system);

  static void set(ThemeMode m) => mode.value = m;
}
