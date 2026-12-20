// A page or component model (a screen of the project templates) written
// into the open project, without the AI: the file with the new class name,
// the colors on the project's theme (FlutterFlow's when the project comes
// from it), the App State variables it reads, its sample data and the
// components it shows. Buttons that would open a page the project doesn't
// have are left without that navigation.

import 'package:path/path.dart' as p;

/// Theme fields both the templates' `AppTheme` and FlutterFlow's theme have.
const _ffThemeFields = {
  'primary',
  'secondary',
  'tertiary',
  'alternate',
  'primaryText',
  'secondaryText',
  'primaryBackground',
  'secondaryBackground',
  'accent1',
  'accent2',
  'accent3',
  'accent4',
  'success',
  'warning',
  'error',
  'info',
};

class ModelImport {
  ModelImport(this.files, this.appStateFields, this.mainFile);

  /// Files to write (path inside `lib/` → content).
  final Map<String, String> files;

  /// App State variables the model reads (they come from the template's
  /// app_state.dart).
  final Set<String> appStateFields;

  /// The model's own file (inside `lib/`).
  final String mainFile;
}

/// Plans writing the template file [file] (inside the template's `lib/`,
/// whose files are [tpl]) as class [newClass] at [target] (inside the
/// project's `lib/`).
///
/// [classFiles]: classes the project already has → their file inside
/// `lib/`. [exists]: whether a file inside `lib/` is taken. [ff]: a
/// FlutterFlow project. [appStateClass] / [appStateFile]: the project's App
/// State (`FFAppState` in `app_state.dart`). [themeFile]: the project's own
/// `AppTheme` file, if it has one (plain projects).
ModelImport planModelImport({
  required Map<String, String> tpl,
  required String file,
  required String newClass,
  required String target,
  required String template,
  required bool ff,
  required Map<String, String> classFiles,
  required bool Function(String libRel) exists,
  required String appStateClass,
  required String appStateFile,
  String? themeFile,
}) {
  final out = <String, String>{};
  final fields = <String>{};
  // Template classes already brought in this import → where they went.
  final brought = <String, String>{};

  String? classOf(String src) =>
      RegExp(r'class (\w+) extends (?:StatelessWidget|StatefulWidget)\b').firstMatch(src)?[1];

  String copyOnce(String from, String to) {
    if (!exists(to) && !out.containsKey(to)) out[to] = tpl[from] ?? '';
    return to;
  }

  String write(String fromRel, String cls, String toRel, int depth) {
    var src = tpl[fromRel]!;
    final orig = classOf(src);
    if (orig != null && orig != cls) {
      src = src.replaceAll('_${orig}State', '_${cls}State').replaceAll(RegExp('\\b$orig\\b'), cls);
    }
    brought[orig ?? cls] = toRel;
    final imports = <String>{};
    final importRe = RegExp(r"^import '([^':]+)';[ \t]*\r?\n", multiLine: true);
    final rels = [for (final m in importRe.allMatches(src)) m[1]!];
    src = src.replaceAll(importRe, '');
    for (final rel in rels) {
      final key = p.posix.normalize(p.posix.join(p.posix.dirname(fromRel), rel));
      switch (key) {
        case 'theme/app_theme.dart':
          // Colors only some templates have (`star`, `high`…): fixed, as the
          // template's light theme has them (the project's theme lacks them).
          final light = _lightColors(tpl['theme/app_theme.dart'] ?? '');
          src = src.replaceAllMapped(RegExp(r'AppTheme\.of\(context\)\.(\w+)'), (m) {
            final f = m[1]!;
            if (_ffThemeFields.contains(f)) {
              return ff ? 'FlutterFlowTheme.of(context).$f' : m[0]!;
            }
            return light[f] ?? (ff ? 'FlutterFlowTheme.of(context).primary' : m[0]!);
          });
          if (ff) {
            imports.add('/flutter_flow/flutter_flow_theme.dart');
          } else {
            imports.add(themeFile ?? copyOnce(key, 'theme/app_theme.dart'));
          }
        case 'theme/app_theme_mode.dart':
          imports.add(copyOnce(key, 'theme/app_theme_mode.dart'));
        case 'data/sample_data.dart':
          imports.add(copyOnce(key, 'data/${template}_sample_data.dart'));
        case 'app_state.dart':
          for (final m in RegExp(r'\bAppState\(\)\s*\.\s*(\w+)').allMatches(src)) {
            final name = m[1]!;
            final list = RegExp(r'^(?:addTo|removeFrom)([A-Z]\w*)$').firstMatch(name);
            if (list != null) {
              fields.add(list[1]![0].toLowerCase() + list[1]!.substring(1));
            } else if (name != 'update') {
              fields.add(name);
            }
          }
          if (appStateClass != 'AppState') {
            src = src.replaceAll(RegExp(r'\bAppState\(\)'), '$appStateClass()');
          }
          // Redraw when it changes: FlutterFlow reads it through provider.
          if (ff && src.contains('AppState.watch(context)')) {
            src = src.replaceAll('AppState.watch(context)', 'context.watch<$appStateClass>()');
            imports.add('package:provider/provider.dart');
          }
          imports.add(appStateFile);
        default:
          final other = tpl[key];
          final c = other == null ? null : classOf(other);
          if (c == null) continue;
          final have = brought[c] ?? classFiles[c];
          if (have != null) {
            imports.add(have);
          } else if (key.startsWith('components/') && depth < 3) {
            imports.add(write(key, c, 'components/${p.posix.basename(key)}', depth + 1));
          } else {
            // A page the project doesn't have: no way there yet.
            src = _withoutNavigationTo(src, c);
          }
      }
    }
    // Imports again, relative to where the file goes.
    final dir = p.posix.dirname(toRel);
    final lines = [
      for (final i in imports.where((i) => i != toRel))
        i.startsWith('/') || i.startsWith('package:')
            ? "import '$i';"
            : "import '${p.posix.relative(i, from: dir == '.' ? '' : dir)}';",
    ]..sort();
    final pkg = RegExp(r"^import 'package:[^']+';[ \t]*\r?\n", multiLine: true);
    final last = pkg.allMatches(src).lastOrNull;
    final at = last?.end ?? 0;
    src =
        '${src.substring(0, at)}${lines.isEmpty ? '' : '\n${lines.join('\n')}\n'}${src.substring(at)}';
    out[toRel] = src;
    return toRel;
  }

  final main = write(file, newClass, target, 0);
  return ModelImport(out, fields, main);
}

