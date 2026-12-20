// Generates lib/core/preview/flutter_builders.g.dart: a canvas builder for
// every public widget of Flutter's material, cupertino and widgets
// libraries that the interpreter doesn't draw with a builder of its own.
//
// Run from the project root, with the Flutter the app is built with:
//   dart run tool/gen_flutter_builders.dart
//
// Each widget argument is read by its type (numbers, texts, colors, enums,
// paddings, child widgets, callbacks…); the ones that can't be read are left
// out (the widget's default), and widgets with a required argument that
// can't be read are skipped. The file is then analyzed and anything that
// doesn't compile is dropped, so the result is always clean.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:path/path.dart' as p;

const _out = 'lib/core/preview/flutter_builders.g.dart';

/// Widgets that would break or mislead in the canvas: they need a
/// controller or an ancestor the canvas doesn't have, run platform views,
/// or are app/navigation scaffolding.
const _skip = {
  'TabBar', 'TabBarView', 'TabPageSelector', 'Navigator', 'Overlay', 'Router', //
  'MaterialApp', 'CupertinoApp', 'WidgetsApp', 'Localizations', 'Texture',
  'PlatformViewLink', 'AndroidView', 'UiKitView', 'AppKitView', 'HtmlElementView',
  'PlatformViewSurface', 'AndroidViewSurface', 'RawView', 'View', 'ViewAnchor',
  'ViewCollection', 'RestorationScope', 'RootRestorationScope', 'UnmanagedRestorationScope',
  'SemanticsDebugger', 'PerformanceOverlay', 'CheckedModeBanner', 'ErrorWidget',
  'CustomScrollView', 'NestedScrollView', 'Scrollable', 'Scaffold', 'CupertinoPageScaffold',
  'CupertinoTabScaffold', 'CupertinoTabView', 'HeroControllerScope', 'SharedAppData',
  'WidgetInspector', 'StatusTransitionWidget', 'ModalBarrier', 'PositionedDirectional',
  'TableCell', 'KeepAlive', 'TapRegion', 'TapRegionSurface', 'TextFieldTapRegion',
  'RawGestureDetector', 'ScaffoldMessenger', 'DrawerController', 'RootWidget',
  'DisableWidgetInspectorScope', 'EnableWidgetInspectorScope', 'TextSelectionGestureDetector',
  'PlatformSelectableRegionContextMenu',
  'LicensePage',
  // Need a parent the canvas doesn't give them (test/flutter_builders_test.dart).
  'AutomaticKeepAlive', 'BottomAppBar', 'CheckboxMenuButton', 'CheckedPopupMenuItem',
  'CupertinoDesktopTextSelectionToolbarButton', 'CupertinoNavigationBarBackButton',
  'CupertinoTextSelectionToolbarButton', 'DefaultSelectionStyle', 'ExpansionPanelList',
  'FadeInImage', 'FlexibleSpaceBar', 'ListBody', 'MaterialBanner', 'MergeableMaterial',
  'NavigationDrawerDestination', 'PopupMenuItem', 'SnackBar', 'TableRowInkWell',
  'Form',
  'FormField',
  'DraggableScrollableSheet',
  'BottomSheet', 'Dialog', 'AlertDialog', 'SimpleDialog', 'CupertinoAlertDialog',
  'RawAutocomplete', 'Autocomplete', 'MenuAnchor', 'MenuBar', 'SubmenuButton',
  'DropdownMenu', 'SearchAnchor', 'SearchBar', 'TextField', 'TextFormField', 'EditableText',
  'CupertinoTextField', 'CupertinoTextFormFieldRow', 'CupertinoSearchTextField',
  'RawKeyboardListener', 'KeyboardListener', 'Focus', 'FocusScope',
};

