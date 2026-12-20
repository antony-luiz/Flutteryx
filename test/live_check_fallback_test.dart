import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/console/live_check.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

import 'core/fixture_utils.dart';

/// Without a Flutter SDK the live check can't start: it gives up, and the
/// problems badge does not stay on "checking" for the whole session.
void main() {
  test('no SDK: the check falls back and stops showing it is checking', () async {
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('loom_live_nosdk_')),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    final live = c.read(liveCheckProvider);
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(copyFixture('nav_app').path), isTrue);
    expect(ctrl.liveCheckPending, isTrue);
    await Future<void>.delayed(LiveCheck.startDelay + const Duration(seconds: 1));
    expect(live.active, isFalse);
    expect(ctrl.liveCheckPending, isFalse);
    expect(ctrl.analyzing.value, isFalse);

    // Switching it off and on again without an SDK ends the same way.
    c.read(settingsProvider.notifier).update((s) => s.copyWith(liveCheck: false));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(ctrl.analyzing.value, isFalse);
    await ctrl.closeProject();
  });
}
