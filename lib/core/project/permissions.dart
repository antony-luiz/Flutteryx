/// App permissions, as FlutterFlow's App Settings › Permissions: each one
/// on or off (its `final cameraPermission = Permission.camera;` in the
/// permissions file, the Android `<uses-permission>` lines and the iOS
/// usage message in Info.plist), requested by the action
/// `await requestPermission(cameraPermission);`. Pure Dart.
library;

import '../../app/i18n.dart';

const ffPermissionsFile = 'lib/flutter_flow/permissions_util.dart';
const appPermissionsFile = 'lib/widgets/app_permissions.dart';

enum AppPermission {
  bluetooth(
    'Bluetooth',
    'bluetoothPermission',
    'Permission.bluetooth',
    ['BLUETOOTH', 'BLUETOOTH_SCAN', 'BLUETOOTH_CONNECT'],
    ['NSBluetoothAlwaysUsageDescription'],
  ),
  biometrics('Biometria', null, null, ['USE_BIOMETRIC'], ['NSFaceIDUsageDescription']),
  calendar(
    'Calendário',
    'calendarPermission',
    'Permission.calendarFullAccess',
    ['READ_CALENDAR', 'WRITE_CALENDAR'],
    ['NSCalendarsUsageDescription', 'NSCalendarsFullAccessUsageDescription'],
  ),
  camera(
    'Câmera',
    'cameraPermission',
    'Permission.camera',
    ['CAMERA'],
    ['NSCameraUsageDescription'],
  ),
  contacts(
    'Contatos',
    'contactsPermission',
    'Permission.contacts',
    ['READ_CONTACTS', 'WRITE_CONTACTS'],
    ['NSContactsUsageDescription'],
  ),
  location(
    'Localização',
    'locationPermission',
    'Permission.location',
    ['ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION'],
    ['NSLocationWhenInUseUsageDescription'],
  ),
  microphone(
    'Microfone',
    'microphonePermission',
    'Permission.microphone',
    ['RECORD_AUDIO'],
    ['NSMicrophoneUsageDescription'],
  ),
  notifications('Notificações', 'notificationsPermission', 'Permission.notification', [
    'POST_NOTIFICATIONS',
  ], []),
  photoLibrary(
    'Galeria de fotos',
    'photoLibraryPermission',
    'Permission.photos',
    ['READ_EXTERNAL_STORAGE', 'READ_MEDIA_IMAGES'],
    ['NSPhotoLibraryUsageDescription'],
  );

  const AppPermission(this.label, this.variable, this.expr, this.android, this.ios);

  /// Name in pt (the key of its translation).
  final String label;

  /// `cameraPermission` (null: not requested in code, as biometrics).
  final String? variable;
  final String? expr;

  /// `android.permission.X` names.
  final List<String> android;

  /// Info.plist keys holding the message shown to the user.
  final List<String> ios;

  static AppPermission? byVariable(String v) => values.where((p) => p.variable == v).firstOrNull;
}

/// Permissions turned on in the permissions file / manifest.
Set<AppPermission> enabledPermissions(String util, String manifest) => {
  for (final p in AppPermission.values)
    if (p.variable != null
        ? RegExp('final\\s+${p.variable}\\s*=').hasMatch(util)
        : p.android.any((a) => manifest.contains('android.permission.$a"')))
      p,
};

/// The permissions file with [p]'s variable added or removed.
String setPermissionInUtil(String util, AppPermission p, bool on) {
  final v = p.variable;
  return v == null ? util : setPermissionVariable(util, v, p.expr!, on);
}

/// The permissions file with `final [v] = [expr];` added or removed.
String setPermissionVariable(String util, String v, String expr, bool on) {
  final line = RegExp('^final\\s+$v\\s*=[^;]*;[ \\t]*\\r?\\n', multiLine: true);
  if (!on) return util.replaceAll(line, '');
  if (line.hasMatch(util)) return util;
  final decl = 'final $v = $expr;\n';
  // After the other permission variables, else before getPermissionStatus.
  final last = RegExp(
    r'^final\s+\w+Permission\s*=[^;]*;[ \t]*\r?\n',
    multiLine: true,
  ).allMatches(util).lastOrNull;
  if (last != null) return util.replaceRange(last.end, last.end, decl);
  final at = util.indexOf('Future<bool> getPermissionStatus');
  if (at >= 0) return util.replaceRange(at, at, '$decl\n');
  return '$util\n$decl';
}

/// AndroidManifest.xml with [p]'s `<uses-permission>` lines added/removed.
String setAndroidPermission(String manifest, AppPermission p, bool on) =>
    setAndroidPermissionNames(manifest, p.android, on);

