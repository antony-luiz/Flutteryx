import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/android_signing.dart';
import '../console/terminal_balloon.dart';
import 'editor_controller.dart';
import 'run_controller.dart';

/// "Build gerado" in the corner when a build ends, with "Ver" opening the
/// folder it was written to (or the console when it failed).
class BuildFinishNotice extends ConsumerStatefulWidget {
  const BuildFinishNotice({super.key});

  @override
  ConsumerState<BuildFinishNotice> createState() => _BuildFinishNoticeState();
}

class _BuildFinishNoticeState extends ConsumerState<BuildFinishNotice> {
  bool _shown = false;
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  static String _target(String? t) => switch (t) {
    'apk' => 'APK',
    'appbundle' => 'App Bundle (AAB)',
    'windows' => 'Windows',
    'web' => 'Web',
    _ => t ?? '',
  };

  @override
  Widget build(BuildContext context) {
    ref.listen(runProvider.select((s) => s.buildCount), (_, _) {
      _hide?.cancel();
      setState(() => _shown = true);
      _hide = Timer(const Duration(seconds: 30), () {
        if (mounted) setState(() => _shown = false);
      });
    });
    if (!_shown) return const SizedBox.shrink();
    final run = ref.read(runProvider);
    final c = LoomColors.of(context);
    final ok = run.lastBuildOk;
    final root = ref.read(editorProvider).root;
    // An Android release build signed with the debug key: the stores refuse it.
    final debugKey =
        ok &&
        root != null &&
        (run.lastBuildTarget == 'apk' || run.lastBuildTarget == 'appbundle') &&
        AndroidSigning.state(root) != SigningState.ready;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 360,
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
            StatusDot(color: ok ? Loom.success : Loom.error, size: 8),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ok
                        ? trf('Build {0} gerado', [_target(run.lastBuildTarget)])
                        : trf('O build {0} falhou', [_target(run.lastBuildTarget)]),
                    style: TextStyle(color: c.textStrong, fontWeight: FontWeight.w500),
                  ),
                  if (ok && run.lastBuildDir != null)
                    Text(
                      run.lastBuildDir!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(size: 10.5, color: c.textMuted),
                    )
                  else if (!ok)
                    Text(
                      tr('Veja o erro no console.'),
                      style: TextStyle(fontSize: 11.5, color: c.textMuted),
                    ),
                  if (debugKey)
                    InkWell(
                      onTap: () {
                        setState(() => _shown = false);
                        appSettingsSectionRequest.value = 'build';
                        ref.read(editorProvider.notifier).setView(EditorView.appSettings);
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          tr('Com a chave de teste: a Play Store recusa. Assinar…'),
                          style: const TextStyle(fontSize: 11.5, color: Loom.warning),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            FilledButton(
              onPressed: () {
                setState(() => _shown = false);
                if (ok) {
                  ref.read(runProvider.notifier).openBuildFolder();
                } else {
                  // The "Saída" tab, where the build wrote its error.
                  ref.read(terminalBalloonProvider).show(TerminalTab.output);
                }
              },
              child: Text(tr('Ver')),
            ),
            IconButton(
              tooltip: tr('Fechar'),
              onPressed: () => setState(() => _shown = false),
              icon: const Icon(TablerIcons.x, size: 14),
            ),
          ],
        ),
      ),
    );
  }
}
