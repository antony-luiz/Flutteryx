import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/codec/material_names.dart' show materialColors;
import '../../core/project/web_app.dart';
import '../../core/project/web_deploy.dart';
import '../editor/editor_controller.dart';
import '../properties/color_picker.dart';

/// Configurações do app › Web: lets the web app be installed like an app
/// (PWA) and sets what the browser shows for it (`web/manifest.json`).
class WebAppPage extends ConsumerStatefulWidget {
  const WebAppPage({super.key});

  @override
  ConsumerState<WebAppPage> createState() => _WebAppPageState();
}

class _WebAppPageState extends ConsumerState<WebAppPage> {
  WebAppConfig? _saved;
  WebAppConfig _cfg = const WebAppConfig();
  final _name = TextEditingController();
  final _shortName = TextEditingController();
  final _description = TextEditingController();
  final _startUrl = TextEditingController();
  final _siteUrl = TextEditingController();
  bool _busy = false;

  /// Link preview image picked and not saved yet (its path).
  String? _newImage;

  /// Address of the last publication (Publicar), used when the field is empty.
  String _published = '';

  late final EditorController _ctrl = ref.read(editorProvider.notifier);

  @override
  void initState() {
    super.initState();
    _ctrl.appConfigRevision.addListener(_reload);
    _load();
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  void _load() {
    final root = ref.read(editorProvider).root;
    final cfg = root == null || !_ctrl.hasPlatform('web')
        ? null
        : WebAppConfig.read((rel) {
            final f = File(p.join(root, rel));
            return f.existsSync() ? f.readAsStringSync() : null;
          }, fallbackName: _ctrl.readAppConfig()?.displayName ?? '');
    _saved = cfg;
    _cfg = cfg ?? const WebAppConfig();
    _name.text = _cfg.name;
    _shortName.text = _cfg.shortName;
    _description.text = _cfg.description;
    _startUrl.text = _cfg.startUrl;
    _siteUrl.text = _cfg.siteUrl;
    _newImage = null;
    _published = root == null ? '' : DeployConfig.read(root).url;
  }

  @override
  void dispose() {
    _ctrl.appConfigRevision.removeListener(_reload);
    for (final c in [_name, _shortName, _description, _startUrl, _siteUrl]) {
      c.dispose();
    }
    super.dispose();
  }

  WebAppConfig get _draft => _cfg.copyWith(
    name: _name.text.trim(),
    shortName: _shortName.text.trim(),
    description: _description.text.trim(),
    startUrl: _startUrl.text.trim(),
    siteUrl: _siteUrl.text.trim(),
  );

  /// Picks the link preview image (copied to web/ when saving).
  Future<void> _pickShareImage() async {
    final r = await FilePicker.pickFiles(
      dialogTitle: tr('Imagem da prévia do link'),
      type: FileType.image,
    );
    if (r.isEmpty || !mounted) return;
    final path = r.first.path;
    if (path == null) return;
    final ext = p.extension(path).toLowerCase();
    setState(() {
      _newImage = path;
      _cfg = _cfg.copyWith(shareImage: '$webShareImageName${ext.isEmpty ? '.png' : ext}');
    });
  }

  void _snack(String t) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<void> _save() async {
    final draft = _draft;
    final err = draft.error;
    if (err != null) {
      _snack(err);
      return;
    }
    setState(() => _busy = true);
    try {
      final root = ref.read(editorProvider).root!;
      final web = p.join(root, 'web');
      // The image file: the one left out (or replaced) removed, the new one in.
      final old = _saved?.shareImage ?? '';
      if (old.isNotEmpty && (old != draft.shareImage || _newImage != null)) {
        final f = File(p.join(web, old));
        if (f.existsSync() && !p.equals(f.path, _newImage ?? '')) f.deleteSync();
      }
      final picked = _newImage;
      if (picked != null && draft.shareImage.isNotEmpty) {
        await File(picked).copy(p.join(web, draft.shareImage));
      }
      // No address typed: the published one.
      final ready = draft.siteUrl.isEmpty && draft.shareImage.isNotEmpty && _published.isNotEmpty
          ? draft.copyWith(siteUrl: _published)
          : draft;
      final n = await _ctrl.applyAppConfig(
        tr('Web'),
        (plan) => ready.write(plan, iconFiles: webIconFiles(root)),
      );
      if (!mounted) return;
      _snack(n == 0 ? tr('Nada mudou.') : trf('Salvo: {0} arquivo(s) alterado(s).', [n]));
      setState(_load);
    } catch (e) {
      _snack('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// `#RRGGBB` of a color picked in [pickColor] (theme color, palette or code).
  String? _hexOf(String code) {
    Color? col = _ctrl.projectColors[code.trim()];
    final m = RegExp(r'0x([0-9a-fA-F]{8})').firstMatch(code);
    if (col == null && m != null) col = Color(int.parse(m.group(1)!, radix: 16));
    final h = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(code.trim());
    if (col == null && h != null) col = Color(0xFF000000 | int.parse(h.group(1)!, radix: 16));
    final named = RegExp(r'^Colors\.(\w+)$').firstMatch(code.trim());
    if (col == null && named != null) col = materialColors[named.group(1)];
    if (col == null) return null;
    return '#${(col.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Color _colorOf(String hex) =>
      Color(0xFF000000 | (int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0));

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final web = _ctrl.hasPlatform('web') && _saved != null;
    final dirty = _saved != null && (_draft != _saved || _newImage != null);
    final root = ref.read(editorProvider).root;
    final imageFile =
        _newImage ??
        (root == null || _cfg.shareImage.isEmpty ? null : p.join(root, 'web', _cfg.shareImage));

    Widget group(String? title, List<Widget> children) => Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[SectionLabel(title), const SizedBox(height: 12)],
          ...children,
        ],
      ),
    );
    Widget note(String t) => Text(t, style: TextStyle(fontSize: 12, color: c.textMuted));
    Widget field(
      String label,
      TextEditingController ctl, {
      String? help,
      double width = 360,
      bool mono = false,
      String? key,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.text2)),
          const SizedBox(height: 6),
          SizedBox(
            width: width,
            child: TextField(
              key: key == null ? null : ValueKey(key),
              controller: ctl,
              enabled: !_busy,
              style: mono ? monoStyle(size: 13) : const TextStyle(fontSize: 13),
              decoration: const InputDecoration(isDense: true),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (help != null) ...[const SizedBox(height: 4), note(help)],
        ],
      ),
    );
    Widget row(String label, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: TextStyle(fontSize: 12, color: c.text2)),
          ),
          Flexible(child: child),
        ],
      ),
    );
    Widget colorRow(String label, String hex, void Function(String) set) => row(
      label,
      SizedBox(
        width: 230,
        child: ColorChip(
          color: _colorOf(hex),
          label: hex,
          onTap: _busy
              ? () {}
              : () async {
                  final r = await pickColor(context, initial: _colorOf(hex));
                  final h = r == null ? null : _hexOf(r);
                  if (h != null) setState(() => set(h));
                },
        ),
      ),
    );

    return Container(
      color: c.bg,
      child: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionPageHeader(
                      icon: TablerIcons.world,
                      title: tr('Web'),
                      subtitle: tr(
                        'Como o app aparece no navegador e quando é instalado no celular ou no '
                        'computador (PWA).',
                      ),
                    ),
                    if (!web)
                      group(null, [
                        Text(
                          tr('A plataforma Web não está ativada neste projeto.'),
                          style: TextStyle(color: c.textStrong),
                        ),
                        const SizedBox(height: 4),
                        note(tr('Ative a Web em Plataformas para configurar o app web.')),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton(
                            key: const ValueKey('web-open-platforms'),
                            onPressed: () => appSettingsSectionRequest.value = 'platforms',
                            child: Text(tr('Ir para Plataformas')),
                          ),
                        ),
                      ])
                    else ...[
                      group(null, [
                        Row(
                          children: [
                            LoomSwitch(
                              key: const ValueKey('web-installable'),
                              value: _cfg.installable,
                              onChanged: _busy
                                  ? null
                                  : (v) => setState(() => _cfg = _cfg.copyWith(installable: v)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                tr('Permitir instalar como app (PWA)'),
                                style: TextStyle(color: c.textStrong),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        note(
                          _cfg.installable
                              ? tr(
                                  'O navegador oferece "Instalar app" e o app abre numa janela '
                                  'própria, com ícone na tela inicial ou no menu Iniciar.',
                                )
                              : tr(
                                  'O app só abre no navegador: o index.html deixa de apontar '
                                  'para o manifest.json.',
                                ),
                        ),
                      ]),
                      group(tr('Nomes'), [
                        field(tr('Nome'), _name, key: 'web-name'),
                        field(
                          tr('Nome curto'),
                          _shortName,
                          width: 220,
                          help: tr('Até 12 letras: aparece embaixo do ícone.'),
                        ),
                        field(tr('Descrição'), _description, width: 520),
                      ]),
                      group(tr('App instalado'), [
                        row(
                          tr('Abrir como'),
                          Segmented<WebDisplay>(
                            items: [
                              Segment(WebDisplay.standalone, Text(tr('Janela própria'))),
                              Segment(WebDisplay.fullscreen, Text(tr('Tela cheia'))),
                              Segment(WebDisplay.minimalUi, Text(tr('Com botões do navegador'))),
                            ],
                            value: _cfg.display,
                            onChanged: (v) => setState(() => _cfg = _cfg.copyWith(display: v)),
                          ),
                        ),
                        row(
                          tr('Orientação'),
                          Segmented<WebOrientation>(
                            items: [
                              Segment(WebOrientation.any, Text(tr('Livre'))),
                              Segment(WebOrientation.portrait, Text(tr('Retrato'))),
                              Segment(WebOrientation.landscape, Text(tr('Paisagem'))),
                            ],
                            value: _cfg.orientation,
                            onChanged: (v) => setState(() => _cfg = _cfg.copyWith(orientation: v)),
                          ),
                        ),
                        colorRow(
                          tr('Cor do tema'),
                          _cfg.themeColor,
                          (h) => _cfg = _cfg.copyWith(themeColor: h),
                        ),
                        colorRow(
                          tr('Cor de fundo'),
                          _cfg.backgroundColor,
                          (h) => _cfg = _cfg.copyWith(backgroundColor: h),
                        ),
                        note(
                          tr(
                            'A cor do tema pinta a barra do navegador e da janela; a de fundo '
                            'aparece enquanto o app abre.',
                          ),
                        ),
                        const SizedBox(height: 12),
                        field(
                          tr('Endereço inicial'),
                          _startUrl,
                          width: 220,
                          mono: true,
                          help: tr('Onde o app instalado abre. "." é a página inicial.'),
                        ),
                      ]),
                      group(tr('Prévia do link'), [
                        note(
                          tr(
                            'A imagem, o nome e a descrição que aparecem quando o link do app é '
                            'enviado no WhatsApp ou nas redes sociais. Use 1200 × 630 pixels.',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 240,
                              height: 126,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: c.surface2,
                                border: Border.all(color: c.border),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: imageFile != null && File(imageFile).existsSync()
                                  ? Image.file(
                                      File(imageFile),
                                      key: ValueKey(imageFile),
                                      fit: BoxFit.cover,
                                    )
                                  : Center(
                                      child: Icon(TablerIcons.photo, color: c.textMuted, size: 28),
                                    ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        key: const ValueKey('web-share-image'),
                                        onPressed: _busy ? null : _pickShareImage,
                                        icon: const Icon(TablerIcons.photo, size: 16),
                                        label: Text(
                                          _cfg.shareImage.isEmpty
                                              ? tr('Escolher imagem')
                                              : tr('Trocar imagem'),
                                        ),
                                      ),
                                      if (_cfg.shareImage.isNotEmpty)
                                        TextButton(
                                          onPressed: _busy
                                              ? null
                                              : () => setState(() {
                                                  _newImage = null;
                                                  _cfg = _cfg.copyWith(shareImage: '');
                                                }),
                                          child: Text(tr('Remover')),
                                        ),
                                    ],
                                  ),
                                  if (_cfg.shareImage.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      'web/${_cfg.shareImage}',
                                      style: monoStyle(size: 12, color: c.textMuted),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          tr('Endereço do site'),
                          style: TextStyle(fontSize: 12, color: c.text2),
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SizedBox(
                            width: 420,
                            child: TextField(
                              key: const ValueKey('web-site-url'),
                              controller: _siteUrl,
                              enabled: !_busy,
                              style: monoStyle(size: 13),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: _published.isEmpty ? 'https://meu-app.com' : _published,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        note(
                          _published.isEmpty
                              ? tr(
                                  'O WhatsApp só mostra a imagem com o endereço completo de onde o '
                                  'app está publicado.',
                                )
                              : trf(
                                  'Vazio: usa o endereço publicado ({0}). O WhatsApp só mostra a '
                                  'imagem com o endereço completo.',
                                  [_published],
                                ),
                        ),
                      ]),
                      group(tr('Ícone'), [
                        Row(
                          children: [
                            Expanded(
                              child: note(
                                tr(
                                  'O ícone do app instalado é o ícone da web (web/icons), '
                                  'trocado em Ícones.',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            OutlinedButton(
                              onPressed: () => appSettingsSectionRequest.value = 'icons',
                              child: Text(tr('Ir para Ícones')),
                            ),
                          ],
                        ),
                      ]),
                      Row(
                        children: [
                          FilledButton(
                            key: const ValueKey('web-save'),
                            onPressed: _busy || !dirty ? null : _save,
                            child: Text(tr('Salvar alterações')),
                          ),
                          const SizedBox(width: 8),
                          if (dirty)
                            OutlinedButton(
                              onPressed: _busy ? null : () => setState(_load),
                              child: Text(tr('Descartar')),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      note(
                        tr(
                          'Rode o app de novo depois de salvar (não basta o hot reload). A '
                          'instalação só aparece com o app publicado em https ou em localhost.',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
        ],
      ),
    );
  }
}
