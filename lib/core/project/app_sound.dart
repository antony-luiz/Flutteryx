// Playing sounds from an action: the helper the editor writes into the app as
// `lib/backend/app_sound.dart` when the "Tocar som" block is used (package
// audioplayers, added with `flutter pub add`).

const appSoundFile = 'lib/backend/app_sound.dart';

const appSoundSource = r"""
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Sounds of the app (written by Flutteryx). Short effects can overlap
/// (a tap while another plays); the music plays one at a time, in a loop.
class AppSound {
  static final Map<String, List<AudioPlayer>> _effects = {};
  static final Map<String, int> _next = {};
  static AudioPlayer? _music;
  static bool _ready = false;

  /// On: no sound at all (a "mute" switch in the app's settings).
  static bool muted = false;

  /// `assets/sounds/x.mp3` → `sounds/x.mp3` (AssetSource adds `assets/`).
  static String _asset(String path) =>
      path.startsWith('assets/') ? path.substring('assets/'.length) : path;

  /// Mixes with music from other apps instead of stopping it.
  static Future<void> _setUp() async {
    if (_ready) return;
    _ready = true;
    try {
      await AudioPlayer.global.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
      );
    } catch (_) {}
  }

  /// Plays a short sound once. [volume] from 0 to 1.
  static Future<void> play(String path, {double volume = 1}) async {
    if (muted || path.isEmpty) return;
    try {
      await _setUp();
      // Three players per sound, in turn: fast taps don't cut each other.
      final players = _effects[path] ??= [];
      if (players.length < 3) {
        final p = AudioPlayer();
        await p.setReleaseMode(ReleaseMode.stop);
        players.add(p);
      }
      final i = (_next[path] ?? 0) % players.length;
      _next[path] = i + 1;
      final p = players[i];
      await p.stop();
      await p.play(AssetSource(_asset(path)), volume: volume.clamp(0.0, 1.0));
    } catch (e) {
      debugPrint('AppSound: $path: $e');
    }
  }

  /// Plays music (or any sound) in a loop, replacing the music playing.
  static Future<void> playLoop(String path, {double volume = 1}) async {
    if (muted || path.isEmpty) return;
    try {
      await _setUp();
      final p = _music ??= AudioPlayer();
      await p.stop();
      await p.setReleaseMode(ReleaseMode.loop);
      await p.play(AssetSource(_asset(path)), volume: volume.clamp(0.0, 1.0));
    } catch (e) {
      debugPrint('AppSound: $path: $e');
    }
  }

  /// Stops the music started by [playLoop].
  static Future<void> stopLoop() async {
    try {
      await _music?.stop();
    } catch (_) {}
  }
}
""";
