import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The editor UI uses only Tabler icons (DESIGN.md › Icons, AGENTS.md rule 22).
/// Material `Icons.*` stay only where they mirror the user's Flutter code.
void main() {
  test('editor screens use Tabler icons, not Material Icons.*', () {
    const allowed = {
      'widget_icons.dart',
      'i18n_en.dart',
      'icon_picker.dart',
      'editor_controller.dart',
    };
    final material = RegExp(r'''(?<![A-Za-z_'"`])Icons\.[a-z]''');
    final offenders = <String>[];
    for (final dir in ['lib/features', 'lib/app']) {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        if (allowed.contains(f.uri.pathSegments.last)) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trimLeft();
          if (line.startsWith('//')) continue;
          if (material.hasMatch(line)) offenders.add('${f.path}:${i + 1}: $line');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Use LoomIcons / TablerIcons instead');
  });
}
