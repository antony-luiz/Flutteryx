import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:path/path.dart' as p;

import 'source_edit.dart';

/// Renames identifier tokens equal to [from] (and the conventional
/// `_<from>State` class) to [to]. Strings and comments are untouched.
String renameIdentifier(String source, String from, String to) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final edits = <SourceEdit>[];
  final stateFrom = '_${from}State';
  final stateTo = '_${to}State';
  Token? t = unit.beginToken;
  while (t != null && t.type != TokenType.EOF) {
    if (t.type == TokenType.IDENTIFIER) {
      if (t.lexeme == from) edits.add(SourceEdit(t.offset, t.length, to));
      if (t.lexeme == stateFrom) edits.add(SourceEdit(t.offset, t.length, stateTo));
    }
    t = t.next;
  }
  if (edits.isEmpty) return source;
  return applyEdits(source, edits).$1;
}

/// Rewrites import / export URIs in [source] that point at [oldPath] so
/// they point at [newPath]. [filePath] is the file being rewritten and
/// [packageName]/[libDir] resolve `package:` URIs.
String retargetImports(
  String source, {
  required String filePath,
  required String oldPath,
  required String newPath,
  required String packageName,
  required String libDir,
}) {
  final re = RegExp(r'''((?:import|export)\s+)(['"])([^'"]+)\2''');
  return source.replaceAllMapped(re, (m) {
    final uri = m.group(3)!;
    final resolved = resolveImport(
      uri,
      filePath: filePath,
      packageName: packageName,
      libDir: libDir,
    );
    if (resolved == null || !p.equals(resolved, oldPath)) return m.group(0)!;
    final String newUri;
    if (uri.startsWith('package:')) {
      newUri =
          'package:$packageName/${p.posix.joinAll(p.split(p.relative(newPath, from: libDir)))}';
    } else if (uri.startsWith('/')) {
      newUri = '/${p.posix.joinAll(p.split(p.relative(newPath, from: libDir)))}';
    } else {
      newUri = relativeImport(from: filePath, to: newPath);
    }
    return '${m.group(1)}${m.group(2)}$newUri${m.group(2)}';
  });
}

/// Rewrites, in one pass, the import / export URIs of [source] whose target
/// [moved] maps to a new path (a renamed file or folder); [filePath] is where
/// [source] lives now and [writtenAt] where it was (when it moved too, its
/// relative imports of files that stayed are counted again from the new
/// place). Package URIs stay package URIs, relative stay relative.
String retargetMovedImports(
  String source, {
  required String filePath,
  String? writtenAt,
  required String? Function(String target) moved,
  required String packageName,
  required String libDir,
}) {
  final re = RegExp(r'''((?:import|export)\s+)(['"])([^'"]+)\2''');
  final self = writtenAt != null && !p.equals(writtenAt, filePath);
  return source.replaceAllMapped(re, (m) {
    final uri = m.group(3)!;
    final resolved = resolveImport(
      uri,
      filePath: writtenAt ?? filePath,
      packageName: packageName,
      libDir: libDir,
    );
    final relative = !uri.startsWith('package:') && !uri.startsWith('/');
    final to = resolved == null
        ? null
        : moved(resolved) ?? (self && relative ? resolved : null);
    if (to == null) return m.group(0)!;
    final inLib = p.posix.joinAll(p.split(p.relative(to, from: libDir)));
    final newUri = uri.startsWith('package:')
        ? 'package:$packageName/$inLib'
        : uri.startsWith('/')
        ? '/$inLib'
        : relativeImport(from: filePath, to: to);
    return '${m.group(1)}${m.group(2)}$newUri${m.group(2)}';
  });
}

/// Absolute path of an import [uri] (null for `dart:` / other packages).
String? resolveImport(
  String uri, {
  required String filePath,
  required String packageName,
  required String libDir,
}) {
  if (uri.startsWith('dart:')) return null;
  if (uri.startsWith('package:')) {
    final prefix = 'package:$packageName/';
    if (!uri.startsWith(prefix)) return null;
    return p.normalize(p.join(libDir, uri.substring(prefix.length)));
  }
  // FlutterFlow's `/flutter_flow/...`: from lib/ of the project.
  if (uri.startsWith('/')) return p.normalize(p.join(libDir, uri.substring(1)));
  return p.normalize(p.join(p.dirname(filePath), uri));
}

/// Relative import URI (forward slashes) from [from] to [to].
String relativeImport({required String from, required String to}) =>
    p.posix.joinAll(p.split(p.relative(to, from: p.dirname(from))));

/// `MyProfile` → `my_profile`.
String snakeCase(String s) =>
    s.replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => '_${m.group(1)}').toLowerCase();

/// `meu perfil` / `meu_perfil` → `MeuPerfil`.
String pascalCase(String s) {
  final parts = s
      .replaceAll(RegExp(r'[^A-Za-z0-9À-ÿ]+'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty);
  return parts.map((w) => w[0].toUpperCase() + w.substring(1)).join();
}

/// Dart reserved words and built-in identifiers that can't name a member.
const _reserved = {
  'abstract', 'as', 'assert', 'async', 'await', 'base', 'break', 'case', 'catch', 'class', //
  'const', 'continue', 'covariant', 'default', 'deferred', 'do', 'dynamic', 'else', 'enum',
  'export', 'extends', 'extension', 'external', 'factory', 'false', 'final', 'finally', 'for',
  'function', 'get', 'hide', 'if', 'implements', 'import', 'in', 'interface', 'is', 'late',
  'library', 'mixin', 'new', 'null', 'of', 'on', 'operator', 'part', 'required', 'rethrow',
  'return', 'sealed', 'set', 'show', 'static', 'super', 'switch', 'sync', 'this', 'throw',
  'true', 'try', 'type', 'typedef', 'var', 'void', 'when', 'while', 'with', 'yield',
};

/// [name] made a valid Dart identifier: letters, digits and `_` only, not
/// starting with a digit (`1Azul` → `n1Azul`) and not a reserved word
/// (`default` → `defaultValue`).
String safeIdentifier(String name, {bool type = false}) {
  var s = asciiFold(name).replaceAll(RegExp(r'[^A-Za-z0-9_]'), '');
  if (s.isEmpty) return s;
  if (RegExp('^[0-9]').hasMatch(s)) s = '${type ? 'N' : 'n'}$s';
  if (_reserved.contains(s)) s = '${s}Value';
  return s;
}

/// Removes accents so names are valid Dart identifiers.
String asciiFold(String s) {
  final from = 'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇçÑñ';
  const to = 'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCcNn';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}
