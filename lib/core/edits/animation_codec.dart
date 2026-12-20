import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../model/loom_node.dart' show SourceSpan;
import 'source_edit.dart';

import '../../app/i18n.dart';

/// One argument of an effect (`delay: 250.0.ms`), with its span.
class AnimArg {
  const AnimArg(this.source, this.span);
  final String source;
  final SourceSpan span;
}

/// `FadeEffect(curve: …, delay: 250.0.ms, duration: 400.0.ms, begin: 0.0, end: 1.0)`.
class AnimEffect {
  const AnimEffect(this.type, this.args);

  /// `FadeEffect`, `MoveEffect`, `ScaleEffect`…
  final String type;
  final Map<String, AnimArg> args;

  String get label => effectLabels[type] ?? type.replaceAll('Effect', '');
}

/// An entry of FlutterFlow's `animationsMap`.
class AnimInfo {
  const AnimInfo(this.key, this.trigger, this.effects, {this.loop = false, this.reverse = false});
  final String key;

  /// Plays again and again (`loop: true`); with [reverse] it goes back and
  /// forth instead of jumping to the start.
  final bool loop;
  final bool reverse;

  /// `onPageLoad` / `onActionTrigger`.
  final String trigger;
  final List<AnimEffect> effects;

  String get triggerLabel => switch (trigger) {
    'onPageLoad' => tr('Ao carregar a página'),
    'onActionTrigger' => tr('Por gatilho de ação'),
    _ => trigger,
  };
}

final effectLabels = {
  'FadeEffect': tr('Fade (opacidade)'),
  'MoveEffect': tr('Mover'),
  'ScaleEffect': tr('Escala'),
  'ShimmerEffect': tr('Brilho (shimmer)'),
  'BlurEffect': tr('Desfoque'),
  'RotateEffect': tr('Girar'),
  'VisibilityEffect': tr('Visibilidade'),
  'SaturateEffect': tr('Saturação'),
  'TintEffect': tr('Tingir'),
  'ShakeEffect': tr('Tremer'),
  'FlipEffect': tr('Virar'),
};

/// Reads the `animationsMap` entries of [source] (`addAll({...})` or the
/// map literal it is initialised with).
Map<String, AnimInfo> readAnimations(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final v = _MapFinder();
  unit.accept(v);
  final out = <String, AnimInfo>{};
  for (final map in v.maps) {
    for (final el in map.elements) {
      if (el is! MapLiteralEntry) continue;
      final k = el.key;
      if (k is! SimpleStringLiteral) continue;
      final info = _info(el.value, source);
      if (info != null) {
        out[k.value] = AnimInfo(k.value, info.$1, info.$2, loop: info.$3, reverse: info.$4);
      }
    }
  }
  return out;
}

(String, List<AnimEffect>, bool, bool)? _info(Expression e, String source) {
  final args = switch (e) {
    InstanceCreationExpression() => e.argumentList,
    MethodInvocation() when e.methodName.name == 'AnimationInfo' => e.argumentList,
    _ => null,
  };
  if (args == null) return null;
  String trigger = '';
  var loop = false, reverse = false;
  final effects = <AnimEffect>[];
  for (final a in args.arguments) {
    if (a is! NamedArgument) continue;
    final x = a.argumentExpression;
    if (a.name.lexeme == 'loop') {
      loop = x.toSource() == 'true';
    } else if (a.name.lexeme == 'reverse') {
      reverse = x.toSource() == 'true';
    } else if (a.name.lexeme == 'trigger') {
      trigger = x.toSource().split('.').last;
    } else if (a.name.lexeme == 'effectsBuilder' && x is FunctionExpression) {
      final body = x.body;
      final list = body is ExpressionFunctionBody ? body.expression : null;
      if (list is! ListLiteral) continue;
      for (final item in list.elements) {
        final (type, eargs) = switch (item) {
          InstanceCreationExpression() => (
            item.constructorName.type.name.lexeme,
            item.argumentList,
          ),
          MethodInvocation() => (item.methodName.name, item.argumentList),
          _ => ('', null),
        };
        if (eargs == null) continue;
        effects.add(
          AnimEffect(type, {
            for (final ea in eargs.arguments)
              if (ea is NamedArgument)
                ea.name.lexeme: AnimArg(
                  source.substring(ea.argumentExpression.offset, ea.argumentExpression.end),
                  SourceSpan(ea.argumentExpression.offset, ea.argumentExpression.length),
                ),
          }),
        );
      }
    }
  }
  return (trigger, effects, loop, reverse);
}

