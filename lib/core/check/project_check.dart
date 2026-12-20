import 'dart:io';

import 'package:path/path.dart' as p;

import '../edits/animation_codec.dart' show readAnimations;
import '../edits/app_button_codec.dart' show appButtonOfIcon;
import '../edits/placement.dart';
import 'accessibility.dart';
import '../model/loom_node.dart';
import '../parser/dart_parser.dart';
import '../project/android_signing.dart';
import '../theme/font_codec.dart' show readPubspecFonts;

import '../../app/i18n.dart';

/// `flutteryx-check`: tells whether pages and components open in the
/// Flutteryx visual editor, so an AI (or a person) editing the code by hand
/// can confirm the result stays editable. Pure Dart (no Flutter), so it
/// compiles to a console executable.

enum CheckLevel { error, warning, info }

class CheckIssue {
  const CheckIssue(this.file, this.line, this.level, this.message);
  final String file;
  final int line;
  final CheckLevel level;
  final String message;

  String format() {
    final l = switch (level) {
      CheckLevel.error => tr('erro'),
      CheckLevel.warning => tr('aviso'),
      CheckLevel.info => 'info',
    };
    return '$file:$line: $l: $message';
  }
}

class CheckReport {
  final issues = <CheckIssue>[];
  final pages = <String>[];
  final components = <String>[];
  var files = 0;

  int get errors => issues.where((i) => i.level == CheckLevel.error).length;
  int get warnings => issues.where((i) => i.level == CheckLevel.warning).length;

  /// 0 editable, 1 with warnings, 2 with errors.
  int get exitCode => errors > 0 ? 2 : (warnings > 0 ? 1 : 0);

  String summary() {
    final b = StringBuffer();
    for (final i in issues) {
      b.writeln(i.format());
    }
    if (issues.isNotEmpty) b.writeln();
    b.writeln(
      trf('{0} arquivo(s): {1} página(s), {2} componente(s); {3} erro(s), {4} aviso(s).', [
        files,
        pages.length,
        components.length,
        errors,
        warnings,
      ]),
    );
    b.write(
      exitCode == 0
          ? tr('OK: tudo abre no editor visual do Flutteryx.')
          : tr('Corrija os itens acima para que tudo continue editável no Flutteryx.'),
    );
    return b.toString();
  }
}

int _lineOf(String source, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < source.length; i++) {
    if (source.codeUnitAt(i) == 10) line++;
  }
  return line;
}

String _snippet(String s) {
  final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return one.length > 60 ? '${one.substring(0, 57)}...' : one;
}

