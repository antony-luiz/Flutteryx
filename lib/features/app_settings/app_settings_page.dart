import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../core/theme/theme_codec.dart' show themeColorLabel;
import '../../core/codec/material_names.dart' show materialColors;
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/edits/app_splash_codec.dart';
import '../../core/project/app_animations.dart';
import '../../core/project/app_config.dart';
import '../../core/project/app_icons.dart';
import '../api/api_page.dart';
import '../assets/assets_page.dart';
import '../dependencies/dependencies_page.dart';
import '../theme/theme_page.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';
import '../properties/color_picker.dart';
import '../settings/settings_controller.dart';
import '../supabase/database_page.dart';
import 'deep_links_page.dart';
import 'languages_page.dart';
import 'loading_scrollbar_pages.dart';
import 'permissions_page.dart';
import 'project_flutter_page.dart';
import 'build_options_page.dart';
import 'publish_page.dart';
import 'push_page.dart';
import 'web_app_page.dart';

import '../../app/i18n.dart';

enum _Section {
  details,
  platforms,
  web,
  flutter,
  build,
  publish,
  deepLinks,
  icons,
  splash,
  animations,
  theme,
  loading,
  scrollbar,
  languages,
  permissions,
  push,
  assets,
  dependencies,
  supabase,
  api,
  ai,
}

final _sectionLabels = {
  _Section.details: tr('Detalhes do app'),
  _Section.platforms: tr('Plataformas'),
  _Section.web: tr('Web'),
  _Section.flutter: 'Flutter',
  _Section.build: 'Build',
  _Section.publish: tr('Publicar'),
  _Section.deepLinks: tr('Links diretos'),
  _Section.icons: tr('Ícones'),
  _Section.splash: tr('Tela de carregamento'),
  _Section.animations: tr('Animações'),
  _Section.theme: tr('Tema'),
  _Section.loading: tr('Indicador de carregamento'),
  _Section.scrollbar: tr('Barra de rolagem'),
  _Section.languages: tr('Idiomas'),
  _Section.permissions: tr('Permissões'),
  _Section.push: tr('Notificações push'),
  _Section.assets: 'Assets',
  _Section.dependencies: tr('Dependências'),
  _Section.supabase: tr('Banco de dados'),
  _Section.api: tr('Chamadas de API'),
  _Section.ai: tr('Assistentes de IA'),
};

const _sectionIcons = {
  _Section.details: TablerIcons.adjustments_horizontal,
  _Section.platforms: TablerIcons.devices,
  _Section.web: TablerIcons.world,
  _Section.flutter: TablerIcons.brand_flutter,
  _Section.build: TablerIcons.tool,
  _Section.publish: TablerIcons.cloud_upload,
  _Section.deepLinks: TablerIcons.link,
  _Section.icons: TablerIcons.apps,
  _Section.splash: TablerIcons.photo,
  _Section.animations: TablerIcons.keyframes,
  _Section.theme: TablerIcons.contrast,
  _Section.loading: TablerIcons.refresh,
  _Section.scrollbar: TablerIcons.grip_vertical,
  _Section.languages: TablerIcons.language,
  _Section.permissions: TablerIcons.lock,
  _Section.push: TablerIcons.bell_ringing,
  _Section.assets: TablerIcons.photo_video,
  _Section.dependencies: TablerIcons.package,
  _Section.supabase: TablerIcons.database,
  _Section.api: TablerIcons.api,
  _Section.ai: TablerIcons.robot,
};

/// A tab of the side list: one section, or several shown as sub-tabs.
class _NavEntry {
  const _NavEntry(this.sections, {this.label, this.icon});
  final List<_Section> sections;
  final String? label;
  final IconData? icon;

  String get title => label ?? _sectionLabels[sections.first]!;
  IconData get glyph => icon ?? _sectionIcons[sections.first]!;
}

/// The side list, in groups.
final _nav = <(String, List<_NavEntry>)>[
  (
    tr('App'),
    const [
      _NavEntry([_Section.details]),
      _NavEntry([_Section.platforms]),
      _NavEntry([_Section.languages]),
      _NavEntry([_Section.permissions]),
    ],
  ),
  (
    tr('Aparência'),
    [
      const _NavEntry([_Section.theme]),
      _NavEntry(
        const [_Section.icons, _Section.splash],
        label: tr('Ícone e abertura'),
        icon: TablerIcons.apps,
      ),
      _NavEntry(
        const [_Section.animations, _Section.loading, _Section.scrollbar],
        label: tr('Animações e efeitos'),
        icon: TablerIcons.keyframes,
      ),
    ],
  ),
  (
    tr('Dados e serviços'),
    const [
      _NavEntry([_Section.supabase]),
      _NavEntry([_Section.api]),
      _NavEntry([_Section.assets]),
      _NavEntry([_Section.push]),
      _NavEntry([_Section.ai]),
    ],
  ),
  (
    tr('Compilar e publicar'),
    [
      _NavEntry(const [_Section.flutter, _Section.dependencies], label: tr('Flutter e pacotes')),
      const _NavEntry([_Section.build]),
      _NavEntry(
        const [_Section.web, _Section.deepLinks],
        label: tr('Web e links diretos'),
        icon: TablerIcons.world,
      ),
      const _NavEntry([_Section.publish]),
    ],
  ),
];

const _platformLabels = {
  'android': 'Android',
  'ios': 'iOS',
  'web': 'Web',
  'macos': 'macOS',
  'windows': 'Windows',
  'linux': 'Linux',
};

final _platformNotes = {
  'ios': tr('Compila só em um Mac.'),
  'macos': tr('Compila só em um Mac.'),
  'linux': tr('Compila só no Linux.'),
};

/// Configurações do app: name, package, version, platforms, icons and the
/// launch image — FlutterFlow's "App Settings" for any Flutter project.
class AppSettingsPage extends ConsumerStatefulWidget {
  const AppSettingsPage({super.key});