class _MapFinder extends RecursiveAstVisitor<void> {
  final maps = <SetOrMapLiteral>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'addAll' && node.target?.toSource() == 'animationsMap') {
      final a = node.argumentList.arguments.firstOrNull?.argumentExpression;
      if (a is SetOrMapLiteral) maps.add(a);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final init = node.initializer;
    if (node.name.lexeme == 'animationsMap' && init is SetOrMapLiteral) maps.add(init);
    super.visitVariableDeclaration(node);
  }
}

/// `250.0.ms` → `250`; null when it is not a plain duration literal.
num? msOf(String source) {
  final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*\.ms\s*$').firstMatch(source);
  if (m == null) return null;
  final v = double.parse(m.group(1)!);
  return v == v.roundToDouble() ? v.round() : v;
}

/// `300` → `300.0.ms` (FlutterFlow's style).
String msSource(num v) => '${v.toDouble()}.ms';

/// Replaces argument [arg] of effect [effect] of animation [key].
String setAnimationArg(String source, String key, int effect, String arg, String value) {
  final info = readAnimations(source)[key];
  final a = info == null || effect >= info.effects.length ? null : info.effects[effect].args[arg];
  if (a == null) return source;
  return applyEdits(source, [SourceEdit(a.span.offset, a.span.length, value)]).$1;
}

/// Sets `loop:` / `reverse:` of animation [key] (`AnimationInfo(trigger: …,
/// loop: true, reverse: true, …)`); a false value is removed.
String setAnimationRepeat(String source, String key, {required bool loop, required bool reverse}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final finder = _MapFinder();
  unit.accept(finder);
  for (final map in finder.maps) {
    for (final el in map.elements) {
      if (el is! MapLiteralEntry) continue;
      final k = el.key;
      if (k is! SimpleStringLiteral || k.value != key) continue;
      final v = el.value;
      final args = switch (v) {
        InstanceCreationExpression() => v.argumentList,
        MethodInvocation() => v.argumentList,
        _ => null,
      };
      if (args == null) return source;
      final edits = <SourceEdit>[];
      final named = args.arguments.whereType<NamedArgument>();
      for (final (name, on) in [('loop', loop), ('reverse', loop && reverse)]) {
        final old = named.where((a) => a.name.lexeme == name).firstOrNull;
        if (old != null) {
          var end = old.end;
          if (old.endToken.next?.lexeme == ',') end = old.endToken.next!.end;
          edits.add(SourceEdit(old.offset, end - old.offset, on ? '$name: true,' : ''));
        } else if (on) {
          edits.add(SourceEdit.insert(args.leftParenthesis.end, '$name: true, '));
        }
      }
      return applyEdits(source, edits).$1;
    }
  }
  return source;
}

/// Animations offered by "+ Adicionar animação": id → label. The last ones
/// repeat (`loop: true`), as attention effects do.
final newAnimationKinds = {
  'fade': tr('Fade (opacidade)'),
  'slide': tr('Deslizar de baixo'),
  'scale': tr('Escala'),
  'fadeUp': tr('Surgir de baixo'),
  'pop': tr('Entrada elástica'),
  'pulse': tr('Pulsar (repete)'),
  'blink': tr('Piscar (repete)'),
  'spin': tr('Girar sem parar'),
  'shake': tr('Tremer (repete)'),
};

