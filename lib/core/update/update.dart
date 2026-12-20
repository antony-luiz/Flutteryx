/// Version of this build (`1.2.3+4` from pubspec, passed by
/// tool/build_installer.ps1; the fallback is for `flutter run`).
const currentVersion = String.fromEnvironment('FLUTTERYX_VERSION', defaultValue: '0.1.0+1');

/// `1.2.3+4` → comparable parts; missing pieces count as 0.
List<int> versionParts(String v) {
  final m = RegExp(r'^(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:\+(\d+))?').firstMatch(v.trim());
  if (m == null) return const [0, 0, 0, 0];
  return [for (var i = 1; i <= 4; i++) int.tryParse(m.group(i) ?? '') ?? 0];
}

int compareVersions(String a, String b) {
  final x = versionParts(a), y = versionParts(b);
  for (var i = 0; i < 4; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

/// Display form: `1.2.3` (the build number only matters internally).
String shortVersion(String v) => v.split('+').first;