  @override
  ConsumerState<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends ConsumerState<AppSettingsPage> {
  _Section _section = _Section.details;
  late final _ctrl = ref.read(editorProvider.notifier);
  AppConfig? _cfg;
  FfSplash? _ff;
  NativeSplash? _native;
  bool _busy = false;
  int _rev = 0;

  final _name = TextEditingController();
  final _description = TextEditingController();
  final _display = TextEditingController();
  final _package = TextEditingController();
  final _version = TextEditingController();
  final _build = TextEditingController();
  final _duration = TextEditingController();
  final _appMs = TextEditingController();
  final _pageMs = TextEditingController();
  final _sheetMs = TextEditingController();

  /// Animações: as saved and as being edited.
  AppAnimations _animSaved = const AppAnimations();
  AppAnimations _anim = const AppAnimations();
  bool _ffPages = false;
  int _plainSheets = 0;
  bool _applyExisting = true;

  @override
  void initState() {
    super.initState();
    _ctrl.appConfigRevision.addListener(_load);
    appSettingsSectionRequest.addListener(_onSectionRequest);
    _onSectionRequest();
    _load();
  }

  void _onSectionRequest() {
    final name = appSettingsSectionRequest.value;
    if (name == null) return;
    appSettingsSectionRequest.value = null;
    final s = _Section.values.where((x) => x.name == name).firstOrNull;
    if (s != null && mounted) setState(() => _section = s);
  }

  @override
  void dispose() {
    _ctrl.appConfigRevision.removeListener(_load);
    appSettingsSectionRequest.removeListener(_onSectionRequest);
    for (final c in [
      _name,
      _description,
      _display,
      _package,
      _version,
      _build,
      _duration,
      _appMs,
      _pageMs,
      _sheetMs,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _load() {
    final cfg = _ctrl.readAppConfig();
    if (!mounted || cfg == null) return;
    setState(() {
      _cfg = cfg;
      _ff = _ctrl.readFfSplash();
      _native = _ctrl.readNativeSplash();
      _rev++;
      _name.text = cfg.name;
      _description.text = cfg.description;
      _display.text = cfg.displayName ?? '';
      _package.text = cfg.packageId ?? '';
      _version.text = cfg.version;
      _build.text = cfg.build;
      _duration.text = '${_ff?.durationMs ?? ''}';
      _appMs.text = '${_ctrl.appSplash?.durationMs ?? ''}';
      _animSaved = _anim = _ctrl.readAppAnimations();
      _ffPages = _ctrl.ffPageTransitions;
      _pageMs.text = '${_anim.pageMs}';
      _sheetMs.text = '${_anim.sheetMs}';
      _plainSheets = _countPlainSheets();
    });
  }

  void _snack(String t) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      _snack('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
      _load();
    }
  }

  String get _root => ref.read(editorProvider).root!;

  // ------------------------------------------------------------- details

  String? get _detailsError {
    final cfg = _cfg!;
    final name = _name.text.trim();
    if (name != cfg.name) {
      final e = validatePackageName(name);
      if (e != null) return trf('Nome do projeto: {0}', [e]);
    }
    final id = _package.text.trim();
    if (cfg.packageId != null && id != cfg.packageId) {
      final e = validatePackageId(id);
      if (e != null) return 'Pacote: $e';
    }
    return validateVersion(_version.text.trim(), _build.text.trim());
  }

  bool get _detailsDirty {
    final cfg = _cfg!;
    return _name.text.trim() != cfg.name ||
        _description.text.trim() != cfg.description ||
        (_display.text.trim() != (cfg.displayName ?? '') && _display.text.trim().isNotEmpty) ||
        (cfg.packageId != null && _package.text.trim() != cfg.packageId) ||
        _version.text.trim() != cfg.version ||
        _build.text.trim() != cfg.build;
  }

  Future<void> _saveDetails() async {
    final cfg = _cfg!;
    final err = _detailsError;
    if (err != null) {
      _snack(err);
      return;
    }
    final name = _name.text.trim();
    final id = _package.text.trim();
    final renaming = name != cfg.name;
    final repackaging = cfg.packageId != null && id != cfg.packageId;
    if (renaming || repackaging) {
      final ok = await confirm(
        context,
        tr('Aplicar as mudanças?'),
        [
          if (renaming)
            'O projeto passa a se chamar "$name": o pubspec, todos os imports '
                '"package:${cfg.name}/" e os arquivos das plataformas que usam o nome são atualizados.',
          if (repackaging)
            trf(
              'O pacote passa a ser "{0}" (Android, iOS e demais plataformas). Um app com outro pacote é outro app para a loja e para o celular.',
              [id],
            ),
          tr('Antes disso uma versão é salva em Versões, então dá para voltar.'),
        ].join('\n\n'),
      );
      if (!ok) return;
    }
    await _run(() async {
      final n = await _ctrl.applyAppConfig(tr('Detalhes do app'), (plan) {
        if (_description.text.trim() != cfg.description) {
          plan.setDescription(_description.text.trim());
        }
        if (_version.text.trim() != cfg.version || _build.text.trim() != cfg.build) {
          plan.setVersion(_version.text.trim(), _build.text.trim());
        }
        if (renaming) plan.renameProject(cfg.name, name, _ctrl.projectDartFiles());
        final display = _display.text.trim();
        if (display.isNotEmpty && display != (cfg.displayName ?? '')) plan.setDisplayName(display);
        if (repackaging) {
          plan.setPackageId(cfg.packageId!, id, mainActivity: findMainActivity(_root));
        }
      });
      _snack(n == 0 ? tr('Nada mudou.') : trf('Salvo: {0} arquivo(s) alterado(s).', [n]));
      // Imports point to the new package name only after pub get.
      if (renaming) await ref.read(runProvider.notifier).runCommand('pub get', ['pub', 'get']);
    });
  }

  Widget _details() {
    final cfg = _cfg!;
    final c = LoomColors.of(context);
    final noAndroid = cfg.packageId == null;
    return _Page(
      icon: _sectionIcons[_section]!,
      title: tr('Detalhes do app'),
      subtitle: tr('Nome, descrição, pacote e versão do projeto.'),
      children: [
        _Group(
          children: [
            _TwoFields(
              left: _Field(
                label: tr('Nome do projeto'),
                controller: _name,
                mono: true,
                hint: tr(
                  'Nome do pacote Dart (pubspec). Ao mudar, os imports e os arquivos '
                  'das plataformas são atualizados.',
                ),
                onChanged: (_) => setState(() {}),
              ),
              right: _Field(
                label: tr('Descrição'),
                controller: _description,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        _Group(
          title: tr('Nomes do app'),
          children: [
            _TwoFields(
              left: _Field(
                label: tr('Pacote (application id)'),
                controller: _package,
                mono: true,
                enabled: !noAndroid,
                hint: noAndroid
                    ? tr('Ative a plataforma Android para definir o pacote.')
                    : tr('Ex.: com.empresa.app — usado no Android, iOS, macOS e Linux.'),
                onChanged: (_) => setState(() {}),
              ),
              right: _Field(
                label: tr('Nome de exibição'),
                controller: _display,
                hint: tr(
                  'O nome que aparece embaixo do ícone, na aba do navegador e no título da janela.',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        _Group(
          title: tr('Versão'),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 180,
                  child: _Field(
                    label: tr('Versão'),
                    controller: _version,
                    mono: true,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 120,
                  child: _Field(
                    label: tr('Build'),
                    controller: _build,
                    mono: true,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Padding(
                  padding: const EdgeInsets.only(top: 22),
                  child: TextButton(
                    onPressed: () => setState(() {
                      final b = int.tryParse(_build.text.trim()) ?? 0;
                      _build.text = '${b + 1}';
                    }),
                    child: Text(tr('+1 no build')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'No Android a versão é o versionName e o build é o versionCode (precisa subir a cada '
                'envio para a loja).',
              ),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
          ],
        ),
        Row(
          children: [
            FilledButton(
              onPressed: _busy || !_detailsDirty ? null : _saveDetails,
              child: Text(tr('Salvar alterações')),
            ),
            const SizedBox(width: 8),
            if (_detailsDirty)
              OutlinedButton(onPressed: _busy ? null : _load, child: Text(tr('Descartar'))),
          ],
        ),
      ],
    );
  }

  // ----------------------------------------------------------- platforms

  Future<void> _togglePlatform(String pl, bool on) async {
    final label = _platformLabels[pl]!;
    final ok = await confirm(
      context,
      on ? trf('Adicionar {0}?', [label]) : trf('Remover {0}?', [label]),
      on
          ? trf(
              'Cria a pasta "{0}" com "flutter create --platforms={1}". Os arquivos do projeto (lib, pubspec) não mudam.',
              [pl, pl],
            )
          : trf(
              'A pasta "{0}" sai do projeto e vai para os backups do Flutteryx (dá para recuperar). Build e execução para {1} ficam indisponíveis.',
              [pl, label],
            ),
    );
    if (!ok) return;
    await _run(() async {
      final done = on ? await _ctrl.addPlatform(pl) : await _ctrl.removePlatform(pl);
      _snack(
        done
            ? (on ? '$label adicionado.' : '$label removido.')
            : tr('Não deu certo — veja a Saída no console.'),
      );
    });
  }

  Widget _platforms() {
    final c = LoomColors.of(context);
    final cfg = _cfg!;
    return _Page(
      icon: _sectionIcons[_section]!,
      title: tr('Plataformas'),
      subtitle: tr(
        'Escolha para quais plataformas o projeto é gerado. Sem a plataforma, '
        'o build e a execução dela ficam bloqueados.',
      ),
      children: [
        _Group(
          children: [
            for (final pl in appPlatforms)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    LoomSwitch(
                      value: cfg.platforms.contains(pl),
                      onChanged: _busy ? null : (v) => _togglePlatform(pl, v),
                    ),
                    const SizedBox(width: 10),
                    Text(_platformLabels[pl]!, style: TextStyle(color: c.textStrong)),
                    const SizedBox(width: 8),
                    Text(pl, style: monoStyle(color: c.textMuted)),
                    if (_platformNotes[pl] != null) ...[
                      const SizedBox(width: 10),
                      Text(_platformNotes[pl]!, style: TextStyle(fontSize: 12, color: c.textMuted)),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  // --------------------------------------------------------------- icons

  Future<String?> _pickImage(String title) async {
    final r = await FilePicker.pickFiles(dialogTitle: title, type: FileType.image);
    return r.isEmpty ? null : r.first.path;
  }

  Future<void> _icon({required bool web}) async {
    final f = await _pickImage(web ? tr('Ícone da web') : tr('Ícone do app'));
    if (f == null) return;
    await _run(() async {
      final n = await _ctrl.generateIcons(f, web: web);
      _snack(
        n == 0
            ? tr('Nenhuma pasta de plataforma para receber o ícone.')
            : trf('{0} imagem(ns) gerada(s).', [n]),
      );
    });
  }

  /// First existing file of [rels] (to preview the current icon).
  File? _first(List<String> rels) {
    for (final r in rels) {
      final f = File(p.join(_root, r));
      if (f.existsSync()) return f;
    }
    return null;
  }

  Widget _icons() {
    final cfg = _cfg!;
    final c = LoomColors.of(context);
    final appTargets = [
      for (final pl in ['android', 'ios', 'macos', 'windows'])
        if (cfg.platforms.contains(pl)) _platformLabels[pl]!,
    ];
    final adaptive = Directory(
      p.join(_root, 'android', 'app', 'src', 'main', 'res', 'mipmap-anydpi-v26'),
    ).existsSync();
    return _Page(
      icon: _sectionIcons[_section]!,
      title: tr('Ícones'),
      subtitle: tr(
        'Escolha uma imagem quadrada (PNG de 1024×1024 é o ideal); os tamanhos de cada '
        'plataforma são gerados automaticamente.',
      ),
      children: [
        _Group(
          title: tr('Ícone do app'),
          children: [
            _ImageRow(
              key: ValueKey('app$_rev'),
              // Any platform's icon (a Windows-only project has just the .ico).
              bytes: projectIconBytes(_root),
              info: appTargets.isEmpty
                  ? tr('Nenhuma plataforma nativa no projeto.')
                  : trf('Gera para: {0}.', [appTargets.join(', ')]),
              action: OutlinedButton(
                onPressed: _busy || appTargets.isEmpty ? null : () => _icon(web: false),
                child: Text(tr('Escolher imagem…')),
              ),
            ),
            if (adaptive) ...[
              const SizedBox(height: 8),
              Text(
                tr(
                  'Este projeto tem ícone adaptativo no Android (mipmap-anydpi-v26); no Android 8+ '
                  'ele continua valendo no lugar das imagens geradas.',
                ),
                style: TextStyle(fontSize: 12, color: Loom.warning),
              ),
            ],
          ],
        ),
        _Group(
          title: tr('Ícone da web'),
          children: [
            _ImageRow(
              key: ValueKey('web$_rev'),
              file: _first(['web/icons/Icon-512.png', 'web/icons/Icon-192.png', 'web/favicon.png']),
              info: cfg.platforms.contains('web')
                  ? tr('favicon e ícones do PWA (web/icons).')
                  : tr('Ative a plataforma Web para usar.'),
              action: OutlinedButton(
                onPressed: _busy || !cfg.platforms.contains('web') ? null : () => _icon(web: true),
                child: Text(tr('Escolher imagem…')),
              ),
            ),
          ],
        ),
        Text(
          tr('Depois de trocar o ícone, rode o app de novo (não basta o hot reload).'),
          style: TextStyle(fontSize: 12, color: c.textMuted),
        ),
      ],
    );
  }

  // -------------------------------------------------------------- splash

  Color? _colorOf(String? code) {
    if (code == null) return null;
    final known = _ctrl.projectColors[code.trim()];
    if (known != null) return known;
    final m = RegExp(r'0x([0-9a-fA-F]{8})').firstMatch(code);
    if (m != null) return Color(int.parse(m.group(1)!, radix: 16));
    final h = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(code.trim());
    if (h != null) return Color(0xFF000000 | int.parse(h.group(1)!, radix: 16));
    // The picker returns `Colors.x` for palette colors (and exact matches).
    final named = RegExp(r'^Colors\.(\w+)$').firstMatch(code.trim());
    if (named != null) return materialColors[named.group(1)];
    return null;
  }

  static String _hex(Color col) =>
      '#${(col.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  Widget _splash() {
    final ff = _ff;
    final ns = _native;
    final c = LoomColors.of(context);
    return _Page(
      icon: _sectionIcons[_section]!,
      title: tr('Tela de carregamento'),
      subtitle: tr('A imagem mostrada enquanto o app abre.'),
      children: [
        if (ff != null)
          _Group(
            title: tr('Imagem de carregamento (FlutterFlow)'),
            children: [
              _ImageRow(
                key: ValueKey('ff$_rev'),
                file: ff.image == null ? null : _first([ff.image!]),
                info: ff.image ?? tr('Sem imagem.'),
                mono: ff.image != null,
                background: _colorOf(ff.color),
                action: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          final f = await _pickImage(tr('Imagem de carregamento'));
                          if (f == null) return;
                          await _run(() => _ctrl.setFfSplash(imageFile: f));
                        },
                  child: Text(tr('Trocar imagem…')),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 90,
                    child: Text(tr('Fundo'), style: TextStyle(color: c.text2)),
                  ),
                  SizedBox(
                    width: 320,
                    child: ColorChip(
                      color: _colorOf(ff.color),
                      label: ff.color == null ? '—' : themeColorLabel(ff.color!),
                      onTap: () async {
                        final r = await pickColor(context, initial: _colorOf(ff.color));
                        if (r != null) await _run(() => _ctrl.setFfSplash(color: r));
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 90,
                    child: Text(tr('Duração'), style: TextStyle(color: c.text2)),
                  ),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _duration,
                      style: monoStyle(size: 13),
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(isDense: true, suffixText: 'ms'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(_durationLabel(), style: TextStyle(fontSize: 12, color: c.textMuted)),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: _busy || '${ff.durationMs}' == _duration.text.trim()
                        ? null
                        : () {
                            final ms = int.tryParse(_duration.text.trim());
                            if (ms == null || ms < 0) {
                              _snack(tr('Duração em milissegundos (ex.: 2000).'));
                              return;
                            }
                            _run(() => _ctrl.setFfSplash(durationMs: ms));
                          },
                    child: Text(tr('Aplicar')),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _labeled(
                tr('Tamanho da imagem'),
                _SplashSizeField(
                  value: ff.size,
                  original: false,
                  onChanged: (v) {
                    if (v != null) _run(() => _ctrl.setFfSplash(size: v));
                  },
                ),
              ),
              const SizedBox(height: 16),
              _SplashPreview(
                key: ValueKey('ffp$_rev'),
                file: ff.image == null ? null : _first([ff.image!]),
                background: _colorOf(ff.color) ?? Colors.white,
                fit: SplashFit.center,
                share: ff.size ?? 1,
              ),
              if (ff.durationMs == null) ...[
                const SizedBox(height: 6),
                Text(
                  tr(
                    'Não achei o tempo em lib/main.dart (Future.delayed … stopShowingSplashImage).',
                  ),
                  style: TextStyle(fontSize: 12, color: Loom.warning),
                ),
              ],
            ],
          ),
        // Plain apps: on/off and one kind or the other (the app's, by
        // default). FlutterFlow projects keep FlutterFlow's launch image.
        if (ff == null && !_ctrl.isFlutterFlowProject) _splashModeGroup(),
        if (ff == null && !_ctrl.isFlutterFlowProject && _ctrl.splashMode == SplashMode.app)
          _appSplashGroup(),
        if (ns != null && !_ctrl.isFlutterFlowProject && _ctrl.splashMode == SplashMode.native)
          _Group(
            title: tr('Splash nativo (flutter_native_splash)'),
            children: [
              Text(
                trf(
                  'Aparece antes do Flutter iniciar (Android, iOS e Web); fica até o app carregar. Salvo em {0} e gerado com "dart run flutter_native_splash:create".{1}',
                  [
                    ns.file,
                    ns.installed
                        ? ''
                        : tr(
                            ' O pacote flutter_native_splash é adicionado ao projeto '
                            'na primeira vez (precisa de internet).',
                          ),
                  ],
                ),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
              const SizedBox(height: 10),
              _ImageRow(
                key: ValueKey('ns$_rev'),
                file: ns.image == null ? null : _first([ns.image!]),
                info: ns.image ?? tr('Só a cor de fundo.'),
                mono: ns.image != null,
                background: _colorOf(ns.color),
                action: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          final f = await _pickImage(tr('Imagem do splash nativo'));
                          if (f == null) return;
                          await _run(
                            () => _ctrl.setNativeSplash(
                              colorHex: ns.color ?? '#FFFFFF',
                              imageFile: f,
                              fit: ns.fit,
                            ),
                          );
                        },
                  child: Text(tr('Trocar imagem…')),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 90,
                    child: Text(tr('Fundo'), style: TextStyle(color: c.text2)),
                  ),
                  SizedBox(
                    width: 320,
                    child: ColorChip(
                      color: _colorOf(ns.color),
                      label: ns.color == null ? '—' : themeColorLabel(ns.color!),
                      onTap: () async {
                        final r = await pickColor(
                          context,
                          initial: _colorOf(ns.color),
                          showProjectColors: false,
                        );
                        if (r == null) return;
                        final col = _colorOf(r);
                        if (col == null) {
                          _snack(trf('Cor não reconhecida: {0}', [r]));
                          return;
                        }
                        await _run(() => _ctrl.setNativeSplash(colorHex: _hex(col)));
                      },
                    ),
                  ),
                ],
              ),
              if (ns.image != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(tr('Imagem'), style: TextStyle(color: c.text2)),
                    ),
                    Segmented<SplashFit>(
                      items: [
                        Segment(SplashFit.center, Text(tr('Centralizar'))),
                        Segment(SplashFit.stretch, Text(tr('Esticar'))),
                      ],
                      value: ns.fit,
                      onChanged: (f) {
                        if (_busy || f == ns.fit) return;
                        _run(() => _ctrl.setNativeSplash(colorHex: ns.color ?? '#FFFFFF', fit: f));
                      },
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              _labeled(
                tr('Plataformas'),
                _PlatformChecks(
                  keyPrefix: 'native-splash-platform',
                  platforms: {for (final k in NativeSplash.platformKeys) k: splashPlatforms[k]!},
                  value: ns.platforms,
                  onChanged: _busy
                      ? null
                      : (k, on) => _run(
                          () => _ctrl.setNativeSplash(
                            colorHex: ns.color ?? '#FFFFFF',
                            platforms: {...ns.platforms, k: on},
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              _SplashPreview(
                key: ValueKey('nsp$_rev'),
                file: ns.image == null ? null : _first([ns.image!]),
                background: _colorOf(ns.color) ?? Colors.white,
                fit: ns.fit,
              ),
            ],
          ),
        if (ns == null && !_ctrl.isFlutterFlowProject)
          _Group(
            children: [
              Text(
                tr('O pubspec.yaml do projeto não pôde ser lido.'),
                style: TextStyle(color: c.text2),
              ),
            ],
          ),
      ],
    );
  }

  /// A label (90 px) and its field, as the other rows of this page.
  Widget _labeled(String label, Widget child) => Row(
    children: [
      SizedBox(
        width: 90,
        child: Text(label, style: TextStyle(color: LoomColors.of(context).text2)),
      ),
      Flexible(child: child),
    ],
  );

  /// The launch screen drawn by Flutter (lib/widgets/app_splash.dart): it
  /// also shows on Windows, macOS and Linux.
  Widget _appSplashGroup() => Consumer(
    builder: (context, ref, _) {
      ref.watch(editorProvider.select((s) => s.revision));
      final c = LoomColors.of(context);
      final s = _ctrl.appSplash;
      final about = Text(
        tr(
          'Desenhada pelo Flutter quando o app abre, em todas as plataformas (inclusive '
          'Windows, macOS e Linux). Fica em '
          'lib/widgets/app_splash.dart e aparece por cima do app pelo builder do MaterialApp.',
        ),
        style: TextStyle(fontSize: 12, color: c.textMuted),
      );
      if (s == null) return const SizedBox.shrink();
      final isDefaultColor = s.color == const AppSplashSettings().color;
      Future<void> save(AppSplashSettings n, {String? imageFile}) =>
          _run(() => _ctrl.setAppSplash(n, imageFile: imageFile));
      return _Group(
        title: tr('Tela de carregamento do app'),
        children: [
          about,
          const SizedBox(height: 10),
          _ImageRow(
            key: ValueKey('app${s.image}'),
            file: s.image == null ? null : _first([s.image!]),
            info: s.image ?? tr('Só a cor de fundo.'),
            mono: s.image != null,
            background: _colorOf(s.color),
            action: OutlinedButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final f = await _pickImage(tr('Imagem de carregamento'));
                      if (f != null) await save(s, imageFile: f);
                    },
              child: Text(tr('Trocar imagem…')),
            ),
          ),
          const SizedBox(height: 12),
          _labeled(
            tr('Fundo'),
            SizedBox(
              width: 320,
              child: ColorChip(
                color: _colorOf(s.color),
                label: isDefaultColor ? tr('fundo do tema') : themeColorLabel(s.color),
                onTap: () async {
                  final r = await pickColor(context, initial: _colorOf(s.color));
                  if (r != null) await save(s.copyWith(color: r));
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          _labeled(
            tr('Duração'),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _appMs,
                    style: monoStyle(size: 13),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(isDense: true, suffixText: 'ms'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: _busy || '${s.durationMs}' == _appMs.text.trim()
                      ? null
                      : () {
                          final ms = int.tryParse(_appMs.text.trim());
                          if (ms == null || ms < 0) {
                            _snack(tr('Duração em milissegundos (ex.: 2000).'));
                            return;
                          }
                          save(s.copyWith(durationMs: ms));
                        },
                  child: Text(tr('Aplicar')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _labeled(
            tr('Tamanho da imagem'),
            _SplashSizeField(
              value: s.size,
              original: true,
              onChanged: (v) => save(v == null ? s.copyWith(clearSize: true) : s.copyWith(size: v)),
            ),
          ),
          const SizedBox(height: 12),
          _labeled(
            tr('Plataformas'),
            _PlatformChecks(
              platforms: splashPlatforms,
              value: s.platforms,
              onChanged: _busy
                  ? null
                  : (k, on) => save(s.copyWith(platforms: {...s.platforms, k: on})),
            ),
          ),
          const SizedBox(height: 16),
          _SplashPreview(
            key: ValueKey('app${s.image}${s.color}${s.size}'),
            file: s.image == null ? null : _first([s.image!]),
            background: _colorOf(s.color) ?? Colors.white,
            fit: SplashFit.center,
            share: s.size,
            native: false,
          ),
        ],
      );
    },
  );

  /// Plain apps: the launch screen on or off, and which one: the app's
  /// (the default when turned on) or the native one, never both.
  Widget _splashModeGroup() {
    final c = LoomColors.of(context);
    final mode = _ctrl.splashMode;
    Widget kind(String title, String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$title: ',
              style: TextStyle(fontWeight: FontWeight.w600, color: c.text2),
            ),
            TextSpan(text: text),
          ],
        ),
        style: TextStyle(fontSize: 12, color: c.textMuted),
      ),
    );
    return _Group(
      children: [
        Row(
          children: [
            LoomSwitch(
              key: const ValueKey('splash-on'),
              value: mode != SplashMode.off,
              onChanged: _busy
                  ? null
                  : (on) => _run(() => _ctrl.setSplashMode(on ? SplashMode.app : SplashMode.off)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(tr('Mostrar uma tela de carregamento quando o app abre'))),
          ],
        ),
        if (mode != SplashMode.off) ...[
          const SizedBox(height: 12),
          _labeled(
            tr('Tipo'),
            Segmented<SplashMode>(
              items: [
                Segment(SplashMode.app, Text(tr('Do app (recomendada)'))),
                Segment(SplashMode.native, Text(tr('Nativa'))),
              ],
              value: mode,
              onChanged: (m) {
                if (!_busy && m != mode) _run(() => _ctrl.setSplashMode(m));
              },
            ),
          ),
        ],
        const SizedBox(height: 10),
        kind(
          tr('Do app'),
          tr(
            'desenhada pelo Flutter assim que ele inicia, em todas as plataformas (inclusive '
            'Windows, macOS e Linux), com imagem em % da tela, tempo e plataformas. A cor de '
            'fundo também vai para a tela do sistema no Android, iOS e Web, para não piscar '
            'branco antes dela.',
          ),
        ),
        kind(
          tr('Nativa'),
          tr(
            'mostrada pelo sistema antes do Flutter iniciar, só no Android, iOS e Web, e some '
            'quando o app carrega. Sem tamanho em % nem tempo; no Android 12 ou mais novo '
            'aparece só o ícone do app num círculo.',
          ),
        ),
      ],
    );
  }

  String _durationLabel() {
    final ms = int.tryParse(_duration.text.trim());
    if (ms == null) return '';
    return '${(ms / 1000).toStringAsFixed(ms % 1000 == 0 ? 0 : 1)} s';
  }

  // ----------------------------------------------------------- animations

  /// Bottom sheets that don't use the app animation yet.
  int _countPlainSheets() {
    var n = 0;
    final s = ref.read(editorProvider);
    for (final e in s.buffers.entries) {
      if (!e.key.endsWith('.dart') || !e.value.contains('showModalBottomSheet')) continue;
      n += animateBottomSheets(e.value).$2;
    }
    return n;
  }

  AppAnimations get _animDraft => _anim.copyWith(
    pageMs: int.tryParse(_pageMs.text.trim()),
    sheetMs: int.tryParse(_sheetMs.text.trim()),
  );

  bool get _animDirty {
    final a = _animDraft;
    final b = _animSaved;
    return a.page != b.page ||
        a.pageMs != b.pageMs ||
        a.sheet != b.sheet ||
        a.sheetMs != b.sheetMs ||
        (_applyExisting && _plainSheets > 0);
  }

  Widget _animations() {
    final c = LoomColors.of(context);
    final a = _anim;
    // FlutterFlow's default ("no transition") is the platform's own.
    final pageOptions = {
      for (final e in pageTransitions.entries)
        e.key: e.key == 'platform' && _ffPages ? tr('Padrão (FlutterFlow)') : e.value,
    };
    Widget row(String label, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: TextStyle(color: c.text2)),
          ),
          Expanded(child: child),
        ],
      ),
    );
    Widget ms(TextEditingController ctl, bool enabled) => Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: 120,
        child: TextField(
          controller: ctl,
          enabled: enabled,
          style: monoStyle(size: 13),
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(isDense: true, suffixText: 'ms'),
          onChanged: (_) => setState(() {}),
        ),
      ),
    );
    Widget dropdown(String value, Map<String, String> items, ValueChanged<String> onChanged) =>
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 260,
            child: DropdownButtonFormField<String>(
              key: ValueKey('$value$_rev'),
              initialValue: items.containsKey(value) ? value : items.keys.first,
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: [
                for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => onChanged(v!)),
            ),
          ),
        );
    return _Page(
      icon: _sectionIcons[_section]!,
      title: tr('Animações'),
      subtitle: tr('Como as páginas e os componentes aparecem no app.'),
      children: [
        _Group(
          title: tr('Navegar para outra página'),
          children: [
            row(
              tr('Transição'),
              dropdown(a.page, pageOptions, (v) => _anim = _anim.copyWith(page: v)),
            ),
            row(tr('Duração'), ms(_pageMs, a.page != 'platform' && a.page != 'none')),
            Text(
              _ffPages
                  ? tr(
                      'Padrão de todas as navegações (TransitionInfo.appDefault em '
                      'flutter_flow/nav/nav.dart). Uma navegação com transição própria '
                      'continua com a dela.',
                    )
                  : tr(
                      'Vale para todas as navegações (pageTransitionsTheme do MaterialApp em '
                      'lib/main.dart).',
                    ),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
          ],
        ),
        _Group(
          title: tr('Abrir componente (bottom sheet)'),
          children: [
            row(
              tr('Animação'),
              dropdown(a.sheet, sheetAnimations, (v) => _anim = _anim.copyWith(sheet: v)),
            ),
            row(tr('Duração'), ms(_sheetMs, a.sheet != 'none')),
            Text(
              tr(
                'Bottom sheets novos já usam esta animação (lib/flutteryx_animations.dart); '
                'dá para desligar em cada um, na ação.',
              ),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
            if (_plainSheets > 0)
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _applyExisting,
                  onChanged: (v) => setState(() => _applyExisting = v ?? false),
                  title: Text(
                    trf('Aplicar também aos {0} bottom sheet(s) que já existem no projeto', [
                      _plainSheets,
                    ]),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
          ],
        ),
        Row(
          children: [
            FilledButton(
              onPressed: _busy || !_animDirty ? null : _saveAnimations,
              child: Text(tr('Salvar')),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _saveAnimations() async {
    final a = _animDraft;
    if (a.pageMs < 0 || a.sheetMs < 0 || a.pageMs > 5000 || a.sheetMs > 5000) {
      _snack(tr('Duração em milissegundos, de 0 a 5000.'));
      return;
    }
    await _run(() async {
      final n = await _ctrl.setAppAnimations(a, existingSheets: _applyExisting && _plainSheets > 0);
      _snack(n == 0 ? tr('Nada mudou.') : trf('Salvo: {0} arquivo(s) alterado(s).', [n]));
    });
  }

  // ------------------------------------------------------------------- ai

  Widget _ai() {
    final c = LoomColors.of(context);
    final has = _ctrl.hasAiGuide;
    final optedOut = _ctrl.aiGuideOptedOut;
    final exe = EditorController.checkExePath();
    final auto = ref.watch(settingsProvider.select((s) => s.aiGuide));
    Widget file(String name, String what) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 190,
            child: Text(name, style: monoStyle(size: 12.5, color: c.text)),
          ),
          Expanded(
            child: Text(what, style: TextStyle(fontSize: 12.5, color: c.textMuted)),
          ),
        ],
      ),
    );
    return _Page(
      icon: _sectionIcons[_section]!,
      title: tr('Assistentes de IA'),
      subtitle: tr(
        'Instruções para o Claude Code, o Codex e outras IAs editarem este projeto no '
        'formato do Flutteryx.',
      ),
      children: [
        _Group(
          title: tr('Arquivos no projeto'),
          children: [
            file('CLAUDE.md', 'lido pelo Claude Code'),
            file('AGENTS.md', 'lido pelo Codex e outras IAs'),
            file(
              '.flutteryx/GUIDE.md',
              tr('as regras: páginas, componentes, ações, estado do app, cores'),
            ),
            file('.flutteryx/check.cmd', tr('verificador: mostra o que não abre no editor visual')),
            const SizedBox(height: 8),
            Text(
              tr(
                'Se CLAUDE.md ou AGENTS.md já existirem, o Flutteryx só acrescenta um bloco '
                'marcado; o resto do texto é mantido.',
              ),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
          ],
        ),
        _Group(
          title: tr('Situação'),
          children: [
            Row(
              children: [
                StatusDot(
                  color: has && auto ? Loom.success : (has || optedOut ? Loom.warning : c.textDim),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    has && auto
                        ? tr('Ativas: atualizadas sozinhas ao abrir e ao salvar o projeto.')
                        : has
                        ? tr(
                            'Criadas, mas a atualização automática está desligada em Configurações.',
                          )
                        : optedOut
                        ? tr('Desligado neste projeto.')
                        : tr('Ainda não criadas.'),
                    style: TextStyle(color: c.text2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                StatusDot(color: exe != null ? Loom.success : Loom.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    exe != null
                        ? trf('Verificador instalado: {0}', [exe])
                        : tr('Verificador não encontrado (vem com o instalador do Flutteryx).'),
                    style: TextStyle(fontSize: 12.5, color: c.text2),
                  ),
                ),
              ],
            ),
          ],
        ),
        Row(
          children: [
            if (!has)
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await _ctrl.writeAiGuide(force: true);
                        _snack(tr('Instruções criadas.'));
                      }),
                child: Text(tr('Criar instruções')),
              ),
            if (has)
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final ok = await confirm(
                          context,
                          tr('Remover as instruções?'),
                          tr(
                            'O bloco do Flutteryx sai do CLAUDE.md e do AGENTS.md (o resto do texto '
                            'fica) e a pasta .flutteryx deixa de ter o guia. O Flutteryx não '
                            'volta a criá-las neste projeto até você clicar em "Criar '
                            'instruções".',
                          ),
                        );
                        if (ok) await _run(_ctrl.removeAiGuide);
                      },
                child: Text(tr('Remover deste projeto')),
              ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- page

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    if (_cfg == null) return Container(color: c.bg);
    return SideNavLayout(
      title: tr('Configurações do app'),
      sectionKey: _section,
      nav: [
        for (final (i, (header, entries)) in _nav.indexed) ...[
          SideNavSection(header, first: i == 0),
          for (final e in entries)
            SideNavItem(
              icon: e.glyph,
              glyph: e.sections.first == _Section.flutter
                  ? (color) => FlutterGlyph(color: color)
                  : null,
              label: e.title,
              active: e.sections.contains(_section),
              onTap: () {
                if (!e.sections.contains(_section)) {
                  setState(() => _section = e.sections.first);
                }
              },
            ),
        ],
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?_subTabs(),
          Expanded(child: _content()),
        ],
      ),
    );
  }

  /// The sections shown together under one tab of the side list
  /// (Ícone e abertura → Ícones · Tela de carregamento).
  Widget? _subTabs() {
    final entry = _nav.expand((g) => g.$2).where((e) => e.sections.contains(_section)).first;
    if (entry.sections.length < 2) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 18, 28, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Segmented<_Section>(
          value: _section,
          onChanged: (s) => setState(() => _section = s),
          items: [for (final s in entry.sections) Segment(s, Text(_sectionLabels[s]!))],
        ),
      ),
    );
  }

  Widget _content() {
    // Tema, Assets and Dependências are whole pages of their own.
    if (_page(_section) case final page?) return page;
    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: switch (_section) {
                _Section.details => _details(),
                _Section.platforms => _platforms(),
                _Section.icons => _icons(),
                _Section.splash => _splash(),
                _Section.animations => _animations(),
                _Section.ai => _ai(),
                _ => const SizedBox(),
              },
            ),
          ),
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
      ],
    );
  }
}

Widget? _page(_Section s) => switch (s) {
  _Section.flutter => const ProjectFlutterPage(),
  _Section.build => const BuildOptionsPage(),
  _Section.theme => const ThemePage(),
  _Section.loading => const LoadingIndicatorPage(),
  _Section.scrollbar => const ScrollbarSettingsPage(),
  _Section.languages => const LanguagesPage(),
  _Section.permissions => const PermissionsPage(),
  _Section.push => const PushPage(),
  _Section.assets => const AssetsPage(),
  _Section.dependencies => const DependenciesPage(),
  _Section.supabase => const DatabasePage(),
  _Section.api => const ApiPage(),
  _Section.publish => const PublishPage(),
  _Section.deepLinks => const DeepLinksPage(),
  _Section.web => const WebAppPage(),
  _ => null,
};

/// Section title, subtitle and its groups.
class _Page extends StatelessWidget {
  const _Page({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionPageHeader(icon: icon, title: title, subtitle: subtitle),
      for (final w in children) ...[w, const SizedBox(height: 16)],
    ],
  );
}

/// A bordered block with an optional uppercase header.
class _Group extends StatelessWidget {
  const _Group({this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[SectionLabel(title!), const SizedBox(height: 12)],
          ...children,
        ],
      ),
    );
  }
}

class _TwoFields extends StatelessWidget {
  const _TwoFields({required this.left, required this.right});
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => box.maxWidth < 520
        ? Column(children: [left, const SizedBox(height: 12), right])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: 16),
              Expanded(child: right),
            ],
          ),
  );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.mono = false,
    this.enabled = true,
    this.onChanged,
  });
  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool mono;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: c.text2)),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          enabled: enabled,
          onChanged: onChanged,
          style: mono ? monoStyle(size: 13) : const TextStyle(fontSize: 13),
          decoration: const InputDecoration(isDense: true),
        ),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(hint!, style: TextStyle(fontSize: 11, color: c.textMuted)),
        ],
      ],
    );
  }
}

/// Current image preview + info + an action button.
class _ImageRow extends StatelessWidget {
  const _ImageRow({
    super.key,
    this.file,
    this.bytes,
    required this.info,
    required this.action,
    this.background,
    this.mono = false,
  });
  final File? file;

  /// Image bytes, instead of [file] (e.g. taken out of an .ico).
  final Uint8List? bytes;
  final String info;

  /// [info] is a path.
  final bool mono;
  final Widget action;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final img = bytes ?? file?.readAsBytesSync();
    return Row(
      children: [
        Container(
          width: 72,
          height: 72,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: background ?? c.surface2,
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(10),
          ),
          // Bytes, not Image.file: the file is overwritten in place.
          child: img == null
              ? Icon(TablerIcons.photo_off, color: c.textMuted)
              : Image.memory(
                  img,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Icon(TablerIcons.photo_off, color: c.textMuted),
                ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            info,
            style: mono
                ? monoStyle(size: 12, color: c.text2)
                : TextStyle(fontSize: 12, color: c.text2),
          ),
        ),
        const SizedBox(width: 12),
        action,
      ],
    );
  }
}

/// How the native splash looks on a phone and on a computer (Web): the
/// background color and the image at its size (taken as 4x, like
/// flutter_native_splash) or stretched.
class _SplashPreview extends StatelessWidget {
  const _SplashPreview({
    super.key,
    this.file,
    required this.background,
    required this.fit,
    this.share,
    this.native = true,
  });
  final File? file;
  final Color background;
  final SplashFit fit;

  /// Image fitted in this share of the screen (0.3 = 30%), as the launch
  /// screen drawn by Flutter does; null: at its own size.
  final double? share;

  /// The native splash (Android, iOS and Web), not the one drawn by Flutter.
  final bool native;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    Uint8List? img;
    try {
      img = file?.readAsBytesSync();
    } catch (_) {}
    // A screen at its real size (dp), scaled down to [width].
    Widget screen(String label, Size size, double width, double radius) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: sectionHeaderStyle(c)),
        const SizedBox(height: 6),
        Container(
          width: width,
          height: width * size.height / size.width,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: c.borderStrong, width: 3),
          ),
          child: FittedBox(
            child: SizedBox.fromSize(
              size: size,
              child: ColoredBox(
                color: background,
                child: img == null
                    ? null
                    : share != null
                    ? Center(
                        child: Image.memory(
                          img,
                          width: size.width * share!,
                          height: size.height * share!,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const SizedBox(),
                        ),
                      )
                    : Image.memory(
                        img,
                        scale: 4,
                        fit: fit == SplashFit.stretch ? BoxFit.fill : BoxFit.none,
                        width: size.width,
                        height: size.height,
                        errorBuilder: (_, _, _) => const SizedBox(),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 24,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            screen(tr('Celular'), const Size(360, 780), 110, 14),
            screen(
              native ? tr('Computador (Web)') : tr('Computador'),
              const Size(1440, 900),
              300,
              6,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          native
              ? tr(
                  'Prévia aproximada. No Android 12 ou mais novo o sistema mostra só o ícone, '
                  'centralizado num círculo. O app de Windows não tem splash nativo.',
                )
              : tr('Prévia aproximada.'),
          style: TextStyle(fontSize: 12, color: c.textMuted),
        ),
      ],
    );
  }
}

/// Size of the launch image as a share of the screen: 10% … 100% (and, for
/// the launch screen drawn by Flutter, its own size).
class _SplashSizeField extends StatelessWidget {
  const _SplashSizeField({required this.value, required this.original, required this.onChanged});
  final double? value;

