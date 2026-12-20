import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

import '../../app/i18n.dart';

/// Platform folders `flutter create` can generate, in display order.
const appPlatforms = ['android', 'ios', 'web', 'macos', 'windows', 'linux'];

/// Which platform a `flutter devices` target platform belongs to.
String? platformOfDevice(String targetPlatform) {
  final t = targetPlatform.toLowerCase();
  if (t.startsWith('android')) return 'android';
  if (t.startsWith('web') || t == 'chrome') return 'web';
  if (t.startsWith('windows')) return 'windows';
  if (t.startsWith('ios')) return 'ios';
  if (t.startsWith('darwin') || t.startsWith('macos')) return 'macos';
  if (t.startsWith('linux')) return 'linux';
  return null;
}

/// Platform a `flutter build` target needs.
String? platformOfBuild(String target) => switch (target) {
  'apk' || 'appbundle' => 'android',
  'ipa' || 'ios' => 'ios',
  _ => appPlatforms.contains(target) ? target : null,
};

final _dartName = RegExp(r'^[a-z_][a-z0-9_]*$');
final _packageId = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$');
const _reserved = {
  'abstract', 'as', 'assert', 'async', 'await', 'break', 'case', 'catch', 'class', 'const', //
  'continue', 'default', 'do', 'else', 'enum', 'export', 'extends', 'false', 'final', 'finally',
  'for', 'if', 'import', 'in', 'is', 'library', 'new', 'null', 'part', 'return', 'super',
  'switch', 'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with', 'flutter', 'test',
};

/// Null when [name] is a valid Dart package name, else the reason.
String? validatePackageName(String name) {
  if (!_dartName.hasMatch(name)) {
    return tr('Use só letras minúsculas, números e _ (sem começar com número).');
  }
  if (_reserved.contains(name)) return trf('"{0}" é uma palavra reservada.', [name]);
  return null;
}

/// Null when [id] is a valid application id (com.empresa.app), else the reason.
String? validatePackageId(String id) =>
    _packageId.hasMatch(id) ? null : tr('Use o formato com.empresa.app (letras, números e _).');

/// Null when [name] (1.2.3) and [build] (4) form a valid pubspec version.
String? validateVersion(String name, String build) {
  if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(name)) return tr('Versão no formato 1.0.0.');
  if (!RegExp(r'^\d+$').hasMatch(build)) return tr('Build é um número inteiro.');
  return null;
}

/// A value inside a platform file: group 1 prefix, 2 value, 3 suffix.
class _Slot {
  const _Slot(this.rel, this.pattern);
  final String rel;
  final String pattern;
  RegExp get re => RegExp(pattern);
}

/// Where the name users see is written, per platform.
const _displaySlots = [
  _Slot(
    'android/app/src/main/AndroidManifest.xml',
    r'(<application[^>]*?android:label=")([^"]*)(")',
  ),
  _Slot('ios/Runner/Info.plist', r'(<key>CFBundleDisplayName</key>\s*<string>)([^<]*)(</string>)'),
  _Slot('web/index.html', r'(<title>)([^<]*)(</title>)'),
  _Slot('web/index.html', r'(apple-mobile-web-app-title"\s+content=")([^"]*)(")'),
  _Slot('web/manifest.json', r'("name"\s*:\s*")([^"]*)(")'),
  _Slot('web/manifest.json', r'("short_name"\s*:\s*")([^"]*)(")'),
  _Slot('windows/runner/main.cpp', r'(\.Create(?:AndShow)?\(L")([^"]*)(")'),
  _Slot('windows/runner/Runner.rc', r'(VALUE "FileDescription", ")([^"]*)(")'),
  _Slot('windows/runner/Runner.rc', r'(VALUE "ProductName", ")([^"]*)(")'),
  _Slot('linux/runner/my_application.cc', r'(gtk_header_bar_set_title\(header_bar, ")([^"]*)(")'),
  _Slot('linux/runner/my_application.cc', r'(gtk_window_set_title\(window, ")([^"]*)(")'),
  _Slot('linux/my_application.cc', r'(gtk_header_bar_set_title\(header_bar, ")([^"]*)(")'),
  _Slot('linux/my_application.cc', r'(gtk_window_set_title\(window, ")([^"]*)(")'),
];

