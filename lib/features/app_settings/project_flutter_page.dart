import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/flutter_updates.dart';
import '../../core/flutter_cli/flutter_versions.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';
import '../flutter_sdk/flutter_page.dart' show flutterStableReleasesProvider;
import '../flutter_sdk/project_sdk.dart';
import '../toolchain/toolchain_panel.dart';

/// Configurações do app › Flutter: the general version, the one pinned to
/// this project and the switch that picks between them.
class ProjectFlutterPage extends ConsumerStatefulWidget {
  const ProjectFlutterPage({super.key});

  @override
  ConsumerState<ProjectFlutterPage> createState() => _ProjectFlutterPageState();
}

class _ProjectFlutterPageState extends ConsumerState<ProjectFlutterPage> {
  bool _busy = false;
  String? _problem;

  /// Saves [next]; when the project's SDK changes, stops the running app and
  /// resolves the packages again (they point at the SDK folder).
  Future<void> _apply(ProjectSdkInfo info, ProjectFlutter next) async {
    final root = ref.read(editorProvider).root;
    if (root == null) return;
    final base = ref.read(flutterVersionsDirProvider);
    final after = resolveProjectSdk(info.general, next, base: base).sdk;
    final changes = after?.root != info.sdk?.root;
    final run = ref.read(runProvider.notifier);
    if (changes && run.isRunning) {
      final ok = await confirm(
        context,
        tr('Trocar o Flutter deste projeto?'),
        tr('O app em execução será parado antes.'),
      );
      if (!ok || !mounted) return;
      await run.stop();
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      next.write(root);
      ref.invalidate(projectSdkInfoProvider);
      if (changes && after != null) {
        final code = await ref.read(editorProvider.notifier).pubGet();
        if (code != 0) {
          problem = tr(
            'O "flutter pub get" falhou com esta versão. Veja o console: algum pacote pode '
            'não ser compatível.',
          );
        }
      }
    } catch (e) {
      problem = '$e';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _problem = problem;
      });
    }
  }

  Future<void> _install(ProjectSdkInfo info, String version) async {
    final ok = await ref
        .read(toolchainProvider.notifier)
        .installFlutterVersion(version, ref.read(flutterVersionsDirProvider));
    if (!ok || !mounted) return;
    // `info` still describes the SDK in use, so a pinned project sees the
    // change and gets its packages resolved.
    await _apply(info, ProjectFlutter(version: version, pinned: info.pin.pinned));
  }

  /// Stable versions the generated code supports, plus what is on this
  /// computer (the list needs internet).
  List<String> _versions(ProjectSdkInfo info, String shown) {
    final releases = ref.watch(flutterStableReleasesProvider).value ?? const [];
    return {
      shown,
      recommendedFlutterVersion,
      ?info.general?.version,
      ...installedFlutterVersions(ref.watch(flutterVersionsDirProvider)),
      for (final r in releases)
        if (compareFlutterVersions(r.version, minimumFlutterVersion) >= 0) r.version,
    }.toList()..sort((a, b) => compareFlutterVersions(b, a));
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final info = ref.watch(projectSdkInfoProvider).value;
    return Container(
      color: c.bg,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionPageHeader(
                  icon: TablerIcons.brand_flutter,
                  title: 'Flutter',
                  subtitle: tr('Escolha com qual versão do Flutter este projeto roda e compila.'),
                ),
                if (info == null)
                  const LinearProgressIndicator(minHeight: 2)
                else
                  ..._content(c, info),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(LoomColors c, ProjectSdkInfo info) {
    final tools = ref.watch(toolchainProvider);
    final base = ref.watch(flutterVersionsDirProvider);
    final installing = tools.busy != null;
    final locked = _busy || installing;
    final pin = info.pin;
    final shown = pin.version ?? info.general?.version ?? recommendedFlutterVersion;
    final installed = findFlutterVersion(shown, general: info.general, base: base);
    final versions = _versions(info, shown);

    return [
      SectionLabel(tr('Versão geral')),
      const SizedBox(height: 8),
      LoomCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              info.general?.version ?? tr('Não encontrada'),
              style: monoStyle(size: 18, color: c.textStrong).copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (info.general != null) ...[
              FlutterCompatBadge(info.general!.version),
              const SizedBox(height: 6),
            ],
            Text(
              tr('É a do menu Flutter da tela inicial, usada pelos projetos sem versão fixada.'),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
          ],
        ),
      ),
      const SizedBox(height: 22),
      SectionLabel(tr('Versão fixada neste projeto')),
      const SizedBox(height: 8),
      LoomCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Usar a versão fixada'), style: TextStyle(color: c.textStrong)),
                      const SizedBox(height: 2),
                      Text(
                        pin.pinned
                            ? tr('Este projeto usa a versão escolhida abaixo.')
                            : tr('Desligado: este projeto usa a versão geral.'),
                        style: TextStyle(fontSize: 12, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                LoomSwitch(
                  value: pin.pinned,
                  onChanged: locked
                      ? null
                      : (v) => _apply(info, ProjectFlutter(version: shown, pinned: v)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 320,
              child: DropdownButtonFormField<String>(
                key: ValueKey('flutter-pin:$shown:${versions.length}'),
                initialValue: shown,
                isExpanded: true,
                items: [
                  for (final v in versions)
                    DropdownMenuItem(
                      value: v,
                      child: Text(
                        [
                          v,
                          if (v == recommendedFlutterVersion) tr('recomendada'),
                          if (v == info.general?.version) tr('geral'),
                        ].join('  ·  '),
                        style: monoStyle(size: 12.5),
                      ),
                    ),
                ],
                onChanged: locked
                    ? null
                    : (v) {
                        if (v != null && v != shown) {
                          _apply(info, ProjectFlutter(version: v, pinned: pin.pinned));
                        }
                      },
              ),
            ),
            const SizedBox(height: 10),
            FlutterCompatBadge(shown, risks: true),
            const SizedBox(height: 10),
            if (installed != null)
              Text(
                trf('Instalada em {0}', [installed.root]),
                style: monoStyle(size: 11.5, color: c.textMuted),
              )
            else ...[
              Text(
                trf('O Flutter {0} não está instalado neste computador.', [shown]),
                style: TextStyle(fontSize: 12.5, color: pin.pinned ? Loom.warning : c.textMuted),
              ),
              const SizedBox(height: 4),
              Text(
                trf('Ele fica em {0}, sem mexer na versão geral. O download tem alguns GB.', [
                  managedFlutterRoot(base, shown),
                ]),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: locked ? null : () => _install(info, shown),
                icon: const Icon(TablerIcons.download, size: 16),
                label: Text(trf('Baixar e instalar {0}', [shown])),
              ),
            ],
            if (installing) ...[const SizedBox(height: 14), const ToolchainProgress()],
            if (tools.error != null && !installing) ...[
              const SizedBox(height: 10),
              Text(tools.error!, style: const TextStyle(fontSize: 12.5, color: Loom.error)),
            ],
          ],
        ),
      ),
      const SizedBox(height: 22),
      SectionLabel(tr('Em uso agora')),
      const SizedBox(height: 8),
      LoomCard(padding: const EdgeInsets.fromLTRB(16, 14, 16, 14), child: _current(c, info)),
      if (_busy) ...[const SizedBox(height: 12), const LinearProgressIndicator(minHeight: 2)],
      if (_problem != null) ...[
        const SizedBox(height: 12),
        Text(_problem!, style: const TextStyle(fontSize: 12.5, color: Loom.error)),
      ],
    ];
  }

  Widget _current(LoomColors c, ProjectSdkInfo info) {
    final source = info.pinnedMissing
        ? trf('Versão geral, porque o Flutter {0} não está instalado', [info.pin.version])
        : info.pin.active
        ? tr('Versão fixada neste projeto')
        : tr('Versão geral');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          info.sdk?.version ?? tr('Não encontrada'),
          style: monoStyle(size: 13, color: c.textStrong),
        ),
        const SizedBox(height: 4),
        Text(
          source,
          style: TextStyle(fontSize: 12.5, color: info.pinnedMissing ? Loom.warning : c.textMuted),
        ),
      ],
    );
  }
}
