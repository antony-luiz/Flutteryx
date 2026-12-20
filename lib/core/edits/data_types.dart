// Data types of the app (FlutterFlow's "Data Types" and "Enums"): a struct is
// a class with named fields, an enum a list of names. FlutterFlow projects
// keep them as FlutterFlow writes them (`lib/backend/schema/structs/
// x_struct.dart`, `XStruct extends BaseStruct`, `enums/enums.dart`); other
// projects get plain Dart classes in `lib/models/`.

import 'rename.dart' show snakeCase;

const scalarTypes = ['String', 'int', 'double', 'bool', 'DateTime'];

class DataField {
  const DataField(this.name, this.type, {this.isList = false});
  final String name;

  /// A scalar ([scalarTypes]), another data type or an enum (plain projects).
  final String type;
  final bool isList;

  String get dartType => isList ? 'List<$type>' : type;

  @override
  bool operator ==(Object other) =>
      other is DataField && other.name == name && other.type == type && other.isList == isList;

  @override
  int get hashCode => Object.hash(name, type, isList);

  @override
  String toString() => '$name: $dartType';
}

class DataStruct {
  const DataStruct(this.name, this.fields);

  /// Name without FlutterFlow's `Struct` suffix (`Cliente`).
  final String name;
  final List<DataField> fields;
}

