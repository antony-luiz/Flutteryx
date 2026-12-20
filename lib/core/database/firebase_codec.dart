import 'dart:convert';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../edits/rename.dart';

/// Values of one Firebase app (`FirebaseOptions`).
class FirebaseAppOptions {
  const FirebaseAppOptions(this.values);

  /// `apiKey`, `appId`, `messagingSenderId`, `projectId`, `storageBucket`,
  /// `authDomain`, `measurementId`, `iosBundleId`…
  final Map<String, String> values;

  String? get projectId => values['projectId'];
  bool get isComplete =>
      ['apiKey', 'appId', 'messagingSenderId', 'projectId'].every(values.containsKey);
}

/// Platforms of `DefaultFirebaseOptions` (FlutterFire's layout).
const firebasePlatforms = ['web', 'android', 'ios', 'macos', 'windows'];

/// Reads a configuration pasted from the Firebase console: the web
/// `firebaseConfig = {...}` snippet, `google-services.json` (Android) or
/// `GoogleService-Info.plist` (iOS/macOS). Returns the platform and values.
(String platform, FirebaseAppOptions options)? parseFirebaseConfig(
  String text, {
  String? androidPackage,
}) {
  final t = text.trim();
  if (t.contains('<plist') || t.contains('GOOGLE_APP_ID')) {
    String? key(String k) =>
        RegExp('<key>$k</key>\\s*<string>([^<]*)</string>').firstMatch(t)?.group(1);
    final values = {
      'apiKey': ?key('API_KEY'),
      'appId': ?key('GOOGLE_APP_ID'),
      'messagingSenderId': ?key('GCM_SENDER_ID'),
      'projectId': ?key('PROJECT_ID'),
      'storageBucket': ?key('STORAGE_BUCKET'),
      'iosBundleId': ?key('BUNDLE_ID'),
    };
    return ('ios', FirebaseAppOptions(values));
  }
  if (t.startsWith('{') && t.contains('project_info')) {
    final Object? doc;
    try {
      doc = jsonDecode(t);
    } on FormatException {
      return null;
    }
    if (doc is! Map) return null;
    final info = doc['project_info'];
    final clients = (doc['client'] as List?)?.whereType<Map>().toList() ?? const [];
    Map? client = clients.firstOrNull;
    if (androidPackage != null) {
      client =
          clients
              .where(
                (c) => c['client_info']?['android_client_info']?['package_name'] == androidPackage,
              )
              .firstOrNull ??
          client;
    }
    if (info is! Map || client == null) return null;
    final values = {
      'apiKey': ?((client['api_key'] as List?)?.firstOrNull as Map?)?['current_key'] as String?,
      'appId': ?client['client_info']?['mobilesdk_app_id'] as String?,
      'messagingSenderId': ?info['project_number'] as String?,
      'projectId': ?info['project_id'] as String?,
      'storageBucket': ?info['storage_bucket'] as String?,
    };
    return ('android', FirebaseAppOptions(values));
  }
  // Web: const firebaseConfig = { apiKey: "…", authDomain: "…", … };
  final values = <String, String>{};
  for (final k in [
    'apiKey',
    'authDomain',
    'projectId',
    'storageBucket',
    'messagingSenderId',
    'appId',
    'measurementId',
  ]) {
    final m = RegExp('["\']?$k["\']?\\s*:\\s*["\']([^"\']+)["\']').firstMatch(t);
    if (m != null) values[k] = m.group(1)!;
  }
  if (values.isEmpty) return null;
  return ('web', FirebaseAppOptions(values));
}

/// Options per platform already in `lib/firebase_options.dart`.
Map<String, FirebaseAppOptions> readFirebaseOptions(String source) {
  final out = <String, FirebaseAppOptions>{};
  final re = RegExp(r'static const FirebaseOptions (\w+) = FirebaseOptions\(([^;]*)\);');
  for (final m in re.allMatches(source)) {
    final values = <String, String>{
      for (final v in RegExp(r"(\w+):\s*'([^']*)'").allMatches(m.group(2)!))
        v.group(1)!: v.group(2)!,
    };
    out[m.group(1)!] = FirebaseAppOptions(values);
  }
  return out;
}

/// `lib/firebase_options.dart` (same layout as `flutterfire configure`).
/// Platforms without their own app use the web app's values.
String firebaseOptionsSource(Map<String, FirebaseAppOptions> byPlatform) {
  final fallback =
      byPlatform['web'] ?? byPlatform['android'] ?? byPlatform['ios'] ?? byPlatform.values.first;
  String options(String platform) {
    final o = byPlatform[platform] ?? (platform == 'macos' ? byPlatform['ios'] : null) ?? fallback;
    const order = [
      'apiKey',
      'appId',
      'messagingSenderId',
      'projectId',
      'authDomain',
      'storageBucket',
      'measurementId',
      'iosBundleId',
    ];
    final allowed = {
      ...order.take(6),
      if (platform == 'web' || platform == 'windows') 'measurementId',
      if (platform == 'ios' || platform == 'macos') 'iosBundleId',
    };
    final args = [
      for (final k in order)
        if (allowed.contains(k) && o.values[k] != null)
          "    $k: '${o.values[k]!.replaceAll("'", '')}',",
    ];
    final own = byPlatform.containsKey(platform) ? '' : '  // Same values as the web app.\n';
    return '$own  static const FirebaseOptions $platform = FirebaseOptions(\n${args.join('\n')}\n  );';
  }

  return '''// Firebase settings (Flutteryx › Banco de dados › Firebase).
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      default:
        return web;
    }
  }

${[for (final pl in firebasePlatforms) options(pl)].join('\n\n')}
}
''';
}

