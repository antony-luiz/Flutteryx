import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/flutter_process.dart';
import '../../core/flutter_cli/flutter_sdk.dart';
import '../../core/flutter_cli/flutter_updates.dart';
import '../../core/flutter_cli/flutter_versions.dart';
import '../editor/run_controller.dart';
import '../settings/settings_controller.dart';
import 'project_sdk.dart';

/// At startup: offers the recommended Flutter when it is newer than the
/// general SDK, unless the user turned this one down. A new recommended
/// version asks again.
Future<void> offerFlutterBaseAtStartup(BuildContext context, WidgetRef ref) async {
  final sdk = await ref.read(sdkProvider.future);
  if (sdk == null || !context.mounted) return;
  final dismissed = ref.read(settingsProvider).dismissedFlutterBase;
  if (!shouldOfferFlutterBase(sdk.version, dismissed)) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => FlutterBaseDialog(sdk: sdk),
  );
}

/// Asks to move the general SDK to the recommended version and does it here,
/// with its progress.
class FlutterBaseDialog extends ConsumerStatefulWidget {
  const FlutterBaseDialog({super.key, required this.sdk});
  final FlutterSdk sdk;

  @override
  ConsumerState<FlutterBaseDialog> createState() => _FlutterBaseDialogState();
}

class _FlutterBaseDialogState extends ConsumerState<FlutterBaseDialog> {
  final _commands = flutterVersionCommands(recommendedFlutterVersion);
  bool _running = false;
  bool _done = false;
  bool _failed = false;
  int _step = 0;
  String? _line;

  Future<void> _update() async {
    setState(() {
      _running = true;
      _failed = false;
      _step = 0;
      _line = null;
    });
    final run = ref.read(runProvider.notifier);
    if (run.isRunning) await run.stop();
    final cli = FlutterCli(widget.sdk, widget.sdk.root);
    var code = 0;
    for (var n = 0; n < _commands.length && code == 0; n++) {
      if (!mounted) return;
      setState(() => _step = n);
      final c = _commands[n];
      code = await cli.run(c.args, (l) {
        if (mounted) setState(() => _line = l.text);
      }, executable: c.exe);
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _done = code == 0;
      _failed = code != 0;
    });
    if (code == 0) ref.invalidate(sdkProvider);
  }

  void _dontShowAgain() {
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(dismissedFlutterBase: recommendedFlutterVersion));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return AlertDialog(
      title: Text(
        _done
            ? trf('Flutter {0} instalado', [recommendedFlutterVersion])
            : trf('Nova versão recomendada: Flutter {0}', [recommendedFlutterVersion]),
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _done
                  ? tr('Os projetos sem versão fixada já usam esta versão.')
                  : trf('Você usa o Flutter {0}. Esta é a versão testada com o Flutteryx.', [
                      widget.sdk.version,
                    ]),
              style: TextStyle(color: c.text2, height: 1.4),
            ),
            if (!_done) ...[
              const SizedBox(height: 8),
              Text(
                tr('Projetos com uma versão fixada continuam na versão deles.'),
                style: TextStyle(fontSize: 12.5, color: c.textMuted, height: 1.4),
              ),
            ],
            if (_running) ...[
              const SizedBox(height: 16),
              LoomProgress(
                title: trf('Etapa {0} de {1}: {2}', [
                  _step + 1,
                  _commands.length,
                  flutterStepLabel(_commands[_step]),
                ]),
                value: _step / _commands.length,
                trailing: '${(_step * 100 / _commands.length).round()}%',
                detail: _line,
              ),
            ],
            if (_failed) ...[
              const SizedBox(height: 12),
              Text(
                tr(
                  'Não foi possível atualizar. Abra a aba Flutter para tentar de novo e ver os '
                  'detalhes.',
                ),
                style: const TextStyle(color: Loom.error, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
      actions: _running
          ? const []
          : _done
          ? [FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fechar')))]
          : [
              TextButton(onPressed: _dontShowAgain, child: Text(tr('Não mostrar novamente'))),
              TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Depois'))),
              FilledButton(
                onPressed: _update,
                child: Text(trf('Atualizar para {0}', [recommendedFlutterVersion])),
              ),
            ],
    );
  }
}