/// Where the project (binary) name is written besides pubspec and imports.
const _nameSlots = [
  _Slot('windows/CMakeLists.txt', r'(project\()([\w-]+)(\s+LANGUAGES)'),
  _Slot('windows/CMakeLists.txt', r'(set\(BINARY_NAME ")([^"]*)(")'),
  _Slot('windows/runner/Runner.rc', r'(VALUE "InternalName", ")([^"]*)(")'),
  _Slot('windows/runner/Runner.rc', r'(VALUE "OriginalFilename", ")([^"]*)(\.exe")'),
  _Slot('linux/CMakeLists.txt', r'(set\(BINARY_NAME ")([^"]*)(")'),
  _Slot('ios/Runner/Info.plist', r'(<key>CFBundleName</key>\s*<string>)([^<]*)(</string>)'),
  _Slot('macos/Runner/Configs/AppInfo.xcconfig', r'(PRODUCT_NAME = )([^\r\n]*)()'),
];

/// Files that hold the application id.
const _packageIdFiles = [
  'android/app/build.gradle',
  'android/app/build.gradle.kts',
  'android/app/src/main/AndroidManifest.xml',
  'android/app/src/debug/AndroidManifest.xml',
  'android/app/src/profile/AndroidManifest.xml',
  'ios/Runner.xcodeproj/project.pbxproj',
  'macos/Runner.xcodeproj/project.pbxproj',
  'macos/Runner/Configs/AppInfo.xcconfig',
  'linux/CMakeLists.txt',
];

/// App metadata of a Flutter project, read from pubspec and platform files.
class AppConfig {
  const AppConfig({
    required this.name,
    this.description = '',
    this.version = '1.0.0',
    this.build = '1',
    this.displayName,
    this.packageId,
    this.platforms = const {},
  });

  final String name;
  final String description;
  final String version;
  final String build;

  /// Name shown under the icon / in the window title (null: no platform folder).
  final String? displayName;

  /// Android applicationId (null without an android folder).
  final String? packageId;
  final Set<String> platforms;

  static AppConfig read(String root) {
    String? file(String rel) {
      final f = File(p.join(root, rel));
      return f.existsSync() ? f.readAsStringSync() : null;
    }

    final yaml = loadYaml(file('pubspec.yaml') ?? '');
    final map = yaml is YamlMap ? yaml : YamlMap();
    final v = (map['version'] ?? '1.0.0+1').toString().split('+');
    String? display;
    for (final s in _displaySlots) {
      final m = s.re.firstMatch(file(s.rel) ?? '');
      if (m != null && m.group(2)!.trim().isNotEmpty) {
        display = m.group(2)!.trim();
        break;
      }
    }
    return AppConfig(
      name: (map['name'] ?? p.basename(root)).toString(),
      description: (map['description'] ?? '').toString(),
      version: v.first,
      build: v.length > 1 ? v[1] : '1',
      displayName: display,
      packageId: readPackageId(file),
      platforms: platformsOf(root),
    );
  }

  static Set<String> platformsOf(String root) => {
    for (final pl in appPlatforms)
      if (Directory(p.join(root, pl)).existsSync()) pl,
  };

  static String? readPackageId(String? Function(String rel) file) {
    for (final rel in ['android/app/build.gradle', 'android/app/build.gradle.kts']) {
      final m = RegExp(r'applicationId\s*=?\s*"([^"]+)"').firstMatch(file(rel) ?? '');
      if (m != null) return m.group(1);
    }
    return null;
  }
}

/// Pure planning of app-config edits: collects the new text of each changed
/// file (relative paths) and file moves, without touching the disk.
class AppConfigPlan {
  AppConfigPlan(this._read);
  final String? Function(String rel) _read;

  /// New text per relative path.
  final changes = <String, String>{};

  /// File moves (relative from → to), applied after [changes].
  final moves = <String, String>{};

