// Robustness check of the parser + edit engine on real code (read-only):
//   dart run tool/robustness.dart <project dir> [maxNodesPerClass]
// The project's lib/ is copied to a temp folder first; nothing is written to
// the original. Every operation result must re-parse without syntax errors.
import 'dart:io';

import 'package:flutterloom/core/edits/widget_ops.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/robustness.dart <project dir> [maxNodesPerClass]');
    exit(64);
  }
  final maxNodes = args.length > 1 ? int.parse(args[1]) : 40;
  final src = Directory(p.join(args[0], 'lib'));
  final tmp = Directory.systemTemp.createTempSync('loom_robust_');
  final files = <String, String>{};
  for (final f in src.listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    final rel = p.relative(f.path, from: src.path);
    final copy = File(p.join(tmp.path, rel))..createSync(recursive: true);
    copy.writeAsStringSync(f.readAsStringSync());
    files[copy.path] = copy.readAsStringSync();
  }
  final names = <String>{for (final s in files.values) ...collectWidgetClassNames(s)};
  var nodes = 0, ops = 0, rejected = 0, crashes = 0, broken = 0, parseMs = 0;
  final problems = <String>[];
  final sw = Stopwatch();
  for (final entry in files.entries) {
    sw
      ..reset()
      ..start();
    final parsed = parseDartFile(entry.key, entry.value, projectWidgets: names);
    parseMs += sw.elapsedMilliseconds;
    if (parsed.hasErrors) continue;
    for (final cls in parsed.classes) {
      final all = cls.root?.descendants.toList() ?? const <LoomNode>[];
      final step = (all.length / maxNodes).ceil().clamp(1, 1 << 30);
      for (var i = 0; i < all.length; i += step) {
        final n = all[i];
        nodes++;
        final tries = <String, EditResult Function(EditContext)>{
          'wrap': (c) => WidgetOps.wrap(c, n.id, 'Padding'),
          'remove': (c) => WidgetOps.remove(c, n.id),
          'duplicate': (c) => WidgetOps.duplicate(c, n.id),
          'unwrap': (c) => WidgetOps.unwrap(c, n.id),
          'setProp': (c) => WidgetOps.setProp(c, n.id, 'key', 'const ValueKey(1)'),
          'insert': (c) => WidgetOps.insert(c, n.id, 'children', "Text('x')"),
          'moveUp': (c) =>
              WidgetOps.move(c, n.id, n.parent?.id ?? n.id, n.parentSlot ?? 'child', 0),
        };
        for (final t in tries.entries) {
          ops++;
          try {
            final ctx = EditContext(source: entry.value, file: parsed, wasFormatted: false);
            final out = t.value(ctx).source;
            final re = parseDartFile(entry.key, out, projectWidgets: names);
            if (re.hasErrors) {
              broken++;
              if (problems.length < 25) {
                problems.add(
                  '${t.key} ${n.id} (${p.basename(entry.key)}): ${re.syntaxErrors.first.message}',
                );
              }
            }
          } on EditException {
            rejected++;
          } catch (e) {
            crashes++;
            if (problems.length < 25) problems.add('CRASH ${t.key} ${n.id}: $e');
          }
        }
      }
    }
  }
  stdout.writeln('arquivos: ${files.length}, parse total: $parseMs ms, nós testados: $nodes');
  stdout.writeln(
    'operações: $ops, recusadas (EditException): $rejected, '
    'quebraram a sintaxe: $broken, exceções: $crashes',
  );
  for (final pr in problems) {
    stdout.writeln('  - $pr');
  }
  tmp.deleteSync(recursive: true);
  exit(broken + crashes == 0 ? 0 : 1);
}
