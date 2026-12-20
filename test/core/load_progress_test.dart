import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/flutter_project.dart';

import 'fixture_utils.dart';

void main() {
  test('loading reports reading and parsing progress up to the total', () async {
    final dir = copyFixture('nav_app');
    final seen = <LoadProgress>[];
    final snap = await loadProject(dir.path, onProgress: seen.add);
    final n = snap.files.length;
    expect(n, greaterThan(0));
    expect(seen.where((p) => p.stage == LoadStage.reading).last.done, n);
    final parsing = seen.where((p) => p.stage == LoadStage.parsing).toList();
    expect(parsing.last.done, n);
    expect(parsing.last.total, n);
  });
}