/// `Color get high => const Color(0xFF…)` / `late Color high = const
/// Color(0xFF…);` of the light theme of a template's app_theme.dart.
Map<String, String> _lightColors(String themeSource) {
  final light = themeSource.indexOf('class LightModeTheme');
  if (light < 0) return const {};
  final end = themeSource.indexOf('\nclass ', light + 10);
  final body = themeSource.substring(light, end < 0 ? themeSource.length : end);
  return {
    for (final m in RegExp(
      r'Color\s+(\w+)\s*=\s*(const\s+Color\(0x[0-9A-Fa-f]+\))',
    ).allMatches(body))
      m[1]!: m[2]!,
  };
}

/// [src] with every `Navigator.…(…)` that builds [cls] taken out: as a
/// statement it goes away (a comment says why), in `=> …` it becomes `null`.
String _withoutNavigationTo(String src, String cls) {
  var out = src;
  var from = 0;
  while (true) {
    final start = out.indexOf('Navigator.', from);
    if (start < 0) break;
    final open = out.indexOf('(', start);
    if (open < 0) break;
    var depth = 0;
    var end = -1;
    for (var i = open; i < out.length; i++) {
      final ch = out[i];
      if (ch == '(') depth++;
      if (ch == ')') {
        depth--;
        if (depth == 0) {
          end = i + 1;
          break;
        }
      }
    }
    if (end < 0) break;
    final call = out.substring(start, end);
    if (!RegExp('\\b$cls\\(').hasMatch(call)) {
      from = end;
      continue;
    }
    // `await Navigator…` / `Navigator…;` / `=> Navigator…`.
    var s = start;
    final before = out.substring(0, s).trimRight();
    if (before.endsWith('await')) s = out.lastIndexOf('await', s);
    final arrow = out.substring(0, s).trimRight().endsWith('=>');
    final after = out.substring(end).trimLeft();
    if (!arrow && after.startsWith(';')) {
      final semi = out.indexOf(';', end) + 1;
      out = '${out.substring(0, s)}// $cls is not in this project yet.${out.substring(semi)}';
      from = s;
    } else {
      out = '${out.substring(0, s)}null${out.substring(end)}';
      from = s + 4;
    }
  }
  return out;
}
