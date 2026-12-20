import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/update/update.dart';

void main() {
  test('versions compare by number, build included', () {
    expect(compareVersions('0.2.0+2', '0.1.0+1'), greaterThan(0));
    expect(compareVersions('0.10.0', '0.9.9'), greaterThan(0));
    expect(compareVersions('1.0.0+3', '1.0.0+2'), greaterThan(0));
    expect(compareVersions('1.0.0', '1.0.0+0'), 0);
    expect(compareVersions('0.1.0+1', '0.1.0+2'), lessThan(0));
    expect(shortVersion('1.2.3+4'), '1.2.3');
  });
}