class DataEnum {
  const DataEnum(this.name, this.values);
  final String name;
  final List<String> values;
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// A valid class name from what the user typed (`cliente resumo` → `ClienteResumo`).
String typeNameOf(String raw) {
  final parts = raw.trim().split(RegExp(r'[^A-Za-z0-9]+')).where((x) => x.isNotEmpty);
  final name = parts.map(_cap).join();
  return name.replaceFirst(RegExp(r'^\d+'), '');
}

/// A valid field / enum value name (`Nome do cliente` → `nomeDoCliente`).
String fieldNameOf(String raw) {
  final t = typeNameOf(raw);
  return t.isEmpty ? t : t[0].toLowerCase() + t.substring(1);
}

// ------------------------------------------------------------------ paths

const plainModelsDir = 'lib/models';
const plainEnumsFile = 'lib/models/enums.dart';
const ffStructsDir = 'lib/backend/schema/structs';
const ffStructsIndex = 'lib/backend/schema/structs/index.dart';
const ffEnumsFile = 'lib/backend/schema/enums/enums.dart';

/// Class name in code (`ClienteStruct` in FlutterFlow projects).
String structClass(String name, {required bool flutterFlow}) =>
    flutterFlow ? '${name}Struct' : name;

/// File of the struct [name], relative to the project.
String structFile(String name, {required bool flutterFlow}) => flutterFlow
    ? '$ffStructsDir/${snakeCase(name)}_struct.dart'
    : '$plainModelsDir/${snakeCase(name)}.dart';

String enumsFile({required bool flutterFlow}) => flutterFlow ? ffEnumsFile : plainEnumsFile;

// ------------------------------------------------------------------ plain

const plainMarker = '// Data type of the app (written by Flutteryx; edit it in Tipos de dados).';

String _fromMap(DataField f, Set<String> structs, Set<String> enums) {
  final v = "map['${f.name}']";
  String one(String x) {
    if (structs.contains(f.type)) {
      return '$x is Map ? ${f.type}.fromMap($x.cast<String, dynamic>()) : null';
    }
    if (enums.contains(f.type)) {
      return '${f.type}.values.where((e) => e.name == $x).firstOrNull';
    }
    return switch (f.type) {
      'double' => '($x as num?)?.toDouble()',
      'int' => '($x as num?)?.toInt()',
      'DateTime' => "$x is DateTime ? $x : DateTime.tryParse('\${$x ?? ''}')",
      'bool' => '$x as bool?',
      'String' => '$x?.toString()',
      _ => '$x as ${f.type}?',
    };
  }

  if (!f.isList) return one(v);
  return '[for (final x in ($v as List?) ?? const []) ${one('x')}].whereType<${f.type}>().toList()';
}

String _toMap(DataField f, Set<String> structs, Set<String> enums) {
  String one(String x, {required bool nullable}) {
    final q = nullable ? '?' : '';
    if (structs.contains(f.type)) return '$x$q.toMap()';
    if (enums.contains(f.type)) return '$x$q.name';
    if (f.type == 'DateTime') return '$x$q.toIso8601String()';
    return x;
  }

  if (!f.isList) return one(f.name, nullable: true);
  final item = one('x', nullable: false);
  return item == 'x' ? f.name : '[for (final x in ${f.name}) $item]';
}

/// A plain Dart class for [s]. [structs] / [enums]: the other types of the
/// project, by name. Imports of the ones it uses come first.
String plainStructSource(
  DataStruct s, {
  Set<String> structs = const {},
  Set<String> enums = const {},
}) {
  final b = StringBuffer();
  final usedStructs = {
    for (final f in s.fields)
      if (structs.contains(f.type) && f.type != s.name) f.type,
  };
  final usesEnum = s.fields.any((f) => enums.contains(f.type));
  for (final t in usedStructs.toList()..sort()) {
    b.writeln("import '${snakeCase(t)}.dart';");
  }
  if (usesEnum) b.writeln("import 'enums.dart';");
  if (usedStructs.isNotEmpty || usesEnum) b.writeln();
  b
    ..writeln(plainMarker)
    ..writeln('class ${s.name} {');
  if (s.fields.isEmpty) {
    b.writeln('  ${s.name}();');
  } else {
    b.writeln('  ${s.name}({');
    for (final f in s.fields) {
      b.writeln(f.isList ? '    List<${f.type}>? ${f.name},' : '    this.${f.name},');
    }
    final lists = [
      for (final f in s.fields)
        if (f.isList) '${f.name} = ${f.name} ?? []',
    ];
    b.writeln(lists.isEmpty ? '  });' : '  }) : ${lists.join(',\n       ')};');
  }
  b.writeln();
  for (final f in s.fields) {
    b.writeln(f.isList ? '  List<${f.type}> ${f.name};' : '  ${f.type}? ${f.name};');
  }
  b
    ..writeln()
    ..writeln('  factory ${s.name}.fromMap(Map<String, dynamic> map) => ${s.name}(');
  for (final f in s.fields) {
    b.writeln('    ${f.name}: ${_fromMap(f, structs, enums)},');
  }
  b
    ..writeln('  );')
    ..writeln()
    ..writeln('  Map<String, dynamic> toMap() => {');
  for (final f in s.fields) {
    b.writeln("    '${f.name}': ${_toMap(f, structs, enums)},");
  }
  b
    ..writeln('  };')
    ..writeln()
    ..writeln('  @override')
    ..writeln("  String toString() => '${s.name}(\${toMap()})';")
    ..writeln('}');
  return b.toString();
}

/// `lib/models/enums.dart` with every enum.
String plainEnumsSource(List<DataEnum> enums) {
  final b = StringBuffer(
    '// Enums of the app (written by Flutteryx; edit them in Tipos de dados).\n',
  );
  for (final e in enums) {
    b
      ..writeln()
      ..writeln('enum ${e.name} { ${e.values.join(', ')} }');
  }
  return b.toString();
}

// ------------------------------------------------------------- FlutterFlow

String _ffDefault(DataField f) {
  if (f.isList) return ' ?? const []';
  return switch (f.type) {
    'String' => " ?? ''",
    'int' => ' ?? 0',
    'double' => ' ?? 0.0',
    'bool' => ' ?? false',
    _ => '',
  };
}

String _ffParam(String type) => 'ParamType.$type';

/// The struct as FlutterFlow writes it (scalar fields and lists of them).
String ffStructSource(DataStruct s) {
  final cls = '${s.name}Struct';
  final b = StringBuffer()
    ..writeln('// ignore_for_file: unnecessary_getters_setters')
    ..writeln()
    ..writeln("import '/backend/schema/util/schema_util.dart';")
    ..writeln()
    ..writeln("import 'index.dart';")
    ..writeln("import '/flutter_flow/flutter_flow_util.dart';")
    ..writeln()
    ..writeln('class $cls extends BaseStruct {');
  if (s.fields.isEmpty) {
    b.writeln('  $cls();');
  } else {
    b.writeln('  $cls({');
    for (final f in s.fields) {
      b.writeln('    ${f.dartType}? ${f.name},');
    }
    b.write('  })  : ');
    b.write([for (final f in s.fields) '_${f.name} = ${f.name}'].join(',\n        '));
    b.writeln(';');
  }
  for (final f in s.fields) {
    final n = f.name, c = _cap(f.name), t = f.dartType;
    final nullableGet = _ffDefault(f).isEmpty;
    b
      ..writeln()
      ..writeln('  // "$n" field.')
      ..writeln('  $t? _$n;')
      ..writeln('  $t${nullableGet ? '?' : ''} get $n => _$n${_ffDefault(f)};')
      ..writeln('  set $n($t? val) => _$n = val;');
    if (f.isList) {
      b
        ..writeln()
        ..writeln('  void update$c(Function($t) updateFn) {')
        ..writeln('    updateFn(_$n ??= []);')
        ..writeln('  }');
    } else if (f.type == 'int' || f.type == 'double') {
      b
        ..writeln()
        ..writeln('  void increment$c(${f.type} amount) => $n = $n + amount;');
    }
    b
      ..writeln()
      ..writeln('  bool has$c() => _$n != null;');
  }
  String from(DataField f) {
    final v = "data['${f.name}']";
    if (f.isList) return 'getDataList($v)';
    return switch (f.type) {
      'int' => 'castToType<int>($v)',
      'double' => 'castToType<double>($v)',
      _ => '$v as ${f.type}?',
    };
  }

  b
    ..writeln()
    ..writeln('  static $cls fromMap(Map<String, dynamic> data) => $cls(');
  for (final f in s.fields) {
    b.writeln('        ${f.name}: ${from(f)},');
  }
  b
    ..writeln('      );')
    ..writeln()
    ..writeln('  static $cls? maybeFromMap(dynamic data) =>')
    ..writeln('      data is Map ? $cls.fromMap(data.cast<String, dynamic>()) : null;')
    ..writeln()
    ..writeln('  Map<String, dynamic> toMap() => {');
  for (final f in s.fields) {
    b.writeln("        '${f.name}': _${f.name},");
  }
  b
    ..writeln('      }.withoutNulls;')
    ..writeln()
    ..writeln('  @override')
    ..writeln('  Map<String, dynamic> toSerializableMap() => {');
  for (final f in s.fields) {
    b
      ..writeln("        '${f.name}': serializeParam(")
      ..writeln('          _${f.name},')
      ..writeln('          ${_ffParam(f.type)},');
    if (f.isList) b.writeln('          isList: true,');
    b.writeln('        ),');
  }
  b
    ..writeln('      }.withoutNulls;')
    ..writeln()
    ..writeln('  static $cls fromSerializableMap(Map<String, dynamic> data) => $cls(');
  for (final f in s.fields) {
    b
      ..writeln('        ${f.name}: deserializeParam${f.isList ? '<${f.type}>' : ''}(')
      ..writeln("          data['${f.name}'],")
      ..writeln('          ${_ffParam(f.type)},')
      ..writeln('          ${f.isList},')
      ..writeln('        ),');
  }
  b
    ..writeln('      );')
    ..writeln()
    ..writeln('  @override')
    ..writeln("  String toString() => '$cls(\${toMap()})';")
    ..writeln()
    ..writeln('  @override')
    ..writeln('  bool operator ==(Object other) {');
  if (s.fields.isEmpty) {
    b.writeln('    return other is $cls;');
  } else {
    b.writeln('    return other is $cls &&');
    final eq = [
      for (final f in s.fields)
        f.isList
            ? 'const ListEquality().equals(${f.name}, other.${f.name})'
            : '${f.name} == other.${f.name}',
    ];
    b.writeln('        ${eq.join(' &&\n        ')};');
  }
  b
    ..writeln('  }')
    ..writeln()
    ..writeln('  @override')
    ..writeln(
      '  int get hashCode => const ListEquality().hash([${s.fields.map((f) => f.name).join(', ')}]);',
    )
    ..writeln('}')
    ..writeln()
    ..writeln('$cls create$cls({');
  for (final f in s.fields) {
    if (!f.isList) b.writeln('  ${f.type}? ${f.name},');
  }
  b.writeln('}) =>');
  b.writeln('    $cls(');
  for (final f in s.fields) {
    if (!f.isList) b.writeln('      ${f.name}: ${f.name},');
  }
  b.writeln('    );');
  return b.toString();
}

/// FlutterFlow's `structs/index.dart` listing [names].
String ffIndexSource(List<String> names) {
  final b = StringBuffer("export '/backend/schema/util/schema_util.dart';\n\n");
  for (final n in names.toList()..sort()) {
    b.writeln("export '${snakeCase(n)}_struct.dart';");
  }
  return b.toString();
}

/// FlutterFlow's `enums/enums.dart`.
String ffEnumsSource(List<DataEnum> enums) {
  final b = StringBuffer("import 'package:collection/collection.dart';\n");
  for (final e in enums) {
    b
      ..writeln()
      ..writeln('enum ${e.name} {');
    for (final v in e.values) {
      b.writeln('  $v,');
    }
    b.writeln('}');
  }
  b
    ..writeln()
    ..writeln('extension FFEnumExtensions<T extends Enum> on T {')
    ..writeln('  String serialize() => name;')
    ..writeln('}')
    ..writeln()
    ..writeln('extension FFEnumListExtensions<T extends Enum> on Iterable<T> {')
    ..writeln('  T? deserialize(String? value) =>')
    ..writeln('      firstWhereOrNull((e) => e.serialize() == value);')
    ..writeln('}')
    ..writeln()
    ..writeln('T? deserializeEnum<T>(String? value) {')
    ..writeln('  switch (T) {');
  for (final e in enums) {
    b
      ..writeln('    case (${e.name}):')
      ..writeln('      return ${e.name}.values.deserialize(value) as T?;');
  }
  b
    ..writeln('    default:')
    ..writeln('      return null;')
    ..writeln('  }')
    ..writeln('}');
  return b.toString();
}

// ----------------------------------------------------------------- reading

DataField _field(String type, String name) {
  final t = type.trim().replaceFirst(RegExp(r'\?$'), '');
  final list = RegExp(r'^List<(.+)>$').firstMatch(t);
  return DataField(name, list?[1] ?? t, isList: list != null);
}

/// The struct in [source] (either format), or null when it isn't one.
DataStruct? readStruct(String source) {
  final ff = RegExp(r'class (\w+)Struct extends BaseStruct').firstMatch(source);
  if (ff != null) {
    return DataStruct(ff[1]!, [
      for (final m in RegExp(r'// "(\w+)" field\.\s*\n\s*([\w<>, ]+)\? _\w+;').allMatches(source))
        _field(m[2]!, m[1]!),
    ]);
  }
  if (!source.contains(plainMarker)) return null;
  final cls = RegExp(r'class (\w+) \{').firstMatch(source);
  if (cls == null) return null;
  final body = source.substring(cls.end);
  final end = body.indexOf('factory ');
  return DataStruct(cls[1]!, [
    for (final m in RegExp(
      r'^  ([A-Za-z][\w<>, ]*\??) (\w+);$',
      multiLine: true,
    ).allMatches(end < 0 ? body : body.substring(0, end)))
      _field(m[1]!, m[2]!),
  ]);
}

/// The enums declared in [source].
List<DataEnum> readEnums(String source) => [
  for (final m in RegExp(r'enum (\w+)\s*\{([^}]*)\}').allMatches(source))
    DataEnum(m[1]!, [
      for (final v in m[2]!.split(','))
        if (v.trim().isNotEmpty) v.trim(),
    ]),
];