/// `loop` / `reverse` of a new [kind] animation.
(bool, bool) newAnimationRepeat(String kind) => switch (kind) {
  'pulse' || 'blink' => (true, true),
  'spin' || 'shake' => (true, false),
  _ => (false, false),
};

/// "Itens em sequência": each child of a Row/Column/Wrap comes in
/// ([newEffectSource] `fadeUp`) this much later than the one before.
const staggerStepMs = 80;

/// The effect list of a new [kind] animation (600 ms, like the defaults of
/// the visual editors), starting after [delayMs].
String newEffectSource(String kind, {int delayMs = 0}) => switch (kind) {
  'fadeUp' =>
    'FadeEffect(curve: Curves.easeOutCubic, delay: ${delayMs.toDouble()}.ms, duration: 500.0.ms, '
        'begin: 0.0, end: 1.0), '
        'MoveEffect(curve: Curves.easeOutCubic, delay: ${delayMs.toDouble()}.ms, '
        'duration: 500.0.ms, begin: Offset(0.0, 24.0), end: Offset(0.0, 0.0))',
  'pop' =>
    'FadeEffect(curve: Curves.easeOut, delay: ${delayMs.toDouble()}.ms, duration: 300.0.ms, '
        'begin: 0.0, end: 1.0), '
        'ScaleEffect(curve: Curves.elasticOut, delay: ${delayMs.toDouble()}.ms, '
        'duration: 700.0.ms, begin: Offset(0.6, 0.6), end: Offset(1.0, 1.0))',
  'pulse' =>
    'ScaleEffect(curve: Curves.easeInOut, delay: 0.0.ms, duration: 800.0.ms, '
        'begin: Offset(1.0, 1.0), end: Offset(1.08, 1.08))',
  'blink' =>
    'FadeEffect(curve: Curves.easeInOut, delay: 0.0.ms, duration: 700.0.ms, '
        'begin: 1.0, end: 0.3)',
  'spin' =>
    'RotateEffect(curve: Curves.linear, delay: 0.0.ms, duration: 1200.0.ms, '
        'begin: 0.0, end: 1.0)',
  'shake' =>
    'ShakeEffect(curve: Curves.easeInOut, delay: 1000.0.ms, duration: 600.0.ms, '
        'hz: 4.0, offset: Offset(0.0, 0.0), rotation: 0.087)',
  'slide' =>
    'MoveEffect(curve: Curves.easeInOut, delay: 0.0.ms, duration: 600.0.ms, '
        'begin: Offset(0.0, 30.0), end: Offset(0.0, 0.0))',
  'scale' =>
    'ScaleEffect(curve: Curves.easeInOut, delay: 0.0.ms, duration: 600.0.ms, '
        'begin: Offset(0.8, 0.8), end: Offset(1.0, 1.0))',
  _ =>
    'FadeEffect(curve: Curves.easeInOut, delay: 0.0.ms, duration: 600.0.ms, '
        'begin: 0.0, end: 1.0)',
};

/// A free `animationsMap` key for a widget of [type] (`containerOnPageLoadAnimation2`).
String newAnimationKey(String source, String type) {
  final base = type.split('.').first;
  final name = '${base[0].toLowerCase()}${base.substring(1)}OnPageLoadAnimation';
  final used = readAnimations(source).keys.toSet();
  if (!used.contains(name)) return name;
  var i = 2;
  while (used.contains('$name$i')) {
    i++;
  }
  return '$name$i';
}

