// The launch screen drawn by Flutter itself (lib/widgets/app_splash.dart),
// like FlutterFlow's launch image: unlike the native splash
// (flutter_native_splash: Android, iOS and Web only) it also shows on
// Windows, macOS and Linux. The app shows it through MaterialApp's
// `builder:`, so the start page and login are left as they are. Pure Dart.

const appSplashFile = 'lib/widgets/app_splash.dart';

/// Which launch screen a (plain Flutter) app shows.
enum SplashMode {
  /// None: Flutter's defaults.
  off,

  /// The launch screen drawn by Flutter, on every platform (the default).
  app,

  /// The system's, by flutter_native_splash: Android, iOS and Web only.
  native,
}

/// Platforms the launch screen can be turned on or off for, with the
/// label key shown in Configurações do app.
const splashPlatforms = <String, String>{
  'android': 'Android',
  'ios': 'iOS',
  'web': 'Web',
  'windows': 'Windows',
  'macos': 'macOS',
  'linux': 'Linux',
};

/// The launch screen's settings, kept in the helper's constants.
class AppSplashSettings {
  const AppSplashSettings({
    this.image,
    this.color = 'Theme.of(context).scaffoldBackgroundColor',
    this.durationMs = 1500,
    this.size = 0.3,
    this.platforms = const {
      'android': true,
      'ios': true,
      'web': true,
      'windows': true,
      'macos': true,
      'linux': true,
    },
  });

  /// Asset path of the image (null: only the color).
  final String? image;

  /// Dart code of the background color (may read the theme: `context`).
  final String color;
  final int durationMs;

  /// Image size as a share of the screen (0.3 = 30%); null: its own size.
  final double? size;

  /// Where it shows (`windows` → true).
  final Map<String, bool> platforms;

  AppSplashSettings copyWith({
    String? image,
    String? color,
    int? durationMs,
    double? size,
    bool clearSize = false,
    Map<String, bool>? platforms,
  }) => AppSplashSettings(
    image: image ?? this.image,
    color: color ?? this.color,
    durationMs: durationMs ?? this.durationMs,
    size: clearSize ? null : (size ?? this.size),
    platforms: platforms ?? this.platforms,
  );
}

final _imageRe = RegExp(r"static const image = '([^']*)';");
final _colorRe = RegExp(r'static Color backgroundColor\(BuildContext context\) =>\s*([^;]+);');
final _durationRe = RegExp(r'static const durationMs = (\d+);');
final _sizeRe = RegExp(r'static const imageSize = ([\d.]+);');
RegExp _platformRe(String p) => RegExp('static const $p = (true|false);');

/// Settings written in [source] (the helper).
AppSplashSettings appSplashSettingsOf(String source) {
  final image = _imageRe.firstMatch(source)?[1];
  final size = double.tryParse(_sizeRe.firstMatch(source)?[1] ?? '');
  return AppSplashSettings(
    image: image == null || image.isEmpty ? null : image,
    color: _colorRe.firstMatch(source)?[1]?.trim() ?? const AppSplashSettings().color,
    durationMs: int.tryParse(_durationRe.firstMatch(source)?[1] ?? '') ?? 1500,
    size: size == null || size == 0 ? null : size,
    platforms: {
      for (final p in splashPlatforms.keys) p: _platformRe(p).firstMatch(source)?[1] != 'false',
    },
  );
}

String _num(double v) => v == v.roundToDouble() ? '${v.toInt()}.0' : '$v';

/// [source] with [s] in its constants.
String setAppSplashSettings(String source, AppSplashSettings s) {
  var out = source
      .replaceFirst(_imageRe, "static const image = '${s.image ?? ''}';")
      .replaceFirst(_colorRe, 'static Color backgroundColor(BuildContext context) => ${s.color};')
      .replaceFirst(_durationRe, 'static const durationMs = ${s.durationMs};')
      .replaceFirst(_sizeRe, 'static const imageSize = ${_num(s.size ?? 0)};');
  for (final p in splashPlatforms.keys) {
    out = out.replaceFirst(_platformRe(p), 'static const $p = ${s.platforms[p] ?? true};');
  }
  return out;
}

/// MaterialApp's `builder:` that shows the launch screen over the app
/// ([current]: the builder it had, kept inside).
String splashBuilderCode(String? current) => current == null
    ? '(context, child) => AppSplash(child: child!)'
    : '(context, child) => AppSplash(child: ($current)(context, child))';

/// The builder MaterialApp had before the launch screen (null: none), or
/// [builder] itself when it doesn't show it.
String? builderWithoutSplash(String builder) {
  // As formatted in main.dart: line breaks and trailing commas.
  final t = builder.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (RegExp(r'^\(context, child\) => AppSplash\( ?child: child!,? ?\)$').hasMatch(t)) return null;
  final m = RegExp(r'^\(context, child\) => AppSplash\( ?child: \((.*)\)\(context, child\),? ?\)$')
      .firstMatch(t);
  return m == null ? builder.trim() : m[1]!;
}

/// Whether MaterialApp's [builder] shows the launch screen.
bool showsSplash(String? builder) => builder != null && builder.contains('AppSplash(');

/// [source] without `import '[uri]';`.
String dropImport(String source, String uri) =>
    source.replaceFirst(RegExp("import '${RegExp.escape(uri)}';\\r?\\n"), '');

/// The helper written into the app.
const appSplashSource = r'''
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Launch screen shown over the app while it opens (written by Flutteryx;
/// change it in Configurações do app › Tela de carregamento). It is drawn by
/// Flutter, so it also shows on Windows, macOS and Linux.
class AppSplash extends StatefulWidget {
  const AppSplash({super.key, required this.child});

  /// The app, shown when the launch screen goes away.
  final Widget child;

  /// Image in the middle of the screen ('': only the color).
  static const image = '';

  /// How long it stays, in milliseconds.
  static const durationMs = 1500;

  /// Image size as a share of the screen (0.3 = 30%); 0: its own size.
  static const imageSize = 0.3;

  /// Platforms where it shows.
  static const android = true;
  static const ios = true;
  static const web = true;
  static const windows = true;
  static const macos = true;
  static const linux = true;

  /// Background color.
  static Color backgroundColor(BuildContext context) => Theme.of(context).scaffoldBackgroundColor;

  /// Whether it shows on the platform the app runs on.
  static bool get enabled {
    if (kIsWeb) return web;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => ios,
      TargetPlatform.windows => windows,
      TargetPlatform.macOS => macos,
      TargetPlatform.linux => linux,
      TargetPlatform.fuchsia => false,
    };
  }

  @override
  State<AppSplash> createState() => _AppSplashState();
}

class _AppSplashState extends State<AppSplash> {
  bool _show = AppSplash.enabled;

  @override
  void initState() {
    super.initState();
    if (_show) {
      Future.delayed(const Duration(milliseconds: AppSplash.durationMs), () {
        if (mounted) setState(() => _show = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = AppSplash.image;
    final share = AppSplash.imageSize;
    final screen = MediaQuery.sizeOf(context);
    return Stack(
      children: [
        // The app opens underneath while the launch screen is shown.
        widget.child,
        if (_show)
          Positioned.fill(
            child: Container(
              color: AppSplash.backgroundColor(context),
              child: image.isEmpty
                  ? null
                  : Center(
                      child: Image.asset(
                        image,
                        width: share == 0 ? null : screen.width * share,
                        height: share == 0 ? null : screen.height * share,
                        fit: BoxFit.contain,
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}
''';
