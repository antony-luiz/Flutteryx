import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../app/i18n.dart';

/// Where the Android release build stands with its signing key.
enum SigningState {
  /// The project has no android folder.
  noAndroid,

  /// Signed with the debug key, which the Play Store refuses.
  debugKey,

  /// `key.properties` points to a key that is not on this computer.
  missingKeystore,

  /// Signed with the user's own key.
  ready,
}

class SigningException implements Exception {
  SigningException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The app's upload key for the stores, the Flutter way: the keystore lives
/// outside the project and `android/key.properties` (kept out of Git) holds
/// its path and passwords; `android/app/build.gradle(.kts)` signs the release
/// build with it when that file exists, and with the debug key otherwise.
class AndroidSigning {
  const AndroidSigning({
    required this.storeFile,
    required this.storePassword,
    required this.keyAlias,
    required this.keyPassword,
  });

  static const propsRel = 'android/key.properties';

  final String storeFile;
  final String storePassword;
  final String keyAlias;
  final String keyPassword;

  /// `android/key.properties`, or null when missing or incomplete.
  static AndroidSigning? read(String root) {
    final f = File(p.join(root, propsRel));
    if (!f.existsSync()) return null;
    final m = parseProperties(f.readAsStringSync());
    final store = m['storeFile'];
    if (store == null || store.isEmpty) return null;
    return AndroidSigning(
      storeFile: store,
      storePassword: m['storePassword'] ?? '',
      keyAlias: m['keyAlias'] ?? '',
      keyPassword: m['keyPassword'] ?? m['storePassword'] ?? '',
    );
  }

  /// The keystore's absolute path (`storeFile` is relative to android/app).
  String keystorePath(String root) =>
      p.normalize(p.isAbsolute(storeFile) ? storeFile : p.join(root, 'android', 'app', storeFile));

  /// Writes `android/key.properties` and keeps it (and keystores) out of Git.
  void write(String root) {
    final f = File(p.join(root, propsRel))..parent.createSync(recursive: true);
    f.writeAsStringSync(
      [
        '# Upload key of the app (Flutteryx). Never share this file.',
        'storePassword=${_escape(storePassword)}',
        'keyPassword=${_escape(keyPassword)}',
        'keyAlias=${_escape(keyAlias)}',
        'storeFile=${_escape(storeFile.replaceAll(r'\', '/'))}',
        '',
      ].join('\n'),
    );
    ensureIgnored(root);
  }

  /// Deletes `android/key.properties`: the release build goes back to the
  /// debug key. The keystore itself is kept.
  static void remove(String root) {
    final f = File(p.join(root, propsRel));
    if (f.existsSync()) f.deleteSync();
  }

  /// `android/.gitignore` lists key.properties and keystores.
  static void ensureIgnored(String root) {
    final f = File(p.join(root, 'android', '.gitignore'));
    final text = f.existsSync() ? f.readAsStringSync() : '';
    final lines = text.split(RegExp(r'\r?\n')).map((l) => l.trim()).toSet();
    final add = [
      if (!lines.contains('key.properties') && !lines.contains('/key.properties')) 'key.properties',
      if (!lines.contains('**/*.jks')) '**/*.jks',
      if (!lines.contains('**/*.keystore')) '**/*.keystore',
    ];
    if (add.isEmpty) return;
    final sep = text.isEmpty || text.endsWith('\n') ? '' : '\n';
    f.writeAsStringSync('$text$sep${add.join('\n')}\n');
  }

  static String _escape(String v) {
    var s = v.replaceAll(r'\', r'\\');
    if (s.startsWith(' ')) s = '\\$s';
    return s;
  }

  /// `key=value` lines of a Java properties file (comments skipped).
  static Map<String, String> parseProperties(String text) {
    final out = <String, String>{};
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final l = raw.trimLeft();
      if (l.isEmpty || l.startsWith('#') || l.startsWith('!')) continue;
      final m = RegExp(r'^([^=:\s]+)\s*[=:]\s?(.*)$').firstMatch(l);
      if (m == null) continue;
      out[m.group(1)!] = m.group(2)!.replaceAllMapped(RegExp(r'\\(.)'), (x) => x.group(1)!);
    }
    return out;
  }

