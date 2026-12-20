import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../edits/source_edit.dart';
import '../../app/i18n.dart';
import '../model/loom_node.dart';

/// One variable of FlutterFlow's `FFAppState` (`lib/app_state.dart`).
class AppStateVar {
  const AppStateVar({
    required this.name,
    required this.type,
    required this.defaultSource,
    required this.defaultSpan,
    required this.persisted,
    required this.declSpan,
  });

  /// Public name (`nomeLOJA`); the field is `_nomeLOJA`.
  final String name;

  /// Dart type as written (`String`, `bool`, `List<String>`, `DateTime?`).
  final String type;

  /// Initializer source (`'DeviceDoc'`), empty when there is none.
  final String defaultSource;

  /// Span of the initializer (null when the field has none).
  final SourceSpan? defaultSpan;
  final bool persisted;

  /// Span of the field declaration line.
  final SourceSpan declSpan;

  bool get isList => type.startsWith('List<');
}

/// Kinds offered when creating a variable.
const appStateTypes = [
  'String',
  'bool',
  'int',
  'double',
  'DateTime?',
  'List<String>',
  'List<int>',
  'Color',
];

/// Types for a data type of the project ([cls], FlutterFlow's `XStruct`):
/// one of it (empty at first) or a list of it.
List<String> appStateStructTypes(String cls) => ['$cls?', 'List<$cls>'];

/// Reads and edits `FFAppState` with surgical text edits.
class AppStateFile {
  AppStateFile._(this.source, this.cls, this.vars, this.storageName);

  final String source;

  /// `FFAppState` (FlutterFlow) or `AppState` (Flutteryx).
  String get className => cls.namePart.typeName.lexeme;
  final ClassDeclaration cls;
  final List<AppStateVar> vars;

  /// `secureStorage` / `prefs` — what the persisted fields use.
  final String? storageName;

  /// Parses [source]; null when it has no `FFAppState` class.
  static AppStateFile? parse(String source) {
    final unit = parseString(content: source, throwIfDiagnostics: false).unit;
    ClassDeclaration? cls;
    for (final d in unit.declarations) {
      if (d is ClassDeclaration && appStateClassNames.contains(d.namePart.typeName.lexeme)) {
        cls = d;
      }
    }
    if (cls == null) return null;
    final getters = <String>{
      for (final m in cls.body.members)
        if (m is MethodDeclaration && m.isGetter) m.name.lexeme,
    };
    final vars = <AppStateVar>[];
    for (final m in cls.body.members) {
      if (m is! FieldDeclaration || m.isStatic) continue;
      final type = m.fields.type?.toSource();
      if (type == null) continue;
      for (final v in m.fields.variables) {
        final field = v.name.lexeme;
        if (!field.startsWith('_')) continue;
        final name = field.substring(1);
        if (!getters.contains(name)) continue; // not an app state variable
        final init = v.initializer;
        vars.add(
          AppStateVar(
            name: name,
            type: type,
            defaultSource: init == null ? '' : source.substring(init.offset, init.end),
            defaultSpan: init == null ? null : SourceSpan(init.offset, init.length),
            persisted: source.contains("'ff_$name'"),
            declSpan: SourceSpan(m.offset, m.length),
          ),
        );
      }
    }
    String? storage;
    if (source.contains('secureStorage.')) {
      storage = 'secureStorage';
    } else if (source.contains('prefs.') || source.contains('SharedPreferences')) {
      storage = 'prefs';
    }
    return AppStateFile._(source, cls, vars, storage);
  }

  AppStateVar? byName(String name) {
    for (final v in vars) {
      if (v.name == name) return v;
    }
    return null;
  }

  /// Sets the default value of [name] (also the reset value FlutterFlow
  /// repeats inside `deleteX`).
  String setDefault(String name, String valueSource) {
    final v = byName(name);
    if (v == null || v.defaultSpan == null) return source;
    final edits = <SourceEdit>[
      SourceEdit(v.defaultSpan!.offset, v.defaultSpan!.length, valueSource),
    ];
    final reset = _method('delete${_cap(name)}');
    if (reset != null && v.defaultSource.isNotEmpty) {
      final body = source.substring(reset.offset, reset.end);
      final pattern = '_$name = ${v.defaultSource};';
      final i = body.indexOf(pattern);
      if (i >= 0) {
        final at = reset.offset + i + '_$name = '.length;
        edits.add(SourceEdit(at, v.defaultSource.length, valueSource));
      }
    }
    return applyEdits(source, edits).$1;
  }

