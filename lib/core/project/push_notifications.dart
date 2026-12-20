// Push notifications of an app (Firebase Cloud Messaging), set up from
// Configurações do app › Notificações push. The app is told about its
// Firebase project by the four values of the Firebase console (they are
// public identifiers that ship in every app, not secrets), so no
// google-services file or Gradle plugin is needed. The file the editor
// writes into the app is `lib/notifications/push_notifications.dart`.

import '../codec/dart_writer.dart';

const pushFile = 'lib/notifications/push_notifications.dart';
const pushPackages = ['firebase_core', 'firebase_messaging'];

class PushConfig {
  const PushConfig({
    this.projectId = '',
    this.messagingSenderId = '',
    this.apiKey = '',
    this.androidAppId = '',
    this.iosAppId = '',
  });
  final String projectId;
  final String messagingSenderId;
  final String apiKey;

  /// "ID do app" of the Android app in Firebase (`1:123:android:abc`).
  final String androidAppId;

  /// "ID do app" of the iOS app (optional).
  final String iosAppId;

  bool get isComplete =>
      projectId.isNotEmpty &&
      messagingSenderId.isNotEmpty &&
      apiKey.isNotEmpty &&
      (androidAppId.isNotEmpty || iosAppId.isNotEmpty);
}

String pushSource(PushConfig c) {
  String s(String v) => DartWriter.string(v);
  return '''
// Push notifications of the app (written by Flutteryx; edit it in Configurações do app ›
// Notificações push).
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

@pragma('vm:entry-point')
Future<void> _pushInBackground(RemoteMessage message) async {}

class PushNotifications {
  static const projectId = ${s(c.projectId)};
  static const messagingSenderId = ${s(c.messagingSenderId)};
  static const apiKey = ${s(c.apiKey)};
  static const androidAppId = ${s(c.androidAppId)};
  static const iosAppId = ${s(c.iosAppId)};

  /// The last notification received with the app open (title and text).
  static final ValueNotifier<RemoteMessage?> lastMessage = ValueNotifier(null);

  static bool _ready = false;

  /// Push works on Android and iOS; elsewhere every call is a no-op.
  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static String get _appId => !kIsWeb && Platform.isIOS ? iosAppId : androidAppId;

  /// Connects to Firebase. Called once in `main()` before `runApp`.
  static Future<void> init() async {
    if (_ready || !supported || _appId.isEmpty) return;
    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: apiKey,
          appId: _appId,
          messagingSenderId: messagingSenderId,
          projectId: projectId,
        ),
      );
      FirebaseMessaging.onBackgroundMessage(_pushInBackground);
      FirebaseMessaging.onMessage.listen((m) => lastMessage.value = m);
      _ready = true;
    } catch (e) {
      debugPrint('PushNotifications.init: \$e');
    }
  }

  /// Asks the user to allow notifications. True when allowed.
  static Future<bool> requestPermission() async {
    if (!_ready) return false;
    final r = await FirebaseMessaging.instance.requestPermission();
    return r.authorizationStatus == AuthorizationStatus.authorized ||
        r.authorizationStatus == AuthorizationStatus.provisional;
  }

  /// This device's address for notifications (save it with the user, to
  /// send to them later). Null when push isn't available.
  static Future<String?> token() async {
    if (!_ready) return null;
    try {
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } catch (e) {
      debugPrint('PushNotifications.token: \$e');
      return null;
    }
  }

  /// Receives what is sent to [topic] (`promocoes`).
  static Future<void> subscribe(String topic) async {
    if (_ready) await FirebaseMessaging.instance.subscribeToTopic(topic);
  }

  static Future<void> unsubscribe(String topic) async {
    if (_ready) await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
  }
}
''';
}

String _unquote(String literal) =>
    literal.substring(1, literal.length - 1).replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!);

/// The configuration written in [source] (null when it isn't the file).
PushConfig? readPush(String source) {
  if (!source.contains('class PushNotifications')) return null;
  String v(String name) {
    final m = RegExp('static const $name = (\'(?:[^\'\\\\]|\\\\.)*\'|"(?:[^"\\\\]|\\\\.)*");')
        .firstMatch(source);
    return m == null ? '' : _unquote(m[1]!);
  }

  return PushConfig(
    projectId: v('projectId'),
    messagingSenderId: v('messagingSenderId'),
    apiKey: v('apiKey'),
    androidAppId: v('androidAppId'),
    iosAppId: v('iosAppId'),
  );
}

const pushInitCall = 'await PushNotifications.init();';

/// `main.dart` with `PushNotifications.init()` before `runApp` (and the
/// binding initialised, `main` made async). Null when `main` has a shape
/// this can't edit safely; unchanged when it is already there.
String? addPushInit(String main, String importUri) {
  if (main.contains('PushNotifications.init()')) return main;
  var out = main;
  // `void main() => runApp(X);` → a block.
  final arrow = RegExp(
    r'(?:Future<void>|void)\s+main\(\)\s*(?:async\s*)?=>\s*(runApp\([\s\S]*?\));',
  );
  final a = arrow.firstMatch(out);
  if (a != null) {
    out = out.replaceRange(a.start, a.end, 'Future<void> main() async {\n  ${a[1]};\n}');
  }
  final head = RegExp(r'(?:Future<void>|void)\s+main\(\)\s*(async\s*)?\{').firstMatch(out);
  if (head == null) return null;
  final body = out.substring(head.end);
  final binding = RegExp(r'WidgetsFlutterBinding\.ensureInitialized\(\);').firstMatch(body);
  final insert = binding == null
      ? '\n  WidgetsFlutterBinding.ensureInitialized();\n  $pushInitCall'
      : '\n  $pushInitCall';
  final at = head.end + (binding?.end ?? 0);
  out = out.replaceRange(at, at, insert);
  out = out.replaceRange(head.start, head.end, 'Future<void> main() async {');
  if (!out.contains(importUri)) {
    final lastImport = RegExp(
      r'''^import\s+['"][^'"]+['"][^;]*;[ \t]*\r?\n''',
      multiLine: true,
    ).allMatches(out).lastOrNull;
    final pos = lastImport?.end ?? 0;
    out = out.replaceRange(pos, pos, "import '$importUri';\n");
  }
  return out;
}

/// Android's permission to show notifications (Android 13+).
const androidPostNotifications =
    '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>';

/// The manifest with [androidPostNotifications] (unchanged when it has it).
String addPostNotifications(String manifest) {
  if (manifest.contains('android.permission.POST_NOTIFICATIONS')) return manifest;
  final m = RegExp(r'<manifest[^>]*>\s*\r?\n').firstMatch(manifest);
  if (m == null) return manifest;
  return manifest.replaceRange(m.end, m.end, '    $androidPostNotifications\n');
}
