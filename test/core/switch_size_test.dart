import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/app/ui_kit.dart';

/// Every on/off switch of the editor has the same compact size
/// (DESIGN.md › Components: LoomSwitch / LoomSwitchTile).
void main() {
  test('editor screens use LoomSwitch, not a bare Switch / SwitchListTile', () {
    final bare = RegExp(r'''(?<![A-Za-z_.'"`])(Switch|SwitchListTile)\(''');
    final offenders = <String>[];
    for (final dir in ['lib/features', 'lib/app']) {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart') || f.path.endsWith('ui_kit.dart')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trimLeft();
          if (line.startsWith('//')) continue;
          if (bare.hasMatch(line)) offenders.add('${f.path}:${i + 1}: $line');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Use LoomSwitch / LoomSwitchTile (ui_kit.dart)');
  });

  testWidgets('LoomSwitch is 42×26 and LoomSwitchTile toggles from the row', (tester) async {
    var on = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLoomTheme(dark: true),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => LoomSwitchTile(
              title: const Text('Repetir'),
              value: on,
              onChanged: (v) => set(() => on = v),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(LoomSwitch)), const Size(42, 26));
    await tester.tap(find.text('Repetir'));
    await tester.pump();
    expect(on, isTrue);
  });
}
