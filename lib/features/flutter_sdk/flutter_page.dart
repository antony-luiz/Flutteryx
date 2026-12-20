import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/flutter_process.dart';
import '../../core/flutter_cli/flutter_updates.dart';
import '../../core/flutter_cli/flutter_versions.dart';
import '../editor/dialogs.dart';
import '../editor/run_controller.dart';
import '../../app/links.dart';
import '../settings/settings_controller.dart';
import '../toolchain/toolchain_panel.dart';
import 'project_sdk.dart';

/// Installed Flutter SDK, the latest release and what the recommended version
/// changes (null when no SDK is found).
final flutterUpdateProvider = FutureProvider<FlutterUpdateStatus?>((ref) async {
  final sdk = await ref.watch(sdkProvider.future);
  if (sdk == null) return null;
  return checkFlutterUpdate(sdk, changesTo: recommendedFlutterVersion);
});

/// Stable Flutter releases, newest first (for "Instalar outra versão").
final flutterStableReleasesProvider = FutureProvider<List<FlutterReleaseInfo>>(
  (ref) => fetchStableReleases(),
);

/// Flutter: the installed SDK, a button to update when a newer version is
/// recommended and what it changes; switching channel or installing another
/// version.
class FlutterPage extends ConsumerStatefulWidget {
  const FlutterPage({super.key});

  @override
  ConsumerState<FlutterPage> createState() => _FlutterPageState();
}

class _FlutterPageState extends ConsumerState<FlutterPage> {
  final _log = <LogLine>[];
  final _logScroll = ScrollController();
  bool _upgrading = false;
  int? _exitCode;

  /// The command running on the SDK, for the progress bar.
  int _step = 0;
  List<SdkCommand> _commands = const [];

  /// Version picked in "Instalar outra versão".
  String? _version;

  @override
  void dispose() {
    _logScroll.dispose();
    super.dispose();
  }

