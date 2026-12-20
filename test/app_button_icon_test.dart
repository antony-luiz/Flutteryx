import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/edits/app_button_codec.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/tree/tree_panel.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// The icon of an AppButton is edited in the button's panel (shown, which
/// icon, size) and is not listed in the tree.
void main() {
  test('AppButton icon: hidden in the tree, size, pick, hide and show', () async {
    final project = copyFixture('nav_app');
    final file = File(p.join(project.path, 'lib/pages/home_page.dart'));
    // An icon-only button as an AI wrote it: Icon in a Padding, its own size.
    file.writeAsStringSync(
      "import '../widgets/app_button.dart';\n${file.readAsStringSync().replaceFirst('          ],\n        ),\n      ),\n    );', "            AppButton(text: '', icon: const Padding(padding: EdgeInsets.all(14), "
          'child: Icon(Icons.search_rounded, size: 16)), onPressed: () async {}),\n'
          '          ],\n        ),\n      ),\n    );')}",
    );
    // An app_button.dart from an older Flutteryx (gap even without text).
    File(p.join(project.path, appButtonFile))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        appButtonSource.replaceFirst(
          'if (widget.text.isNotEmpty) const SizedBox(width: 8)',
          'const SizedBox(width: 8)',
        ),
      );
    // flutteryx-check points out the size on the Icon.
    String checked() =>
        checkSources({'lib/pages/home_page.dart': file.readAsStringSync()}).issues
            .map((i) => i.message)
            .join('\n');
    expect(checked(), contains('iconSize:'));
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_db_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    final path = p.normalize(file.path);
    String home() => c.read(editorProvider).buffers[path]!;
    LoomNode button() =>
        c.read(editorProvider).current!.root!.descendants.firstWhere((n) => n.type == 'AppButton');

    // Not in the tree; clicking the icon on the canvas selects the button.
    expect(treeChildren(button()), isEmpty);
    final icon = ctrl.appButtonIcon(button().id)!;
    expect(icon.type, 'Icon');
    ctrl.select(icon.id);
    expect(c.read(editorProvider).selectedId, button().id);

    // The size written on the Icon is shown; changing it moves it to iconSize.
    expect(ctrl.appButtonIconSize(button().id), 16);
    ctrl.setAppButtonIconSize(button().id, 24);
    expect(home(), contains('iconSize: 24'));
    expect(home(), isNot(contains('size: 16')));
    expect(home(), contains('padding: EdgeInsets.all(14)'));
    expect(ctrl.appButtonIconSize(button().id), 24);
    // The older helper learned the icon-only button.
    final helper = p.normalize(p.join(project.path, appButtonFile));
    expect(c.read(editorProvider).buffers[helper], contains('widget.text.isNotEmpty'));

    ctrl.setAppButtonIcon(button().id, 'Icons.home');
    expect(home(), contains('Icon(Icons.home)'));
    expect(home(), contains('padding: EdgeInsets.all(14)'));

    ctrl.setAppButtonIconShown(button().id, false);
    expect(home(), isNot(contains('Icons.home')));
    expect(button().slot('icon'), isNull);
    ctrl.setAppButtonIconShown(button().id, true);
    expect(home(), contains('Icon(Icons.check)'));
    ctrl.setAppButtonIcon(button().id, 'Icons.search');
    expect(home(), contains('Icon(Icons.search)'));
    expect(c.read(editorProvider).selectedId, button().id);

    // Text on and off (an icon-only button keeps `text: ''`).
    expect(ctrl.appButtonHasText(button().id), isFalse);
    ctrl.setAppButtonTextShown(button().id, true);
    expect(home(), contains("AppButton(text: 'Botão'"));
    expect(ctrl.appButtonHasText(button().id), isTrue);
    ctrl.setAppButtonTextShown(button().id, false);
    expect(home(), contains("AppButton(text: ''"));
    // Icon off too: still valid code.
    ctrl.setAppButtonIconShown(button().id, false);
    expect(home(), isNot(contains('icon:')));
    ctrl.setAppButtonIconShown(button().id, true);

    await ctrl.save();
    expect(checked(), isNot(contains('iconSize:')));
    await ctrl.closeProject();
    c.dispose();
  });
}
