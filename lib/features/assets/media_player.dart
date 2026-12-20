import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;
import 'package:webview_windows/webview_windows.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/preview/webview_environment.dart';

/// Audio files the editor plays (WebView2 / Chromium codecs).
const mediaAudioExts = {
  '.mp3',
  '.wav',
  '.ogg',
  '.oga',
  '.m4a',
  '.aac',
  '.flac',
  '.opus',
  '.weba',
  '.mka',
};

/// Video files the editor plays.
const mediaVideoExts = {'.mp4', '.m4v', '.webm', '.mov', '.mkv', '.3gp'};

/// Sounds Chromium cannot decode: shown as sounds, opened in Windows.
const mediaWindowsAudioExts = {'.wma', '.aif', '.aiff', '.mid', '.midi'};

/// Videos Chromium cannot decode: shown as videos, opened in Windows.
const mediaWindowsVideoExts = {'.avi', '.wmv'};

enum MediaKind { audio, video }

/// Whether [path] is a sound or a video; null otherwise.
MediaKind? mediaKindOf(String path) {
  final ext = p.extension(path).toLowerCase();
  if (mediaAudioExts.contains(ext) || mediaWindowsAudioExts.contains(ext)) return MediaKind.audio;
  if (mediaVideoExts.contains(ext) || mediaWindowsVideoExts.contains(ext)) return MediaKind.video;
  return null;
}

/// Whether the editor itself plays [path] (otherwise only Windows does).
bool mediaPlaysInEditor(String path) {
  final ext = p.extension(path).toLowerCase();
  return mediaAudioExts.contains(ext) || mediaVideoExts.contains(ext);
}

const _mediaHost = 'flutteryx-media.local';
const _playerHost = 'flutteryx-player.local';

/// The page WebView2 runs: one `<audio>`/`<video>` without the browser's
/// controls (the editor draws its own). Its options come in the URL hash
/// (JSON): `src`, `video`, `bg`. It posts `{t: 'state', pos, dur, playing,
/// vol, muted}`, `{t: 'error'}` and `{t: 'escape'}`, and takes
/// `{cmd: 'toggle' | 'seek' | 'volume' | 'mute', value}`. Clicking a video
/// plays or pauses it.
const mediaPlayerHtml = r"""<!doctype html>
<html><head><meta charset="utf-8"><style>
html,body{margin:0;height:100%;overflow:hidden;user-select:none}
video{display:block;width:100%;height:100%;object-fit:contain;outline:none}
</style></head><body><script>
(function () {
  var q = JSON.parse(decodeURIComponent(location.hash.slice(1)));
  var wv = window.chrome.webview;
  document.body.style.background = q.bg;
  var m = document.createElement(q.video ? 'video' : 'audio');
  m.preload = 'auto';
  function send() {
    wv.postMessage({t: 'state', pos: m.currentTime || 0,
      dur: isFinite(m.duration) ? m.duration : 0,
      playing: !m.paused && !m.ended, vol: m.volume, muted: m.muted});
  }
  function toggle() { if (m.paused || m.ended) m.play(); else m.pause(); }
  ['loadedmetadata', 'durationchange', 'play', 'pause', 'ended', 'volumechange',
   'seeked', 'timeupdate'].forEach(function (e) { m.addEventListener(e, send); });
  setInterval(function () { if (!m.paused) send(); }, 150);
  m.onerror = function () { wv.postMessage({t: 'error'}); };
  m.addEventListener('click', toggle);
  document.addEventListener('keydown', function (e) {
    if (e.code === 'Space') { e.preventDefault(); toggle(); }
    else if (e.code === 'Escape') wv.postMessage({t: 'escape'});
  });
  wv.addEventListener('message', function (e) {
    var d = e.data;
    if (d.cmd === 'toggle') toggle();
    else if (d.cmd === 'seek') m.currentTime = d.value;
    else if (d.cmd === 'volume') { m.volume = d.value; m.muted = false; }
    else if (d.cmd === 'mute') m.muted = d.value;
  });
  m.src = q.src;
  document.body.appendChild(m);
})();
</script></body></html>
""";

/// URL hash with the player options for [file].
String mediaPlayerHash({required String file, required Color background}) {
  String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  return Uri.encodeComponent(
    jsonEncode({
      'src': 'https://$_mediaHost/${Uri.encodeComponent(p.basename(file))}',
      'video': mediaKindOf(file) == MediaKind.video,
      'bg': hex(background),
    }),
  );
}