Future<void> main() async {
  final root = Directory.current.path;
  final interp = File(p.join(root, 'lib/core/preview/interpreter.dart')).readAsStringSync();
  final handWritten = _handWritten(interp);

  final probe = File(p.join(root, 'tool', '_gen_probe.dart'))
    ..writeAsStringSync("import 'package:flutter/material.dart';\n");
  final coll = AnalysisContextCollection(includedPaths: [probe.absolute.path]);
  final session = coll.contextFor(probe.absolute.path).currentSession;
  final visible = <String, Element>{};
  for (final uri in ['package:flutter/material.dart', 'package:flutter/cupertino.dart']) {
    final r = await session.getLibraryByUri(uri);
    if (r is! LibraryElementResult) throw StateError('Could not resolve $uri');
    visible.addAll(r.element.exportNamespace.definedNames2);
  }
  probe.deleteSync();

  final widgets = <ClassElement>[];
  for (final e in visible.values.toSet()) {
    if (e is! ClassElement) continue;
    final name = e.name ?? '';
    if (name.startsWith('_') || e.isAbstract || e.metadata.hasDeprecated) continue;
    if (handWritten.contains(name) || _skip.contains(name)) continue;
    if (name.contains('Sliver') || name.contains('Viewport')) continue;
    // Parent data widgets need a given parent; app bars keep their own
    // size rules.
    if (!_isA(e, 'Widget') || _isA(e, 'ParentDataWidget') || _isA(e, 'PreferredSizeWidget')) {
      continue;
    }
    widgets.add(e);
  }
  widgets.sort((a, b) => a.name!.compareTo(b.name!));

  final entries = <_Entry>[];
  for (final w in widgets) {
    final typeArgs = _typeArgs(w);
    if (typeArgs == null) continue;
    for (final ctor in w.constructors) {
      final cname = ctor.name;
      if (cname == null || cname.startsWith('_') || ctor.metadata.hasDeprecated) continue;
      final key = cname == 'new' || cname.isEmpty ? w.name! : '${w.name}.$cname';
      if (handWritten.contains(key)) continue;
      final call = cname == 'new' || cname.isEmpty
          ? '${w.name}$typeArgs'
          : '${w.name}$typeArgs.$cname';
      final entry = _Entry(key, call);
      var ok = true;
      var positionalGap = false;
      for (final prm in ctor.formalParameters) {
        final name = prm.name ?? '';
        if (name.isEmpty || name == 'key') continue;
        final deprecated = prm.metadata.hasDeprecated;
        final read = deprecated || (!prm.isNamed && positionalGap) ? null : _read(prm, visible);
        if (read == null) {
          if (prm.isRequired) {
            ok = false;
            break;
          }
          // Positional arguments after a skipped one can't be passed.
          if (!prm.isNamed) positionalGap = true;
          continue;
        }
        entry.args.add(_Arg(prm.isNamed ? name : null, read, prm.isRequired));
      }
      if (ok) entries.add(entry);
    }
  }

  // Write, analyze, drop what doesn't compile, until clean.
  final out = File(p.join(root, _out));
  for (var round = 0; round < 12; round++) {
    final lines = _write(entries);
    // Unformatted while checking: one argument per line maps each problem
    // to its argument. Formatted at the end.
    out.writeAsStringSync(lines.map((l) => l.text).join('\n'));
    final r = await Process.run('dart', [
      'analyze',
      '--format=machine',
      p.join(root, 'lib/core/preview'),
    ], runInShell: true);
    final bad = <int>{};
    for (final l in '${r.stdout}\n${r.stderr}'.split('\n')) {
      final f = l.split('|');
      // Paths come with doubled backslashes on Windows.
      if (f.length < 8 || !f[3].replaceAll(RegExp(r'[\\/]+'), '/').endsWith(_out)) continue;
      bad.add(int.parse(f[4]) - 1);
    }
    stdout.writeln('round $round: ${entries.length} widgets, ${bad.length} problems');
    if (bad.isEmpty) break;
    for (final i in bad) {
      if (i < 0 || i >= lines.length) continue;
      final m = lines[i];
      if (m.entry == null) continue;
      if (m.arg != null && !m.arg!.required && m.arg!.name != null) {
        m.entry!.args.remove(m.arg);
      } else {
        entries.remove(m.entry);
      }
    }
  }
  await Process.run('dart', ['format', '-l', '100', out.path], runInShell: true);
  stdout.writeln('${entries.length} builders → $_out');
}

/// Keys of the interpreter's own `_builders` map.
Set<String> _handWritten(String src) {
  final start = src.indexOf('final Map<String, _Builder> _builders = {');
  final end = src.indexOf('\n};', start);
  // Wrappers drawn as their child on purpose (`_transparent`): drawn for
  // real they would block clicks or selection in the canvas.
  final tStart = src.indexOf('const _transparent = {');
  final tEnd = src.indexOf('\n};', tStart);
  return {
    for (final m in RegExp(
      r"^  '([\w.]+)':",
      multiLine: true,
    ).allMatches(src.substring(start, end)))
      m[1]!,
    for (final m in RegExp(r"^  '(\w+)',", multiLine: true).allMatches(src.substring(tStart, tEnd)))
      m[1]!,
  };
}

bool _isA(ClassElement c, String name) => c.allSupertypes.any(
  (t) => t.element.name == name && '${t.element.library.uri}'.startsWith('package:flutter/'),
);

/// `<Object?>` for generic widgets with unbounded type parameters; null
/// when a parameter has a bound (skipped).
String? _typeArgs(ClassElement c) {
  if (c.typeParameters.isEmpty) return '';
  if (c.typeParameters.any((t) => t.bound != null)) return null;
  return '<${c.typeParameters.map((_) => 'Object?').join(', ')}>';
}