  void _addLine(LogLine l) {
    if (!mounted) return;
    setState(() => _log.add(l));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
    });
  }

  /// Shown before moving the SDK to a version Flutteryx was not tested with.
  String? _untested(String version) => flutterCompat(version) == FlutterCompat.tested
      ? null
      : trf('O Flutter {0} não é a versão testada com o Flutteryx. A recomendada é {1}.', [
          version,
          recommendedFlutterVersion,
        ]);

  /// Moves the SDK to the recommended version.
  Future<void> _updateToRecommended(FlutterUpdateStatus status) =>
      _runSdk(status, trf('Atualizar o Flutter para {0}?', [recommendedFlutterVersion]), [
        tr(
          'O SDK vai para a versão recomendada, testada com o Flutteryx. Pode levar alguns minutos '
          'e baixa algumas centenas de MB.',
        ),
        tr('Projetos com uma versão fixada continuam na versão deles.'),
      ], flutterVersionCommands(recommendedFlutterVersion));

  Future<void> _switchChannel(FlutterUpdateStatus status, String channel) => _runSdk(
    status,
    trf('Trocar o Flutter para o canal {0}?', [channel]),
    [
      tr(
        'O Flutteryx vai rodar "flutter channel" e "flutter upgrade": o SDK passa para a '
        'versão mais recente desse canal. Pode levar alguns minutos.',
      ),
      if (channel != 'stable') tr('Canais fora do stable têm versões de teste e podem ter erros.'),
      trf('A versão mais recente pode não ter sido testada com o Flutteryx. A recomendada é {0}.', [
        recommendedFlutterVersion,
      ]),
    ],
    flutterChannelCommands(channel),
  );

  Future<void> _installVersion(FlutterUpdateStatus status, String version) =>
      _runSdk(status, trf('Instalar o Flutter {0}?', [version]), [
        tr(
          'O SDK vai para essa versão (git checkout da versão no repositório do Flutter) e baixa '
          'o Dart e as ferramentas dela.',
        ),
        ?_untested(version),
      ], flutterVersionCommands(version));

  /// Confirms and runs [commands] on the SDK with a live log, stopping the
  /// running app first.
  Future<void> _runSdk(
    FlutterUpdateStatus status,
    String title,
    List<String> body,
    List<SdkCommand> commands,
  ) async {
    final running = ref.read(runProvider.notifier).isRunning;
    final ok = await confirm(
      context,
      title,
      [...body, if (running) tr('O app em execução será parado antes.')].join('\n\n'),
    );
    if (!ok || !mounted) return;
    if (running) await ref.read(runProvider.notifier).stop();
    setState(() {
      _upgrading = true;
      _exitCode = null;
      _log.clear();
      _step = 0;
      _commands = commands;
    });
    final cli = FlutterCli(status.sdk, status.sdk.root);
    var code = 0;
    for (var n = 0; n < commands.length; n++) {
      if (!mounted) return;
      setState(() => _step = n);
      final c = commands[n];
      code = await cli.run(c.args, _addLine, executable: c.exe);
      if (code != 0) break;
    }
    if (!mounted) return;
    setState(() {
      _upgrading = false;
      _exitCode = code;
    });
    ref.invalidate(sdkProvider);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final async = ref.watch(flutterUpdateProvider);
    return Container(
      color: c.bg,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
            children: [
              Row(
                children: [
                  const FlutterLogo(size: 22),
                  const SizedBox(width: 10),
                  Text(
                    'Flutter',
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: _upgrading || async.isLoading
                        ? null
                        : () => ref.invalidate(flutterUpdateProvider),
                    icon: const Icon(TablerIcons.refresh, size: 16),
                    label: Text(tr('Verificar de novo')),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                tr('O SDK do Flutter usado para rodar, analisar e compilar os projetos.'),
                style: TextStyle(color: c.textMuted),
              ),
              const SizedBox(height: 20),
              ...async.when(
                loading: () => [
                  Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text(tr('Verificando atualizações…'), style: TextStyle(color: c.textMuted)),
                    ],
                  ),
                ],
                error: (e, _) => [Text('$e', style: const TextStyle(color: Loom.error))],
                data: (s) => s == null
                    ? [
                        LoomCard(
                          child: Text(
                            tr(
                              'Flutter não encontrado. Instale abaixo, em Componentes de '
                              'desenvolvimento, ou indique a pasta do SDK em Configurações.',
                            ),
                          ),
                        ),
                        ..._toolchain(context),
                      ]
                    : _content(context, s),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Canal" (stable / beta / main) and "Instalar outra versão".
  Widget _channelCard(BuildContext context, FlutterUpdateStatus s) {
    final c = LoomColors.of(context);
    final i = s.installed;
    final channel = i?.channel == 'master' ? 'main' : i?.channel;
    final releases = ref.watch(flutterStableReleasesProvider);
    final versions = releases.value ?? const <FlutterReleaseInfo>[];
    final picked = versions.any((r) => r.version == _version) ? _version : null;
    return LoomCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Canal'), style: TextStyle(fontSize: 12.5, color: c.textMuted)),
          const SizedBox(height: 8),
          Row(
            children: [
              Segmented<String?>(
                height: 30,
                value: flutterSelectableChannels.contains(channel) ? channel : null,
                onChanged: (v) {
                  if (v != null && v != channel && !_upgrading) _switchChannel(s, v);
                },
                items: [for (final ch in flutterSelectableChannels) Segment(ch, Text(ch))],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr(
                    'stable: versões finais (recomendado). beta: prévia do próximo. main: a mais nova, sem testes.',
                  ),
                  style: TextStyle(fontSize: 11.5, color: c.textDim),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(tr('Instalar outra versão'), style: TextStyle(fontSize: 12.5, color: c.textMuted)),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 280,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('ver:$picked:${versions.length}'),
                  initialValue: picked,
                  isExpanded: true,
                  hint: Text(
                    releases.isLoading
                        ? tr('Carregando versões…')
                        : versions.isEmpty
                        ? tr('Sem lista de versões (sem internet?)')
                        : tr('Escolha a versão'),
                  ),
                  items: [
                    for (final r in versions)
                      DropdownMenuItem(
                        value: r.version,
                        child: Text(
                          [
                            r.version,
                            if (r.date != null) _date(r.date!),
                            if (r.version == recommendedFlutterVersion) tr('recomendada'),
                            if (r.version == i?.version) tr('instalada'),
                          ].join('  ·  '),
                          style: monoStyle(size: 12.5),
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _version = v),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: picked == null || picked == i?.version || _upgrading
                    ? null
                    : () => _installVersion(s, picked),
                icon: const Icon(TablerIcons.download, size: 16),
                label: Text(tr('Instalar')),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tr('Útil quando um projeto precisa de uma versão anterior do Flutter.'),
            style: TextStyle(fontSize: 11.5, color: c.textDim),
          ),
          const SizedBox(height: 12),
          FlutterCompatBadge(picked ?? i?.version, risks: true),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, FlutterUpdateStatus s) {
    final c = LoomColors.of(context);
    final i = s.installed;
    final l = s.latest;

    Widget fact(String label, String? value) => value == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 130,
                  child: Text(label, style: TextStyle(fontSize: 12.5, color: c.textMuted)),
                ),
                Expanded(
                  child: SelectableText(value, style: monoStyle(size: 12, color: c.text)),
                ),
              ],
            ),
          );

    final testedNow = flutterCompat(i?.version) == FlutterCompat.tested;
    final recommendedNewer = recommendedFlutterIsNewer(i?.version);
    final (Color dot, String status) = recommendedNewer
        ? (Loom.warning, trf('Atualização recomendada: Flutter {0}', [recommendedFlutterVersion]))
        : l == null
        ? (c.textDim, tr('Não foi possível verificar se há atualização (sem internet?).'))
        : (Loom.success, tr('Você está na versão mais recente.'));
    // A newer release that is not the recommended one is not announced here.
    final showStatus = recommendedNewer || !s.hasUpdate;

    return [
      SectionLabel(tr('Versão instalada')),
      const SizedBox(height: 8),
      LoomCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  i?.version ?? '?',
                  style: monoStyle(
                    size: 26,
                    color: c.textStrong,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 10),
                if (i?.channel != null)
                  Text(
                    i!.onChannel ? i.channel! : tr('fora de um canal'),
                    style: TextStyle(color: c.textMuted),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            fact('Dart', i?.dartVersion),
            fact('DevTools', i?.devToolsVersion),
            fact(tr('Data'), i?.date),
            fact(tr('Pasta'), s.sdk.root),
            const SizedBox(height: 6),
            FlutterCompatBadge(i?.version, risks: true),
            if (showStatus) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  StatusDot(color: dot, size: 8),
                  const SizedBox(width: 8),
                  Expanded(child: Text(status)),
                ],
              ),
            ],
            if (recommendedNewer) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _upgrading ? null : () => _updateToRecommended(s),
                icon: const Icon(TablerIcons.download, size: 16),
                label: Text(trf('Atualizar para {0}', [recommendedFlutterVersion])),
              ),
            ] else if (!testedNow) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _upgrading ? null : () => _installVersion(s, recommendedFlutterVersion),
                icon: const Icon(TablerIcons.rosette_discount_check, size: 16),
                label: Text(trf('Usar a recomendada ({0})', [recommendedFlutterVersion])),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 22),
      SectionLabel(tr('Canal e versão')),
      const SizedBox(height: 8),
      _channelCard(context, s),
      if (_upgrading || _log.isNotEmpty) ...[
        const SizedBox(height: 22),
        Row(
          children: [
            Text(tr('Atualização').toUpperCase(), style: sectionHeaderStyle(c)),
            const SizedBox(width: 10),
            if (_upgrading)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (_exitCode != null)
              StatusDot(color: _exitCode == 0 ? Loom.success : Loom.error, size: 8),
          ],
        ),
        const SizedBox(height: 8),
        if (_upgrading && _commands.isNotEmpty) ...[
          LoomProgress(
            title: trf('Etapa {0} de {1}: {2}', [
              _step + 1,
              _commands.length,
              flutterStepLabel(_commands[_step]),
            ]),
            value: _step / _commands.length,
            trailing: '${(_step * 100 / _commands.length).round()}%',
            detail: _log.isEmpty ? null : _log.last.text,
          ),
          const SizedBox(height: 10),
        ],
        Container(
          height: 240,
          decoration: BoxDecoration(
            color: c.surface,
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ListView.builder(
            controller: _logScroll,
            padding: const EdgeInsets.all(10),
            itemCount: _log.length,
            itemBuilder: (context, n) {
              final line = _log[n];
              return SelectableText(
                line.text,
                style: monoStyle(
                  size: 11.5,
                  color: switch (line.level) {
                    LogLevel.error => Loom.error,
                    LogLevel.warning => Loom.warning,
                    LogLevel.success => Loom.success,
                    LogLevel.command => c.accent,
                    LogLevel.info => c.text,
                  },
                ),
              );
            },
          ),
        ),
        if (_exitCode != null && _exitCode != 0) ...[
          const SizedBox(height: 8),
          Text(
            tr(
              'O comando falhou. Veja o log acima; se o SDK tiver alterações locais, rode '
              '"flutter upgrade --force" (ou "git stash" na pasta do SDK) num terminal.',
            ),
            style: const TextStyle(color: Loom.error, fontSize: 12.5),
          ),
        ],
      ],
      ..._toolchain(context),
      if (recommendedNewer) ...[
        const SizedBox(height: 22),
        SectionLabel(
          tr('Novidades'),
          trailing: Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: () => openUrl(flutterReleaseNotesUrl(recommendedFlutterVersion)),
                child: Text(trf('Notas da versão {0}', [_minor(recommendedFlutterVersion)])),
              ),
              TextButton(
                onPressed: () => openUrl(flutterWhatsNewUrl),
                child: Text(tr('O que há de novo')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (s.changes.isEmpty)
          Text(
            tr(
              'Sem lista de correções para esta versão. Abra as notas da versão para ver tudo o '
              'que mudou.',
            ),
            style: TextStyle(color: c.textMuted),
          ),
        for (final e in s.changes) _ChangelogCard(e),
      ],
    ];
  }

  /// Componentes de desenvolvimento: Flutter, Git and each platform's tools.
  List<Widget> _toolchain(BuildContext context) {
    final c = LoomColors.of(context);
    return [
      const SizedBox(height: 22),
      SectionLabel(tr('Componentes de desenvolvimento')),
      const SizedBox(height: 4),
      Text(
        tr('O que o Flutter precisa para rodar e compilar o app em cada plataforma.'),
        style: TextStyle(fontSize: 12.5, color: c.textMuted),
      ),
      const SizedBox(height: 8),
      const LoomCard(padding: EdgeInsets.fromLTRB(16, 4, 16, 12), child: ToolchainPanel()),
    ];
  }

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return appLanguage == AppLanguage.pt
        ? '${two(l.day)}/${two(l.month)}/${l.year}'
        : '${l.year}-${two(l.month)}-${two(l.day)}';
  }

  static String _minor(String v) => RegExp(r'^\d+\.\d+').stringMatch(v) ?? v;
}

