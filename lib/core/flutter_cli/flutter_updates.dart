import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../toolchain/toolchain.dart';
import 'flutter_sdk.dart';

/// What `flutter --version --machine` reports about an installed SDK.
class FlutterVersionInfo {
  const FlutterVersionInfo({
    required this.version,
    this.channel,
    this.dartVersion,
    this.devToolsVersion,
    this.date,
  });

  final String version;

  /// `stable`, `beta`, `main`… or `[user-branch]` when the checkout is not on
  /// a channel branch (a tag or a detached HEAD).
  final String? channel;
  final String? dartVersion;
  final String? devToolsVersion;

  /// Framework commit date (`2026-08-19`).
  final String? date;

  /// Whether `flutter upgrade` works as is (the checkout follows a channel).
  bool get onChannel => flutterChannels.contains(channel);

  /// The channel whose releases are compared against (stable by default).
  String get releaseChannel => channel == 'beta' ? 'beta' : 'stable';

  static FlutterVersionInfo? fromJson(Object? j) {
    if (j is! Map) return null;
    final v = j['frameworkVersion'] ?? j['flutterVersion'];
    if (v is! String || v.isEmpty) return null;
    final date = j['frameworkCommitDate'];
    return FlutterVersionInfo(
      version: v,
      channel: j['channel'] as String?,
      dartVersion: (j['dartSdkVersion'] as String?)?.split(' ').first,
      devToolsVersion: j['devToolsVersion'] as String?,
      date: date is String && date.length >= 10 ? date.substring(0, 10) : null,
    );
  }
}

const flutterChannels = {'stable', 'beta', 'main', 'master'};

/// Reads the installed SDK's version: the cached `flutter.version.json`, or
/// `flutter --version --machine` when it is missing.
Future<FlutterVersionInfo?> readFlutterVersionInfo(FlutterSdk sdk) async {
  final cached = File(p.join(sdk.root, 'bin', 'cache', 'flutter.version.json'));
  if (cached.existsSync()) {
    try {
      final info = FlutterVersionInfo.fromJson(jsonDecode(cached.readAsStringSync()));
      if (info != null) return info;
    } catch (_) {}
  }
  try {
    final r = await Process.run(
      sdk.flutterExecutable,
      ['--version', '--machine'],
      runInShell: true,
      environment: toolEnvironment(),
      stdoutEncoding: utf8,
    );
    final out = r.stdout as String;
    final start = out.indexOf('{');
    if (start >= 0) return FlutterVersionInfo.fromJson(jsonDecode(out.substring(start)));
  } catch (_) {}
  final v = sdk.version;
  return v == null ? null : FlutterVersionInfo(version: v);
}

