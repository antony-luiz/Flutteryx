// Helper widgets that need a package (a web view, a video player, a QR /
// barcode scanner, a map, a tilt by the accelerometer). Flutteryx itself doesn't depend on those
// packages, so their source lives here as text: the editor writes it into
// the app (`lib/widgets/app_*.dart`), adds the package with `flutter pub
// add`, and shows a stand-in in the canvas.

const appWebViewSource = r'''
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// A web page shown inside the app, on Android and iOS
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppWebView extends StatefulWidget {
  const AppWebView({
    super.key,
    required this.url,
    this.width,
    this.height = 400,
    this.javascript = true,
  });

  final String url;
  final double? width;
  final double height;

  /// Lets the page run its scripts (most sites need it).
  final bool javascript;

  @override
  State<AppWebView> createState() => _AppWebViewState();
}

class _AppWebViewState extends State<AppWebView> {
  late final WebViewController _controller = WebViewController()
    ..setJavaScriptMode(
      widget.javascript ? JavaScriptMode.unrestricted : JavaScriptMode.disabled,
    )
    ..loadRequest(Uri.parse(widget.url));

  @override
  void didUpdateWidget(AppWebView old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _controller.loadRequest(Uri.parse(widget.url));
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: WebViewWidget(controller: _controller),
  );
}
''';

const appVideoPlayerSource = r'''
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// A video from an address, with play / pause and a progress bar
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppVideoPlayer extends StatefulWidget {
  const AppVideoPlayer({
    super.key,
    required this.url,
    this.width,
    this.autoPlay = false,
    this.looping = false,
    this.showControls = true,
    this.borderRadius = 0,
  });

  final String url;
  final double? width;
  final bool autoPlay;
  final bool looping;
  final bool showControls;
  final double borderRadius;

  @override
  State<AppVideoPlayer> createState() => _AppVideoPlayerState();
}

class _AppVideoPlayerState extends State<AppVideoPlayer> {
  late VideoPlayerController _controller = _open();

  VideoPlayerController _open() {
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    c.setLooping(widget.looping);
    c.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      if (widget.autoPlay) c.play();
    });
    c.addListener(_changed);
    return c;
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(AppVideoPlayer old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _controller.removeListener(_changed);
      _controller.dispose();
      _controller = _open();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _controller.value.isInitialized;
    final playing = _controller.value.isPlaying;
    return SizedBox(
      width: widget.width,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: AspectRatio(
          aspectRatio: ready ? _controller.value.aspectRatio : 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              if (ready) VideoPlayer(_controller),
              if (!ready) const Center(child: CircularProgressIndicator()),
              if (widget.showControls && ready) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => playing ? _controller.pause() : _controller.play(),
                  child: Center(
                    child: AnimatedOpacity(
                      opacity: playing ? 0 : 1,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(
                        Icons.play_circle_fill,
                        size: 64,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: VideoProgressIndicator(_controller, allowScrubbing: true),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
''';

const appQrScannerSource = r'''
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// The camera reading QR codes and barcodes
/// (written by Flutteryx; edit it in the Flutteryx panel). [onScanned] runs with what was read.
class AppQrScanner extends StatefulWidget {
  const AppQrScanner({
    super.key,
    this.width,
    this.height = 280,
    this.borderRadius = 12,
    this.scanOnce = true,
    this.onChanged,
    this.onScanned,
  });

  final double? width;
  final double height;
  final double borderRadius;

  /// Stops at the first code read (off: keeps reading new ones).
  final bool scanOnce;

  /// Keeps the code read in the page (widget state).
  final ValueChanged<String>? onChanged;

  /// Actions to run when a code is read.
  final Future<void> Function(String code)? onScanned;

  @override
  State<AppQrScanner> createState() => _AppQrScannerState();
}

class _AppQrScannerState extends State<AppQrScanner> {
  String? _last;

  void _detected(BarcodeCapture capture) {
    for (final b in capture.barcodes) {
      final code = b.rawValue;
      if (code == null || code.isEmpty || code == _last) continue;
      if (widget.scanOnce && _last != null) return;
      _last = code;
      widget.onChanged?.call(code);
      widget.onScanned?.call(code);
      return;
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: MobileScanner(onDetect: _detected),
    ),
  );
}
''';