/// Checks [sources] (relative path → text) of one project. [allSources]
/// (defaults to [sources]) gives the project's widget classes.
CheckReport checkSources(Map<String, String> sources, {Map<String, String>? allSources}) {
  final report = CheckReport();
  final names = <String>{
    for (final s in (allSources ?? sources).values) ...collectWidgetClassNames(s),
  };
  for (final e in sources.entries) {
    final rel = e.key;
    final src = e.value;
    report.files++;
    final parsed = parseDartFile(rel, src, projectWidgets: names);
    for (final err in parsed.syntaxErrors) {
      report.issues.add(CheckIssue(rel, _lineOf(src, err.offset), CheckLevel.error, err.message));
    }
    if (parsed.hasErrors) continue;
    // One color system: the theme colors (AppTheme.of(context)).
    final old = RegExp(r'\bAppColors\.\w+').firstMatch(src);
    if (old != null && !rel.replaceAll(r'\', '/').endsWith('theme/app_colors.dart')) {
      report.issues.add(
        CheckIssue(
          rel,
          _lineOf(src, old.start),
          CheckLevel.info,
          tr(
            'usa AppColors: use as cores do tema, AppTheme.of(context).<nome> '
            '(Tema › Converter para o tema faz isso no projeto todo).',
          ),
        ),
      );
    }
    // Languages on, but Flutter's own widget texts left out: the calendar and
    // pickers would stay in English whatever the language.
    final delegates = src.indexOf('AppTranslationsDelegate()');
    if (delegates >= 0 && !src.contains('GlobalMaterialLocalizations')) {
      report.issues.add(
        CheckIssue(
          rel,
          _lineOf(src, delegates),
          CheckLevel.warning,
          tr(
            'o app tem idiomas mas o MaterialApp não lista GlobalMaterialLocalizations.delegate: '
            'calendário e seletores de data ficam em inglês.',
          ),
        ),
      );
    }
    // The local database and the links work only when main() wires them.
    final file = rel.replaceAll(r'\', '/');
    if (file.endsWith('lib/main.dart') || file == 'main.dart') {
      final all = allSources ?? sources;
      bool has(String suffix) => all.keys.any((k) => k.replaceAll(r'\', '/').endsWith(suffix));
      if (has('local_db/local_db.dart') && !src.contains('LocalDb.init()')) {
        report.issues.add(
          CheckIssue(
            rel,
            1,
            CheckLevel.error,
            tr(
              'o projeto tem lib/local_db/local_db.dart mas main() não chama '
              '`await LocalDb.init();` antes do runApp: o banco local não abre.',
            ),
          ),
        );
      }
      if (has('lib/deep_links.dart') && !src.contains('deepLinkRoute')) {
        report.issues.add(
          CheckIssue(
            rel,
            1,
            CheckLevel.warning,
            tr(
              'o projeto tem lib/deep_links.dart mas o MaterialApp não tem `onGenerateRoute: '
              'deepLinkRoute`: os links diretos não abrem as páginas.',
            ),
          ),
        );
      }
    }
    // "Animar widget" plays an animation of this page that waits for an action.
    final played = RegExp(r"animationsMap\[\s*'(\w+)'\s*\]\s*!\s*\.\s*controller\b");
    final plays = played.allMatches(src).toList();
    if (plays.isNotEmpty) {
      final anims = readAnimations(src);
      for (final m in plays) {
        final a = anims[m[1]];
        if (a?.trigger == 'onActionTrigger') continue;
        report.issues.add(
          CheckIssue(
            rel,
            _lineOf(src, m.start),
            CheckLevel.warning,
            a == null
                ? trf('a ação anima "{0}", que não está no animationsMap desta página.', [m[1]])
                : trf(
                    'a ação anima "{0}", mas ela toca ao carregar a página: use `trigger: '
                    'AnimationTrigger.onActionTrigger` e `.animateOnActionTrigger(...)` no widget.',
                    [m[1]],
                  ),
          ),
        );
      }
    }
    for (final cls in parsed.classes) {
      final root = cls.root;
      if (root == null) {
        report.issues.add(
          CheckIssue(
            rel,
            _lineOf(src, cls.span.offset),
            CheckLevel.warning,
            trf(
              '{0}: o build não retorna um widget que o editor entenda (retorne a árvore de widgets direto: `return Scaffold(...)`).',
              [cls.name],
            ),
          ),
        );
        continue;
      }
      (cls.isPage ? report.pages : report.components).add(cls.name);
      // Pages and components are born complete (StatefulWidget + State).
      if (!cls.isStateful) {
        report.issues.add(
          CheckIssue(
            rel,
            _lineOf(src, cls.span.offset),
            CheckLevel.info,
            trf(
              '{0} é StatelessWidget: páginas e componentes do Flutteryx são StatefulWidget + State '
              '(o editor converte em Ações › Ao carregar › Converter em StatefulWidget).',
              [cls.name],
            ),
          ),
        );
      }
      // Accessibility and responsiveness hints (they never fail the check).
      for (final a in accessibilityIssues(root)) {
        report.issues.add(
          CheckIssue(
            rel,
            _lineOf(src, a.node.span.offset),
            CheckLevel.info,
            '${cls.name}: ${a.message}',
          ),
        );
      }
      for (final n in [root, ...root.descendants]) {
        final line = _lineOf(src, n.span.offset);
        // Placements that compile but break the layout when the app runs
        // (Expanded outside a Row/Column, Positioned outside a Stack…).
        if (n.kind == LoomNodeKind.widget) {
          var parent = n.parent;
          var slot = n.parentSlot;
          // Through `if` / `for` / `?:` to the widget that holds it.
          while (parent != null && parent.kind != LoomNodeKind.widget) {
            slot = parent.parentSlot;
            parent = parent.parent;
          }
          // (a Scaffold wrapped by GestureDetector / PopScope is how pages are written)
          final why = parent == null || slot == null || n.type == 'Scaffold'
              ? null
              : placementError(parent, slot, n.type);
          if (why != null) {
            report.issues.add(CheckIssue(rel, line, CheckLevel.warning, '${cls.name}: $why'));
          }
          // A list or field with no limit on a side it fills (ListView in a Row).
          final u = unboundedLayoutOf(n);
          if (u != null) {
            report.issues.add(
              CheckIssue(rel, line, CheckLevel.error, '${cls.name}: ${unboundedMessage(u)}'),
            );
          }
        }
        // A size on the button's Icon wins over the button's iconSize.
        if ((n.baseType == 'Icon' || n.baseType == 'FaIcon') &&
            n.props.containsKey('size') &&
            appButtonOfIcon(n) != null) {
          report.issues.add(
            CheckIssue(
              rel,
              line,
              CheckLevel.info,
              trf(
                '{0}: o ícone do AppButton tem `size:`; use `iconSize:` no AppButton para o painel do botão controlar o tamanho.',
                [cls.name],
              ),
            ),
          );
        }
        switch (n.kind) {
          case LoomNodeKind.helperCall:
            report.issues.add(
              CheckIssue(
                rel,
                line,
                CheckLevel.warning,
                trf(
                  '{0}: `{1}` é um método que monta widgets; no editor vira um bloco de código. Escreva os widgets direto no build ou crie um componente (classe em lib/components/).',
                  [cls.name, _snippet(n.span.of(src))],
                ),
              ),
            );
          // A variable (`child`, `widget.child`): the parent passes the widget.
          case LoomNodeKind.opaque
              when RegExp(r'^(widget!?\.)?[a-z_]\w*!?$').hasMatch(n.span.of(src).trim()):
            break;
          case LoomNodeKind.opaque:
            report.issues.add(
              CheckIssue(
                rel,
                line,
                CheckLevel.warning,
                trf(
                  '{0}: `{1}` não é um widget que o editor reconheça; aparece como bloco de código.',
                  [cls.name, _snippet(n.span.of(src))],
                ),
              ),
            );
          // A calendar or text field without its widget state: actions and
          // conditions can't read the day picked / the text typed.
          case LoomNodeKind.widget
              when (n.type == 'AppCalendar' && !n.props.containsKey('onChanged')) ||
                  ((n.type == 'TextField' || n.type == 'TextFormField') &&
                      !n.props.containsKey('controller')) ||
                  // A form without its key can't be validated by an action.
                  (n.type == 'Form' && !n.props.containsKey('key')):
            report.issues.add(
              CheckIssue(
                rel,
                line,
                CheckLevel.info,
                trf(
                  '{0}: `{1}` sem estado do widget (o valor não fica disponível para ações). '
                  'Crie-o como no .flutteryx/GUIDE.md (o Flutteryx também cria quando a IA termina).',
                  [cls.name, n.type],
                ),
              ),
            );
          case LoomNodeKind.widget ||
              LoomNodeKind.customWidget ||
              LoomNodeKind.conditional ||
              LoomNodeKind.loop:
            break;
        }
      }
    }
  }
  return report;
}

/// Dart files under [paths] (files or folders; default `lib`) of the
/// Flutter project that contains them.
CheckReport checkPaths(List<String> paths, {String? cwd}) {
  final base = cwd ?? Directory.current.path;
  final targets = paths.isEmpty ? ['lib'] : paths;
  final first = p.normalize(p.absolute(base, targets.first));
  var root = FileSystemEntity.isDirectorySync(first) ? first : p.dirname(first);
  while (!File(p.join(root, 'pubspec.yaml')).existsSync()) {
    final up = p.dirname(root);
    if (up == root) {
      root = base;
      break;
    }
    root = up;
  }
  Map<String, String> read(String dir) => {
    if (Directory(dir).existsSync())
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart'))
          p.relative(f.path, from: root).replaceAll(r'\', '/'): f.readAsStringSync(),
  };
  final all = read(p.join(root, 'lib'));
  final chosen = <String, String>{};
  for (final t in targets) {
    final abs = p.normalize(p.absolute(base, t));
    if (FileSystemEntity.isDirectorySync(abs)) {
      chosen.addAll(read(abs));
    } else if (File(abs).existsSync()) {
      chosen[p.relative(abs, from: root).replaceAll(r'\', '/')] = File(abs).readAsStringSync();
    } else {
      final r = CheckReport();
      r.issues.add(CheckIssue(t, 0, CheckLevel.error, tr('arquivo ou pasta não encontrado')));
      return r;
    }
  }
  // Generated by Flutteryx, not meant to be edited.
  chosen.remove('lib/flutteryx_animations.dart');
  final report = checkSources(chosen, allSources: all);
  // Android signing set up (key.properties) but the release build still
  // signs with the debug key: the stores refuse what it builds.
  final gradle = AndroidSigning.gradleRel(root);
  if (gradle != null &&
      AndroidSigning.read(root) != null &&
      !AndroidSigning.isWired(File(p.join(root, gradle)).readAsStringSync())) {
    report.issues.add(
      CheckIssue(
        gradle,
        0,
        CheckLevel.warning,
        tr(
          'android/key.properties existe, mas o buildTypes.release ainda assina com a chave de '
          'teste: use signingConfigs.release (Configurações do app › Build › Assinatura Android).',
        ),
      ),
    );
  }
  final pubspec = File(p.join(root, 'pubspec.yaml'));
  report.issues.addAll(checkIconFonts(all, pubspec.existsSync() ? pubspec.readAsStringSync() : ''));
  return report;
}

/// Icon font classes (Tema › Ícones: `lib/theme/icons/`, FlutterFlow's
/// `lib/flutter_flow/icons/` and `custom_icons.dart`) whose font family is
/// not declared in [pubspec]: their icons show as empty boxes.
List<CheckIssue> checkIconFonts(Map<String, String> sources, String pubspec) {
  final declared = {for (final f in readPubspecFonts(pubspec)) f.family};
  final out = <CheckIssue>[];
  for (final e in sources.entries) {
    final file = e.key.replaceAll(r'\', '/');
    final iconFile =
        file.contains('lib/theme/icons/') ||
        file.contains('lib/flutter_flow/icons/') ||
        file.endsWith('lib/flutter_flow/custom_icons.dart');
    if (!iconFile) continue;
    final families = <String>{
      for (final m in RegExp(
        r'''(?:fontFamily:\s*|_\w*[Ff]ont[Ff]am\w*\s*=\s*)['"]([^'"]+)['"]''',
      ).allMatches(e.value))
        m[1]!,
    };
    for (final f in families.difference(declared)) {
      out.add(
        CheckIssue(
          e.key,
          0,
          CheckLevel.warning,
          trf(
            'a fonte de ícones {0} não está em pubspec.yaml (flutter: fonts:): os ícones aparecem '
            'como quadrados. Adicione a fonte por Tema › Ícones.',
            [f],
          ),
        ),
      );
    }
  }
  return out;
}