  /// Files deleted (relative), applied last.
  final deletes = <String>{};

  /// Deletes [rel].
  void delete(String rel) {
    changes.remove(rel);
    deletes.add(rel);
  }

  String? text(String rel) => changes[rel] ?? _read(rel);

  /// Sets the whole text of [rel].
  void set(String rel, String t) => _put(rel, t);

  void _put(String rel, String t) {
    if (t != _read(rel)) {
      changes[rel] = t;
    } else {
      changes.remove(rel);
    }
  }

  void _editPubspec(void Function(YamlEditor e) f) {
    final src = text('pubspec.yaml');
    if (src == null) return;
    final e = YamlEditor(src);
    f(e);
    _put('pubspec.yaml', e.toString());
  }

  void setDescription(String d) => _editPubspec((e) => e.update(['description'], d));

  /// Removes the top-level [key] of pubspec.yaml (when it has it).
  void removePubspecKey(String key) => _editPubspec((e) {
    if ((e.parseAt([]) as YamlMap).containsKey(key)) e.remove([key]);
  });

  void setVersion(String name, String build) =>
      _editPubspec((e) => e.update(['version'], '$name+$build'));

  /// Replaces group 2 of [s] (every match) when [when] accepts the old value.
  void _setSlot(_Slot s, String value, {bool Function(String old)? when}) {
    final t = text(s.rel);
    if (t == null) return;
    final out = t.replaceAllMapped(s.re, (m) {
      final old = m.group(2)!;
      if (when != null && !when(old)) return m.group(0)!;
      return '${m.group(1)}${_escapeFor(s.rel, value)}${m.group(3)}';
    });
    _put(s.rel, out);
  }

  static String _escapeFor(String rel, String v) {
    if (rel.endsWith('.xml') || rel.endsWith('.plist') || rel.endsWith('.html')) {
      return const HtmlEscape(HtmlEscapeMode.attribute).convert(v);
    }
    if (rel.endsWith('.json')) {
      final j = jsonEncode(v);
      return j.substring(1, j.length - 1);
    }
    return v.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  }

  /// Name shown to users on every platform.
  void setDisplayName(String name) {
    for (final s in _displaySlots) {
      _setSlot(s, name);
    }
  }

  /// Renames the Dart package: pubspec, `package:` imports of [dartFiles]
  /// (relative paths) and every platform file that still holds the old name.
  void renameProject(String oldName, String newName, Iterable<String> dartFiles) {
    _editPubspec((e) => e.update(['name'], newName));
    final import = RegExp('package:${RegExp.escape(oldName)}/');
    for (final rel in dartFiles) {
      final t = text(rel);
      if (t == null || !t.contains(import)) continue;
      _put(rel, t.replaceAll(import, 'package:$newName/'));
    }
    for (final s in [..._nameSlots, ..._displaySlots]) {
      _setSlot(s, newName, when: (old) => old.trim() == oldName);
    }
  }

  /// Changes the application id in Android/iOS/macOS/Linux files and the
  /// package of MainActivity ([mainActivity]: relative path, moved when its
  /// folder follows the package).
  void setPackageId(String oldId, String newId, {String? mainActivity}) {
    final token = RegExp('(?<![\\w.])${RegExp.escape(oldId)}(?![\\w])');
    for (final rel in _packageIdFiles) {
      final t = text(rel);
      if (t == null) continue;
      _put(rel, t.replaceAll(token, newId));
    }
    if (mainActivity == null) return;
    final t = text(mainActivity);
    if (t == null) return;
    _put(
      mainActivity,
      t.replaceFirst(
        RegExp('^package\\s+${RegExp.escape(oldId)}\\b', multiLine: true),
        'package $newId',
      ),
    );
    final dir = p.posix.dirname(mainActivity);
    final oldPath = oldId.replaceAll('.', '/');
    if (dir.endsWith('/$oldPath')) {
      final base = dir.substring(0, dir.length - oldPath.length);
      moves[mainActivity] = '$base${newId.replaceAll('.', '/')}/${p.posix.basename(mainActivity)}';
    }
  }
}