/// Makes `main()` run [statement] (awaited) before `runApp`, adding
/// [imports]. Unchanged when [marker] is already in main. Null when there
/// is no `main()` to change.
String? addMainInit(String main, String statement, List<String> imports, {required String marker}) {
  if (main.contains(marker)) return main;
  final unit = parseString(content: main, throwIfDiagnostics: false).unit;
  FunctionDeclaration? fn;
  for (final d in unit.declarations) {
    if (d is FunctionDeclaration && d.name.lexeme == 'main') fn = d;
  }
  final body = fn?.functionExpression.body;
  if (fn == null || body is! BlockFunctionBody) return null;
  final eol = main.contains('\r\n') ? '\r\n' : '\n';
  final block = main.substring(body.offset, body.end);
  final ensure = RegExp(r'WidgetsFlutterBinding\.ensureInitialized\(\);').firstMatch(block);
  // After ensureInitialized() when present, else first in main.
  final at = ensure != null ? body.offset + ensure.end : body.block.leftBracket.end;
  final code = ensure != null
      ? '$eol  $statement'
      : '$eol  WidgetsFlutterBinding.ensureInitialized();$eol  $statement';
  var out = main.replaceRange(at, at, code);
  if (!body.isAsynchronous) {
    out = out.replaceRange(body.block.offset, body.block.offset, 'async ');
  }
  final ret = fn.returnType;
  if (ret != null && ret.toSource() == 'void') {
    out = out.replaceRange(ret.offset, ret.end, 'Future<void>');
  } else if (ret == null) {
    out = out.replaceRange(fn.name.offset, fn.name.offset, 'Future<void> ');
  }
  for (final imp in imports) {
    if (out.contains("'$imp'")) continue;
    final last = RegExp(r'^import [^\n]*;\r?\n', multiLine: true).allMatches(out).lastOrNull;
    final pos = last?.end ?? 0;
    out = "${out.substring(0, pos)}import '$imp';$eol${out.substring(pos)}";
  }
  return out;
}

/// `main()` initializing Firebase with `lib/firebase_options.dart`.
String? wireFirebaseInMain(String main) => addMainInit(
  main,
  'await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);',
  ['package:firebase_core/firebase_core.dart', 'firebase_options.dart'],
  marker: 'Firebase.initializeApp(',
);

// --------------------------------------------------------------- Firestore

/// Where Flutteryx writes one file per Firestore collection.
const firestoreDir = 'lib/database/firestore';

/// Field types offered for Firestore documents.
const firestoreTypes = ['String', 'int', 'double', 'bool', 'DateTime', 'List<String>', 'List<int>'];

class FirestoreField {
  const FirestoreField(this.name, this.type);
  final String name;
  final String type;
}

class FirestoreCollection {
  const FirestoreCollection(this.name, this.fields, {this.file});

  /// Collection path in Firestore (`produtos`).
  final String name;
  final List<FirestoreField> fields;

  /// File it was read from.
  final String? file;

  /// `produtos` → `ProdutosRecord`.
  String get recordClass {
    final parts = asciiFold(name)
        .split(RegExp('[^A-Za-z0-9]+'))
        .where((p) => p.isNotEmpty)
        .map((p) => p[0].toUpperCase() + p.substring(1));
    return '${safeIdentifier(parts.join(), type: true)}Record';
  }

  String get fileRel =>
      '$firestoreDir/${snakeCase(recordClass.substring(0, recordClass.length - 6))}.dart';
}