/// Compares Flutter versions (`3.47.9`, `3.50.0-0.3.pre`); a pre-release is
/// older than its final version.
int compareFlutterVersions(String a, String b) {
  List<int> nums(String v) =>
      RegExp(r'\d+').allMatches(v).map((m) => int.parse(m.group(0)!)).toList();
  final ma = a.split('-'), mb = b.split('-');
  final x = nums(ma.first), y = nums(mb.first);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  final preA = ma.length > 1, preB = mb.length > 1;
  if (preA != preB) return preA ? -1 : 1;
  if (!preA) return 0;
  final px = nums(ma.sublist(1).join('-')), py = nums(mb.sublist(1).join('-'));
  for (var i = 0; i < px.length || i < py.length; i++) {
    final d = (i < px.length ? px[i] : 0) - (i < py.length ? py[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// A published Flutter release (releases_windows.json).
class FlutterReleaseInfo {
  const FlutterReleaseInfo({
    required this.version,
    required this.channel,
    this.date,
    this.dartVersion,
  });

  final String version;
  final String channel;
  final DateTime? date;
  final String? dartVersion;

  /// The current release of [channel] in releases_windows.json.
  static FlutterReleaseInfo? latestFrom(Object? j, String channel) {
    if (j is! Map) return null;
    final cur = j['current_release'], list = j['releases'];
    if (cur is! Map || list is! List) return null;
    final hash = cur[channel];
    for (final r in list.whereType<Map>()) {
      if (r['hash'] == hash && r['channel'] == channel) {
        return FlutterReleaseInfo(
          version: '${r['version']}',
          channel: channel,
          date: DateTime.tryParse('${r['release_date']}'),
          dartVersion: (r['dart_sdk_version'] as String?)?.split(' ').first,
        );
      }
    }
    return null;
  }
}

Future<String?> _get(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final res = await (await client.getUrl(Uri.parse(url))).close();
    if (res.statusCode != 200) return null;
    return await res.transform(utf8.decoder).join();
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<FlutterReleaseInfo?> latestFlutterRelease(String channel) async {
  final body = await _get(flutterReleasesUrl);
  if (body == null) return null;
  try {
    return FlutterReleaseInfo.latestFrom(jsonDecode(body), channel);
  } catch (_) {
    return null;
  }
}

/// One line of a version's notes in Flutter's CHANGELOG.md.
class FlutterChangeItem {
  const FlutterChangeItem(this.text, {this.ref, this.url, this.heading = false});

  final String text;

  /// Issue/PR label (`flutter/194570`) and its link.
  final String? ref;
  final String? url;

  /// A sub-heading (`Security advisory …`) rather than a change.
  final bool heading;
}

/// A version's section of Flutter's CHANGELOG.md (hotfix notes).
class FlutterChangelogEntry {
  const FlutterChangelogEntry(this.version, this.items, {this.url});
  final String version;
  final String? url;
  final List<FlutterChangeItem> items;
}

String flutterChangelogUrl(String channel) =>
    'https://raw.githubusercontent.com/flutter/flutter/$channel/CHANGELOG.md';

/// Official release notes of a feature release (`3.50.x` → 3.50.0's page).
String flutterReleaseNotesUrl(String version) {
  final m = RegExp(r'^(\d+)\.(\d+)').firstMatch(version);
  if (m == null) return 'https://docs.flutter.dev/release/release-notes';
  return 'https://docs.flutter.dev/release/release-notes/release-notes-${m[1]}.${m[2]}.0';
}

const flutterWhatsNewUrl = 'https://docs.flutter.dev/release/whats-new';

final _mdLink = RegExp(r'\[([^\]]*)\]\(([^)]*)\)');

/// Parses the `### [3.47.9](…)` sections of Flutter's CHANGELOG.md.
List<FlutterChangelogEntry> parseFlutterChangelog(String md) {
  final out = <FlutterChangelogEntry>[];
  String? version, url;
  var items = <FlutterChangeItem>[];
  void flush() {
    if (version != null) out.add(FlutterChangelogEntry(version!, items, url: url));
    version = null;
    url = null;
    items = [];
  }

  for (final raw in LineSplitter.split(md)) {
    final line = raw.trim();
    if (line.startsWith('## ')) {
      flush();
    } else if (line.startsWith('### ')) {
      flush();
      final head = line.substring(4).trim();
      final link = _mdLink.firstMatch(head);
      final v = (link?.group(1) ?? head).trim();
      if (RegExp(r'^\d+\.\d+').hasMatch(v)) {
        version = v;
        url = link?.group(2);
      }
    } else if (version == null) {
      continue;
    } else if (line.startsWith('#### ')) {
      final head = line.substring(5);
      items.add(FlutterChangeItem(_plain(head), heading: true, url: _firstUrl(head)));
    } else if (line.startsWith('- ') || line.startsWith('* ')) {
      var body = line.substring(2).trim();
      String? ref, link;
      final lead = _mdLink.matchAsPrefix(body);
      if (lead != null) {
        ref = lead.group(1);
        link = lead.group(2);
        body = body.substring(lead.end).trim();
      }
      items.add(FlutterChangeItem(_plain(body), ref: ref, url: link));
    }
  }
  flush();
  return out;
}

String _plain(String md) =>
    md.replaceAllMapped(_mdLink, (m) => m.group(1)!).replaceAll(RegExp(r':$'), '').trim();

String? _firstUrl(String md) => _mdLink.firstMatch(md)?.group(2);

/// Entries newer than [installed] up to [latest], newest first.
List<FlutterChangelogEntry> changesBetween(
  List<FlutterChangelogEntry> all,
  String installed,
  String latest,
) => [
  for (final e in all)
    if (compareFlutterVersions(e.version, installed) > 0 &&
        compareFlutterVersions(e.version, latest) <= 0)
      e,
]..sort((a, b) => compareFlutterVersions(b.version, a.version));

Future<List<FlutterChangelogEntry>> fetchFlutterChangelog(String channel) async {
  final body = await _get(flutterChangelogUrl(channel));
  return body == null ? const [] : parseFlutterChangelog(body);
}

/// The result of checking for a newer Flutter.
class FlutterUpdateStatus {
  const FlutterUpdateStatus({
    required this.sdk,
    required this.installed,
    this.latest,
    this.changes = const [],
  });

  final FlutterSdk sdk;
  final FlutterVersionInfo? installed;

  /// Null when the release list could not be read (offline).
  final FlutterReleaseInfo? latest;

  /// CHANGELOG notes between the installed and the latest version.
  final List<FlutterChangelogEntry> changes;

  bool get hasUpdate {
    final i = installed, l = latest;
    return i != null && l != null && compareFlutterVersions(l.version, i.version) > 0;
  }
}

/// [changesTo] is the version whose changes are listed, when newer than the
/// installed one.
Future<FlutterUpdateStatus> checkFlutterUpdate(FlutterSdk sdk, {String? changesTo}) async {
  final installed = await readFlutterVersionInfo(sdk);
  final channel = installed?.releaseChannel ?? 'stable';
  final latest = await latestFlutterRelease(channel);
  var changes = const <FlutterChangelogEntry>[];
  if (installed != null &&
      changesTo != null &&
      compareFlutterVersions(changesTo, installed.version) > 0) {
    changes = changesBetween(await fetchFlutterChangelog(channel), installed.version, changesTo);
  }
  return FlutterUpdateStatus(sdk: sdk, installed: installed, latest: latest, changes: changes);
}

/// One command run on the SDK: [exe] null = `flutter`, else e.g. `git`
/// (run in the SDK folder).
typedef SdkCommand = ({String? exe, List<String> args});

/// Channels offered by "Canal" (master is now main).
const flutterSelectableChannels = ['stable', 'beta', 'main'];

/// Moves the SDK to [channel] and brings it to that channel's latest.
List<SdkCommand> flutterChannelCommands(String channel) => [
  (exe: null, args: ['channel', channel]),
  (exe: null, args: ['upgrade']),
];

/// Puts the SDK on the release [version] (a git tag of the Flutter repo, as
/// the docs suggest for older versions), then downloads its Dart SDK and
/// tools with `flutter --version`.
List<SdkCommand> flutterVersionCommands(String version) => [
  (exe: 'git', args: ['fetch', '--tags', 'origin']),
  (exe: 'git', args: ['checkout', version]),
  (exe: null, args: ['--version']),
];

/// Stable versions in releases_windows.json, newest first, one per version.
List<FlutterReleaseInfo> stableReleasesFrom(Object? j) {
  if (j is! Map || j['releases'] is! List) return const [];
  final seen = <String>{};
  final out = <FlutterReleaseInfo>[];
  for (final r in (j['releases'] as List).whereType<Map>()) {
    final v = '${r['version']}';
    if (r['channel'] != 'stable' || !seen.add(v)) continue;
    out.add(
      FlutterReleaseInfo(
        version: v,
        channel: 'stable',
        date: DateTime.tryParse('${r['release_date']}'),
        dartVersion: (r['dart_sdk_version'] as String?)?.split(' ').first,
      ),
    );
  }
  return out..sort((a, b) => compareFlutterVersions(b.version, a.version));
}

Future<List<FlutterReleaseInfo>> fetchStableReleases() async {
  final body = await _get(flutterReleasesUrl);
  if (body == null) return const [];
  try {
    return stableReleasesFrom(jsonDecode(body));
  } catch (_) {
    return const [];
  }
}
