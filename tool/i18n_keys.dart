// Lists the texts that still have no English translation, as JSON:
//   dart run tool/i18n_keys.dart [--all]
import 'dart:convert';
import 'dart:io';

import 'package:flutterloom/app/i18n_en.dart';
import 'package:flutterloom/app/i18n_keys.dart';

void main(List<String> args) {
  final keys = <String>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (f.path.endsWith('.dart')) keys.addAll(translatableTexts(f.readAsStringSync()));
  }
  final out = args.contains('--all') ? keys : keys.where((k) => !enStrings.containsKey(k));
  stdout.writeln(const JsonEncoder.withIndent(' ').convert(out.toList()..sort()));
}
