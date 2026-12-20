import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/flutter_cli/flutter_sdk.dart';
import '../../core/project/settings.dart';

/// `%APPDATA%\Flutteryx`; overridden in tests so nothing touches the
/// real profile.
final appDataDirProvider = Provider<String>((ref) => appDataDir());

final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => SettingsStore(ref.read(appDataDirProvider)),
);

class SettingsController extends Notifier<Settings> {
  @override
  Settings build() => ref.read(settingsStoreProvider).load();

  void update(Settings Function(Settings) f) {
    state = f(state);
    ref.read(settingsStoreProvider).save(state);
  }
}

final settingsProvider = NotifierProvider<SettingsController, Settings>(SettingsController.new);

/// Tab of Configurações to show (by name: general, editor, appearance, ai,
/// license, about), set before opening it (command palette).
final settingsTabRequest = ValueNotifier<String?>(null);

/// The located Flutter SDK (null when not found).
final sdkProvider = FutureProvider<FlutterSdk?>((ref) async {
  final configured = ref.watch(settingsProvider.select((s) => s.flutterSdkPath));
  final sdk = await locateFlutterSdk(configured: configured);
  if (sdk == null) return null;
  return withVersion(sdk);
});
