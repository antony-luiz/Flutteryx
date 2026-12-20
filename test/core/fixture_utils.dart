import 'dart:io';

import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:path/path.dart' as p;

String fixturePath(String app, String rel) =>
    p.join(Directory.current.path, 'test', 'fixtures', app, rel);

String readFixture(String app, String rel) => File(fixturePath(app, rel)).readAsStringSync();

ParsedFile parseFixture(String app, String rel, {Set<String> projectWidgets = const {}}) =>
    parseDartFile(fixturePath(app, rel), readFixture(app, rel), projectWidgets: projectWidgets);

/// Debug dump of a tree.
String dumpTree(LoomNode n, [int depth = 0]) {
  final b = StringBuffer()
    ..writeln(
      '${'  ' * depth}${n.type} [${n.kind.name}] ${n.id}'
      '${n.props.isEmpty ? '' : ' {${n.props.keys.join(', ')}}'}',
    );
  for (final c in n.children) {
    b.write(dumpTree(c, depth + 1));
  }
  return b.toString();
}

/// Copies a fixture project to a temp dir (for analyze tests).
Directory copyFixture(String app) {
  final tmp = Directory.systemTemp.createTempSync('loom_${app}_');
  void copy(Directory from, Directory to) {
    for (final e in from.listSync()) {
      final name = p.basename(e.path);
      if (name == 'build') continue;
      if (e is Directory) {
        final d = Directory(p.join(to.path, name))..createSync();
        copy(e, d);
      } else if (e is File) {
        e.copySync(p.join(to.path, name));
      }
    }
  }

  copy(Directory(p.join(Directory.current.path, 'test', 'fixtures', app)), tmp);
  return tmp;
}

/// A temp app-data folder whose settings save only on Ctrl+S (the app
/// saves by itself by default; tests that edit and check the disk or the
/// buffers step by step want it off).
String manualSaveAppData(String prefix) {
  final d = Directory.systemTemp.createTempSync(prefix);
  File(p.join(d.path, 'settings.json')).writeAsStringSync('{"autoSave": false}');
  return d.path;
}
