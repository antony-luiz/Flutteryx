import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ai/cli_agent.dart';
import '../../core/ai/openrouter.dart';
import '../../app/links.dart';
import '../settings/settings_controller.dart';
import 'ai_account.dart';
import 'api_key_setup.dart' show ApiKeysSection;
import 'ai_page.dart' show engineIcon, formatUsd;

/// Configurações › IA: OpenRouter account, who answers (automatic by
/// default), edit permission and the finish notice. Models and effort are
/// always chosen automatically.
class AiSettingsBody extends ConsumerWidget {
  const AiSettingsBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final s = ref.watch(settingsProvider);
    final account = ref.watch(aiAccountProvider);
    final acc = ref.read(aiAccountProvider.notifier);

    Widget toggle(String title, bool value, ValueChanged<bool> on, {String? subtitle}) =>
        LoomSwitchTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: subtitle == null
              ? null
              : Text(subtitle, style: TextStyle(fontSize: 12, color: c.textMuted)),
          value: value,
          onChanged: on,
        );

    // Only what is set up: API key, OpenRouter when connected, installed CLIs.
    final engines = ref.watch(aiEnginesProvider).value ?? const <AiEngine>[];
    String? loginState(AiEngine e) => switch (ref.watch(cliLoginProvider(e)).value) {
      true => tr('conectado'),
      false => tr('precisa entrar'),
      null => null,
    };
    final chosen = AiEngine.tryId(s.aiEngine);
    final auto = effectiveEngine(null, engines);

    Widget engineRow(AiEngine e) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        engineIcon(e, color: c.textSecondary),
        const SizedBox(width: 8),
        Text(e.label),
        if (e != AiEngine.openRouter && loginState(e) != null)
          Text('  ·  ${loginState(e)}', style: TextStyle(fontSize: 12, color: c.textMuted)),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(tr('Chaves de API')),
        const SizedBox(height: 4),
        Text(
          tr(
            'Use a IA com a sua própria chave: Google Gemini (recomendado, grátis), OpenAI, '
            'Anthropic, DeepSeek, Groq, OpenRouter ou outra compatível com OpenAI.',
          ),
          style: TextStyle(fontSize: 12, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        const ApiKeysSection(),
        const SizedBox(height: 18),
        SectionLabel(tr('Quem responde')),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text(tr('Quem responde na aba IA'))),
              DropdownButton<String>(
                // '' = automatic: an installed coding AI, else OpenRouter.
                value: chosen != null && engines.contains(chosen) ? chosen.id : '',
                underline: const SizedBox(),
                items: [
                  DropdownMenuItem(value: '', child: Text(trf('Automático ({0})', [auto.label]))),
                  for (final e in engines) DropdownMenuItem(value: e.id, child: engineRow(e)),
                ],
                onChanged: (v) => v == null
                    ? null
                    : ref.read(settingsProvider.notifier).update((x) => x.copyWith(aiEngine: v)),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              StatusDot(size: 8, color: account.connected ? Loom.success : c.textDim),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.connected
                          ? tr('OpenRouter conectado')
                          : (account.connecting
                                ? tr('Autorize no navegador que abriu…')
                                : tr('OpenRouter não conectado')),
                      style: TextStyle(color: c.textStrong),
                    ),
                    if (account.balance?.remaining != null)
                      Text(
                        trf('Saldo {0}', [formatUsd(account.balance!.remaining!)]),
                        style: monoStyle(size: 11, color: c.textMuted),
                      )
                    else if (!account.connected)
                      Text(
                        tr('A chave fica só neste computador, protegida pelo Windows.'),
                        style: TextStyle(fontSize: 12, color: c.textMuted),
                      ),
                    if (account.error != null)
                      Text(account.error!, style: const TextStyle(fontSize: 12, color: Loom.error)),
                  ],
                ),
              ),
              if (account.connected) ...[
                TextButton(
                  onPressed: () => openUrl(openRouterCreditsPage),
                  child: Text(tr('Adicionar créditos')),
                ),
                const SizedBox(width: 4),
                OutlinedButton(onPressed: acc.disconnect, child: Text(tr('Desconectar'))),
              ] else
                FilledButton(
                  onPressed: account.connecting ? acc.cancelConnect : acc.connect,
                  child: Text(account.connecting ? tr('Cancelar') : tr('Conectar OpenRouter')),
                ),
            ],
          ),
        ),
        toggle(
          tr('Perguntar antes de editar'),
          s.aiAskBeforeEdit,
          (v) => ref.read(settingsProvider.notifier).update((x) => x.copyWith(aiAskBeforeEdit: v)),
          subtitle: tr(
            'Desligado: a IA edita direto. Em qualquer caso ela só mexe na pasta do projeto e dá '
            'para desfazer cada tarefa.',
          ),
        ),
        toggle(
          tr('Avisar quando a IA terminar'),
          s.aiNotify,
          (v) => ref.read(settingsProvider.notifier).update((x) => x.copyWith(aiNotify: v)),
          subtitle: tr('Mostra um aviso no canto quando você está em outra aba.'),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