/// `1:05`, or `1:02:05` past an hour.
String formatMediaTime(double seconds) {
  final s = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  String two(int n) => n.toString().padLeft(2, '0');
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// Plays a sound or video file. WebView2 (already used by the preview, so no
/// new dependency) only decodes it; the controls are the editor's own. If
/// WebView2 is missing or the format is not supported, says so and offers
/// to open the file in Windows.
class MediaPlayer extends StatefulWidget {
  const MediaPlayer({super.key, required this.path, this.background, this.onEscape});
  final String path;

  /// Esc pressed while the page has the keyboard (after a click on a video).
  final VoidCallback? onEscape;

  /// Behind a video; defaults to black.
  final Color? background;

  @override
  State<MediaPlayer> createState() => _MediaPlayerState();
}

class _MediaPlayerState extends State<MediaPlayer> {
  final _ctrl = WebviewController();
  StreamSubscription<dynamic>? _messages;
  bool _ready = false;
  bool _failed = false;
  bool _started = false;

  double _pos = 0;
  double _dur = 0;
  bool _playing = false;
  double _volume = 1;
  bool _muted = false;

  /// Where the timeline thumb is while it is being dragged.
  double? _dragPos;

  bool get _video => mediaKindOf(widget.path) == MediaKind.video;
  Color get _bg => widget.background ?? Colors.black;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (mediaPlaysInEditor(widget.path)) {
      unawaited(_init());
    } else {
      _failed = true;
    }
  }

  Future<void> _init() async {
    try {
      // The page lives in the app's temp folder, never in the user's project.
      final dir = Directory(p.join(Directory.systemTemp.path, 'flutteryx_media'))
        ..createSync(recursive: true);
      File(p.join(dir.path, 'player.html')).writeAsStringSync(mediaPlayerHtml);
      await ensureWebviewEnvironment();
      await _ctrl.initialize();
      _messages = _ctrl.webMessage.listen(_onMessage, onError: (Object _) {});
      await _ctrl.setBackgroundColor(_bg);
      await _ctrl.addVirtualHostNameMapping(
        _playerHost,
        dir.path,
        WebviewHostResourceAccessKind.allow,
      );
      await _ctrl.addVirtualHostNameMapping(
        _mediaHost,
        p.dirname(widget.path),
        WebviewHostResourceAccessKind.allow,
      );
      final hash = mediaPlayerHash(file: widget.path, background: _bg);
      await _ctrl.loadUrl('https://$_playerHost/player.html#$hash');
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _onMessage(dynamic m) {
    if (m is! Map || !mounted) return;
    if (m['t'] == 'escape') {
      widget.onEscape?.call();
    } else if (m['t'] == 'error') {
      setState(() => _failed = true);
    } else if (m['t'] == 'state') {
      setState(() {
        _pos = (m['pos'] as num?)?.toDouble() ?? 0;
        _dur = (m['dur'] as num?)?.toDouble() ?? 0;
        _playing = m['playing'] == true;
        _volume = (m['vol'] as num?)?.toDouble() ?? 1;
        _muted = m['muted'] == true;
      });
    }
  }

  void _send(String cmd, [Object? value]) {
    if (!_ready) return;
    unawaited(_ctrl.postWebMessage(jsonEncode({'cmd': cmd, 'value': value})));
  }

  @override
  void dispose() {
    unawaited(_messages?.cancel());
    // Throws when WebView2 never started (missing runtime).
    unawaited(_ctrl.dispose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    if (_failed) {
      final message = Text(
        tr('Não deu para tocar este arquivo aqui.'),
        textAlign: TextAlign.center,
        style: TextStyle(color: c.text2, fontSize: 12.5),
      );
      final open = OutlinedButton(
        onPressed: () => Process.run('explorer', [widget.path]),
        child: Text(tr('Abrir no Windows')),
      );
      return ColoredBox(
        color: c.surface2,
        child: LayoutBuilder(
          // A sound's box is one line high: message and button side by side.
          builder: (context, box) => box.maxHeight < 100
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Expanded(child: message),
                      const SizedBox(width: 12),
                      open,
                    ],
                  ),
                )
              : Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [message, const SizedBox(height: 10), open],
                    ),
                  ),
                ),
        ),
      );
    }
    final controls = _MediaControls(
      enabled: _ready && _dur > 0,
      playing: _playing,
      pos: _dragPos ?? _pos,
      dur: _dur,
      volume: _muted ? 0 : _volume,
      onToggle: () => _send('toggle'),
      onSeekDrag: (v) => setState(() => _dragPos = v),
      onSeek: (v) {
        setState(() {
          _dragPos = null;
          _pos = v;
        });
        _send('seek', v);
      },
      onVolume: (v) {
        setState(() {
          _volume = v;
          _muted = false;
        });
        _send('volume', v);
      },
      onMute: () {
        if (_muted) {
          _send('mute', false);
        } else if (_volume == 0) {
          _send('volume', 1.0);
        } else {
          _send('mute', true);
        }
      },
    );
    // A sound needs no picture: the page plays it while only the controls
    // are on screen.
    if (!_video) {
      return ColoredBox(
        color: c.surface2,
        child: Center(child: controls),
      );
    }
    return Column(
      children: [
        Expanded(
          child: ColoredBox(
            color: _bg,
            child: _ready
                ? Webview(_ctrl)
                : Center(
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(color: c.accent, strokeWidth: 2),
                    ),
                  ),
          ),
        ),
        ColoredBox(color: c.surface2, child: controls),
      ],
    );
  }
}