const appMapSource = r'''
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// A map (OpenStreetMap) centered on a place, with an optional pin
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppMap extends StatelessWidget {
  const AppMap({
    super.key,
    required this.latitude,
    required this.longitude,
    this.zoom = 14,
    this.width,
    this.height = 260,
    this.borderRadius = 12,
    this.showMarker = true,
    this.markerColor,
    this.markerSize = 40,
    this.interactive = true,
    this.userAgent = 'com.example.app',
  });

  final double latitude;
  final double longitude;
  final double zoom;
  final double? width;
  final double height;
  final double borderRadius;
  final bool showMarker;
  final Color? markerColor;
  final double markerSize;

  /// Lets the user drag and zoom the map.
  final bool interactive;

  /// Your app's id, sent to the map server (OpenStreetMap asks for it).
  final String userAgent;

  @override
  Widget build(BuildContext context) {
    final place = LatLng(latitude, longitude);
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: FlutterMap(
          options: MapOptions(
            initialCenter: place,
            initialZoom: zoom,
            interactionOptions: InteractionOptions(
              flags: interactive ? InteractiveFlag.all : InteractiveFlag.none,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: userAgent,
            ),
            if (showMarker)
              MarkerLayer(
                markers: [
                  Marker(
                    point: place,
                    width: markerSize,
                    height: markerSize,
                    alignment: Alignment.topCenter,
                    child: Icon(
                      Icons.location_pin,
                      size: markerSize,
                      color: markerColor ?? Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
''';

const appTiltSource = r'''
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Tilts its child in 3D as the phone is tilted (the accelerometer), for
/// cards, prizes and covers with depth. Where there is no sensor (computer,
/// web) it can be dragged instead (written by Flutteryx; edit it in the
/// Flutteryx panel).
class AppTilt extends StatefulWidget {
  const AppTilt({
    super.key,
    required this.child,
    this.maxAngle = 20,
    this.dragToTilt = true,
    this.idleSway = true,
    this.enabled = true,
  });

  final Widget child;

  /// Most it leans, in degrees.
  final double maxAngle;

  /// Dragging the child tilts it too (and is the way on a computer).
  final bool dragToTilt;

  /// Sways slowly by itself while there is no sensor and no drag.
  final bool idleSway;

  /// Off: stays flat.
  final bool enabled;

  @override
  State<AppTilt> createState() => _AppTiltState();
}

class _AppTiltState extends State<AppTilt> with SingleTickerProviderStateMixin {
  Offset _tilt = Offset.zero; // -1..1 on each side
  StreamSubscription<AccelerometerEvent>? _sub;
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );
  bool _sensor = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    if (widget.idleSway) _idle.repeat();
    try {
      _sub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
        (e) {
          if (_dragging || !mounted || !widget.enabled) return;
          final target = Offset((e.x / 6).clamp(-1.0, 1.0), ((e.y - 5) / 6).clamp(-1.0, 1.0));
          setState(() {
            _sensor = true;
            _tilt = Offset.lerp(_tilt, -target, 0.15)!;
          });
        },
        onError: (_) {},
        cancelOnError: true,
      );
    } catch (_) {}
  }

  @override
  void didUpdateWidget(AppTilt old) {
    super.didUpdateWidget(old);
    if (widget.idleSway && !_idle.isAnimating) _idle.repeat();
    if (!widget.idleSway && _idle.isAnimating) _idle.stop();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final max = widget.maxAngle * math.pi / 180;
    final tilted = AnimatedBuilder(
      animation: _idle,
      builder: (context, child) {
        final idle = (_sensor || _dragging || !widget.idleSway)
            ? Offset.zero
            : Offset(
                math.sin(_idle.value * 2 * math.pi) * 0.35,
                math.cos(_idle.value * 2 * math.pi) * 0.2,
              );
        final t = _tilt + idle;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0015)
            ..rotateY(t.dx * max)
            ..rotateX(-t.dy * max),
          child: child,
        );
      },
      child: widget.child,
    );
    if (!widget.dragToTilt) return tilted;
    return GestureDetector(
      onPanStart: (_) => _dragging = true,
      onPanUpdate: (e) => setState(() {
        _tilt = Offset(
          (_tilt.dx + e.delta.dx / 120).clamp(-1.0, 1.0),
          (_tilt.dy + e.delta.dy / 120).clamp(-1.0, 1.0),
        );
      }),
      onPanEnd: (_) => setState(() {
        _dragging = false;
        _tilt = Offset.zero;
      }),
      child: tilted,
    );
  }
}
''';
