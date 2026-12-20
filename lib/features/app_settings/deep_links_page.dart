import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/model/loom_node.dart';
import '../../core/project/deep_links.dart';
import '../../core/project/web_deploy.dart';
import '../editor/editor_controller.dart';

/// Configurações do app › Links diretos: a link (`meuapp://app/produto` or
/// `https://site.com/produto`) opens a page of the app.
class DeepLinksPage extends ConsumerStatefulWidget {
  const DeepLinksPage({super.key});

  @override
  ConsumerState<DeepLinksPage> createState() => _DeepLinksPageState();
}

class _DeepLinksPageState extends ConsumerState<DeepLinksPage> {
  late DeepLinkConfig _cfg;
  late DeepLinkConfig _saved;
  final _scheme = TextEditingController();
  final _domain = TextEditingController();
  final _team = TextEditingController();
  final _sha = TextEditingController();
  final _paths = <String, TextEditingController>{};
  bool _busy = false;

  EditorController get _ctrl => ref.read(editorProvider.notifier);

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final cfg = _ctrl.deepLinkConfig;
    final pkg = _ctrl.readAppConfig()?.packageId ?? ref.read(editorProvider).projectName;
    _saved = cfg;
    _cfg = cfg;
    _scheme.text = cfg.scheme.isNotEmpty ? cfg.scheme : schemeOf(pkg.split('.').last);
    _domain.text = cfg.domain;
    _team.text = cfg.teamId;
    _sha.text = cfg.sha256;
    for (final c in _paths.values) {
      c.dispose();
    }
    _paths.clear();
  }

  @override
  void dispose() {
    for (final c in [_scheme, _domain, _team, _sha, ..._paths.values]) {
      c.dispose();
    }
    super.dispose();
  }

  DeepLinkConfig get _draft => _cfg.copyWith(
    scheme: schemeOf(_scheme.text),
    domain: domainOf(_domain.text),
    teamId: _team.text.trim(),
    sha256: _sha.text.trim(),
    paths: {
      for (final e in _paths.entries)
        if (e.value.text.trim().isNotEmpty) e.key: cleanLinkPath(e.value.text),
    },
  );

  Future<void> _apply() async {
    setState(() => _busy = true);
    try {
      final draft = _draft;
      final n = await _ctrl.applyDeepLinks(draft);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            n == 0 ? tr('Nada mudou.') : trf('Salvo: {0} arquivo(s) alterado(s).', [n]),
          ),
        ),
      );
      setState(_load);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    final s = ref.read(editorProvider);
    final ff = _ctrl.isFlutterFlowProject;
    final home = _ctrl.homePageClass;
    final scheme = schemeOf(_scheme.text);
    final domain = domainOf(_domain.text);
    final android = _ctrl.hasPlatform('android');
    final ios = _ctrl.hasPlatform('ios');
    final published = s.root == null ? '' : DeployConfig.read(s.root!).url;
    final dirty =
        _draft.toJson() != _saved.toJson() ||
        _cfg.enabled != _saved.enabled ||
        // Never applied yet.
        (_cfg.enabled && _saved.scheme.isEmpty);

    Widget group(String? title, List<Widget> children) => Container(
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
    Widget note(String t, {Color? color}) =>
        Text(t, style: TextStyle(fontSize: 12, color: color ?? c.textMuted));
    Widget field(
      String label,
      TextEditingController ctl, {
      String? hint,
      String? help,
      double width = 320,
      Widget? trailing,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.text2)),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: width,
                child: TextField(
                  controller: ctl,
                  style: monoStyle(size: 13),
                  decoration: InputDecoration(isDense: true, hintText: hint),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing],
            ],
          ),
          if (help != null) ...[const SizedBox(height: 4), note(help)],
        ],
      ),
    );

    final pages = s.pages;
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
                  icon: TablerIcons.link,
                  title: tr('Links diretos'),
                  subtitle: tr(
                    'Um link abre uma página do app: num e-mail, numa mensagem ou num QR code. '
                    'Ex.: meuapp://app/produto?id=3 ou https://seusite.com/produto?id=3.',
                  ),
                ),
                group(null, [
                  Row(
                    children: [
                      LoomSwitch(
                        value: _cfg.enabled,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _cfg = _cfg.copyWith(enabled: v)),
                      ),
                      const SizedBox(width: 10),
                      Text(tr('Ativar links diretos'), style: TextStyle(color: c.textStrong)),
                    ],
                  ),
                ]),
                if (_cfg.enabled) ...[
                  const SizedBox(height: 16),
                  group(tr('Endereços'), [
                    field(
                      tr('Esquema do app'),
                      _scheme,
                      hint: 'meuapp',
                      help: trf('Links do tipo {0}://app/pagina. Funcionam no Android e no iOS.', [
                        scheme,
                      ]),
                    ),
                    field(
                      tr('Domínio do site (opcional)'),
                      _domain,
                      hint: 'seusite.com.br',
                      help: tr(
                        'Com ele, os links https do site abrem o app quando ele está instalado '
                        '(e o site quando não está).',
                      ),
                      trailing: published.isEmpty
                          ? null
                          : TextButton(
                              onPressed: () => setState(() => _domain.text = domainOf(published)),
                              child: Text(tr('Usar o endereço publicado')),
                            ),
                    ),
                    if (domain.isNotEmpty && android)
                      field(
                        tr('Impressão digital SHA-256 da chave do app (Android)'),
                        _sha,
                        width: 560,
                        hint: 'AB:CD:…',
                        help: tr(
                          'Está no Google Play Console › Integridade do app › Assinatura do app. '
                          'Vai para o arquivo .well-known/assetlinks.json do site.',
                        ),
                      ),
                    if (domain.isNotEmpty && ios)
                      field(
                        tr('Team ID da Apple (iOS)'),
                        _team,
                        width: 200,
                        hint: 'ABCDE12345',
                        help: tr(
                          'Está em developer.apple.com › Membership. Vai para o arquivo '
                          '.well-known/apple-app-site-association do site.',
                        ),
                      ),
                    if (domain.isNotEmpty)
                      note(
                        tr(
                          'Publique o site nesse domínio (aba Publicar) para os arquivos .well-known '
                          'irem junto.',
                        ),
                      ),
                  ]),
                  const SizedBox(height: 16),
                  group(tr('Páginas'), [
                    if (ff)
                      note(
                        tr('Projeto do FlutterFlow: os caminhos vêm das rotas do próprio projeto.'),
                      ),
                    for (final pg in pages) _pageRow(context, pg, home, ff, scheme, domain),
                  ]),
                  const SizedBox(height: 10),
                  note(
                    trf(
                      'Para testar num Android ligado ao computador: adb shell am start -a '
                      'android.intent.action.VIEW -d "{0}://app/…"',
                      [scheme],
                    ),
                  ),
                ],
                // Off and never applied: nothing to save. Turned off after
                // being on: the button stays, to take the links out.
                if (_cfg.enabled || _saved.enabled) ...[
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      FilledButton(
                        key: const ValueKey('deep-links-apply'),
                        onPressed: _busy || !dirty ? null : _apply,
                        child: Text(tr('Salvar e aplicar')),
                      ),
                      if (_busy) ...[
                        const SizedBox(width: 12),
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  note(
                    tr(
                      'Aplica no código (lib/deep_links.dart e main.dart), no AndroidManifest.xml, '
                      'no Info.plist e nos arquivos do site. Rode o app de novo depois.',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pageRow(
    BuildContext context,
    WidgetClassInfo page,
    String? home,
    bool ff,
    String scheme,
    String domain,
  ) {
    final c = LoomColors.of(context);
    final linkable = isLinkable(page);
    final isHome = page.name == home;
    final path = _paths[page.name]?.text.trim().isNotEmpty == true
        ? cleanLinkPath(_paths[page.name]!.text)
        : _ctrl.linkPathOf(page, _cfg);
    final link = '$scheme://app${path == '/' ? '' : path}${linkQueryOf(page)}';
    final editable = !ff && !isHome && linkable;
    final ctl = _paths.putIfAbsent(
      page.name,
      () => TextEditingController(text: _ctrl.linkPathOf(page, _cfg)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          ListDot(active: linkable),
          const SizedBox(width: 8),
          SizedBox(
            width: 190,
            child: Text(
              page.displayName,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.text2),
            ),
          ),
          SizedBox(
            width: 200,
            child: editable
                ? TextField(
                    controller: ctl,
                    style: monoStyle(size: 12.5),
                    decoration: const InputDecoration(isDense: true),
                    onChanged: (_) => setState(() {}),
                  )
                : Text(
                    linkable ? path : tr('precisa de valores que um link não dá'),
                    style: linkable
                        ? monoStyle(size: 12.5, color: c.textMuted)
                        : TextStyle(fontSize: 12, color: c.textMuted),
                  ),
          ),
          const SizedBox(width: 10),
          if (linkable)
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      domain.isEmpty ? link : 'https://$domain${path == '/' ? '' : path}',
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(size: 11.5, color: c.textMuted),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Copiar'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(TablerIcons.copy, size: 14),
                    onPressed: () => Clipboard.setData(ClipboardData(text: link)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