/// AndroidManifest.xml with the `<uses-permission>` lines of [names]
/// (`CAMERA`, `com.android.vending.BILLING`) added/removed.
String setAndroidPermissionNames(String manifest, List<String> names, bool on) {
  var out = manifest;
  for (final a in names) {
    final name = androidPermissionName(a);
    final tag = RegExp(
      '[ \\t]*<uses-permission[^>]*android:name="${RegExp.escape(name)}"[^>]*/>[ \\t]*\\r?\\n?',
    );
    if (!on) {
      out = out.replaceAll(tag, '');
      continue;
    }
    if (tag.hasMatch(out)) continue;
    final line = '    <uses-permission android:name="$name"/>\n';
    final internet = RegExp(r'[ \t]*<uses-permission[^>]*/>[ \t]*\r?\n').allMatches(out).lastOrNull;
    if (internet != null) {
      out = out.replaceRange(internet.end, internet.end, line);
    } else {
      final app = out.indexOf('<application');
      if (app < 0) continue;
      final lineStart = out.lastIndexOf('\n', app) + 1;
      out = out.replaceRange(lineStart, lineStart, line);
    }
  }
  return out;
}

/// The iOS message of [p] in Info.plist ('' when none).
String iosPermissionMessage(String plist, AppPermission p) => iosMessageOf(plist, p.ios);

/// The message of the first of [keys] in Info.plist ('' when none).
String iosMessageOf(String plist, List<String> keys) {
  if (keys.isEmpty) return '';
  final m = RegExp('<key>${keys.first}</key>\\s*<string>([\\s\\S]*?)</string>').firstMatch(plist);
  return m == null ? '' : _xmlDecode(m[1]!);
}

/// Info.plist with [p]'s usage message set ([message] null removes it).
String setIosPermission(String plist, AppPermission p, String? message) =>
    setIosMessage(plist, p.ios, message);

/// Info.plist with the message of each of [keys] set ([message] null removes them).
String setIosMessage(String plist, List<String> keys, String? message) {
  var out = plist;
  for (final key in keys) {
    final entry = RegExp('[ \\t]*<key>$key</key>\\s*<string>[\\s\\S]*?</string>[ \\t]*\\r?\\n?');
    if (message == null) {
      out = out.replaceAll(entry, '');
      continue;
    }
    final text = '\t<key>$key</key>\n\t<string>${_xmlEncode(message)}</string>\n';
    if (entry.hasMatch(out)) {
      out = out.replaceFirst(entry, text);
    } else {
      // At the end of the top dictionary.
      final end = out.lastIndexOf('</dict>');
      if (end < 0) continue;
      out = out.replaceRange(end, end, text);
    }
  }
  return out;
}

