import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/pick_folder.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/project/settings.dart';
import '../../core/toolchain/toolchain.dart';
import '../editor/title_bar.dart';
import '../settings/settings_controller.dart';
import '../toolchain/toolchain_panel.dart';

import '../../app/i18n.dart';

/// First launch: what Flutteryx is, the Flutter SDK
/// and the projects folder. Shown once (Settings.welcomeDone).
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  int _step = 0;
  static const _steps = 3;

  @override
  void initState() {
    super.initState();
    // A new computer: Windows fetches the certificates it misses before
    // anything is installed.
    unawaited(primeWindowsCertificates());
    // The projects folder comes already chosen; the user can change it.
    Future.microtask(() {
      if (!mounted || ref.read(settingsProvider).projectsRoot != null) return;
      final root = defaultProjectsRoot();
      if (root == null) return;
      ref.read(settingsProvider.notifier).update((s) => s.copyWith(projectsRoot: root));
    });
  }

  bool get _last => _step == _steps - 1;
  void _next() => setState(() => _step++);
  void _back() => setState(() => _step--);

  void _finish() {
    final root = ref.read(settingsProvider).projectsRoot;
    if (root != null) {
      try {
        Directory(root).createSync(recursive: true);
      } on FileSystemException {
        // A folder it cannot create is reported when creating a project.
      }
    }
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(welcomeDone: true));
  }

  Future<void> _pickSdk() async {
    final d = await pickFolder(dialogTitle: tr('Pasta do Flutter SDK'));
    if (d == null) return;
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(flutterSdkPath: d));
  }

  Future<void> _pickRoot() async {
    final d = await pickFolder(dialogTitle: tr('Pasta dos seus projetos'));
    if (d == null) return;
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(projectsRoot: d));
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Scaffold(
      body: Column(
        children: [
          LoomTitleBar(
            children: [
              const LoomLogo(),
              const SizedBox(width: 10),
              Text(S.appName, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: SizedBox(
                  width: 620,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < _steps; i++)
                            Expanded(
                              child: Container(
                                height: 3,
                                margin: EdgeInsets.only(right: i == _steps - 1 ? 0 : 6),
                                decoration: BoxDecoration(
                                  color: i <= _step ? c.accent : c.border,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      AnimatedSwitcher(
                        duration: LoomMotion.tab,
                        switchInCurve: LoomMotion.curve,
                        child: KeyedSubtree(
                          key: ValueKey(_step),
                          child: switch (_step) {
                            0 => _intro(c),
                            1 => _sdk(c),
                            _ => _projects(c),
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(String t, String sub) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
        ),
        const SizedBox(height: 6),
        Text(sub, style: TextStyle(color: c.text2, height: 1.45)),
        const SizedBox(height: 22),
      ],
    );
  }

  Widget _nav({String? next, VoidCallback? onNext, bool skip = false}) => Padding(
    padding: const EdgeInsets.only(top: 26),
    child: Row(
      children: [
        if (_step > 0) TextButton(onPressed: _back, child: Text(tr('Voltar'))),
        const Spacer(),
        if (skip) ...[
          TextButton(onPressed: _last ? _finish : _next, child: Text(tr('Pular'))),
          const SizedBox(width: 8),
        ],
        FilledButton(
          onPressed: onNext ?? (_last ? _finish : _next),
          child: Text(next ?? (_last ? tr('Concluir') : tr('Continuar'))),
        ),
      ],
    ),
  );

  Widget _intro(LoomColors c) {
    Widget point(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: c.surface2,
              border: Border.all(color: c.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 17, color: c.text2),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: c.textStrong, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(text, style: TextStyle(color: c.text2, fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(alignment: Alignment.centerLeft, child: LoomLogo(size: 56)),
        const SizedBox(height: 18),
        _title(
          tr('Bem-vindo ao Flutteryx'),
          tr(
            'Um editor visual para os seus projetos Flutter, direto no seu computador. '
            'Você monta as telas arrastando widgets, e o Flutteryx escreve o código no seu projeto.',
          ),
        ),
        point(
          TablerIcons.code,
          tr('O código é seu'),
          tr(
            'Edita o projeto de verdade, com mudanças pequenas e precisas. Abre qualquer '
            'projeto Flutter.',
          ),
        ),
        point(
          TablerIcons.wifi_off,
          tr('Funciona offline'),
          tr('Nada vai para a nuvem. Versões do projeto ficam salvas no seu computador.'),
        ),
        point(
          TablerIcons.bolt,
          tr('Ações, estado do app, tema e build'),
          tr('Ações em blocos, variáveis, cores e fontes, e build para Android, Windows e Web.'),
        ),
        point(
          TablerIcons.message_report,
          tr('Achou um erro? Conte pra gente'),
          tr(
            'Use "Reportar erro" na tela inicial, no editor ou em Configurações › Sobre. '
            'O Flutteryx envia os detalhes para resolvermos, e respondemos no seu e-mail.',
          ),
        ),
        _nav(next: tr('Começar')),
      ],
    );
  }

  Widget _sdk(LoomColors c) {
    final busy = ref.watch(toolchainProvider.select((s) => s.busy != null));
    final found = ref.watch(sdkProvider).value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(
          tr('Ferramentas de desenvolvimento'),
          tr(
            'O Flutteryx usa o Flutter do seu computador para rodar e compilar os apps. '
            'Instale o que faltar com um clique, ou pule e faça depois em Configurações.',
          ),
        ),
        _Box(child: const ToolchainPanel()),
        if (found == null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: busy ? null : _pickSdk,
              child: Text(tr('Já tenho o Flutter em outra pasta…')),
            ),
          ),
        // Installs keep running if the user moves on.
        _nav(skip: found == null),
      ],
    );
  }

  Widget _projects(LoomColors c) {
    final root = ref.watch(settingsProvider.select((s) => s.projectsRoot));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(
          tr('Pasta dos seus projetos'),
          tr(
            'Os projetos dessa pasta aparecem na tela inicial, e os novos são criados nela. '
            'Dá para mudar depois nas Configurações.',
          ),
        ),
        _Box(
          child: Row(
            children: [
              Icon(TablerIcons.folder, size: 20, color: c.text2),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  root ?? tr('Nenhuma pasta escolhida'),
                  style: root == null
                      ? TextStyle(color: c.textMuted)
                      : monoStyle(size: 12.5, color: c.textStrong),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: _pickRoot,
                child: Text(root == null ? tr('Escolher pasta…') : tr('Trocar pasta…')),
              ),
            ],
          ),
        ),
        _nav(skip: root == null),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }
}
