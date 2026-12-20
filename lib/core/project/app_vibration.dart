// Vibrating with the phone's motor from an action: the helper the editor
// writes into the app as `lib/backend/app_vibration.dart` when the "Vibrar
// pelo motor" block is used (package vibration, added with `flutter pub add`).

const appVibrationFile = 'lib/backend/app_vibration.dart';

const appVibrationSource = r"""
import 'package:flutter/foundation.dart';
import 'package:vibration/vibration.dart';

/// Vibration with the phone's motor (written by Flutteryx). Unlike
/// HapticFeedback, it works even when the phone's "touch vibration" is off.
/// Does nothing on a computer, on the web or on phones without a motor.
class AppVibration {
  static bool? _has;
  static bool _amplitude = false;

  /// On: no vibration (a switch in the app's settings).
  static bool off = false;

  static Future<bool> _ok() async {
    if (off || kIsWeb) return false;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    if (_has == null) {
      try {
        _has = await Vibration.hasVibrator();
        _amplitude = await Vibration.hasAmplitudeControl();
      } catch (_) {
        _has = false;
      }
    }
    return _has!;
  }

  /// [ms] long, [strength] from 1 to 255 (phones that can't change it use
  /// their own).
  static Future<void> vibrate({int ms = 30, int strength = 150}) async {
    if (!await _ok()) return;
    try {
      await Vibration.vibrate(duration: ms, amplitude: _amplitude ? strength : -1);
    } catch (_) {}
  }

  static Future<void> light() => vibrate(ms: 18, strength: 90);
  static Future<void> medium() => vibrate(ms: 35, strength: 160);
  static Future<void> long() => vibrate(ms: 400, strength: 255);

  /// Two strong pulses (an error, a hit).
  static Future<void> heavy() async {
    if (!await _ok()) return;
    try {
      await Vibration.vibrate(
        pattern: const [0, 45, 70, 70],
        intensities: _amplitude ? const [0, 255, 0, 180] : const [],
      );
    } catch (_) {}
  }
}
""";