/// One version's hotfix notes.
class _ChangelogCard extends StatelessWidget {
  const _ChangelogCard(this.entry);
  final FlutterChangelogEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: LoomCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Flutter ${entry.version}',
                  style: TextStyle(fontWeight: FontWeight.w600, color: c.textStrong),
                ),
                const Spacer(),
                if (entry.url != null)
                  IconButton(
                    tooltip: tr('Abrir no GitHub'),
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    onPressed: () => openUrl(entry.url!),
                    icon: const Icon(TablerIcons.external_link),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (final it in entry.items)
              if (it.heading)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: Text(
                    it.text,
                    style: const TextStyle(fontWeight: FontWeight.w600, color: Loom.warning),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 6, right: 8),
                        child: StatusDot(color: c.textDim, size: 4),
                      ),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (it.ref != null)
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.baseline,
                                  baseline: TextBaseline.alphabetic,
                                  child: InkWell(
                                    onTap: it.url == null ? null : () => openUrl(it.url!),
                                    child: Text(
                                      it.ref!,
                                      style: monoStyle(size: 11.5, color: c.accent),
                                    ),
                                  ),
                                ),
                              if (it.ref != null) const TextSpan(text: '  '),
                              ..._codeSpans(it.text, monoStyle(size: 11.5, color: c.textStrong)),
                            ],
                          ),
                          style: TextStyle(fontSize: 12.5, color: c.text, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Splits `code` runs of a changelog line into monospace spans.
List<InlineSpan> _codeSpans(String text, TextStyle code) {
  final parts = text.split('`');
  return [
    for (var i = 0; i < parts.length; i++)
      if (parts[i].isNotEmpty)
        TextSpan(text: parts[i], style: i.isOdd && i < parts.length - 1 ? code : null),
  ];
}
