import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/edits/animation_codec.dart';
import '../../core/model/loom_node.dart';
import '../editor/editor_controller.dart';
import '../editor/widgets.dart';

import '../../app/i18n.dart';

/// Animations of the selected widget (`animationsMap` entries it is wired
/// to with `.animateOnPageLoad(...)`): effects with their timing, editable
/// in place; "+ Adicionar animação" adds one to any widget.
class AnimationsPanel extends ConsumerWidget {
  const AnimationsPanel({super.key, required this.node});
  final LoomNode node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(editorProvider.select((s) => s.revision));
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final all = ctrl.currentAnimations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in node.animations) ...[
          if (a.key == null || all[a.key] == null)
            Text(
              a.trigger == 'animateOnPageLoad'
                  ? tr('Ao carregar a página')
                  : tr('Por gatilho de ação'),
              style: TextStyle(color: c.textMuted),
            )
          else
            _AnimationCard(
              info: all[a.key]!,
              onRemove: a.trigger == 'animateOnPageLoad' || a.trigger == 'animateOnActionTrigger'
                  ? () => ctrl.removeAnimation(node.id, a.key!)
                  : null,
              onTrigger: a.trigger == 'animateOnPageLoad' || a.trigger == 'animateOnActionTrigger'
                  ? (action) => ctrl.setAnimationTrigger(node.id, a.key!, action: action)
                  : null,
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<String>(
            popUpAnimationStyle: LoomMotion.popupStyle,
            tooltip: tr('Adicionar animação'),
            position: PopupMenuPosition.under,
            onSelected: (kind) => kind == _stagger
                ? ctrl.addStaggeredAnimation(node.id)
                : ctrl.addAnimation(node.id, kind),
            itemBuilder: (_) => [
              for (final e in newAnimationKinds.entries)
                PopupMenuItem(value: e.key, height: 32, child: Text(e.value)),
              // A Row/Column/Wrap: its children come in one after the other.
              if (ctrl.staggerChildren(node.id).length > 1)
                PopupMenuItem(
                  value: _stagger,
                  height: 32,
                  child: Text(tr('Itens em sequência (um após o outro)')),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(tr('+ Adicionar animação'), style: TextStyle(color: c.text2)),
            ),
          ),
        ),
      ],
    );
  }
}

/// Menu value of "Itens em sequência".
const _stagger = 'stagger';

class _AnimationCard extends ConsumerWidget {
  const _AnimationCard({required this.info, this.onRemove, this.onTrigger});
  final AnimInfo info;
  final VoidCallback? onRemove;

  /// Plays it on page load (false) or from an action (true).
  final ValueChanged<bool>? onTrigger;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final action = info.trigger == 'onActionTrigger';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(TablerIcons.player_play, size: 15, color: c.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(info.triggerLabel, style: const TextStyle(fontWeight: FontWeight.w500)),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: tr('Remover animação'),
                  iconSize: 15,
                  visualDensity: VisualDensity.compact,
                  onPressed: onRemove,
                  icon: const Icon(TablerIcons.x),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 21, bottom: 6),
            child: Text(info.key, style: monoStyle(size: 10.5, color: c.textDim)),
          ),
          if (onTrigger != null)
            FieldRow(
              label: tr('Quando tocar'),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Segmented<bool>(
                  value: action,
                  onChanged: onTrigger!,
                  items: [
                    Segment(
                      false,
                      Text(tr('Ao carregar')),
                      tooltip: tr('Toca quando a página abre.'),
                    ),
                    Segment(
                      true,
                      Text(tr('Por ação')),
                      tooltip: tr('Toca quando uma ação manda (bloco "Animar widget").'),
                    ),
                  ],
                ),
              ),
            ),
          if (action)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                tr(
                  'Toque, repita ou pare esta animação com o bloco "Animar widget" no fluxo de '
                  'ações (aba Ações) de um botão ou de outro evento.',
                ),
                style: TextStyle(fontSize: 11.5, color: c.textMuted),
              ),
            ),
          // Repeating: attention effects (pulse, blink) play non-stop.
          if (!action)
            Tooltip(
              message: tr('Toca a animação sem parar, enquanto o widget estiver na tela.'),
              child: FieldRow(
                label: tr('Repetir'),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: LoomSwitch(
                    value: info.loop,
                    onChanged: (v) =>
                        ctrl.setAnimationRepeat(info.key, loop: v, reverse: info.reverse),
                  ),
                ),
              ),
            ),
          if (info.loop && !action)
            Tooltip(
              message: tr('Volta ao início de forma suave em vez de recomeçar de uma vez.'),
              child: FieldRow(
                label: tr('Ir e voltar'),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: LoomSwitch(
                    value: info.reverse,
                    onChanged: (v) => ctrl.setAnimationRepeat(info.key, loop: true, reverse: v),
                  ),
                ),
              ),
            ),
          for (var i = 0; i < info.effects.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: LoomCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      info.effects[i].label,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                    if (info.effects[i].args['curve'] != null)
                      Text(
                        _curve(info.effects[i].args['curve']!.source),
                        style: TextStyle(fontSize: 12, color: c.textMuted),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _msField(
                          context,
                          ctrl,
                          i,
                          'duration',
                          TablerIcons.clock_hour_4,
                          tr('Duração'),
                        ),
                        const SizedBox(width: 8),
                        _msField(context, ctrl, i, 'delay', TablerIcons.hourglass, tr('Atraso')),
                      ],
                    ),
                    for (final arg in const ['begin', 'end'])
                      if (info.effects[i].args[arg] != null)
                        FieldRow(
                          label: arg == 'begin' ? tr('Inicial') : tr('Final'),
                          labelWidth: 56,
                          child: SyncedTextField(
                            key: ValueKey('${info.key}:$i:$arg'),
                            value: info.effects[i].args[arg]!.source,
                            monospace: true,
                            onChanged: (t) {
                              if (t.trim().isNotEmpty) {
                                ctrl.setAnimationArg(info.key, i, arg, t.trim());
                              }
                            },
                          ),
                        ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  static String _curve(String src) {
    final name = src.split('.').last;
    return '${name[0].toUpperCase()}${name.substring(1)}'.replaceAllMapped(
      RegExp('([a-z])([A-Z])'),
      (m) => '${m[1]} ${m[2]}',
    );
  }

  Widget _msField(
    BuildContext context,
    EditorController ctrl,
    int effect,
    String arg,
    IconData icon,
    String tip,
  ) {
    final c = LoomColors.of(context);
    final a = info.effects[effect].args[arg];
    final ms = a == null ? null : msOf(a.source);
    return Expanded(
      child: Tooltip(
        message: '$tip (ms)',
        child: Row(
          children: [
            Icon(icon, size: 14, color: c.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: a == null || ms == null
                  ? Text(a?.source ?? '—', style: monoStyle(size: 12, color: c.textMuted))
                  : NumberField(
                      key: ValueKey('${info.key}:$effect:$arg'),
                      value: ms,
                      onChanged: (v) {
                        if (v != null && v >= 0) {
                          ctrl.setAnimationArg(info.key, effect, arg, msSource(v));
                        }
                      },
                    ),
            ),
            const SizedBox(width: 4),
            Text('ms', style: monoStyle(size: 11, color: c.textDim)),
          ],
        ),
      ),
    );
  }
}
