// Confirming with biometrics from an action: the helper the editor writes
// into the app as `lib/backend/app_biometrics.dart` when the "Confirmar com
// biometria" block is used. Uses the `local_auth` package.

const appBiometricsFile = 'lib/backend/app_biometrics.dart';

const appBiometricsSource = r"""
import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

/// Biometrics of the app (written by Flutteryx).
class AppBiometrics {
  /// Asks the user to confirm with Face ID or the fingerprint (Windows
  /// Hello on a computer), showing [reason]. True when confirmed; false when
  /// cancelled, when it failed, or when the device has no biometrics (and on
  /// the web).
  static Future<bool> confirm(String reason) async {
    if (kIsWeb) return false;
    final auth = LocalAuthentication();
    try {
      if (!await auth.isDeviceSupported()) return false;
      return await auth.authenticate(
        localizedReason: reason,
        // Windows Hello may also take the PIN.
        biometricOnly: defaultTargetPlatform != TargetPlatform.windows,
      );
    } catch (e) {
      debugPrint('AppBiometrics.confirm: $e');
      return false;
    }
  }
}
""";

/// `class MainActivity: FlutterActivity()` → `FlutterFragmentActivity`:
/// local_auth on Android needs a FragmentActivity. Kotlin or Java; [src]
/// unchanged when it already is one (or isn't a Flutter activity).
String withFragmentActivity(String src) {
  if (src.contains('FlutterFragmentActivity')) return src;
  if (!RegExp(r'\bFlutterActivity\b').hasMatch(src)) return src;
  return src
      .replaceAll(
        'io.flutter.embedding.android.FlutterActivity',
        'io.flutter.embedding.android.FlutterFragmentActivity',
      )
      .replaceAll(RegExp(r'\bFlutterActivity\b'), 'FlutterFragmentActivity');
}
