import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../editor/editor_controller.dart';
import '../settings/settings_controller.dart';
import 'ai_controller.dart';
import 'ai_page.dart' show formatUsd;

/// "IA terminou" in the corner when a task ends (or waits for approval)
/// while another tab is open. Off in Configurações › IA.
class AiFinishNotice extends ConsumerStatefulWidget {
  const AiFinishNotice({super.key});

  @override
  ConsumerState<AiFinishNotice> createState() => _AiFinishNoticeState();
}

class _AiFinishNoticeState extends ConsumerState<AiFinishNotice> {
  AiStatus? _shown;
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  bool get _away =>
      ref.read(editorProvider).view != EditorView.ai && ref.read(settingsProvider).aiNotify;

  void _show(AiStatus s, {bool stay = false}) {
    _hide?.cancel();
    setState(() => _shown = s);
    if (stay) return;
    _hide = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _shown = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(aiProvider.select((s) => s.finishCount), (_, _) {
      final s = ref.read(aiProvider).status;
      if (_away && s != AiStatus.stopped) _show(s);
    });
    ref.listen(aiProvider.select((s) => s.status == AiStatus.waiting), (_, waiting) {
      if (waiting && _away) {
        _show(AiStatus.waiting, stay: true);
      } else if (!waiting && _shown == AiStatus.waiting) {
        setState(() => _shown = null);
      }
    });
    ref.listen(editorProvider.select((s) => s.view), (_, v) {
      if (v == EditorView.ai && _shown != null) setState(() => _shown = null);
    });
    final shown = _shown;
    if (shown == null) return const SizedBox.shrink();

    final c = LoomColors.of(context);
    final cost = ref.read(aiProvider).lastCost;
    final (color, text) = switch (shown) {
      AiStatus.waiting => (Loom.warning, tr('A IA precisa da sua aprovação')),
      AiStatus.failed => (Loom.error, tr('A IA parou com um problema')),
      _ => (Loom.success, tr('A IA terminou')),
    };
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 340,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: c.surface2,
          border: Border.all(color: c.borderStrong),
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [
            BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6)),
          ],
        ),
        child: Row(
          children: [
            StatusDot(color: color, size: 8),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    style: TextStyle(color: c.textStrong, fontWeight: FontWeight.w500),
                  ),
                  if (shown != AiStatus.waiting && cost != null && cost > 0)
                    Text(formatUsd(cost), style: monoStyle(size: 11, color: c.accent)),
                ],
              ),
            ),
            FilledButton(
              onPressed: () {
                setState(() => _shown = null);
                ref.read(editorProvider.notifier).setView(EditorView.ai);
              },
              child: Text(tr('Ver')),
            ),
            IconButton(
              tooltip: tr('Fechar'),
              onPressed: () => setState(() => _shown = null),
              icon: const Icon(TablerIcons.x, size: 14),
            ),
          ],
        ),
      ),
    );
  }
}