String _xmlEncode(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

String _xmlDecode(String s) =>
    s.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&');

/// The permissions file of a Flutteryx app (same functions as FlutterFlow's,
/// with the permission_handler package).
const appPermissionsSource = '''
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

// Permissions of the app (written by Flutteryx; turn them on in
// Configurações do app › Permissões). The action "Pedir permissão" calls
// requestPermission(cameraPermission).

const kPermissionStateToBool = {
  PermissionStatus.granted: true,
  PermissionStatus.limited: true,
  PermissionStatus.denied: false,
  PermissionStatus.restricted: false,
  PermissionStatus.permanentlyDenied: false,
};

Future<bool> getPermissionStatus(Permission setting) async {
  final status = await setting.status;
  return kPermissionStateToBool[status] ?? false;
}

Future<void> requestPermission(Permission setting) async {
  // Old Android versions ask for the storage instead of the photos.
  if (setting == Permission.photos && !kIsWeb && Platform.isAndroid) {
    await Permission.storage.request();
  }
  await setting.request();
}
''';

/// FlutterFlow's permissions file, for a FlutterFlow project that has none yet.
const ffPermissionsSource = '''
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '/flutter_flow/flutter_flow_util.dart';

const kPermissionStateToBool = {
  PermissionStatus.granted: true,
  PermissionStatus.limited: true,
  PermissionStatus.denied: false,
  PermissionStatus.restricted: false,
  PermissionStatus.permanentlyDenied: false,
};

Future<bool> getPermissionStatus(Permission setting) async {
  final status = await setting.status;
  return kPermissionStateToBool[status]!;
}

Future<void> requestPermission(Permission setting) async {
  await setting.request();
}
''';

/// The name of the permission held in [variable] (`cameraPermission` → "Câmera").
String permissionLabel(String variable) {
  final x = AppPermission.byVariable(variable);
  if (x != null) return tr(x.label);
  final t = permissionTypes.where((t) => t.variable == variable).firstOrNull;
  return t == null ? variable : tr(t.label);
}

// Custom permissions ---------------------------------------------------------

/// A `Permission.x` of permission_handler that is not in [AppPermission]:
/// what the app can ask for, with the usual Android names and iOS keys.
class PermissionType {
  const PermissionType(this.type, this.label, this.android, this.ios);

  /// `scheduleExactAlarm`, of `Permission.scheduleExactAlarm`.
  final String type;

  /// Name in pt (the key of its translation).
  final String label;
  final List<String> android;
  final List<String> ios;

  String get variable => '${type}Permission';

  static PermissionType? of(String? type) =>
      permissionTypes.where((t) => t.type == type).firstOrNull;
}

const permissionTypes = [
  PermissionType('scheduleExactAlarm', 'Alarme exato', ['SCHEDULE_EXACT_ALARM'], []),
  PermissionType('accessMediaLocation', 'Local das fotos', ['ACCESS_MEDIA_LOCATION'], []),
  PermissionType('activityRecognition', 'Atividade física', ['ACTIVITY_RECOGNITION'], []),
  PermissionType('manageExternalStorage', 'Acesso a todos os arquivos', [
    'MANAGE_EXTERNAL_STORAGE',
  ], []),
  PermissionType('storage', 'Armazenamento', ['WRITE_EXTERNAL_STORAGE'], []),
  PermissionType('audio', 'Arquivos de áudio', ['READ_MEDIA_AUDIO'], []),
  PermissionType('videos', 'Arquivos de vídeo', ['READ_MEDIA_VIDEO'], []),
  PermissionType('bluetoothAdvertise', 'Bluetooth visível para outros', [
    'BLUETOOTH_ADVERTISE',
  ], []),
  PermissionType('ignoreBatteryOptimizations', 'Ignorar economia de bateria', [
    'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
  ], []),
  PermissionType('requestInstallPackages', 'Instalar aplicativos', [
    'REQUEST_INSTALL_PACKAGES',
  ], []),
  PermissionType('reminders', 'Lembretes (iOS)', [], [
    'NSRemindersUsageDescription',
    'NSRemindersFullAccessUsageDescription',
  ]),
  PermissionType(
    'locationAlways',
    'Localização o tempo todo',
    ['ACCESS_BACKGROUND_LOCATION'],
    ['NSLocationAlwaysAndWhenInUseUsageDescription'],
  ),
  PermissionType('mediaLibrary', 'Biblioteca de música (iOS)', [], [
    'NSAppleMusicUsageDescription',
  ]),
  PermissionType('accessNotificationPolicy', 'Não perturbe', ['ACCESS_NOTIFICATION_POLICY'], []),
  PermissionType('appTrackingTransparency', 'Rastreamento (iOS)', [], [
    'NSUserTrackingUsageDescription',
  ]),
  PermissionType('speech', 'Reconhecimento de fala', [], ['NSSpeechRecognitionUsageDescription']),
  PermissionType('photosAddOnly', 'Salvar na galeria (iOS)', [], [
    'NSPhotoLibraryAddUsageDescription',
  ]),
  PermissionType(
    'sensors',
    'Sensores do corpo e movimento',
    ['BODY_SENSORS'],
    ['NSMotionUsageDescription'],
  ),
  PermissionType('systemAlertWindow', 'Aparecer sobre outros apps', ['SYSTEM_ALERT_WINDOW'], []),
  PermissionType('sms', 'SMS', ['SEND_SMS'], []),
  PermissionType('phone', 'Telefone', ['READ_PHONE_STATE'], []),
  PermissionType('nearbyWifiDevices', 'Wi-Fi por perto', ['NEARBY_WIFI_DEVICES'], []),
];

/// A permission the project has besides the [AppPermission] ones: added in
/// the Permissões tab or written by hand in the manifest / Info.plist.
class CustomPermission {
  const CustomPermission({
    required this.name,
    this.type,
    this.variable,
    this.android = const [],
    this.ios = const [],
    this.enabled = true,
  });

  final String name;

  /// `scheduleExactAlarm`; null: only declared, the app can't ask for it.
  final String? type;

  /// The variable in the permissions file, for the action "Pedir permissão".
  final String? variable;

  /// `SCHEDULE_EXACT_ALARM`, or the full name when it is not Android's own.
  final List<String> android;
  final List<String> ios;

  /// Some part of it is in the project.
  final bool enabled;

  Map<String, dynamic> toJson() => {
    'name': name,
    if (type != null) 'type': type,
    if (android.isNotEmpty) 'android': android,
    if (ios.isNotEmpty) 'ios': ios,
  };

  static CustomPermission? fromJson(Object? j) {
    if (j is! Map || j['name'] is! String) return null;
    List<String> list(Object? v) => [
      if (v is List)
        for (final x in v)
          if (x is String) x,
    ];
    final type = j['type'];
    return CustomPermission(
      name: j['name'] as String,
      type: type is String ? type : null,
      android: list(j['android']),
      ios: list(j['ios']),
    );
  }

  /// The same permission: shares what it declares or asks for.
  bool overlaps(CustomPermission o) =>
      (type != null && type == o.type) ||
      android.any(o.android.contains) ||
      ios.any(o.ios.contains);
}

/// `CAMERA` → `android.permission.CAMERA`; a full name stays.
String androidPermissionName(String name) => name.contains('.') ? name : 'android.permission.$name';

/// `android.permission.CAMERA` → `CAMERA`; other full names stay.
String shortAndroidPermission(String name) {
  const prefix = 'android.permission.';
  final s = name.startsWith(prefix) ? name.substring(prefix.length) : name;
  return s.contains('.') ? name : s;
}

/// What the user typed, split at commas, spaces or lines, without repeats.
List<String> permissionNames(String text) => {
  for (final x in text.split(RegExp(r'[\s,;]+')))
    if (x.isNotEmpty) shortAndroidPermission(x),
}.toList();

/// The custom permissions of the project. The files say what is there;
/// [saved] (`.flutteryx/permissions.json`) gives names, groups and the ones
/// turned off.
List<CustomPermission> customPermissions(
  String util,
  String manifest,
  String plist,
  List<CustomPermission> saved,
) {
  final comments = RegExp(r'<!--[\s\S]*?-->');
  final builtInAndroid = {'INTERNET', for (final p in AppPermission.values) ...p.android};
  final builtInIos = {for (final p in AppPermission.values) ...p.ios};
  final android = <String>{
    for (final m in RegExp(
      r'<uses-permission\s[^>]*android:name="([^"]+)"[^>]*>',
    ).allMatches(manifest.replaceAll(comments, '')))
      if (!m[0]!.contains('tools:node="remove"')) shortAndroidPermission(m[1]!),
  }..removeAll(builtInAndroid);
  final ios = <String>{
    for (final m in RegExp(
      r'<key>(\w+UsageDescription)</key>\s*<string',
    ).allMatches(plist.replaceAll(comments, '')))
      m[1]!,
  }..removeAll(builtInIos);
  // Type → variable.
  final vars = <String, String>{
    for (final m in RegExp(
      r'^final\s+(\w+)\s*=\s*Permission\.(\w+)\s*;',
      multiLine: true,
    ).allMatches(util))
      if (AppPermission.byVariable(m[1]!) == null) m[2]!: m[1]!,
  };
  final out = <CustomPermission>[];
  for (final s in saved) {
    final on =
        vars.containsKey(s.type) || s.android.any(android.contains) || s.ios.any(ios.contains);
    out.add(
      CustomPermission(
        name: s.name,
        type: s.type,
        variable: s.type == null ? null : vars[s.type] ?? '${s.type}Permission',
        android: s.android,
        ios: s.ios,
        enabled: on,
      ),
    );
    vars.remove(s.type);
    android.removeAll(s.android);
    ios.removeAll(s.ios);
  }
  for (final e in vars.entries) {
    final t = PermissionType.of(e.key);
    final a = (t?.android ?? const <String>[]).where(android.contains).toList();
    final i = (t?.ios ?? const <String>[]).where(ios.contains).toList();
    out.add(
      CustomPermission(
        name: t == null ? e.key : tr(t.label),
        type: e.key,
        variable: e.value,
        android: a,
        ios: i,
      ),
    );
    android.removeAll(a);
    ios.removeAll(i);
  }
  for (final a in android) {
    out.add(CustomPermission(name: a, android: [a]));
  }
  for (final i in ios) {
    out.add(CustomPermission(name: i, ios: [i]));
  }
  return out;
}

/// What is wrong with [x] before saving it ([others]: the custom ones
/// already there); null when it is fine.
String? customPermissionError(CustomPermission x, Iterable<CustomPermission> others) {
  if (x.type == null && x.android.isEmpty && x.ios.isEmpty) {
    return tr('Escolha um tipo ou escreva a permissão do Android ou a chave do iOS.');
  }
  for (final a in x.android) {
    if (!RegExp(r'^[A-Za-z]\w*(\.\w+)*$').hasMatch(a)) {
      return trf('"{0}" não é uma permissão do Android. Ex.: VIBRATE', [a]);
    }
  }
  for (final i in x.ios) {
    if (!RegExp(r'^\w+UsageDescription$').hasMatch(i)) {
      return trf('"{0}" não é uma chave do iOS. Ex.: NSMotionUsageDescription', [i]);
    }
  }
  if (x.android.contains('INTERNET')) {
    return tr('A permissão INTERNET o Flutteryx já coloca quando o app precisa.');
  }
  for (final p in AppPermission.values) {
    if (p.android.any(x.android.contains) || p.ios.any(x.ios.contains)) {
      return trf('Essa permissão já está na lista: {0}. Ative por lá.', [tr(p.label)]);
    }
  }
  final same = others.where(x.overlaps).firstOrNull;
  return same == null ? null : trf('Essa permissão já está na lista: {0}.', [same.name]);
}
