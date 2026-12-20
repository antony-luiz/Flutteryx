import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/edits/wrappers.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/project/android_internet.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/properties/asset_image_picker.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// The image's "Circular" switch (a hidden ClipOval), "Arquivo do app"
/// picked among the project's pictures, and the Android internet
/// permission added on save when the app goes online.
void main() {
  late ProviderContainer c;
  late EditorController ctrl;
  late Directory project;

  Future<void> open(WidgetTester tester) async {
    await tester.runAsync(() async {
      project = copyFixture('nav_app');
      c = ProviderContainer(
        overrides: [
          appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('img').path),
          sdkProvider.overrideWith((ref) async => null),
        ],
      );
      ctrl = c.read(editorProvider.notifier);
      await ctrl.openProject(project.path);
    });
    ctrl.openClass('HomePage');
  }

  Iterable<LoomNode> nodes() => c.read(editorProvider).current!.root!.descendants;
  String home() {
    final s = c.read(editorProvider);
    return s.buffers[s.current!.file]!;
  }

  test('"Imagem circular" is not offered: the image has the switch', () {
    expect(paletteSpecs.map((s) => s.name), isNot(contains('ClipOval')));
  });

  testWidgets('circular: on and off, hidden in the tree, deleted clean', (tester) async {
    await open(tester);
    ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
    ctrl.insertSmart("Image.network('https://picsum.photos/400/300', fit: BoxFit.contain)");
    final img = nodes().firstWhere((n) => n.type == 'Image.network');
    expect(ctrl.imageIsCircle(img.id), isFalse);

    ctrl.setImageCircle(img.id, true);
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    expect(home(), contains('ClipOval('));
    expect(home(), contains('width: 80'));
    expect(home(), contains('height: 80'));
    expect(home(), contains('BoxFit.cover'));
    // The image stays selected; the ClipOval is its hidden wrapper.
    final sel = c.read(editorProvider).selected!;
    expect(sel.type, 'Image.network');
    expect(hiddenWrapperKind(sel.parent!), WrapperKind.circle);
    expect(ctrl.imageIsCircle(sel.id), isTrue);

    ctrl.setImageCircle(sel.id, false);
    expect(home(), isNot(contains('ClipOval')));

    // Round again, then deleted: the ClipOval goes with it.
    ctrl.setImageCircle(nodes().firstWhere((n) => n.type == 'Image.network').id, true);
    ctrl.select(nodes().firstWhere((n) => n.type == 'Image.network').id);
    ctrl.removeSelected();
    expect(home(), isNot(contains('ClipOval')));
    expect(home(), isNot(contains('Image.network')));
    await tester.runAsync(ctrl.closeProject);
    c.dispose();
  });

  testWidgets('"Arquivo do app": the project pictures to pick from', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      final png = File(p.join(Directory.systemTemp.createTempSync('pic').path, 'logo.png'))
        ..writeAsBytesSync(base64Decode1x1);
      await ctrl.addAssets([png.path]);
    });
    String? picked;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showAssetImagePicker(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('logo.png'), findsOneWidget);
    expect(find.text('Importar do computador'), findsOneWidget);
    await tester.tap(find.text('logo.png'));
    await tester.pumpAndSettle();
    expect(picked, 'assets/images/logo.png');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
    c.dispose();
  });

  group('internet permission', () {
    const manifest =
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\r\n'
        '    <application android:label="app">\r\n'
        '    </application>\r\n'
        '</manifest>\r\n';

    test('added before <application>, line ends kept, once', () {
      final out = withInternetPermission(manifest);
      expect(out, contains('<uses-permission android:name="android.permission.INTERNET"/>\r\n'));
      expect(out.indexOf('INTERNET'), lessThan(out.indexOf('<application')));
      expect(out.replaceAll('\r\n', ''), isNot(contains('\n')));
      expect(withInternetPermission(out), out);
    });

    test('when the app goes online', () {
      expect(usesInternet('dependencies:\n  supabase_flutter: ^2.0.0\n', const []), isTrue);
      expect(usesInternet('dependencies:\n  flutter:\n', const ["Image.network('x')"]), isTrue);
      expect(usesInternet('dependencies:\n  flutter:\n', const ["Text('x')"]), isFalse);
    });

    testWidgets('saved with a picture from the web: the manifest gets it', (tester) async {
      await open(tester);
      final file = File(p.join(project.path, manifestFile))
        ..createSync(recursive: true)
        ..writeAsStringSync(manifest);
      ctrl.select(nodes().firstWhere((n) => n.type == 'Column').id);
      ctrl.insertSmart("Image.network('https://picsum.photos/400/300')");
      await tester.runAsync(ctrl.save);
      expect(hasInternetPermission(file.readAsStringSync()), isTrue);
      await tester.runAsync(ctrl.closeProject);
      c.dispose();
    });
  });
}

/// A 1×1 PNG.
final base64Decode1x1 = const [
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  1,
  8,
  6,
  0,
  0,
  0,
  31,
  21,
  196,
  137,
  0,
  0,
  0,
  13,
  73,
  68,
  65,
  84,
  120,
  156,
  99,
  248,
  15,
  4,
  0,
  9,
  251,
  3,
  253,
  227,
  85,
  242,
  156,
  0,
  0,
  0,
  0,
  73,
  69,
  78,
  68,
  174,
  66,
  96,
  130,
];
