import 'package:webview_windows/webview_windows.dart';

Future<void>? _environment;

/// Starts the WebView2 environment the app shares (preview and media
/// player) once, before the first `WebviewController.initialize`. Media may
/// start from the editor's own play button, which WebView2 does not count as
/// a click on the page, so the autoplay rule is lifted.
Future<void> ensureWebviewEnvironment() => _environment ??= WebviewController.initializeEnvironment(
  additionalArguments: '--autoplay-policy=no-user-gesture-required',
).catchError((Object _) {});
