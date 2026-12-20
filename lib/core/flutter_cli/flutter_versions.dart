import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../toolchain/toolchain.dart';
import 'flutter_sdk.dart';
import 'flutter_updates.dart';

/// The Flutter version this Flutteryx release was tested with and built on
/// (the canvas runs on it). New installs get it instead of the latest stable.
/// It is the last fix of the previous major version, not the newest major one.
/// Raise it only after the tests, templates and page models pass on the new
/// version (AGENTS.md, rules 9 and 11).
const recommendedFlutterVersion = '3.47.9';

/// From this day on the owner is reminded to look at the base Flutter
/// (AGENTS.md, rule 11). After each decision it moves 3 months ahead.
const flutterBaseNextReview = '2027-02-18';

/// The oldest Flutter the generated code compiles on (`Color.withValues`).
const minimumFlutterVersion = '3.27.0';

final _versionPattern = RegExp(r'^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?$');

/// How a Flutter version relates to what Flutteryx was tested with. Only
/// informative: every version may still be used.
enum FlutterCompat { tested, newer, older, tooOld, unknown }

FlutterCompat flutterCompat(String? version) {
  if (version == null || !_versionPattern.hasMatch(version)) return FlutterCompat.unknown;
  if (compareFlutterVersions(version, minimumFlutterVersion) < 0) return FlutterCompat.tooOld;
  if (version == recommendedFlutterVersion) return FlutterCompat.tested;
  return compareFlutterVersions(version, recommendedFlutterVersion) > 0
      ? FlutterCompat.newer
      : FlutterCompat.older;
}

/// The recommended Flutter is newer than [installed].
bool recommendedFlutterIsNewer(
  String? installed, {
  String recommended = recommendedFlutterVersion,
}) {
  if (installed == null || !_versionPattern.hasMatch(installed)) return false;
  return compareFlutterVersions(recommended, installed) > 0;
}

/// Whether to offer the recommended Flutter: it is newer than [installed] and
/// is not the one the user chose not to hear about ([dismissed]).
bool shouldOfferFlutterBase(
  String? installed,
  String? dismissed, {
  String recommended = recommendedFlutterVersion,
}) => dismissed != recommended && recommendedFlutterIsNewer(installed, recommended: recommended);

/// The Flutter version chosen for one project (`.flutteryx/flutter.json`).
/// [version] is remembered while [pinned] is off.
class ProjectFlutter {
  const ProjectFlutter({this.version, this.pinned = false});

  static const file = '.flutteryx/flutter.json';

  final String? version;
  final bool pinned;

  /// The project uses [version] instead of the general SDK.
  bool get active => pinned && version != null;

  /// Never fails: a missing or invalid file means "use the general SDK". The
  /// version names a folder, so anything but a plain version is ignored.
  static ProjectFlutter read(String root) {
    try {
      final j = jsonDecode(File(p.join(root, file)).readAsStringSync());
      if (j is! Map) return const ProjectFlutter();
      final v = j['version'];
      if (v is! String || !_versionPattern.hasMatch(v)) return const ProjectFlutter();
      return ProjectFlutter(version: v, pinned: j['pinned'] == true);
    } catch (_) {
      return const ProjectFlutter();
    }
  }

  void write(String root) {
    final f = File(p.join(root, file));
    f.parent.createSync(recursive: true);
    final json = const JsonEncoder.withIndent('  ').convert({'version': version, 'pinned': pinned});
    f.writeAsStringSync('$json\n');
  }
}

/// Where the versions pinned by projects are installed, side by side (no
/// spaces in the path, which Flutter does not handle well).
String get defaultFlutterVersionsDir => p.join(defaultFlutterParent, 'flutter-versions');

String managedFlutterRoot(String base, String version) => p.join(base, version, 'flutter');

/// Versions installed under [base], newest first.
List<String> installedFlutterVersions(String base) {
  final dir = Directory(base);
  if (!dir.existsSync()) return const [];
  return [
    for (final e in dir.listSync().whereType<Directory>())
      if (_versionPattern.hasMatch(p.basename(e.path)) &&
          FlutterSdk(managedFlutterRoot(base, p.basename(e.path))).isValid)
        p.basename(e.path),
  ]..sort((a, b) => compareFlutterVersions(b, a));
}

/// The SDK of [version]: the general one when it matches, else the copy
/// under [base]. Null when it is not on this computer.
FlutterSdk? findFlutterVersion(String version, {FlutterSdk? general, required String base}) {
  if (general?.version == version) return general;
  final sdk = FlutterSdk(managedFlutterRoot(base, version), version: version);
  return sdk.isValid ? sdk : null;
}

/// The SDK a project runs on. A pinned version that is not installed falls
/// back to [general] and is reported as `missing`.
({FlutterSdk? sdk, bool missing}) resolveProjectSdk(
  FlutterSdk? general,
  ProjectFlutter pin, {
  required String base,
}) {
  if (!pin.active) return (sdk: general, missing: false);
  final found = findFlutterVersion(pin.version!, general: general, base: base);
  return (sdk: found ?? general, missing: found == null);
}

/// Installs [r] under [base] for projects to pin; never touches the general
/// SDK or the PATH. It is extracted aside, so a failed download leaves nothing
/// that looks installed.
Future<String> installManagedFlutter(
  FlutterRelease r,
  String base, {
  void Function(int received, int total)? onBytes,
  void Function()? onDownloaded,
  void Function(String line)? onLine,
}) async {
  final root = managedFlutterRoot(base, r.version);
  if (FlutterSdk(root).isValid) return root;
  final dest = Directory(p.join(base, r.version));
  final tmp = Directory('${dest.path}.tmp');
  if (tmp.existsSync()) await tmp.delete(recursive: true);
  if (dest.existsSync()) await dest.delete(recursive: true);
  await tmp.create(recursive: true);
  try {
    await installFlutterSdk(
      r,
      tmp.path,
      addToPath: false,
      onBytes: onBytes,
      onDownloaded: onDownloaded,
      onLine: onLine,
    );
    // Antivirus scanners may hold the new files for a moment.
    for (var attempt = 0; ; attempt++) {
      try {
        await tmp.rename(dest.path);
        break;
      } on FileSystemException {
        if (attempt == 4) rethrow;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  } catch (_) {
    if (tmp.existsSync()) await tmp.delete(recursive: true).catchError((_) => tmp);
    rethrow;
  }
  return root;
}
