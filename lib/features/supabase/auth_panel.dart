import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/auth_helper.dart';
import '../editor/editor_controller.dart';

/// Banco de dados › Supabase › Autenticação (FlutterFlow "App Settings ›
/// Authentication"): turn it on and pick the entry and signed-in pages.
class AuthPanel extends ConsumerStatefulWidget {
  const AuthPanel({super.key});

  @override
  ConsumerState<AuthPanel> createState() => _AuthPanelState();
}

class _AuthPanelState extends ConsumerState<AuthPanel> {
  String? _entry;
  String? _loggedIn;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    final ctrl = ref.read(editorProvider.notifier);
    final pages = ref.read(editorProvider).pages;
    final enabled = ctrl.authEnabled;
    final ff = ctrl.isFlutterFlowProject;
    final current = ctrl.authPages;
    final entry = _entry ?? current.entry;
    final loggedIn = _loggedIn ?? current.loggedIn;
    final ready = entry != null && loggedIn != null;

    Widget pagePicker(String label, String? value, ValueChanged<String> set) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.textMuted)),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            key: ValueKey('$label:$value'),
            initialValue: pages.any((p) => p.name == value) ? value : null,
            isExpanded: true,
            hint: Text(tr('Escolha a página')),
            items: [
              for (final p in pages) DropdownMenuItem(value: p.name, child: Text(p.displayName)),
            ],
            onChanged: (v) {
              if (v != null) set(v);
            },
          ),
        ],
      ),
    );

    void apply(String? e, String? l) {
      setState(() {
        _entry = e;
        _loggedIn = l;
      });
      if (enabled && e != null && l != null) ctrl.setAuthPages(entry: e, loggedIn: l);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 22),
        SectionLabel(tr('Autenticação')),
        LoomCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  StatusDot(color: enabled ? Loom.success : c.textDim),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      enabled ? tr('Login com Supabase ativo') : tr('Autenticação desativada'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tr(
                  'Usuários entram com e-mail e senha. O app abre na página de entrada e, '
                  'com alguém conectado, na página de quem entrou. Nas ações aparecem os blocos '
                  'Entrar, Criar conta, Sair… e o valor "Usuário autenticado › currentUserUid".',
                ),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
              const SizedBox(height: 14),
              if (ff && !enabled)
                Text(
                  tr(
                    'Ative a autenticação Supabase no FlutterFlow (App Settings › Authentication) '
                    'e exporte o código de novo.',
                  ),
                  style: const TextStyle(color: Loom.warning, fontSize: 12),
                )
              else ...[
                Row(
                  children: [
                    pagePicker(tr('Página de entrada'), entry, (v) => apply(v, loggedIn)),
                    const SizedBox(width: 14),
                    pagePicker(tr('Página depois de entrar'), loggedIn, (v) => apply(entry, v)),
                  ],
                ),
                if (!enabled) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: ready && ctrl.supabaseConfig != null
                            ? () => ctrl.enableAuth(entry: entry, loggedIn: loggedIn)
                            : null,
                        icon: const Icon(TablerIcons.key, size: 16),
                        label: Text(tr('Ativar autenticação')),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          ctrl.supabaseConfig == null
                              ? tr('Configure o Supabase acima primeiro.')
                              : trf('Cria {0} e troca a página inicial do app.', [authHelperFile]),
                          style: monoStyle(size: 11, color: c.textDim),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}