  MethodDeclaration? _method(String name) {
    for (final m in cls.body.members) {
      if (m is MethodDeclaration && m.name.lexeme == name) return m;
    }
    return null;
  }

  /// Members FlutterFlow generates for variable [name].
  Iterable<ClassMember> _membersOf(String name) sync* {
    final cap = _cap(name);
    final names = {
      name,
      'delete$cap',
      'addTo$cap',
      'removeFrom$cap',
      'removeAtIndexFrom$cap',
      'update${cap}AtIndex',
      'insertAtIndexIn$cap',
    };
    for (final m in cls.body.members) {
      if (m is FieldDeclaration && m.fields.variables.any((v) => v.name.lexeme == '_$name')) {
        yield m;
      } else if (m is MethodDeclaration && names.contains(m.name.lexeme)) {
        yield m;
      }
    }
  }

  /// Removes variable [name] (field, accessors, helpers and persisted init).
  String remove(String name) {
    final layout = TextLayout(source);
    final edits = <SourceEdit>[];
    for (final m in _membersOf(name)) {
      edits.add(_wholeLines(layout, m.offset, m.end));
    }
    final init = _method('initializePersistedState');
    final body = init?.body;
    if (body is BlockFunctionBody) {
      for (final st in body.block.statements) {
        final text = source.substring(st.offset, st.end);
        if (RegExp('\\b_${RegExp.escape(name)}\\s*=').hasMatch(text)) {
          edits.add(_wholeLines(layout, st.offset, st.end));
        }
      }
    }
    return applyEdits(source, edits).$1;
  }

  /// Removes [start, end) plus the whole lines it occupies and one blank
  /// line after it.
  SourceEdit _wholeLines(TextLayout layout, int start, int end) {
    // Include preceding doc comments / annotations on their own lines.
    var s = layout.startsLine(start) ? layout.lineStart(start) : start;
    var e = end;
    var eol = layout.lineEnd(e);
    if (source.substring(e, eol).trim().isEmpty) {
      e = eol;
      if (e < source.length && source.codeUnitAt(e) == 0x0D) e++;
      if (e < source.length && source.codeUnitAt(e) == 0x0A) e++;
      // Swallow one following blank line.
      final next = layout.lineEnd(e);
      if (e < source.length && source.substring(e, next).trim().isEmpty && next < source.length) {
        e = next;
        if (e < source.length && source.codeUnitAt(e) == 0x0D) e++;
        if (e < source.length && source.codeUnitAt(e) == 0x0A) e++;
      }
    }
    return SourceEdit(s, e - s, '');
  }

  /// Adds a variable (FlutterFlow style). [persisted] only for String,
  /// bool, int, double and `List<String>`.
  String add(String name, String type, String defaultSource, {bool persisted = false}) {
    if (byName(name) != null) {
      throw ArgumentError(trf('Já existe uma variável "{0}".', [name]));
    }
    final eol = source.contains('\r\n') ? '\r\n' : '\n';
    final store = storageName;
    final canPersist = persisted && store != null && _storageCall(type) != null;
    final setter = canPersist
        ? '    _$name = value;$eol    $store.${_storageCall(type)!.$2}(\'ff_$name\', value);$eol'
        : '    _$name = value;$eol';
    // Empty at first (`DateTime? _x;`), as FlutterFlow writes it.
    final init = defaultSource.trim() == 'null' ? '' : ' = $defaultSource';
    final block = StringBuffer()
      ..write('$eol  $type _$name$init;$eol')
      ..write('  $type get $name => _$name;$eol')
      ..write('  set $name($type value) {$eol$setter  }$eol');
    if (type.startsWith('List<')) {
      final item = type.substring(5, type.length - 1);
      final persistList = canPersist ? '    $store.setStringList(\'ff_$name\', _$name);$eol' : '';
      block
        ..write(
          '$eol  void addTo${_cap(name)}($item value) {$eol    $name.add(value);$eol$persistList  }$eol',
        )
        ..write(
          '$eol  void removeFrom${_cap(name)}($item value) {$eol    $name.remove(value);$eol$persistList  }$eol',
        );
    }
    final edits = <SourceEdit>[];
    // Insert before the class' closing brace (after the last member).
    final close = (cls.body as BlockClassBody).rightBracket.offset;
    edits.add(SourceEdit.insert(close, '$block'));
    if (canPersist) {
      final init = _method('initializePersistedState');
      final body = init?.body;
      if (body is BlockFunctionBody) {
        final getter = _storageCall(type)!.$1;
        final snippet =
            '    await _safeInitAsync(() async {$eol'
            // shared_preferences reads synchronously; secure storage doesn't.
            '      _$name = ${store == 'prefs' ? '' : 'await '}$store.$getter(\'ff_$name\') ?? _$name;$eol'
            '    });$eol';
        edits.add(
          SourceEdit.insert(TextLayout(source).lineStart(body.block.rightBracket.offset), snippet),
        );
      }
    }
    return applyEdits(source, edits).$1;
  }