  /// `android/app/build.gradle` or `build.gradle.kts` (relative), or null.
  static String? gradleRel(String root) {
    for (final rel in ['android/app/build.gradle.kts', 'android/app/build.gradle']) {
      if (File(p.join(root, rel)).existsSync()) return rel;
    }
    return null;
  }

  static SigningState state(String root) {
    if (!Directory(p.join(root, 'android')).existsSync()) return SigningState.noAndroid;
    final rel = gradleRel(root);
    final gradle = rel == null ? '' : File(p.join(root, rel)).readAsStringSync();
    final props = read(root);
    if (props == null || !isWired(gradle)) return SigningState.debugKey;
    if (!File(props.keystorePath(root)).existsSync()) return SigningState.missingKeystore;
    return SigningState.ready;
  }

  /// The release build type signs with the release config.
  static bool isWired(String gradle) {
    final block = _releaseBuildType(gradle);
    if (block == null) return false;
    final body = gradle.substring(block.$1, block.$2);
    return body.contains('signingConfigs.release') ||
        body.contains('signingConfigs.getByName("release")');
  }

  /// Makes the release build sign with `key.properties` when it exists (the
  /// debug key otherwise, so the project still builds on other computers).
  /// Returns the new text, or null when the file has an unknown shape.
  static String? wireGradle(String text, {required bool kts}) {
    var t = text;
    final nl = t.contains('\r\n') ? '\r\n' : '\n';
    String lines(List<String> l) => l.join(nl);

    if (!t.contains('key.properties')) {
      final android = RegExp(r'^android\s*\{', multiLine: true).firstMatch(t);
      if (android == null) return null;
      final block = kts
          ? lines([
              'val keystoreProperties = Properties()',
              'val keystorePropertiesFile = rootProject.file("key.properties")',
              'if (keystorePropertiesFile.exists()) {',
              '    keystoreProperties.load(FileInputStream(keystorePropertiesFile))',
              '}',
              '',
              '',
            ])
          : lines([
              'def keystoreProperties = new Properties()',
              "def keystorePropertiesFile = rootProject.file('key.properties')",
              'if (keystorePropertiesFile.exists()) {',
              '    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))',
              '}',
              '',
              '',
            ]);
      t = t.replaceRange(android.start, android.start, block);
      // Kotlin DSL: inside the script `java` is the java extension, so the
      // classes come in by import (always at the top of the file).
      if (kts) {
        final imports = [
          if (!t.contains('import java.util.Properties')) 'import java.util.Properties',
          if (!t.contains('import java.io.FileInputStream')) 'import java.io.FileInputStream',
        ];
        if (imports.isNotEmpty) t = '${lines(imports)}$nl$nl$t';
      }
    }

    final release = kts
        ? lines([
            '        create("release") {',
            '            keyAlias = keystoreProperties["keyAlias"] as String?',
            '            keyPassword = keystoreProperties["keyPassword"] as String?',
            '            storeFile = keystoreProperties["storeFile"]?.let { file(it) }',
            '            storePassword = keystoreProperties["storePassword"] as String?',
            '        }',
          ])
        : lines([
            '        release {',
            "            keyAlias keystoreProperties['keyAlias']",
            "            keyPassword keystoreProperties['keyPassword']",
            "            storeFile keystoreProperties['storeFile'] ? "
                "file(keystoreProperties['storeFile']) : null",
            "            storePassword keystoreProperties['storePassword']",
            '        }',
          ]);
    final configs = RegExp(r'signingConfigs\s*\{').firstMatch(t);
    if (configs == null) {
      final types = RegExp(r'^([ \t]*)buildTypes\s*\{', multiLine: true).firstMatch(t);
      if (types == null) return null;
      t = t.replaceRange(
        types.start,
        types.start,
        lines(['    signingConfigs {', release, '    }', '', '']),
      );
    } else {
      final end = _closing(t, configs.end - 1);
      if (end == null) return null;
      final body = t.substring(configs.end, end);
      final hasRelease = kts
          ? body.contains('create("release")')
          : RegExp(r'\brelease\s*\{').hasMatch(body);
      if (!hasRelease) t = t.replaceRange(configs.end, configs.end, '$nl$release');
    }

    final block = _releaseBuildType(t);
    if (block == null) return null;
    final sign = kts
        ? 'signingConfig = if (keystorePropertiesFile.exists()) '
              'signingConfigs.getByName("release") else signingConfigs.getByName("debug")'
        : 'signingConfig keystorePropertiesFile.exists() ? '
              'signingConfigs.release : signingConfigs.debug';
    final body = t.substring(block.$1, block.$2);
    final line = RegExp(r'^([ \t]*)signingConfig\b[^\r\n]*', multiLine: true).firstMatch(body);
    if (line != null) {
      t = t.replaceRange(block.$1 + line.start, block.$1 + line.end, '${line.group(1)}$sign');
    } else {
      t = t.replaceRange(block.$1, block.$1, '$nl            $sign');
    }
    // The block above uses keystorePropertiesFile: older files may only
    // have the properties without that name.
    if (!t.contains(kts ? 'val keystorePropertiesFile' : 'def keystorePropertiesFile')) {
      t = t.replaceAll(
        'keystorePropertiesFile.exists()',
        kts
            ? 'rootProject.file("key.properties").exists()'
            : "rootProject.file('key.properties').exists()",
      );
    }
    return t;
  }

