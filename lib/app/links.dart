import 'dart:io';

import 'i18n.dart';

/// Help site (Suporte button on the projects screen), in the app's language.
String get supportUrl => appLanguage == AppLanguage.pt
    ? 'https://antonyluiz.dev/flutteryx/pt/suporte'
    : 'https://antonyluiz.dev/flutteryx/support';

/// Documentation on the site, in the app's language.
String get docsUrl =>
    'https://antonyluiz.dev/flutteryx/${appLanguage == AppLanguage.pt ? 'pt/docs' : 'docs'}';

/// Who made Flutteryx (credits in Settings › About).
const authorName = 'Antony Luiz';

/// The author's portfolio.
const portfolioUrl = 'https://antonyluiz.dev';

/// Opens [url] in the default browser.
Future<void> openUrl(String url) async {
  if (url.isEmpty) return;
  if (Platform.isWindows) {
    await Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
  }
}
