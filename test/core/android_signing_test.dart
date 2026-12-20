import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/project/android_signing.dart';
import 'package:path/path.dart' as p;

/// `flutter create` (Kotlin DSL).
const _kts = '''
plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.app"
    compileSdk = flutter.compileSdkVersion

    defaultConfig {
        applicationId = "com.example.app"
        versionCode = flutter.versionCode
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
''';

/// Older `flutter create` (Groovy).
const _groovy = '''
plugins {
    id "com.android.application"
    id "dev.flutter.flutter-gradle-plugin"
}

android {
    namespace = "com.example.app"

    buildTypes {
        release {
            signingConfig = signingConfigs.debug
        }
    }
}
''';

/// FlutterFlow export: properties and signingConfigs.release already there,
/// release still signed with debug.
const _flutterflow = '''
def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
}

android {
    namespace "com.activeflow"

   signingConfigs {
       release {
           keyAlias keystoreProperties['keyAlias']
           keyPassword keystoreProperties['keyPassword']
           storeFile keystoreProperties['storeFile'] ? file(keystoreProperties['storeFile']) : null
           storePassword keystoreProperties['storePassword']
       }
   }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            signingConfig signingConfigs.debug
            proguardFiles getDefaultProguardFile('proguard-android.txt'), 'proguard-rules.pro'
        }
    }
}
''';

int _count(String s, String part) => part.allMatches(s).length;

