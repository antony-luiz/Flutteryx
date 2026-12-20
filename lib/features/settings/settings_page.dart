import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/pick_folder.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/flutter_sdk.dart';
import '../../core/project/settings.dart';
import '../../core/update/update.dart';
import '../ai/ai_settings.dart';
import '../../app/links.dart';
import 'restart.dart';
import 'settings_controller.dart';

import '../../app/i18n.dart';

/// Configurações: the app's general settings, a tab of the start screen and
/// of the editor (gear at the bottom of the left menu).
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

enum _Tab { general, editor, appearance, ai, about }

class _SettingsPageState extends ConsumerState<SettingsPage> {
  _Tab _tab = _Tab.general;
  late final _sdk = TextEditingController(text: ref.read(settingsProvider).flutterSdkPath ?? '');
  late final _root = TextEditingController(text: ref.read(settingsProvider).projectsRoot ?? '');

  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    settingsTabRequest.addListener(_onTabRequest);
    _onTabRequest();
  }

  void _onTabRequest() {
    final name = settingsTabRequest.value;
    if (name == null) return;
    settingsTabRequest.value = null;
    final t = _Tab.values.where((x) => x.name == name).firstOrNull;
    if (t != null && mounted) setState(() => _tab = t);
  }

  @override
  void dispose() {
    settingsTabRequest.removeListener(_onTabRequest);
    _debounce?.cancel();
    _sdk.dispose();
    _root.dispose();
    super.dispose();
  }

  void _update(Settings Function(Settings x) f) => ref.read(settingsProvider.notifier).update(f);

  // Text fields are saved on Enter or after a pause in typing (a change looks
  // the SDK up again / rescans the projects, so not on each keystroke).
  void _saveSdk() {
    final v = _sdk.text.trim();
    if (v == (ref.read(settingsProvider).flutterSdkPath ?? '')) return;
    _update((x) => v.isEmpty ? x.copyWith(clearSdk: true) : x.copyWith(flutterSdkPath: v));
  }

  void _saveRoot() {
    final v = _root.text.trim();
    if (v == (ref.read(settingsProvider).projectsRoot ?? '')) return;
    _update((x) => x.copyWith(projectsRoot: v.isEmpty ? null : v));
  }

  Future<void> _setLanguage(String v) async {
    _update((x) => x.copyWith(language: v));
    if (resolveLanguage(v) == appLanguage) return;
    // The texts are read as screens are built: restart to apply.
    final next = resolveLanguage(v);
    final restart = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(next == AppLanguage.en ? 'Restart to apply' : 'Reiniciar para aplicar'),
        content: Text(
          next == AppLanguage.en
              ? 'Flutteryx will open again in English. Your edits are saved first.'
              : 'O Flutteryx vai abrir de novo em português. Suas edições são salvas antes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(next == AppLanguage.en ? 'Later' : 'Depois'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(next == AppLanguage.en ? 'Restart now' : 'Reiniciar agora'),
          ),
        ],
      ),
    );
    if (restart ?? false) await restartApp(ref);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final sdk = ref.watch(sdkProvider);
    final c = LoomColors.of(context);

    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title.isNotEmpty) ...[SectionLabel(title), const SizedBox(height: 8)],
          LoomCard(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            // The switches paint their ink on a Material of their own.
            child: Material(
              type: MaterialType.transparency,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ],
      ),
    );

    Widget toggle(String title, bool value, ValueChanged<bool> onChanged, {String? subtitle}) =>
        LoomSwitchTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: subtitle == null
              ? null
              : Text(subtitle, style: TextStyle(fontSize: 12, color: c.textMuted)),
          value: value,
          onChanged: onChanged,
        );

    Widget choice(
      String title,
      String value,
      List<(String, String)> items,
      ValueChanged<String> on,
    ) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(title)),
          DropdownButton<String>(
            value: value,
            underline: const SizedBox(),
            items: [for (final (v, l) in items) DropdownMenuItem(value: v, child: Text(l))],
            onChanged: (v) => v == null ? null : on(v),
          ),
        ],
      ),
    );

    Widget folderField(
      TextEditingController ctrl,
      String label,
      VoidCallback save, {
      String? hint,
      List<Widget> extra = const [],
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: ctrl,
              decoration: InputDecoration(labelText: label, hintText: hint),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 800), save);
              },
              onSubmitted: (_) => save(),
            ),
          ),
          ...extra,
          IconButton(
            tooltip: tr('Escolher pasta'),
            icon: const Icon(TablerIcons.folder_open),
            onPressed: () async {
              final d = await pickFolder();
              if (d == null) return;
              ctrl.text = d;
              save();
            },
          ),
        ],
      ),
    );

    final tabs = <_Tab, (IconData, String, List<Widget>)>{
      _Tab.general: (
        TablerIcons.folder,
        tr('Geral'),
        [
          section(tr('Pastas'), [
            folderField(_root, S.defaultProjectsFolder, _saveRoot),
            folderField(
              _sdk,
              S.flutterSdk,
              _saveSdk,
              hint: r'C:\flutter',
              extra: [
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () async {
                    final found = await locateFlutterSdk();
                    if (found == null) return;
                    _sdk.text = found.root;
                    _saveSdk();
                  },
                  child: Text(S.detect),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: sdk.when(
                data: (v) => Text(
                  v == null ? S.sdkNotFound : trf('Flutter {0} — {1}', [v.version ?? '?', v.root]),
                  style: TextStyle(fontSize: 11, color: v == null ? Loom.error : c.textMuted),
                ),
                loading: () => const Text('…', style: TextStyle(fontSize: 11)),
                error: (e, _) =>
                    Text('$e', style: const TextStyle(fontSize: 11, color: Loom.error)),
              ),
            ),
          ]),
        ],
      ),
      _Tab.editor: (
        TablerIcons.pencil,
        tr('Editor'),
        [
          section('', [
            toggle(
              S.autoSave,
              s.autoSave,
              (v) => _update((x) => x.copyWith(autoSave: v)),
              subtitle: tr(
                'Vale para todos os arquivos: o código do app, os de configuração (pubspec, '
                'Android, iOS, Web) e a aba Código.',
              ),
            ),
            toggle(
              tr('Verificar erros enquanto edita'),
              s.liveCheck,
              (v) => _update((x) => x.copyWith(liveCheck: v)),
              subtitle: tr(
                'Usa o servidor de análise do Dart, que fica aberto: os erros aparecem em menos '
                'de um segundo, antes mesmo de salvar. Ocupa uns 300–600 MB de memória. '
                'Desligado, o projeto é verificado com dart analyze depois de salvar.',
              ),
            ),
            toggle(
              tr('Salvar uma versão por dia automaticamente'),
              s.dailyVersion,
              (v) => _update((x) => x.copyWith(dailyVersion: v)),
              subtitle: tr('Histórico em Versões; dá para voltar a qualquer uma.'),
            ),
            toggle(
              S.formatOnSave,
              s.formatOnSave,
              (v) => _update((x) => x.copyWith(formatOnSave: v)),
            ),
            toggle(
              tr('Instruções para assistentes de IA'),
              s.aiGuide,
              (v) => _update((x) => x.copyWith(aiGuide: v)),
              subtitle: tr(
                'Ao abrir um projeto, cria/atualiza CLAUDE.md e AGENTS.md para que o Claude '
                'Code e o Codex editem o código no formato do Flutteryx.',
              ),
            ),
            choice(S.defaultDevice, s.defaultDevice, [
              ('phone', S.phone),
              ('tablet', S.tablet),
              ('desktop', S.desktop),
            ], (v) => _update((x) => x.copyWith(defaultDevice: v))),
          ]),
        ],
      ),
      _Tab.appearance: (
        TablerIcons.palette,
        tr('Aparência'),
        [
          section('', [
            toggle(S.darkTheme, s.darkTheme, (v) => _update((x) => x.copyWith(darkTheme: v))),
            choice(tr('Idioma'), s.language, [
              ('system', tr('Do computador')),
              ('en', 'English'),
              ('pt', 'Português (Brasil)'),
            ], _setLanguage),
          ]),
        ],
      ),
      _Tab.ai: (
        TablerIcons.robot,
        tr('IA'),
        [
          section('', [const AiSettingsBody()]),
        ],
      ),
      _Tab.about: (
        TablerIcons.info_circle,
        tr('Sobre'),
        [
          section('', [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    trf('Versão {0}', [shortVersion(currentVersion)]),
                    style: monoStyle(size: 12, color: c.textStrong),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: () => showFlutteryxAbout(context),
                    icon: const Icon(TablerIcons.info_circle, size: 16),
                    label: Text(tr('Sobre e licenças')),
                  ),
                ],
              ),
            ),
          ]),
          section(tr('Créditos'), [const _Credits()]),
          section(tr('Ajuda'), [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => openUrl(docsUrl),
                    icon: const Icon(TablerIcons.book, size: 16),
                    label: Text(tr('Documentação')),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => openUrl(supportUrl),
                    icon: const Icon(TablerIcons.help_circle, size: 16),
                    label: Text(tr('Suporte')),
                  ),
                ],
              ),
            ),
          ]),
        ],
      ),
    };
    final (icon, title, children) = tabs[_tab]!;
    final help = switch (_tab) {
      _Tab.general => tr('Pastas e o Flutter usados pelo Flutteryx.'),
      _Tab.editor => tr('Como o editor salva, formata e guarda versões.'),
      _Tab.appearance => tr('Tema e idioma do Flutteryx.'),
      _Tab.ai => tr('Contas e chaves do assistente de IA.'),
      _Tab.about => tr('Versão, créditos e ajuda.'),
    };

    return SideNavLayout(
      title: S.settings,
      subtitle: tr('Valem para todos os projetos.'),
      sectionKey: _tab,
      nav: [
        for (final e in tabs.entries)
          SideNavItem(
            icon: e.value.$1,
            label: e.value.$2,
            active: e.key == _tab,
            onTap: () => setState(() => _tab = e.key),
          ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionPageHeader(icon: icon, title: title, subtitle: help),
                  ...children,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Who made Flutteryx: the author's logo, name and portfolio link.
class _Credits extends StatelessWidget {
  const _Credits();

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          // The logo is white: always on a dark tile, in both themes.
          Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Loom.surface2,
              border: Border.all(color: c.border),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Image.asset('assets/branding/antonyluiz_logo.png', fit: BoxFit.contain),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trf('Criado por {0}', [authorName]),
                  style: TextStyle(color: c.textStrong, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('Código aberto, licença MIT.'),
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => openUrl(portfolioUrl),
            icon: const Icon(TablerIcons.world, size: 16),
            label: const Text('antonyluiz.dev'),
          ),
        ],
      ),
    );
  }
}