/// Edits that add an on-load animation [key] with [effects] to the widget
/// ending at [nodeEnd], inside State class [stateClass]: the entry in
/// `animationsMap` (created when missing) and
/// `.animateOnPageLoad(animationsMap['key']!)` after the widget. Null when
/// the State class is not found.
List<SourceEdit>? addAnimationEdits(
  String source,
  String stateClass,
  int nodeEnd,
  String key,
  String effects, {
  bool loop = false,
  bool reverse = false,
}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final cls = unit.declarations
      .whereType<ClassDeclaration>()
      .where((c) => c.namePart.typeName.lexeme == stateClass)
      .firstOrNull;
  if (cls == null) return null;
  final entry =
      "'$key': AnimationInfo(trigger: AnimationTrigger.onPageLoad, "
      '${loop ? 'loop: true, ' : ''}${loop && reverse ? 'reverse: true, ' : ''}'
      'effectsBuilder: () => [$effects],)';
  final finder = _MapFinder();
  cls.accept(finder);
  final edits = <SourceEdit>[];
  final map = finder.maps.lastOrNull;
  if (map != null) {
    final last = map.elements.lastOrNull;
    final comma = last == null || last.endToken.next?.lexeme == ',' ? '' : ', ';
    edits.add(SourceEdit.insert(map.rightBracket.offset, '$comma$entry,'));
  } else {
    final at = (cls.body as BlockClassBody).leftBracket.end;
    edits.add(
      SourceEdit.insert(at, '\n  final animationsMap = <String, AnimationInfo>{$entry,};\n'),
    );
  }
  edits.add(SourceEdit.insert(nodeEnd, ".animateOnPageLoad(animationsMap['$key']!)"));
  return edits;
}

/// `.animateOnPageLoad(animationsMap['key']!)` / `.animateOnActionTrigger(…)`
/// on a widget (FlutterFlow may add `, hasBeenTriggered: x`).
RegExp _wiring(String key) => RegExp(
  r"\s*\.\s*(animateOnPageLoad|animateOnActionTrigger)\(\s*animationsMap\[\s*'" +
      RegExp.escape(key) +
      r"'\s*\]\s*!\s*(?:,[^()]*)?\)",
);

/// "Animar widget" statements that play animation [key] in an action
/// (`await animationsMap['key']!.controller.forward(from: 0.0);`).
RegExp actionAnimationStatements(String key) => RegExp(
  r"[ \t]*(?:await\s+)?animationsMap\[\s*'" +
      RegExp.escape(key) +
      r"'\s*\]\s*!\s*\.\s*controller\s*\.\s*\w+\([^;]*\)\s*;[ \t]*(?:\r?\n)?",
);

/// The animation's `AnimationInfo(...)` arguments, or null.
ArgumentList? _infoArgs(CompilationUnit unit, String key) {
  final finder = _MapFinder();
  unit.accept(finder);
  for (final map in finder.maps) {
    for (final el in map.elements) {
      if (el is! MapLiteralEntry) continue;
      final k = el.key;
      if (k is! SimpleStringLiteral || k.value != key) continue;
      final v = el.value;
      return switch (v) {
        InstanceCreationExpression() => v.argumentList,
        MethodInvocation() => v.argumentList,
        _ => null,
      };
    }
  }
  return null;
}

/// [source] with animation [key] played when the page loads or, with
/// [action], by the "Animar widget" action block: the `trigger:` of its
/// `animationsMap` entry and the widget's `.animateOnPageLoad(...)` /
/// `.animateOnActionTrigger(...)` in [nodeSpan]. An animation played by an
/// action doesn't repeat by itself (the block has "Repetir sem parar").
String setAnimationTrigger(String source, SourceSpan nodeSpan, String key, {required bool action}) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final args = _infoArgs(unit, key);
  if (args == null) return source;
  final edits = <SourceEdit>[];
  final trigger = args.arguments
      .whereType<NamedArgument>()
      .where((a) => a.name.lexeme == 'trigger')
      .firstOrNull
      ?.argumentExpression;
  final want = 'AnimationTrigger.${action ? 'onActionTrigger' : 'onPageLoad'}';
  if (trigger != null && trigger.toSource() != want) {
    edits.add(SourceEdit(trigger.offset, trigger.length, want));
  }
  final m = _wiring(key).allMatches(nodeSpan.of(source)).lastOrNull;
  if (m != null) {
    final name = m.group(1)!;
    final at = nodeSpan.offset + m.start + m.group(0)!.indexOf(name);
    final next = action ? 'animateOnActionTrigger' : 'animateOnPageLoad';
    if (name != next) edits.add(SourceEdit(at, name.length, next));
  }
  final out = applyEdits(source, edits).$1;
  // (found by its key, wherever the edits above moved it)
  return action ? setAnimationRepeat(out, key, loop: false, reverse: false) : out;
}