/// A valid field name (`Preço unitário` → `precoUnitario`).
String firestoreFieldName(String raw) {
  final parts = asciiFold(raw).split(RegExp('[^A-Za-z0-9]+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '';
  final camel =
      parts.first[0].toLowerCase() +
      parts.first.substring(1) +
      parts.skip(1).map((p) => p[0].toUpperCase() + p.substring(1)).join();
  final id = safeIdentifier(camel);
  return const {'id', 'collection', 'reference'}.contains(id) ? '${id}Value' : id;
}

String _fromMap(FirestoreField f) {
  final k = "d['${f.name}']";
  return switch (f.type) {
    'int' => '($k as num?)?.toInt()',
    'double' => '($k as num?)?.toDouble()',
    'bool' => '$k as bool?',
    'DateTime' => '$k is Timestamp ? ($k as Timestamp).toDate() : null',
    'List<String>' => '($k as List?)?.cast<String>()',
    'List<int>' => '($k as List?)?.cast<int>()',
    _ => '$k as String?',
  };
}

/// Dart code of a collection: the `<Name>Record` document class with
/// reads (stream, list, by id) and writes (add, save, delete).
String firestoreCollectionSource(FirestoreCollection c) {
  final r = c.recordClass;
  final b = StringBuffer()
    ..writeln("import 'package:cloud_firestore/cloud_firestore.dart';")
    ..writeln()
    ..writeln('/// A document of the `${c.name}` collection (Flutteryx › Banco de dados ›')
    ..writeln('/// Firebase; editing the collection there rewrites this file).')
    ..writeln('class $r {')
    ..writeln('  $r({this.id${[for (final f in c.fields) ', this.${f.name}'].join()}});')
    ..writeln()
    ..writeln("  static const collectionName = '${c.name}';")
    ..writeln()
    ..writeln('  static CollectionReference<Map<String, dynamic>> get collection =>')
    ..writeln('      FirebaseFirestore.instance.collection(collectionName);')
    ..writeln()
    ..writeln('  /// Document id (null before the first save).')
    ..writeln('  final String? id;');
  for (final f in c.fields) {
    b.writeln('  final ${f.type}? ${f.name};');
  }
  b
    ..writeln()
    ..writeln('  factory $r.fromSnapshot(DocumentSnapshot<Map<String, dynamic>> doc) {')
    ..writeln('    final d = doc.data() ?? const <String, dynamic>{};')
    ..writeln('    return $r(')
    ..writeln('      id: doc.id,');
  for (final f in c.fields) {
    b.writeln('      ${f.name}: ${_fromMap(f)},');
  }
  b
    ..writeln('    );')
    ..writeln('  }')
    ..writeln()
    ..writeln('  Map<String, dynamic> toMap() => {');
  for (final f in c.fields) {
    b.writeln("    if (${f.name} != null) '${f.name}': ${f.name},");
  }
  b
    ..writeln('  };')
    ..writeln()
    ..writeln('  /// Every document, updated in real time.')
    ..writeln('  static Stream<List<$r>> watchAll() =>')
    ..writeln(
      '      collection.snapshots().map((s) => [for (final d in s.docs) $r.fromSnapshot(d)]);',
    )
    ..writeln()
    ..writeln('  static Future<List<$r>> getAll() async => [')
    ..writeln('    for (final d in (await collection.get()).docs) $r.fromSnapshot(d),')
    ..writeln('  ];')
    ..writeln()
    ..writeln('  static Future<$r?> get(String id) async {')
    ..writeln('    final d = await collection.doc(id).get();')
    ..writeln('    return d.exists ? $r.fromSnapshot(d) : null;')
    ..writeln('  }')
    ..writeln()
    ..writeln('  /// Creates a document and returns its id.')
    ..writeln('  static Future<String> add($r record) async =>')
    ..writeln('      (await collection.add(record.toMap())).id;')
    ..writeln()
    ..writeln('  /// Creates or updates this document (fields left null are kept).')
    ..writeln('  Future<void> save() => collection.doc(id).set(toMap(), SetOptions(merge: true));')
    ..writeln()
    ..writeln('  Future<void> delete() => collection.doc(id).delete();')
    ..writeln('}');
  return b.toString();
}

/// Collections declared by the files of [buffers] (path → source).
List<FirestoreCollection> readFirestoreCollections(Map<String, String> buffers) {
  final out = <FirestoreCollection>[];
  for (final e in buffers.entries) {
    if (!e.key.replaceAll('\\', '/').contains('/$firestoreDir/')) continue;
    final unit = parseString(content: e.value, throwIfDiagnostics: false).unit;
    for (final d in unit.declarations) {
      if (d is! ClassDeclaration) continue;
      String? name;
      final fields = <FirestoreField>[];
      for (final m in d.body.members) {
        if (m is! FieldDeclaration) continue;
        for (final v in m.fields.variables) {
          final init = v.initializer;
          if (m.isStatic && v.name.lexeme == 'collectionName' && init is SimpleStringLiteral) {
            name = init.value;
          } else if (!m.isStatic && v.name.lexeme != 'id') {
            final t = m.fields.type?.toSource().replaceAll('?', '');
            if (t != null) fields.add(FirestoreField(v.name.lexeme, t));
          }
        }
      }
      if (name != null) out.add(FirestoreCollection(name, fields, file: e.key));
    }
  }
  out.sort((a, b) => a.name.compareTo(b.name));
  return out;
}

/// Example shown in the tab for [c].
String firestoreUsageExample(FirestoreCollection c) {
  final r = c.recordClass;
  final f = c.fields.where((x) => x.type == 'String').firstOrNull;
  return '''
// $firestoreDir/${c.fileRel.split('/').last}
final docs = await $r.getAll();
for (final d in docs) {
  print(d.${f?.name ?? 'id'});
}
await $r.add($r(${f == null ? '' : "${f.name}: 'Novo'"}));''';
}