  /// Offers "Tamanho original" (null).
  final bool original;
  final ValueChanged<double?> onChanged;

  static const _shares = [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0];

  @override
  Widget build(BuildContext context) {
    // A share written by hand (0.25) stays offered as it is.
    final shares = {..._shares, ?value}.toList()..sort();
    return SizedBox(
      width: 200,
      child: DropdownButtonFormField<double?>(
        key: ValueKey('splash-size-$value'),
        initialValue: value,
        isDense: true,
        isExpanded: true,
        hint: Text(tr('padrão'), style: const TextStyle(fontSize: 12)),
        items: [
          if (original) DropdownMenuItem(value: null, child: Text(tr('Tamanho original'))),
          for (final x in shares)
            DropdownMenuItem(value: x, child: Text('${(x * 100).round()}% ${tr('da tela')}')),
        ],
        onChanged: (v) {
          if (v != value) onChanged(v);
        },
      ),
    );
  }
}

/// One checkbox per platform (`windows` → Windows).
class _PlatformChecks extends StatelessWidget {
  const _PlatformChecks({
    required this.platforms,
    required this.value,
    required this.onChanged,
    this.keyPrefix = 'splash-platform',
  });

  /// Prefix of each checkbox's key (`splash-platform-windows`).
  final String keyPrefix;

  /// Key → label.
  final Map<String, String> platforms;
  final Map<String, bool> value;
  final void Function(String key, bool on)? onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    runSpacing: 2,
    children: [
      for (final e in platforms.entries)
        InkWell(
          key: ValueKey('$keyPrefix-${e.key}'),
          borderRadius: BorderRadius.circular(6),
          onTap: onChanged == null ? null : () => onChanged!(e.key, !(value[e.key] ?? true)),
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: value[e.key] ?? true,
                  visualDensity: VisualDensity.compact,
                  onChanged: onChanged == null ? null : (b) => onChanged!(e.key, b ?? false),
                ),
                Text(e.value, style: const TextStyle(fontSize: 12.5)),
              ],
            ),
          ),
        ),
    ],
  );
}