/// Relative path (posix) of MainActivity.kt/.java, if any.
String? findMainActivity(String root) {
  for (final lang in ['kotlin', 'java']) {
    final d = Directory(p.join(root, 'android', 'app', 'src', 'main', lang));
    if (!d.existsSync()) continue;
    for (final f in d.listSync(recursive: true).whereType<File>()) {
      final b = p.basename(f.path);
      if (b == 'MainActivity.kt' || b == 'MainActivity.java') {
        return p.relative(f.path, from: root).replaceAll(r'\', '/');
      }
    }
  }
  return null;
}

/// Writes a plan to [root]: changed files, then moves (removing folders
/// left empty). Returns the relative paths touched.
List<String> applyPlan(String root, AppConfigPlan plan) {
  final touched = <String>[];
  plan.changes.forEach((rel, t) {
    File(p.join(root, rel)).writeAsStringSync(t);
    touched.add(rel);
  });
  plan.moves.forEach((from, to) {
    final src = File(p.join(root, from));
    if (!src.existsSync()) return;
    final dst = File(p.join(root, to));
    dst.parent.createSync(recursive: true);
    src.renameSync(dst.path);
    touched.add(to);
    var dir = src.parent;
    while (dir.existsSync() && dir.listSync().isEmpty) {
      dir.deleteSync();
      dir = dir.parent;
    }
  });
  for (final rel in plan.deletes) {
    final f = File(p.join(root, rel));
    if (!f.existsSync()) continue;
    f.deleteSync();
    touched.add(rel);
  }
  return touched;
}

// ------------------------------------------------------------------ splash

/// FlutterFlow's in-app launch image: shown while `showSplashImage` is true,
/// for [durationMs] after start (main.dart), over [color] (nav.dart).
class FfSplash {
  const FfSplash({this.image, this.durationMs, this.color, this.size});
  final String? image;
  final int? durationMs;
  final String? color;

  /// Image size as a share of the screen (FlutterFlow writes
  /// `width: MediaQuery.sizeOf(context).width * 0.6`), or null.
  final double? size;

  static final sizeRe = RegExp(
    r'(width:\s*MediaQuery\.sizeOf\(context\)\.width\s*\*\s*)([\d.]+)'
    r'(,\s*height:\s*MediaQuery\.sizeOf\(context\)\.height\s*\*\s*)([\d.]+)',
  );
  static final _plainImageRe = RegExp(
    r"child:\s*Image\.asset\(\s*('[^']+'),\s*fit:\s*BoxFit\.\w+,?\s*\)",
  );

  static final durationRe = RegExp(
    r'(Future\.delayed\(\s*(?:const\s+)?Duration\(\s*milliseconds:\s*)(\d+)(,?\s*\)\s*,\s*\(\)\s*=>\s*_appStateNotifier\.stopShowingSplashImage\(\))',
  );
  static final imageRe = RegExp(r"(Image\.asset\(\s*')([^']+)(')");
  static final colorRe = RegExp(r'(Container\(\s*color:\s*)([^,]+?)(\s*,)');

  /// Index of the loading branch in nav.dart, or -1.
  static int loadingAt(String nav) => nav.indexOf('appStateNotifier.loading');

  static FfSplash? read(String? main, String? nav) {
    if (main == null || nav == null) return null;
    final at = loadingAt(nav);
    if (at < 0) return null;
    final rest = nav.substring(at);
    final d = durationRe.firstMatch(main);
    return FfSplash(
      image: imageRe.firstMatch(rest)?.group(2),
      color: colorRe.firstMatch(rest)?.group(2),
      durationMs: d == null ? null : int.parse(d.group(2)!),
      size: double.tryParse(sizeRe.firstMatch(rest)?.group(2) ?? ''),
    );
  }

  /// [nav] with the launch image at [share] of the screen (0.3 = 30%), as
  /// FlutterFlow writes it: centered, in a box of that share of the width
  /// and height.
  static String setSize(String nav, double share) {
    final at = loadingAt(nav);
    if (at < 0) return nav;
    final f = share.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
    var rest = nav.substring(at);
    if (sizeRe.hasMatch(rest)) {
      rest = rest.replaceFirstMapped(sizeRe, (m) => '${m[1]}$f${m[3]}$f');
    } else {
      rest = rest.replaceFirstMapped(
        _plainImageRe,
        (m) =>
            'child: Center(child: Image.asset(${m[1]}, '
            'width: MediaQuery.sizeOf(context).width * $f, '
            'height: MediaQuery.sizeOf(context).height * $f, fit: BoxFit.contain,),)',
      );
    }
    return nav.substring(0, at) + rest;
  }

  static String setDuration(String main, int ms) =>
      main.replaceFirstMapped(durationRe, (m) => '${m.group(1)}$ms${m.group(3)}');

  static String _inLoading(String nav, RegExp re, String value) {
    final at = loadingAt(nav);
    if (at < 0) return nav;
    final rest = nav
        .substring(at)
        .replaceFirstMapped(re, (m) => '${m.group(1)}$value${m.group(3)}');
    return nav.substring(0, at) + rest;
  }

  static String setImage(String nav, String assetPath) => _inLoading(nav, imageRe, assetPath);
  static String setColor(String nav, String colorCode) => _inLoading(nav, colorRe, colorCode);
}

/// How the native splash image is laid out on the screen.
enum SplashFit {
  /// At its own size, in the middle of the screen.
  center('center', 'center', 'center'),

  /// Stretched to fill the whole screen.
  stretch('fill', 'scaleToFill', 'stretch');

  const SplashFit(this.android, this.ios, this.web);

  /// `android_gravity`, `ios_content_mode` and `web_image_mode` values.
  final String android, ios, web;

  static SplashFit read(YamlMap cfg) =>
      cfg['web_image_mode']?.toString() == 'stretch' ||
          cfg['android_gravity']?.toString() == 'fill' ||
          cfg['ios_content_mode']?.toString() == 'scaleToFill'
      ? SplashFit.stretch
      : SplashFit.center;
}

/// First line of a flutter_native_splash.yaml that Flutteryx keeps in step
/// with the launch screen of the app (its background, no image).
const nativeSplashMark = '# Written by Flutteryx: follows the launch screen of the app.';

/// [text] (a flutter_native_splash.yaml) with or without [nativeSplashMark].
String markNativeSplash(String text, {required bool managed}) {
  final marked = text.trimLeft().startsWith(nativeSplashMark);
  if (managed && !marked) return '$nativeSplashMark\n$text';
  if (!managed && marked) {
    final t = text.trimLeft();
    return t.substring(t.indexOf('\n') + 1);
  }
  return text;
}

/// flutter_native_splash settings (`flutter_native_splash.yaml` or the
/// pubspec key of the same name).
class NativeSplash {
  const NativeSplash({
    required this.file,
    this.color,
    this.image,
    this.installed = true,
    this.fit = SplashFit.center,
    this.platforms = const {'android': true, 'ios': true, 'web': true},
    this.colorDark,
    this.managed = false,
  });

  /// Kept by Flutteryx in step with the launch screen of the app
  /// ([nativeSplashMark]), not set up by the project itself.
  final bool managed;

  /// The project has a native splash of its own (a color or an image).
  bool get configured => !managed && (color != null || image != null);

  /// Platforms flutter_native_splash writes the splash for.
  static const platformKeys = ['android', 'ios', 'web'];

  /// Relative path of the file holding the config.
  final String file;

  /// Whether the project already depends on flutter_native_splash (it is
  /// added on the first apply otherwise).
  final bool installed;
  final String? color;
  final String? image;
  final SplashFit fit;

  /// Background in dark mode (`color_dark`), or null.
  final String? colorDark;

  /// Where the native splash shows (`android` → true).
  final Map<String, bool> platforms;

  static NativeSplash? read(String? Function(String rel) file, {required bool hasPackage}) {
    final own = file('flutter_native_splash.yaml');
    final src = own ?? file('pubspec.yaml');
    if (src == null) return null;
    final y = loadYaml(src);
    final cfg = y is YamlMap ? y['flutter_native_splash'] : null;
    if (cfg is! YamlMap) {
      return NativeSplash(file: 'flutter_native_splash.yaml', installed: hasPackage);
    }
    return NativeSplash(
      file: own != null ? 'flutter_native_splash.yaml' : 'pubspec.yaml',
      color: cfg['color']?.toString(),
      image: cfg['image']?.toString(),
      installed: hasPackage,
      fit: SplashFit.read(cfg),
      platforms: {for (final k in platformKeys) k: cfg[k] != false},
      colorDark: cfg['color_dark']?.toString(),
      managed: own?.trimLeft().startsWith(nativeSplashMark) ?? false,
    );
  }

  /// New text of [file] with color/image set (null image removes it) and,
  /// when given, the image [fit] for Android, iOS and Web.
  String write(
    String? current, {
    required String color,
    String? image,
    SplashFit? fit,
    Map<String, bool>? platforms,
    String? colorDark,
  }) {
    final y = current == null ? null : loadYaml(current);
    if (y is! YamlMap || y['flutter_native_splash'] is! YamlMap) {
      final base = (current ?? '').trimRight();
      final layout = fit == null
          ? ''
          : '  android_gravity: ${fit.android}\n'
                '  ios_content_mode: ${fit.ios}\n'
                '  web_image_mode: ${fit.web}\n';
      final off = [
        for (final k in platformKeys)
          if (platforms?[k] == false) '  $k: false\n',
      ].join();
      return '${base.isEmpty ? '' : '$base\n\n'}flutter_native_splash:\n'
          '  color: "$color"\n'
          '${image == null ? '' : '  image: $image\n'}'
          '${colorDark == null ? '' : '  color_dark: "$colorDark"\n'}'
          '$layout$off'
          '  android_12:\n'
          '    color: "$color"\n'
          '${colorDark == null ? '' : '    color_dark: "$colorDark"\n'}';
    }
    final e = YamlEditor(current!);
    e.update(['flutter_native_splash', 'color'], color);
    final cfg = e.parseAt(['flutter_native_splash']) as YamlMap;
    if (image != null) {
      e.update(['flutter_native_splash', 'image'], image);
    } else if (cfg.containsKey('image')) {
      e.remove(['flutter_native_splash', 'image']);
    }
    if (fit != null) {
      e.update(['flutter_native_splash', 'android_gravity'], fit.android);
      e.update(['flutter_native_splash', 'ios_content_mode'], fit.ios);
      e.update(['flutter_native_splash', 'web_image_mode'], fit.web);
    }
    // On is the default: only `false` is written.
    for (final k in platformKeys) {
      final on = platforms?[k];
      if (on == false) {
        e.update(['flutter_native_splash', k], false);
      } else if (on == true && cfg.containsKey(k)) {
        e.remove(['flutter_native_splash', k]);
      }
    }
    if (colorDark != null) e.update(['flutter_native_splash', 'color_dark'], colorDark);
    for (final sub in ['android_12']) {
      if (cfg[sub] is YamlMap) {
        e.update(['flutter_native_splash', sub, 'color'], color);
        if (image != null) e.update(['flutter_native_splash', sub, 'image'], image);
      } else {
        // Android 12+ reads only this section: without it the system's
        // default background shows instead of the color.
        e.update(['flutter_native_splash', sub], {'color': color});
      }
      if (colorDark != null) e.update(['flutter_native_splash', sub, 'color_dark'], colorDark);
    }
    return e.toString();
  }
}

/// Recursive copy (used when a folder can't be renamed across drives).
Future<void> copyDirectory(Directory from, Directory to) async {
  await to.create(recursive: true);
  await for (final e in from.list(recursive: true)) {
    final rel = p.relative(e.path, from: from.path);
    if (e is Directory) {
      await Directory(p.join(to.path, rel)).create(recursive: true);
    } else if (e is File) {
      await File(p.join(to.path, rel)).parent.create(recursive: true);
      await e.copy(p.join(to.path, rel));
    }
  }
}
