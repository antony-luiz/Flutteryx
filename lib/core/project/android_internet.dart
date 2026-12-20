// Android needs `android.permission.INTERNET` in the manifest for a
// release app to reach the network (debug builds add it on their own, so
// the app "works in tests" and fails once installed). The editor adds it
// by itself when the project uses something that goes online.

const manifestFile = 'android/app/src/main/AndroidManifest.xml';

/// The app reaches the internet: a package that goes online in
/// pubspec.yaml, or a picture read from the web in [dartSources].
bool usesInternet(String? pubspec, Iterable<String> dartSources) {
  final pkg = RegExp(
    r'^\s+(supabase_flutter|http|dio|firebase_\w+|cloud_firestore|webview_flutter|'
    r'video_player|cached_network_image|flutter_map|google_fonts|stripe\w*)\s*:',
    multiLine: true,
  );
  if (pkg.hasMatch(pubspec ?? '')) return true;
  final web = RegExp(r'\b(Image\.network|NetworkImage)\s*\(');
  return dartSources.any(web.hasMatch);
}

bool hasInternetPermission(String? manifest) =>
    manifest != null && manifest.contains('android.permission.INTERNET');

/// [manifest] asking for the internet permission (line ends kept).
String withInternetPermission(String manifest) {
  if (hasInternetPermission(manifest)) return manifest;
  final crlf = manifest.contains('\r\n');
  final m = crlf ? manifest.replaceAll('\r\n', '\n') : manifest;
  final app = RegExp(r'<application\b').firstMatch(m);
  if (app == null) return manifest;
  final line = m.lastIndexOf('\n', app.start) + 1;
  final out = m.replaceRange(
    line,
    line,
    '    <uses-permission android:name="android.permission.INTERNET"/>\n',
  );
  return crlf ? out.replaceAll('\n', '\r\n') : out;
}