/// Play/pause, timeline with the times and volume, in the editor's look.
class _MediaControls extends StatelessWidget {
  const _MediaControls({
    required this.enabled,
    required this.playing,
    required this.pos,
    required this.dur,
    required this.volume,
    required this.onToggle,
    required this.onSeekDrag,
    required this.onSeek,
    required this.onVolume,
    required this.onMute,
  });
  final bool enabled;
  final bool playing;
  final double pos;
  final double dur;
  final double volume;
  final VoidCallback onToggle;
  final ValueChanged<double> onSeekDrag;
  final ValueChanged<double> onSeek;
  final ValueChanged<double> onVolume;
  final VoidCallback onMute;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final time = monoStyle(size: 11.5, color: c.textSecondary);
    final slider = SliderTheme.of(context).copyWith(
      trackHeight: 3,
      activeTrackColor: c.accent,
      inactiveTrackColor: c.borderStrong,
      disabledActiveTrackColor: c.border,
      disabledInactiveTrackColor: c.border,
      thumbColor: c.textStrong,
      disabledThumbColor: c.border,
      overlayColor: c.hover,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, disabledThumbRadius: 5),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      trackShape: const RoundedRectSliderTrackShape(),
      showValueIndicator: ShowValueIndicator.never,
    );
    final max = dur > 0 ? dur : 1.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      child: SliderTheme(
        data: slider,
        child: Row(
          children: [
            Tooltip(
              message: playing ? tr('Pausar') : tr('Tocar'),
              child: Material(
                color: enabled ? c.text : c.border,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: enabled ? onToggle : null,
                  hoverColor: c.bg.withValues(alpha: 0.15),
                  child: SizedBox.square(
                    dimension: 32,
                    child: Icon(
                      playing ? TablerIcons.player_pause : TablerIcons.player_play,
                      size: 16,
                      color: c.bg,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 44,
              child: Text(formatMediaTime(pos), style: time, textAlign: TextAlign.right),
            ),
            Expanded(
              child: Slider(
                value: pos.clamp(0, max).toDouble(),
                max: max,
                onChanged: enabled ? onSeekDrag : null,
                onChangeEnd: enabled ? onSeek : null,
              ),
            ),
            SizedBox(width: 44, child: Text(formatMediaTime(dur), style: time)),
            const SizedBox(width: 6),
            PanelIconButton(
              icon: volume == 0 ? TablerIcons.volume_3 : TablerIcons.volume,
              tooltip: volume == 0 ? tr('Ativar som') : tr('Silenciar'),
              onPressed: enabled ? onMute : null,
            ),
            SizedBox(
              width: 80,
              child: Slider(
                value: volume.clamp(0, 1).toDouble(),
                onChanged: enabled ? onVolume : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dialog that plays [path] (a sound or video from the Assets page);
/// [subtitle] is the path shown under the name (`assets/sounds/…`).
Future<void> showMediaPlayerDialog(BuildContext context, String path, {required String subtitle}) {
  final video = mediaKindOf(path) == MediaKind.video;
  return showDialog<void>(
    context: context,
    builder: (context) {
      final c = LoomColors.of(context);
      return Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      video ? TablerIcons.movie : TablerIcons.music,
                      size: 18,
                      color: c.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        p.basename(path),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: monoStyle(size: 11.5, color: c.textMuted),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    height: video ? 340 : 64,
                    child: MediaPlayer(path: path, onEscape: () => Navigator.maybePop(context)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Process.run('explorer', [path]),
                      child: Text(tr('Abrir no Windows')),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('Fechar')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