/// How the canvas reads an argument of [prm]'s type, or null when it can't.
String? _read(FormalParameterElement prm, Map<String, Element> visible) {
  final t = prm.type;
  final k = "'${prm.name}'";
  final nullable = t.nullabilitySuffix == NullabilitySuffix.question || t is DynamicType;
  final def = prm.defaultValueCode;
  final hasDef = def != null && !RegExp(r'(^|[^\w.])_').hasMatch(def);
  String opt(String read, String fallback) {
    if (nullable) return read;
    if (hasDef) return '$read ?? $def';
    if (prm.isRequired) return '$read ?? $fallback';
    return read; // non-null optional without a usable default: left out
  }

  if (!nullable && !prm.isRequired && !hasDef) return null;
  if (t is TypeParameterType) return nullable || prm.isRequired ? 'c.v($k)' : null;
  if (t is DynamicType) return 'c.v($k)';
  if (t is FunctionType) {
    final ret = t.returnType;
    final isVoid =
        ret is VoidType ||
        (ret is InterfaceType &&
            (ret.element.name == 'Future' || ret.element.name == 'FutureOr') &&
            ret.typeArguments.every((a) => a is VoidType));
    if (!isVoid || t.formalParameters.any((x) => x.isNamed)) return null;
    final n = t.formalParameters.length;
    if (n == 0) return nullable ? 'c.cb($k)' : 'c.cb($k) ?? () {}';
    final params = [for (var i = 0; i < n; i++) 'a$i'].join(', ');
    return nullable ? 'c.has($k) ? ($params) {} : null' : '($params) {}';
  }
  if (t is! InterfaceType) return null;
  final name = t.element.name ?? '';
  switch (name) {
    case 'Widget':
      return opt('c.w($k)', 'const SizedBox.shrink()');
    case 'List' when t.typeArguments.singleOrNull?.element?.name == 'Widget':
      return nullable ? 'c.has($k) ? c.ws($k) : null' : 'c.ws($k)';
    case 'String':
      return nullable
          ? 'c.has($k) ? c.text($k) : null'
          : hasDef
          ? 'c.has($k) ? c.text($k) : $def'
          : 'c.text($k)';
    case 'double':
      return opt('c.d($k)', '0.0');
    case 'int':
      return opt('c.i($k)', '0');
    case 'bool':
      return opt('c.b($k)', 'false');
    case 'Color':
      return opt('c.color($k)', 'const Color(0xFF9E9E9E)');
    case 'Key' || 'Object':
      return null;
  }
  // Any other type visible from material/cupertino (enums, paddings,
  // styles, durations…), read as is.
  final shown = t.getDisplayString().replaceAll('?', '');
  if (!_visible(t, visible)) return null;
  // A required argument of another type can only be filled for enums.
  final isEnum = t.element is EnumElement;
  if (!nullable && prm.isRequired && !hasDef && !isEnum) return null;
  return opt('c.as<$shown>($k)', '$shown.values.first');
}

bool _visible(DartType t, Map<String, Element> visible) {
  if (t is! InterfaceType) return t is DynamicType || t is VoidType;
  final el = t.element;
  final uri = '${el.library.uri}';
  final ok = uri == 'dart:core' || uri == 'dart:async' || identical(visible[el.name], el);
  return ok && t.typeArguments.every((a) => _visible(a, visible));
}

class _Arg {
  _Arg(this.name, this.read, this.required);
  final String? name;
  final String read;
  final bool required;
}

class _Entry {
  _Entry(this.key, this.call);
  final String key;
  final String call;
  final args = <_Arg>[];
}

class _Line {
  _Line(this.text, [this.entry, this.arg]);
  final String text;
  final _Entry? entry;
  final _Arg? arg;
}

List<_Line> _write(List<_Entry> entries) => [
  _Line('// GENERATED by tool/gen_flutter_builders.dart — do not edit by hand.'),
  _Line(
    '// ignore_for_file: prefer_const_constructors, unnecessary_null_comparison, '
    'sort_child_properties_last',
  ),
  _Line(''),
  _Line("part of 'interpreter.dart';"),
  _Line(''),
  _Line("/// Canvas builders for Flutter's own widgets (see the tool)."),
  _Line('final Map<String, _Builder> _flutterBuilders = {'),
  for (final e in entries) ...[
    _Line("  '${e.key}': (c) => ${e.call}(", e),
    for (final a in e.args) _Line('    ${a.name == null ? '' : '${a.name}: '}${a.read},', e, a),
    _Line('  ),', e),
  ],
  _Line('};'),
  _Line(''),
];
