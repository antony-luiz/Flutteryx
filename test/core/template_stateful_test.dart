import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';

/// Pages and components of the templates are born complete (StatefulWidget +
/// State), so "Ao carregar" never asks to convert them.
void main() {
  test('template pages and components are StatefulWidget', () {
    final stateless = <String>[];
    for (final t in Directory('assets/templates').listSync().whereType<Directory>()) {
      for (final sub in ['pages', 'components']) {
        final dir = Directory('${t.path}/lib/$sub');
        if (!dir.existsSync()) continue;
        for (final f in dir.listSync(recursive: true).whereType<File>()) {
          if (f.path.endsWith('.dart') &&
              f.readAsStringSync().contains(RegExp(r'extends StatelessWidget\b'))) {
            stateless.add(f.path);
          }
        }
      }
    }
    expect(stateless, isEmpty);
  });

  test('flutteryx-check points out a StatelessWidget page', () {
    const src = '''
import 'package:flutter/material.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Text('Oi'));
  }
}
''';
    final r = checkSources({'lib/pages/home_page.dart': src});
    expect(r.issues.where((i) => i.message.contains('StatelessWidget')), hasLength(1));
  });
}