  /// Start and end (inside the braces) of `buildTypes { release { … } }`.
  static (int, int)? _releaseBuildType(String t) {
    final types = RegExp(r'buildTypes\s*\{').firstMatch(t);
    if (types == null) return null;
    final typesEnd = _closing(t, types.end - 1);
    if (typesEnd == null) return null;
    final inner = t.substring(types.end, typesEnd);
    final rel = RegExp(r'(\brelease|getByName\("release"\))\s*\{').firstMatch(inner);
    if (rel == null) return null;
    final open = types.end + rel.end - 1;
    final close = _closing(t, open);
    if (close == null) return null;
    return (open + 1, close);
  }

  /// Index of the `}` closing the `{` at [open].
  static int? _closing(String t, int open) {
    var depth = 0;
    for (var i = open; i < t.length; i++) {
      final ch = t[i];
      if (ch == '{') depth++;
      if (ch == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return null;
  }

  /// Wires `build.gradle(.kts)` of the project (see [wireGradle]).
  static void wireProject(String root) {
    final rel = gradleRel(root);
    if (rel == null) throw SigningException(tr('Não achei o android/app/build.gradle.'));
    final f = File(p.join(root, rel));
    final text = f.readAsStringSync();
    if (isWired(text) && text.contains('key.properties')) return;
    final next = wireGradle(text, kts: rel.endsWith('.kts'));
    if (next == null) {
      throw SigningException(
        tr('Não consegui ajustar o build.gradle; configure a assinatura à mão.'),
      );
    }
    f.writeAsStringSync(next);
  }

  /// A free keystore path in `%USERPROFILE%\.flutteryx\keys`.
  static String newKeystorePath(String name) {
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '.';
    final dir = p.join(home, '.flutteryx', 'keys');
    final base = name.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    var path = p.join(dir, '$base-upload.jks');
    for (var i = 2; File(path).existsSync(); i++) {
      path = p.join(dir, '$base-upload-$i.jks');
    }
    return path;
  }
}

/// The SHA-1 and SHA-256 of the key's certificate (Firebase, Google sign-in,
/// Android App Links ask for them).
class KeyFingerprints {
  const KeyFingerprints(this.sha1, this.sha256);
  final String sha1;
  final String sha256;
}

/// `keytool` from Java (Android Studio brings one).
class Keytool {
  Keytool(this.exe);
  final String exe;

  static Keytool? find() {
    final env = Platform.environment;
    final pf = env['ProgramFiles'];
    final local = env['LOCALAPPDATA'];
    final candidates = [
      if (env['JAVA_HOME'] case final j?) p.join(j, 'bin', 'keytool.exe'),
      if (pf != null) p.join(pf, 'Android', 'Android Studio', 'jbr', 'bin', 'keytool.exe'),
      if (local != null) p.join(local, 'Programs', 'Android Studio', 'jbr', 'bin', 'keytool.exe'),
      if (pf != null) p.join(pf, 'Android', 'Android Studio', 'jre', 'bin', 'keytool.exe'),
      for (final dir in (env['PATH'] ?? '').split(';'))
        if (dir.trim().isNotEmpty) p.join(dir.trim(), 'keytool.exe'),
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return Keytool(c);
    }
    return null;
  }

  static const _passVar = 'FLUTTERYX_KEY_PASS';

  Future<ProcessResult> _run(List<String> args, String password) => Process.run(
    exe,
    ['-J-Duser.language=en', ...args],
    environment: {_passVar: password},
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  ).timeout(const Duration(minutes: 1));

  static String _dn(String v) => v.replaceAll(RegExp(r'[,+=\\"<>;#]'), ' ').trim();

  /// Creates a new upload key (RSA 2048, valid ~27 years) at [path].
  Future<void> create({
    required String path,
    required String alias,
    required String password,
    required String name,
    String organization = '',
    String country = '',
  }) async {
    if (password.length < 6) {
      throw SigningException(tr('A senha precisa de pelo menos 6 caracteres.'));
    }
    Directory(p.dirname(path)).createSync(recursive: true);
    final dn = [
      'CN=${_dn(name).isEmpty ? 'Android' : _dn(name)}',
      if (_dn(organization).isNotEmpty) 'O=${_dn(organization)}',
      if (RegExp(r'^[A-Za-z]{2}$').hasMatch(country.trim())) 'C=${country.trim().toUpperCase()}',
    ].join(', ');
    final r = await _run([
      '-genkeypair',
      '-keystore',
      path,
      '-storetype',
      'PKCS12',
      '-keyalg',
      'RSA',
      '-keysize',
      '2048',
      '-validity',
      '10000',
      '-alias',
      alias,
      '-dname',
      dn,
      '-storepass:env',
      _passVar,
      '-keypass:env',
      _passVar,
    ], password);
    if (r.exitCode != 0) {
      throw SigningException(trf('O keytool falhou: {0}', ['${r.stderr}${r.stdout}'.trim()]));
    }
  }

  /// The aliases inside a keystore (checks the password too).
  Future<List<String>> aliases(String path, String password) async {
    final r = await _run(['-list', '-keystore', path, '-storepass:env', _passVar], password);
    if (r.exitCode != 0) throw SigningException(_listError('${r.stdout}${r.stderr}'));
    return [
      for (final l in '${r.stdout}'.split(RegExp(r'\r?\n')))
        if (l.contains('PrivateKeyEntry')) l.split(',').first.trim(),
    ];
  }

  /// SHA-1/SHA-256 of [alias]'s certificate.
  Future<KeyFingerprints> fingerprints(String path, String alias, String password) async {
    final r = await _run([
      '-list',
      '-v',
      '-keystore',
      path,
      '-alias',
      alias,
      '-storepass:env',
      _passVar,
    ], password);
    if (r.exitCode != 0) throw SigningException(_listError('${r.stdout}${r.stderr}'));
    String pick(String label) =>
        RegExp(
          '^\\s*$label:\\s*([0-9A-F:]+)',
          multiLine: true,
        ).firstMatch('${r.stdout}')?.group(1) ??
        '';
    return KeyFingerprints(pick('SHA1'), pick('SHA256'));
  }

  static String _listError(String out) {
    if (out.contains('password was incorrect') || out.contains('password')) {
      return tr('Senha errada para esta chave.');
    }
    if (out.contains('does not exist')) return tr('Esse nome (alias) não existe na chave.');
    return trf('O keytool falhou: {0}', [out.trim()]);
  }
}
