import 'dart:io';

import 'package:path/path.dart' as p;

/// A suggestion for a file that is not Dart.
class TextSuggestion {
  const TextSuggestion(this.label, {this.detail = ''});
  final String label;
  final String detail;
}

/// Characters of a "word" while completing [path] (XML attributes keep
/// `android:name`, YAML keys `uses-material-design`).
bool isCompletionChar(String path, int ch) {
  final word =
      (ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95;
  if (word) return true;
  final ext = p.extension(path).toLowerCase();
  return switch (ext) {
    '.xml' || '.plist' || '.html' || '.entitlements' => ch == 58 || ch == 46 || ch == 45,
    '.yaml' || '.yml' => ch == 45 || ch == 47 || ch == 46,
    '.gradle' || '.kts' => ch == 46,
    _ => false,
  };
}

const _pubspecTop = [
  'name', 'description', 'version', 'publish_to', 'environment', 'dependencies', //
  'dev_dependencies', 'dependency_overrides', 'flutter', 'homepage', 'repository',
  'flutter_launcher_icons', 'flutter_native_splash',
];
const _pubspecFlutter = ['uses-material-design', 'assets', 'fonts', 'generate', 'shaders'];
const _pubspecDep = ['sdk', 'path', 'git', 'url', 'ref', 'version', 'hosted'];
const _pubspecFont = ['family', 'fonts', 'asset', 'weight', 'style'];

const _manifest = [
  'manifest', 'application', 'activity', 'service', 'receiver', 'provider', 'intent-filter', //
  'action', 'category', 'data', 'meta-data', 'uses-permission', 'uses-feature', 'queries',
  'android:name', 'android:label', 'android:icon', 'android:roundIcon', 'android:exported',
  'android:theme', 'android:launchMode', 'android:taskAffinity', 'android:value',
  'android:resource', 'android:scheme', 'android:host', 'android:pathPrefix',
  'android:autoVerify', 'android:required', 'android:usesCleartextTraffic',
  'android:configChanges', 'android:hardwareAccelerated', 'android:windowSoftInputMode',
  'android:enableOnBackInvokedCallback', 'android:requestLegacyExternalStorage',
  'android.intent.action.MAIN', 'android.intent.action.VIEW', 'android.intent.category.LAUNCHER',
  'android.intent.category.DEFAULT', 'android.intent.category.BROWSABLE',
  'android.permission.INTERNET', 'android.permission.CAMERA',
  'android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION',
  'android.permission.ACCESS_BACKGROUND_LOCATION', 'android.permission.RECORD_AUDIO',
  'android.permission.READ_EXTERNAL_STORAGE', 'android.permission.WRITE_EXTERNAL_STORAGE',
  'android.permission.READ_MEDIA_IMAGES', 'android.permission.READ_MEDIA_VIDEO',
  'android.permission.POST_NOTIFICATIONS', 'android.permission.VIBRATE',
  'android.permission.RECEIVE_BOOT_COMPLETED', 'android.permission.WAKE_LOCK',
  'android.permission.FOREGROUND_SERVICE', 'android.permission.ACCESS_NETWORK_STATE',
  'android.permission.BLUETOOTH', 'android.permission.BLUETOOTH_SCAN',
  'android.permission.BLUETOOTH_CONNECT', 'android.permission.USE_BIOMETRIC',
  'android.permission.CALL_PHONE', 'android.permission.READ_CONTACTS',
];

const _plist = [
  'key', 'string', 'array', 'dict', 'true', 'false', 'integer', //
  'CFBundleDisplayName', 'CFBundleName', 'CFBundleIdentifier', 'CFBundleShortVersionString',
  'CFBundleVersion', 'CFBundleURLTypes', 'CFBundleURLSchemes', 'CFBundleURLName',
  'LSApplicationQueriesSchemes', 'UIBackgroundModes', 'ITSAppUsesNonExemptEncryption',
  'UISupportedInterfaceOrientations', 'UIRequiresFullScreen', 'UIStatusBarHidden',
  'UIViewControllerBasedStatusBarAppearance', 'NSAppTransportSecurity',
  'NSAllowsArbitraryLoads', 'NSCameraUsageDescription', 'NSPhotoLibraryUsageDescription',
  'NSPhotoLibraryAddUsageDescription', 'NSMicrophoneUsageDescription',
  'NSLocationWhenInUseUsageDescription', 'NSLocationAlwaysAndWhenInUseUsageDescription',
  'NSContactsUsageDescription', 'NSCalendarsUsageDescription',
  'NSBluetoothAlwaysUsageDescription', 'NSFaceIDUsageDescription',
  'NSSpeechRecognitionUsageDescription', 'NSUserTrackingUsageDescription',
  'FlutterDeepLinkingEnabled', 'aps-environment', 'com.apple.developer.associated-domains',
];

const _gradle = [
  'android', 'defaultConfig', 'applicationId', 'namespace', 'minSdk', 'minSdkVersion', //
  'targetSdk', 'targetSdkVersion', 'compileSdk', 'compileSdkVersion', 'versionCode',
  'versionName', 'buildTypes', 'release', 'debug', 'signingConfigs', 'signingConfig',
  'minifyEnabled', 'isMinifyEnabled', 'shrinkResources', 'isShrinkResources', 'proguardFiles',
  'dependencies', 'implementation', 'coreLibraryDesugaring', 'compileOptions', 'kotlinOptions',
  'jvmTarget', 'sourceCompatibility', 'targetCompatibility', 'multiDexEnabled', 'ndkVersion',
  'plugins', 'id', 'flutter', 'source', 'repositories', 'google', 'mavenCentral',
  'storeFile', 'storePassword', 'keyAlias', 'keyPassword',
];

const _html = [
  'html', 'head', 'body', 'meta', 'link', 'script', 'style', 'title', 'base', 'div', 'span', //
  'name', 'content', 'rel', 'href', 'src', 'charset', 'type', 'async', 'defer', 'viewport',
  'description', 'manifest', 'icon', 'apple-touch-icon', 'apple-mobile-web-app-capable',
  'apple-mobile-web-app-status-bar-style', 'apple-mobile-web-app-title', 'theme-color',
  'flutter_bootstrap.js', 'width=device-width, initial-scale=1.0',
];

/// Suggestions at [line] (0-based) of [path] for the word being typed
/// ([input]): known keys and names of that kind of file, then words already
/// in the file. [root]: the project folder (packages, assets).
List<TextSuggestion> textSuggestions(
  String path,
  String text,
  int line,
  String input, {
  String? root,
}) {
  final name = p.basename(path).toLowerCase();
  final ext = p.extension(name);
  final known = <TextSuggestion>[];
  if (name == 'pubspec.yaml') {
    known.addAll(_pubspecKeys(text, line, root ?? p.dirname(path)));
  } else if (name == 'androidmanifest.xml') {
    known.addAll(_manifest.map((w) => TextSuggestion(w, detail: 'Android')));
  } else if (ext == '.plist' || ext == '.entitlements') {
    known.addAll(_plist.map((w) => TextSuggestion(w, detail: 'iOS')));
  } else if (ext == '.gradle' || ext == '.kts') {
    known.addAll(_gradle.map((w) => TextSuggestion(w, detail: 'Gradle')));
  } else if (ext == '.html') {
    known.addAll(_html.map((w) => TextSuggestion(w, detail: 'HTML')));
  }
  final lower = input.toLowerCase();
  final seen = <String>{};
  final out = <TextSuggestion>[];
  for (final s in known) {
    if (s.label.toLowerCase().startsWith(lower) && s.label != input && seen.add(s.label)) {
      out.add(s);
    }
  }
  // Words of the file (3+ characters), except the one being typed.
  final re = RegExp(r'[A-Za-z_][A-Za-z0-9_.:-]{2,}');
  final counts = <String, int>{};
  for (final m in re.allMatches(text)) {
    var w = m.group(0)!;
    while (w.endsWith('.') || w.endsWith(':') || w.endsWith('-')) {
      w = w.substring(0, w.length - 1);
    }
    if (w.length < 3 || w == input) continue;
    counts[w] = (counts[w] ?? 0) + 1;
  }
  final words =
      counts.keys.where((w) => w.toLowerCase().startsWith(lower) && !seen.contains(w)).toList()
        ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  out.addAll(words.take(40).map(TextSuggestion.new));
  return out;
}

/// pubspec.yaml keys for where the cursor is: top level, under `flutter:`,
/// a dependency, a font, or the list of assets (folders of the project).
List<TextSuggestion> _pubspecKeys(String text, int line, String root) {
  final lines = text.split('\n');
  if (line >= lines.length) return const [];
  final cur = lines[line];
  final indent = cur.length - cur.trimLeft().length;
  if (indent == 0) return [for (final k in _pubspecTop) TextSuggestion(k, detail: 'pubspec')];
  // The parent key: the closest line above with less indentation.
  String? parent;
  String? grand;
  var parentIndent = indent;
  for (var i = line - 1; i >= 0; i--) {
    final l = lines[i];
    if (l.trim().isEmpty || l.trimLeft().startsWith('#')) continue;
    final ind = l.length - l.trimLeft().length;
    if (ind < parentIndent) {
      final key = l.trim().replaceFirst(RegExp(r'^-\s*'), '').split(':').first.trim();
      if (parent == null) {
        parent = key;
        parentIndent = ind;
      } else {
        grand = key;
        break;
      }
    }
  }
  if (cur.trimLeft().startsWith('-') && parent == 'assets') {
    return [for (final d in _assetFolders(root)) TextSuggestion(d, detail: 'asset')];
  }
  switch (parent) {
    case 'flutter' when grand == null:
      return [for (final k in _pubspecFlutter) TextSuggestion(k, detail: 'flutter')];
    case 'environment':
      return const [TextSuggestion('sdk', detail: 'Dart'), TextSuggestion('flutter')];
    case 'dependencies' || 'dev_dependencies' || 'dependency_overrides':
      return [
        const TextSuggestion('flutter', detail: 'sdk'),
        const TextSuggestion('flutter_test', detail: 'sdk'),
        const TextSuggestion('flutter_localizations', detail: 'sdk'),
        for (final pkg in _lockedPackages(root)) TextSuggestion(pkg, detail: 'pubspec.lock'),
      ];
    case 'fonts':
      return [for (final k in _pubspecFont) TextSuggestion(k, detail: 'fonts')];
  }
  if (grand == 'dependencies' || grand == 'dev_dependencies' || grand == 'dependency_overrides') {
    return [for (final k in _pubspecDep) TextSuggestion(k, detail: 'pubspec')];
  }
  return const [];
}

List<String> _lockedPackages(String root) {
  try {
    final lock = File(p.join(root, 'pubspec.lock')).readAsStringSync();
    return [
      for (final m in RegExp(r'^  ([a-z_][a-z0-9_]*):\s*$', multiLine: true).allMatches(lock))
        m.group(1)!,
    ];
  } catch (_) {
    return const [];
  }
}

List<String> _assetFolders(String root) {
  final out = <String>[];
  final base = Directory(p.join(root, 'assets'));
  if (!base.existsSync()) return out;
  for (final e in base.listSync(recursive: true)) {
    if (out.length >= 200) break;
    final rel = p.relative(e.path, from: root).replaceAll(r'\', '/');
    out.add(e is Directory ? '$rel/' : rel);
  }
  out.insert(0, 'assets/');
  return out;
}
