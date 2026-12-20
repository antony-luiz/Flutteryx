import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/flutter_cli/flutter_updates.dart';

const _changelog = '''
# Changelog

Intro text.

## Flutter 3.47 Changes

### [3.47.9](https://github.com/flutter/flutter/releases/tag/3.47.9)
- [flutter/194570](https://github.com/flutter/flutter/issues/194570) When a path exceeds `MAX_PATH`, the tool crashed.
- [flutter/192933](https://github.com/flutter/flutter/issues/192933) Native assets crashed with a `StateError`.

### [3.47.8](https://github.com/flutter/flutter/releases/tag/3.47.8)
#### Security advisory [GHSA-frr6](https://github.com/advisories/GHSA-frr6):
- [dart/568000](https://dart-review.googlesource.com/c/sdk/+/568000) Updates BoringSSL.
---
- Plain change without a link.

### [3.47.1](https://github.com/flutter/flutter/releases/tag/3.47.1)
- [flutter/1](https://x) Old fix.

## Flutter 3.44 Changes

### [3.44.2](https://github.com/flutter/flutter/releases/tag/3.44.2)
- [flutter/2](https://y) Older fix.
''';

void main() {
  test('compares versions, pre-releases before finals', () {
    expect(compareFlutterVersions('3.47.9', '3.47.1'), 1);
    expect(compareFlutterVersions('3.47.1', '3.47.1'), 0);
    expect(compareFlutterVersions('3.47.10', '3.47.9'), 1);
    expect(compareFlutterVersions('3.50.0', '3.47.9'), 1);
    expect(compareFlutterVersions('3.50.0-0.3.pre', '3.50.0'), -1);
    expect(compareFlutterVersions('3.50.0-0.3.pre', '3.50.0-0.2.pre'), 1);
    expect(compareFlutterVersions('3.50.0-0.3.pre', '3.47.9'), 1);
  });

  test('reads the installed version and channel', () {
    final i = FlutterVersionInfo.fromJson({
      'frameworkVersion': '3.47.1',
      'channel': '[user-branch]',
      'frameworkCommitDate': '2026-08-19 10:07:23 -0700',
      'dartSdkVersion': '3.13.1',
      'devToolsVersion': '2.60.0',
    })!;
    expect(i.version, '3.47.1');
    expect(i.date, '2026-08-19');
    expect(i.onChannel, isFalse);
    expect(i.releaseChannel, 'stable');
    final beta = FlutterVersionInfo.fromJson({'frameworkVersion': '3.50.0', 'channel': 'beta'})!;
    expect(beta.releaseChannel, 'beta');
    expect(FlutterVersionInfo.fromJson({'channel': 'stable'}), isNull);
  });

  test('picks the current release of a channel', () {
    final j = {
      'current_release': {'stable': 'a', 'beta': 'b'},
      'releases': [
        {'hash': 'b', 'channel': 'beta', 'version': '3.50.0-0.3.pre'},
        {
          'hash': 'a',
          'channel': 'stable',
          'version': '3.47.9',
          'release_date': '2026-10-29T19:16:00.663162Z',
          'dart_sdk_version': '3.13.7',
        },
      ],
    };
    final s = FlutterReleaseInfo.latestFrom(j, 'stable')!;
    expect(s.version, '3.47.9');
    expect(s.date!.year, 2026);
    expect(s.dartVersion, '3.13.7');
    expect(FlutterReleaseInfo.latestFrom(j, 'beta')!.version, '3.50.0-0.3.pre');
    expect(FlutterReleaseInfo.latestFrom('x', 'stable'), isNull);
  });

  test('parses the changelog and keeps what is between two versions', () {
    final all = parseFlutterChangelog(_changelog);
    expect(all.map((e) => e.version), ['3.47.9', '3.47.8', '3.47.1', '3.44.2']);
    final first = all.first;
    expect(first.url, 'https://github.com/flutter/flutter/releases/tag/3.47.9');
    expect(first.items.first.ref, 'flutter/194570');
    expect(first.items.first.url, 'https://github.com/flutter/flutter/issues/194570');
    expect(first.items.first.text, 'When a path exceeds `MAX_PATH`, the tool crashed.');
    final sec = all[1].items;
    expect(sec.first.heading, isTrue);
    expect(sec.first.text, 'Security advisory GHSA-frr6');
    expect(sec.last.ref, isNull);
    expect(sec.last.text, 'Plain change without a link.');

    final between = changesBetween(all, '3.47.1', '3.47.9');
    expect(between.map((e) => e.version), ['3.47.9', '3.47.8']);
    expect(changesBetween(all, '3.47.9', '3.47.9'), isEmpty);
  });

  test('release notes link of a feature release', () {
    expect(
      flutterReleaseNotesUrl('3.47.9'),
      'https://docs.flutter.dev/release/release-notes/release-notes-3.47.0',
    );
  });

  test('channel switch and older versions', () {
    expect(flutterChannelCommands('beta').map((c) => c.args), [
      ['channel', 'beta'],
      ['upgrade'],
    ]);
    expect(flutterVersionCommands('3.44.2').map((c) => c.exe), ['git', 'git', null]);
    expect(flutterVersionCommands('3.44.2')[1].args, ['checkout', '3.44.2']);
    final list = stableReleasesFrom({
      'releases': [
        {'version': '3.44.2', 'channel': 'stable'},
        {'version': '3.50.0-0.3.pre', 'channel': 'beta'},
        {'version': '3.47.9', 'channel': 'stable'},
        {'version': '3.47.9', 'channel': 'stable'},
      ],
    });
    expect(list.map((r) => r.version), ['3.47.9', '3.44.2']);
  });
}
