import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

import '../../app/i18n.dart';

/// Sections of pubspec.yaml that hold packages.
enum DepSection {
  dependencies('dependencies', 'Dependências'),
  dev('dev_dependencies', 'Dependências de desenvolvimento'),
  overrides('dependency_overrides', 'Substituições (dependency_overrides)');

  const DepSection(this.key, this._label);
  final String key;
  final String _label;
  String get label => tr(_label);
}

/// Where a package comes from.
enum DepSource { hosted, sdk, git, path, other }

/// One package entry of pubspec.yaml.
class PubDep {
  const PubDep({
    required this.name,
    required this.section,
    required this.source,
    this.version,
    this.detail,
  });

  final String name;
  final DepSection section;
  final DepSource source;

  /// Version constraint (`^1.2.0`, `any`) for hosted packages.
  final String? version;

  /// Extra info for other sources (git url, path, sdk name).
  final String? detail;

  bool get editable => source == DepSource.hosted;
}

/// Reads the package entries of [pubspec].
List<PubDep> readDeps(String pubspec) {
  final out = <PubDep>[];
  final Object? doc;
  try {
    doc = loadYaml(pubspec);
  } on YamlException {
    return out;
  }
  if (doc is! YamlMap) return out;
  for (final sec in DepSection.values) {
    final m = doc[sec.key];
    if (m is! YamlMap) continue;
    for (final e in m.entries) {
      final name = e.key.toString();
      final v = e.value;
      out.add(switch (v) {
        null => PubDep(name: name, section: sec, source: DepSource.hosted, version: 'any'),
        String() ||
        num() => PubDep(name: name, section: sec, source: DepSource.hosted, version: v.toString()),
        YamlMap() when v.containsKey('sdk') => PubDep(
          name: name,
          section: sec,
          source: DepSource.sdk,
          detail: 'sdk: ${v['sdk']}',
        ),
        YamlMap() when v.containsKey('git') => PubDep(
          name: name,
          section: sec,
          source: DepSource.git,
          detail: v['git'] is YamlMap ? '${v['git']['url']}' : '${v['git']}',
        ),
        YamlMap() when v.containsKey('path') => PubDep(
          name: name,
          section: sec,
          source: DepSource.path,
          detail: 'path: ${v['path']}',
        ),
        YamlMap() when v.containsKey('version') => PubDep(
          name: name,
          section: sec,
          source: DepSource.hosted,
          version: '${v['version']}',
        ),
        _ => PubDep(name: name, section: sec, source: DepSource.other, detail: '$v'),
      });
    }
  }
  return out;
}

/// Valid package name (pub rules: lowercase, digits, underscore).
bool isValidPackageName(String n) => RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(n);

/// Valid-looking version constraint.
bool isValidConstraint(String v) {
  final t = v.trim();
  if (t == 'any') return true;
  return RegExp(
    r'^(\^|>=|<=|>|<)?\s*\d+(\.\d+){0,2}([-+][\w.\-+]*)?(\s+(<|<=)\s*\d+(\.\d+){0,2}([-+][\w.\-+]*)?)?$',
  ).hasMatch(t);
}

/// Adds or updates `name: version` in [section], creating the section if
/// needed. Keeps everything else (comments, order, line endings) intact.
String setDep(String pubspec, DepSection section, String name, String version) {
  final ed = YamlEditor(pubspec);
  final doc = loadYaml(pubspec);
  final sec = doc is YamlMap ? doc[section.key] : null;
  if (sec is YamlMap) {
    ed.update([section.key, name], version);
  } else {
    ed.update([section.key], {name: version});
  }
  return ed.toString();
}

/// Removes [name] from [section] (and the section when it becomes empty).
String removeDep(String pubspec, DepSection section, String name) {
  final doc = loadYaml(pubspec);
  final sec = doc is YamlMap ? doc[section.key] : null;
  if (sec is! YamlMap || !sec.containsKey(name)) return pubspec;
  final ed = YamlEditor(pubspec);
  if (sec.length == 1 && section != DepSection.dependencies) {
    ed.remove([section.key]);
  } else {
    ed.remove([section.key, name]);
  }
  return ed.toString();
}

/// Adds a package that comes with the Flutter SDK (`name: {sdk: flutter}`),
/// such as `flutter_localizations`, to `dependencies` (unchanged when there).
String setSdkDep(String pubspec, String name) {
  final doc = loadYaml(pubspec);
  final sec = doc is YamlMap ? doc[DepSection.dependencies.key] : null;
  if (sec is YamlMap && sec.containsKey(name)) return pubspec;
  final ed = YamlEditor(pubspec);
  if (sec is YamlMap) {
    ed.update([DepSection.dependencies.key, name], {'sdk': 'flutter'});
  } else {
    ed.update(
      [DepSection.dependencies.key],
      {
        name: {'sdk': 'flutter'},
      },
    );
  }
  return ed.toString();
}
