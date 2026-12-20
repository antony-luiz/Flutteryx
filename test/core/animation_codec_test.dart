import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/animation_codec.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

const _src = '''
import 'package:flutter/material.dart';

class CardWidget extends StatefulWidget {
  const CardWidget({super.key});
  @override
  State<CardWidget> createState() => _CardWidgetState();
}

class _CardWidgetState extends State<CardWidget> with TickerProviderStateMixin {
  final animationsMap = <String, AnimationInfo>{};

  @override
  void initState() {
    super.initState();
    animationsMap.addAll({
      'containerOnPageLoadAnimation': AnimationInfo(
        trigger: AnimationTrigger.onPageLoad,
        effectsBuilder: () => [
          FadeEffect(
            curve: Curves.easeInOut,
            delay: 250.0.ms,
            duration: 400.0.ms,
            begin: 0.075,
            end: 1.0,
          ),
          MoveEffect(
            curve: Curves.easeInOut,
            delay: 0.0.ms,
            duration: 600.0.ms,
            begin: Offset(0.0, 30.0),
            end: Offset(0.0, 0.0),
          ),
        ],
      ),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 100,
    ).animateOnPageLoad(animationsMap['containerOnPageLoadAnimation']!);
  }
}
''';

void main() {
  test('reads animationsMap and edits an effect argument', () {
    final anims = readAnimations(_src);
    final a = anims['containerOnPageLoadAnimation']!;
    expect(a.trigger, 'onPageLoad');
    expect(a.effects.map((e) => e.type), ['FadeEffect', 'MoveEffect']);
    expect(msOf(a.effects.first.args['delay']!.source), 250);
    expect(a.effects.first.args['begin']!.source, '0.075');
    expect(a.effects[1].args['begin']!.source, 'Offset(0.0, 30.0)');

    final out = setAnimationArg(_src, 'containerOnPageLoadAnimation', 0, 'duration', msSource(800));
    expect(out, contains('duration: 800.0.ms'));
    expect(readAnimations(out)['containerOnPageLoadAnimation']!.effects.length, 2);
  });

  test('repeat: loop and reverse are read, set and removed', () {
    const key = 'containerOnPageLoadAnimation';
    expect(readAnimations(_src)[key]!.loop, isFalse);
    var out = setAnimationRepeat(_src, key, loop: true, reverse: true);
    expect(out, contains('loop: true, '));
    var a = readAnimations(out)[key]!;
    expect((a.loop, a.reverse), (true, true));
    expect(a.effects.length, 2);
    out = setAnimationRepeat(out, key, loop: true, reverse: false);
    a = readAnimations(out)[key]!;
    expect((a.loop, a.reverse), (true, false));
    out = setAnimationRepeat(out, key, loop: false, reverse: false);
    expect(out, isNot(contains('loop:')));
    expect(readAnimations(out)[key]!.effects.length, 2);
    // Every new kind has effects; the attention ones repeat.
    for (final k in newAnimationKinds.keys) {
      expect(newEffectSource(k), endsWith(')'));
    }
    expect(newAnimationRepeat('pulse'), (true, true));
    expect(newAnimationRepeat('fade'), (false, false));
  });

  test('the animated widget node knows its animation', () {
    final f = parseDartFile('C:/x/card_widget.dart', _src);
    final root = f.classes.single.root!;
    expect(root.type, 'Container');
    expect(root.animations.single.trigger, 'animateOnPageLoad');
    expect(root.animations.single.key, 'containerOnPageLoadAnimation');
  });
}
