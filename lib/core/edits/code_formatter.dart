import 'package:dart_style/dart_style.dart';
import 'package:pub_semver/pub_semver.dart';

/// Thin wrapper over dart_style bound to a project's language version.
class CodeFormatter {
  CodeFormatter([Version? languageVersion])
    : _formatter = DartFormatter(
        languageVersion: languageVersion ?? DartFormatter.latestLanguageVersion,
      ),
      _formatterCrlf = DartFormatter(
        languageVersion: languageVersion ?? DartFormatter.latestLanguageVersion,
        lineEnding: '\r\n',
      );

  final DartFormatter _formatter;
  final DartFormatter _formatterCrlf;

  /// Formats [source], or returns null when it doesn't parse.
  String? tryFormat(String source) {
    try {
      final f = source.contains('\r\n') ? _formatterCrlf : _formatter;
      return f.format(source);
    } catch (_) {
      return null;
    }
  }

  bool isFormatted(String source) => tryFormat(source) == source;

  /// Language version from a pubspec `sdk:` constraint such as `^3.4.0` or
  /// `>=2.19.0 <4.0.0`.
  static Version? languageVersionFromConstraint(String? constraint) {
    if (constraint == null) return null;
    try {
      final c = VersionConstraint.parse(constraint);
      if (c is VersionRange && c.min != null) {
        return Version(c.min!.major, c.min!.minor, 0);
      }
      if (c is Version) return Version(c.major, c.minor, 0);
    } catch (_) {}
    return null;
  }
}