  /// (getter, setter) storage calls for a type.
  static (String, String)? _storageCall(String type) => switch (type) {
    'String' => ('getString', 'setString'),
    'bool' => ('getBool', 'setBool'),
    'int' => ('getInt', 'setInt'),
    'double' => ('getDouble', 'setDouble'),
    'List<String>' => ('getStringList', 'setStringList'),
    _ => null,
  };

  static bool canPersist(String type) => _storageCall(type) != null;

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// Usages of `FFAppState().name` / `AppState().name` in [sources]
/// (file → count).
Map<String, int> appStateUsages(
  Map<String, String> sources,
  String name, {
  String className = 'FFAppState',
}) {
  final re = RegExp('\\b$className\\(\\)\\s*\\.\\s*${RegExp.escape(name)}\\b');
  return {
    for (final e in sources.entries)
      if (re.allMatches(e.value).isNotEmpty) e.key: re.allMatches(e.value).length,
  };
}

/// Default literal for a new variable of [type].
String defaultFor(String type) => switch (type) {
  'String' => "''",
  'bool' => 'false',
  'int' => '0',
  'double' => '0.0',
  'Color' => 'Color(0xFF000000)',
  _ when type.startsWith('List<') => '[]',
  _ => 'null',
};

/// App state classes the editor understands: FlutterFlow's and Flutteryx's
/// own (same shape: singleton, `_x` field + getter/setter, `update()`).
const appStateClassNames = {'FFAppState', 'AppState'};

/// `lib/app_state.dart` Flutteryx creates for projects that are not from
/// FlutterFlow. No dependencies: a ChangeNotifier singleton plus an
/// InheritedNotifier so pages that call `AppState.watch(context)` redraw
/// after `AppState().update(() {})`.
const appStateTemplate = """// ignore_for_file: unnecessary_getters_setters

import 'package:flutter/widgets.dart';

/// Global variables of the app (App State).
///
/// Read: `AppState().nome`. Change: `AppState().nome = 'x';` and then
/// `AppState().update(() {});` to redraw the pages that use it.
class AppState extends ChangeNotifier {
  static AppState _instance = AppState._internal();

  factory AppState() => _instance;

  AppState._internal();

  static void reset() => _instance = AppState._internal();

  /// Registers [context] to rebuild when the state changes.
  static AppState watch(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    return _instance;
  }

  void update(VoidCallback callback) {
    callback();
    notifyListeners();
  }
}

/// Put above the app (in main.dart) so `AppState.watch` works.
class AppStateScope extends InheritedNotifier<AppState> {
  AppStateScope({super.key, required super.child}) : super(notifier: AppState());
}
""";

/// Gives the Flutteryx `AppState` device storage (shared_preferences): the
/// `prefs` field and `initializePersistedState()`, where persisted variables
/// are loaded. Unchanged when it already has storage.
String enableAppStatePersistence(String source) {
  if (source.contains('initializePersistedState')) return source;
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  ClassDeclaration? cls;
  for (final d in unit.declarations) {
    if (d is ClassDeclaration && d.namePart.typeName.lexeme == 'AppState') cls = d;
  }
  if (cls == null) return source;
  final close = (cls.body as BlockClassBody).rightBracket.offset;
  final members =
      '$eol  /// Device storage of the persisted variables.$eol'
      '  late SharedPreferences prefs;$eol'
      '$eol  /// Loads the persisted variables; call in main() before runApp.$eol'
      '  Future<void> initializePersistedState() async {$eol'
      '    prefs = await SharedPreferences.getInstance();$eol'
      '  }$eol';
  final helper =
      '$eol/// Ignores a value that can\'t be read (e.g. stored with another type).$eol'
      'Future<void> _safeInitAsync(Future<void> Function() initializeField) async {$eol'
      '  try {$eol'
      '    await initializeField();$eol'
      '  } catch (_) {}$eol'
      '}$eol';
  final out = applyEdits(source, [
    SourceEdit.insert(close, members),
    SourceEdit.insert(cls.end, helper),
  ]).$1;
  return _addPackageImport(out, 'package:shared_preferences/shared_preferences.dart');
}

/// `main()` awaits `AppState().initializePersistedState()` before runApp.
/// Null when main.dart has no `main` function.
String? wirePersistenceInMain(String main) {
  if (main.contains('initializePersistedState')) return main;
  final unit = parseString(content: main, throwIfDiagnostics: false).unit;
  FunctionDeclaration? fn;
  for (final d in unit.declarations) {
    if (d is FunctionDeclaration && d.name.lexeme == 'main') fn = d;
  }
  final body = fn?.functionExpression.body;
  if (fn == null || body is! BlockFunctionBody) return null;
  final eol = main.contains('\r\n') ? '\r\n' : '\n';
  final edits = <SourceEdit>[];
  final ret = fn.returnType;
  if (ret != null && ret.toSource() == 'void') {
    edits.add(SourceEdit(ret.offset, ret.length, 'Future<void>'));
  } else if (ret == null) {
    edits.add(SourceEdit.insert(fn.name.offset, 'Future<void> '));
  }
  if (body.keyword == null) edits.add(SourceEdit.insert(body.block.offset, 'async '));
  final ensure = main.contains('ensureInitialized()')
      ? ''
      : '  WidgetsFlutterBinding.ensureInitialized();$eol';
  edits.add(
    SourceEdit.insert(
      body.block.leftBracket.end,
      '$eol$ensure  await AppState().initializePersistedState();',
    ),
  );
  return _addImport(applyEdits(main, edits).$1, 'app_state.dart');
}

String _addPackageImport(String src, String uri) {
  if (src.contains("'$uri'")) return src;
  final eol = src.contains('\r\n') ? '\r\n' : '\n';
  final m = RegExp(r'^import [^\n]*;\r?\n', multiLine: true).allMatches(src).lastOrNull;
  final at = m?.end ?? 0;
  return "${src.substring(0, at)}import '$uri';$eol${src.substring(at)}";
}

/// Wraps the widget given to `runApp` in `AppStateScope` and imports
/// app_state.dart. Null when main.dart has no `runApp(...)` call.
String? wireAppStateInMain(String main) {
  if (main.contains('AppStateScope(')) return main;
  final unit = parseString(content: main, throwIfDiagnostics: false).unit;
  MethodInvocation? run;
  unit.accept(_RunAppFinder((m) => run ??= m));
  final arg = run?.argumentList.arguments.singleOrNull;
  if (arg == null) return null;
  final argSrc = main.substring(arg.offset, arg.end);
  final out = applyEdits(main, [
    SourceEdit(arg.offset, arg.length, 'AppStateScope(child: $argSrc)'),
  ]).$1;
  return _addImport(out, 'app_state.dart');
}

String _addImport(String src, String uri) {
  if (src.contains("'$uri'")) return src;
  final eol = src.contains('\r\n') ? '\r\n' : '\n';
  final m = RegExp(r'^import [^\n]*;\r?\n', multiLine: true).allMatches(src).lastOrNull;
  final at = m?.end ?? 0;
  return "${src.substring(0, at)}import '$uri';$eol${src.substring(at)}";
}

class _RunAppFinder extends RecursiveAstVisitor<void> {
  _RunAppFinder(this.found);
  final void Function(MethodInvocation m) found;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null && node.methodName.name == 'runApp') found(node);
    super.visitMethodInvocation(node);
  }
}

/// Adds `AppState.watch(context);` at the top of every `build` method that
/// reads `AppState()` without watching it, so the page redraws on update.
String ensureAppStateWatch(String source) {
  final uses = RegExp(r'\bAppState\(\)');
  if (!uses.hasMatch(source)) return source;
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final edits = <SourceEdit>[];
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  for (final d in unit.declarations) {
    if (d is! ClassDeclaration) continue;
    for (final m in d.body.members) {
      if (m is! MethodDeclaration || m.name.lexeme != 'build') continue;
      final body = m.body;
      if (body is! BlockFunctionBody) continue;
      final text = source.substring(body.offset, body.end);
      if (!uses.hasMatch(text) || text.contains('AppState.watch(')) continue;
      final open = body.block.leftBracket.end;
      final first = body.block.statements.firstOrNull;
      final indent = first == null
          ? '    '
          : ' ' * (first.offset - TextLayout(source).lineStart(first.offset));
      edits.add(SourceEdit.insert(open, '$eol${indent}AppState.watch(context);'));
    }
  }
  return edits.isEmpty ? source : applyEdits(source, edits).$1;
}