/// FlutterFlow plays an "on action" animation through a controller made in
/// the State's `initState` (`setupAnimations(...)`), which needs the State
/// to be a `TickerProviderStateMixin`. [source] with both in [stateClass]
/// (unchanged when they are there already).
String ensureFlutterFlowActionAnimations(String source, String stateClass) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final cls = unit.declarations
      .whereType<ClassDeclaration>()
      .where((c) => c.namePart.typeName.lexeme == stateClass)
      .firstOrNull;
  final body = cls?.body;
  if (cls == null || body is! BlockClassBody) return source;
  final edits = <SourceEdit>[];
  final mixins = cls.withClause?.mixinTypes ?? const <NamedType>[];
  if (!mixins.any((t) => t.name.lexeme == 'TickerProviderStateMixin')) {
    final single = mixins.where((t) => t.name.lexeme == 'SingleTickerProviderStateMixin');
    if (single.isNotEmpty) {
      // One ticker is not enough for several controllers.
      edits.add(SourceEdit(single.first.offset, single.first.length, 'TickerProviderStateMixin'));
    } else if (mixins.isNotEmpty) {
      edits.add(SourceEdit.insert(mixins.last.end, ', TickerProviderStateMixin'));
    } else {
      final after = cls.extendsClause?.end;
      if (after == null) return source;
      edits.add(SourceEdit.insert(after, ' with TickerProviderStateMixin'));
    }
  }
  if (!body.toSource().contains('setupAnimations(')) {
    const setup =
        'setupAnimations(animationsMap.values.where((anim) => '
        'anim.trigger == AnimationTrigger.onActionTrigger || !anim.applyInitialState), this,);';
    final init = body.members
        .whereType<MethodDeclaration>()
        .where((m) => m.name.lexeme == 'initState' && m.body is BlockFunctionBody)
        .firstOrNull;
    if (init != null) {
      final block = (init.body as BlockFunctionBody).block;
      edits.add(SourceEdit.insert(block.rightBracket.offset, '\n    $setup\n  '));
    } else {
      edits.add(
        SourceEdit.insert(
          body.leftBracket.end,
          '\n  @override\n  void initState() {\n    super.initState();\n    $setup\n  }\n',
        ),
      );
    }
  }
  return applyEdits(source, edits).$1;
}

/// Edits that remove animation [key]: its `.animateOnPageLoad(...)` call on
/// the widget in [nodeSpan], its `animationsMap` entry and the "Animar
/// widget" action statements that play it.
List<SourceEdit> removeAnimationEdits(String source, SourceSpan nodeSpan, String key) {
  final edits = <SourceEdit>[];
  final inNode = nodeSpan.of(source);
  final m = _wiring(key).allMatches(inNode).lastOrNull;
  if (m != null) {
    edits.add(SourceEdit(nodeSpan.offset + m.start, m.end - m.start, ''));
  }
  for (final s in actionAnimationStatements(key).allMatches(source)) {
    // (one inside the widget's own call is already gone with it)
    if (m != null && s.start >= nodeSpan.offset + m.start && s.end <= nodeSpan.offset + m.end) {
      continue;
    }
    edits.add(SourceEdit(s.start, s.end - s.start, ''));
  }
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final finder = _MapFinder();
  unit.accept(finder);
  for (final map in finder.maps) {
    for (final el in map.elements) {
      if (el is MapLiteralEntry && el.key is SimpleStringLiteral) {
        if ((el.key as SimpleStringLiteral).value != key) continue;
        var end = el.end;
        final next = el.endToken.next;
        if (next?.lexeme == ',') end = next!.end;
        edits.add(SourceEdit(el.offset, end - el.offset, ''));
      }
    }
  }
  return edits;
}