void main() {
  test('wires the Kotlin DSL build', () {
    expect(AndroidSigning.isWired(_kts), isFalse);
    final t = AndroidSigning.wireGradle(_kts, kts: true)!;
    expect(AndroidSigning.isWired(t), isTrue);
    expect(t, contains('val keystorePropertiesFile = rootProject.file("key.properties")'));
    expect(t, contains('create("release") {'));
    expect(t, startsWith('import java.util.Properties\nimport java.io.FileInputStream\n\n'));
    expect(t, contains('val keystoreProperties = Properties()'));
    expect(
      t,
      contains(
        'signingConfig = if (keystorePropertiesFile.exists()) '
        'signingConfigs.getByName("release") else signingConfigs.getByName("debug")',
      ),
    );
    expect(t, isNot(contains('signingConfig = signingConfigs.getByName("debug")')));
    // The properties come before android { and signingConfigs before buildTypes.
    expect(t.indexOf('keystoreProperties.load'), lessThan(t.indexOf('android {')));
    expect(t.indexOf('signingConfigs {'), lessThan(t.indexOf('buildTypes {')));
    // Once is enough.
    final again = AndroidSigning.wireGradle(t, kts: true)!;
    expect(_count(again, 'create("release")'), 1);
    expect(_count(again, 'keystoreProperties.load'), 1);
    expect(_count(again, 'import java.util.Properties'), 1);
    expect(_count(again, 'signingConfig = if'), 1);
  });

  test('wires the Groovy build', () {
    final t = AndroidSigning.wireGradle(_groovy, kts: false)!;
    expect(AndroidSigning.isWired(t), isTrue);
    expect(t, contains("def keystorePropertiesFile = rootProject.file('key.properties')"));
    expect(
      t,
      contains(
        'signingConfig keystorePropertiesFile.exists() ? '
        'signingConfigs.release : signingConfigs.debug',
      ),
    );
    expect(_count(t, 'signingConfig keystorePropertiesFile'), 1);
    expect(_count(t, 'signingConfigs {'), 1);
  });

  test('a FlutterFlow build only switches the release build type', () {
    final t = AndroidSigning.wireGradle(_flutterflow, kts: false)!;
    expect(AndroidSigning.isWired(t), isTrue);
    expect(_count(t, 'keystoreProperties.load'), 1);
    expect(_count(t, 'signingConfigs {'), 1);
    expect(_count(t, "keyAlias keystoreProperties['keyAlias']"), 1);
    expect(t, contains('proguardFiles getDefaultProguardFile'));
    expect(t, isNot(contains('signingConfig signingConfigs.debug')));
  });

  test('unknown shapes are refused instead of guessed', () {
    expect(AndroidSigning.wireGradle('// nothing here', kts: false), isNull);
  });

  group('project files', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('fx_sign_');
      root = tmp.path;
      Directory(p.join(root, 'android', 'app')).createSync(recursive: true);
      File(p.join(root, 'android', 'app', 'build.gradle.kts')).writeAsStringSync(_kts);
      File(p.join(root, 'android', '.gitignore')).writeAsStringSync('/local.properties\n');
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('key.properties round trip, git ignore and state', () {
      expect(AndroidSigning.state(root), SigningState.debugKey);
      final key = p.join(root, 'fora', 'app-upload.jks');
      const pass = r'p@ss\word:=x';
      AndroidSigning(
        storeFile: key,
        storePassword: pass,
        keyAlias: 'upload',
        keyPassword: pass,
      ).write(root);
      AndroidSigning.wireProject(root);
      // The keystore is not here yet (another computer).
      expect(AndroidSigning.state(root), SigningState.missingKeystore);
      File(key)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('x');
      expect(AndroidSigning.state(root), SigningState.ready);

      final back = AndroidSigning.read(root)!;
      expect(back.storePassword, pass);
      expect(back.keyAlias, 'upload');
      expect(back.keystorePath(root), p.normalize(key));
      final ignore = File(p.join(root, 'android', '.gitignore')).readAsStringSync();
      expect(ignore, allOf(contains('/local.properties'), contains('key.properties')));
      expect(ignore, contains('**/*.jks'));

      // Wiring again changes nothing.
      final gradle = File(p.join(root, 'android', 'app', 'build.gradle.kts'));
      final before = gradle.readAsStringSync();
      AndroidSigning.wireProject(root);
      expect(gradle.readAsStringSync(), before);

      AndroidSigning.remove(root);
      expect(AndroidSigning.state(root), SigningState.debugKey);
      expect(File(key).existsSync(), isTrue);
    });

    test('flutteryx-check warns when key.properties exists but release uses the debug key', () {
      File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: app\n');
      File(p.join(root, 'lib', 'main.dart'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('void main() {}\n');
      bool warns() => checkPaths(
        const [],
        cwd: root,
      ).issues.any((i) => i.file.endsWith('build.gradle.kts') && i.level == CheckLevel.warning);
      expect(warns(), isFalse);
      const AndroidSigning(
        storeFile: 'C:/k.jks',
        storePassword: 'segredo1',
        keyAlias: 'upload',
        keyPassword: 'segredo1',
      ).write(root);
      expect(warns(), isTrue);
      AndroidSigning.wireProject(root);
      expect(warns(), isFalse);
    });

    test('no android folder', () {
      Directory(p.join(root, 'android')).deleteSync(recursive: true);
      expect(AndroidSigning.state(root), SigningState.noAndroid);
    });

    test('keytool creates a key and reads its fingerprints', () async {
      final tool = Keytool.find();
      if (tool == null) return; // no Java on this machine
      final key = p.join(root, 'keys', 'app-upload.jks');
      await tool.create(path: key, alias: 'upload', password: 'segredo1', name: 'Teste, Ltda');
      expect(File(key).existsSync(), isTrue);
      expect(await tool.aliases(key, 'segredo1'), ['upload']);
      final f = await tool.fingerprints(key, 'upload', 'segredo1');
      expect(f.sha1, matches(RegExp(r'^([0-9A-F]{2}:){19}[0-9A-F]{2}$')));
      expect(f.sha256.split(':'), hasLength(32));
      await expectLater(tool.aliases(key, 'errada99'), throwsA(isA<SigningException>()));
      await expectLater(
        tool.create(path: p.join(root, 'k2.jks'), alias: 'a', password: '123', name: 'x'),
        throwsA(isA<SigningException>()),
      );
    });
  });
}