/// About dialog: version, independence notice and the licenses of every
/// package the app ships (Flutter collects them; "Ver licenças").
void showFlutteryxAbout(BuildContext context) => showAboutDialog(
  context: context,
  applicationName: S.appName,
  applicationVersion: trf('Versão {0}', [shortVersion(currentVersion)]),
  applicationIcon: Image.asset('assets/branding/flutteryx_icon_256.png', width: 48, height: 48),
  applicationLegalese: '© ${DateTime.now().year} $authorName · MIT · antonyluiz.dev',
  children: [
    SizedBox(height: 16),
    Text(
      tr(
        'Flutteryx é um produto independente. Não é afiliado, patrocinado nem aprovado pela '
        'FlutterFlow, Inc. ou pelo Google LLC. "FlutterFlow" é marca dos seus titulares e '
        '"Flutter" é marca do Google LLC; os nomes aparecem apenas para indicar compatibilidade '
        'com projetos criados nessas ferramentas.',
      ),
      style: TextStyle(fontSize: 12),
    ),
    SizedBox(height: 10),
    Text(
      tr(
        'Ícones: Tabler Icons (MIT), Material Icons (Apache 2.0) e Font Awesome Free (ícones CC BY 4.0, fonte SIL OFL '
        '1.1, código MIT) — fontawesome.com. As licenças completas de todos os pacotes estão em '
        '"Ver licenças".',
      ),
      style: TextStyle(fontSize: 12),
    ),
  ],
);
