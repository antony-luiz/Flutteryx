import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ai/key_store.dart';
import '../../core/project/web_deploy.dart';
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';
import '../../app/links.dart';
import '../settings/settings_controller.dart';
import 'publish_domain.dart';

/// The key (token or service account JSON) of [host], kept encrypted in this
/// computer's Flutteryx data: never in the project.
AiKeyStore deployKeyStore(String appDataDir, DeployHost host) =>
    AiKeyStore.named(appDataDir, 'deploy_${host.name}');

/// Configurações do app › Publicar: the app as a site on Firebase Hosting,
/// Netlify or Vercel in one click (build web + send + publish).
class PublishPage extends ConsumerStatefulWidget {
  const PublishPage({super.key});

  @override
  ConsumerState<PublishPage> createState() => _PublishPageState();
}

class _PublishPageState extends ConsumerState<PublishPage> {
  late DeployConfig _cfg;
  late DeployHost _host;
  final _token = TextEditingController();
  final _site = TextEditingController();
  bool _busy = false;
  String? _step;
  String? _error;

  String get _root => ref.read(editorProvider).root!;
  String get _dataDir => ref.read(appDataDirProvider);

  @override
  void initState() {
    super.initState();
    _cfg = DeployConfig.read(_root);
    _host = _cfg.host ?? DeployHost.netlify;
    _site.text = _cfg.site.isNotEmpty
        ? _cfg.site
        : siteNameOf(ref.read(editorProvider).projectName);
  }

  @override
  void dispose() {
    _token.dispose();
    _site.dispose();
    super.dispose();
  }

  /// The site's name on the host (Netlify picks another when it is taken).
  String get _publishedSite {
    const own = '.netlify.app';
    final at = Uri.tryParse(_cfg.url)?.host ?? '';
    return at.endsWith(own) ? at.substring(0, at.length - own.length) : _cfg.site;
  }

  String? _key(DeployHost h) => deployKeyStore(_dataDir, h).read();

  Future<void> _saveToken() async {
    final t = _token.text.trim();
    if (t.isEmpty) return;
    deployKeyStore(_dataDir, _host).write(t);
    _token.clear();
    setState(() => _error = null);
  }

  Future<void> _pickServiceAccount() async {
    final r = await FilePicker.pickFiles(
      dialogTitle: tr('Chave da conta de serviço (JSON)'),
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (r.isEmpty || r.first.path == null) return;
    final text = File(r.first.path!).readAsStringSync();
    try {
      ServiceAccount.parse(text);
      deployKeyStore(_dataDir, DeployHost.firebase).write(text);
      setState(() => _error = null);
    } on DeployException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _publish() async {
    final key = _key(_host);
    if (key == null) return;
    final site = siteNameOf(_site.text);
    setState(() {
      _busy = true;
      _error = null;
      _step = tr('Compilando o app para a web…');
    });
    try {
      final run = ref.read(runProvider.notifier);
      if (ref.read(runProvider).busy != null) {
        throw DeployException(tr('Espere o comando que está rodando terminar.'));
      }
      await run.buildTarget('web');
      final built = ref.read(runProvider);
      if (!built.lastBuildOk || built.lastBuildTarget != 'web') {
        throw DeployException(tr('O app não compilou para a web. Veja o motivo na Saída.'));
      }
      final files = siteFiles(
        p.join(_root, 'build', 'web'),
        _host,
        wellKnownDir: p.join(_root, 'web', '.well-known'),
      );
      final deployer = WebDeployer(onStep: (s) => mounted ? setState(() => _step = s) : null);
      var siteId = _cfg.host == _host ? _cfg.siteId : '';
      final String url;
      switch (_host) {
        case DeployHost.netlify:
          (url, siteId) = await deployer.netlify(
            token: key,
            site: site,
            siteId: _cfg.site == site ? siteId : '',
            files: files,
          );
        case DeployHost.vercel:
          url = await deployer.vercel(token: key, site: site, files: files);
        case DeployHost.firebase:
          url = await deployer.firebase(serviceAccountJson: key, files: files);
      }
      _cfg = DeployConfig(host: _host, site: site, siteId: siteId, url: url, at: DateTime.now());
      _cfg.write(_root);
      if (mounted) setState(() => _step = null);
    } on DeployException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on SocketException {
      if (mounted) setState(() => _error = tr('Sem internet: não deu para falar com o serviço.'));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _step = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    ref.watch(editorProvider.select((s) => s.revision));
    final hasWeb = ctrl.hasPlatform('web');
    final key = _key(_host);
    final account = _host == DeployHost.firebase && key != null
        ? (() {
            try {
              return ServiceAccount.parse(key);
            } catch (_) {
              return null;
            }
          })()
        : null;
    final address = switch (_host) {
      DeployHost.netlify => 'https://${siteNameOf(_site.text)}.netlify.app',
      DeployHost.vercel => 'https://${siteNameOf(_site.text)}.vercel.app',
      DeployHost.firebase =>
        account == null ? 'https://<projeto>.web.app' : 'https://${account.projectId}.web.app',
    };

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
                  icon: TablerIcons.cloud_upload,
                  title: tr('Publicar'),
                  subtitle: tr(
                    'Coloque o app no ar como site, num clique: o Flutteryx compila para a web, '
                    'envia e devolve o endereço.',
                  ),
                ),
                if (!hasWeb) ...[
                  group(null, [
                    note(tr('O app ainda não tem a plataforma Web.'), color: Loom.warning),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton(
                        onPressed: () => appSettingsSectionRequest.value = 'platforms',
                        child: Text(tr('Abrir Plataformas')),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 16),
                ],
                Segmented<DeployHost>(
                  value: _host,
                  onChanged: _busy
                      ? (_) {}
                      : (h) => setState(() {
                          _host = h;
                          _error = null;
                        }),
                  items: [
                    for (final h in DeployHost.values)
                      Segment(
                        h,
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusDot(color: _key(h) != null ? Loom.success : c.textDim),
                            const SizedBox(width: 7),
                            Text(h.label),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                group(tr('Conta'), [
                  if (key != null) ...[
                    Row(
                      children: [
                        StatusDot(color: Loom.success),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            account != null
                                ? trf('Conectado ao projeto {0}.', [account.projectId])
                                : tr('Conectado.'),
                            style: TextStyle(color: c.text2),
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() => deployKeyStore(_dataDir, _host).delete()),
                          child: Text(tr('Desconectar')),
                        ),
                      ],
                    ),
                  ] else if (_host == DeployHost.firebase) ...[
                    note(
                      tr(
                        'No Firebase, abra Configurações do projeto › Contas de serviço e clique '
                        'em "Gerar nova chave privada". Escolha aqui o arquivo JSON baixado; ele '
                        'fica guardado só neste computador, criptografado.',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: _pickServiceAccount,
                          child: Text(tr('Escolher a chave (JSON)…')),
                        ),
                        TextButton(
                          onPressed: () => openUrl(_host.keyPage),
                          child: Text(tr('Abrir o Firebase')),
                        ),
                      ],
                    ),
                  ] else ...[
                    note(
                      trf(
                        'Crie um token de acesso no {0} e cole aqui. Ele fica guardado só neste '
                        'computador, criptografado.',
                        [_host.label],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _token,
                            obscureText: true,
                            style: monoStyle(size: 13),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: tr('Token de acesso'),
                            ),
                            onSubmitted: (_) => _saveToken(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(onPressed: _saveToken, child: Text(tr('Conectar'))),
                        const SizedBox(width: 4),
                        TextButton(
                          onPressed: () => openUrl(_host.keyPage),
                          child: Text(tr('Criar o token')),
                        ),
                      ],
                    ),
                  ],
                ]),
                const SizedBox(height: 16),
                group(tr('Site'), [
                  if (_host != DeployHost.firebase) ...[
                    Text(tr('Nome do site'), style: TextStyle(fontSize: 12, color: c.text2)),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 320,
                      child: TextField(
                        controller: _site,
                        style: monoStyle(size: 13),
                        decoration: const InputDecoration(isDense: true),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Text(tr('Endereço: '), style: TextStyle(fontSize: 12, color: c.textMuted)),
                      Flexible(
                        child: Text(address, style: monoStyle(size: 12, color: c.text2)),
                      ),
                    ],
                  ),
                  if (_host != DeployHost.firebase)
                    note(
                      tr(
                        'Se o nome já for de outra pessoa, o serviço escolhe um parecido; o '
                        'endereço certo aparece depois de publicar.',
                      ),
                    ),
                ]),
                const SizedBox(height: 18),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: _busy || !hasWeb || key == null ? null : _publish,
                      icon: const Icon(TablerIcons.cloud_upload, size: 16),
                      label: Text(tr('Publicar agora')),
                    ),
                    const SizedBox(width: 14),
                    if (_busy) ...[
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: note(_step ?? '')),
                    ],
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  SelectableText(
                    _error!,
                    style: const TextStyle(fontSize: 12.5, color: Loom.error),
                  ),
                ],
                if (_cfg.url.isNotEmpty && !_busy) ...[
                  const SizedBox(height: 18),
                  group(tr('No ar'), [
                    Row(
                      children: [
                        StatusDot(color: Loom.success),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            onTap: () => openUrl(_cfg.url),
                            child: Text(_cfg.url, style: monoStyle(size: 13, color: c.accent)),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Copiar'),
                          icon: const Icon(TablerIcons.copy, size: 16),
                          onPressed: () => Clipboard.setData(ClipboardData(text: _cfg.url)),
                        ),
                        OutlinedButton(
                          onPressed: () => openUrl(_cfg.url),
                          child: Text(tr('Abrir')),
                        ),
                      ],
                    ),
                    if (_cfg.at != null) ...[
                      const SizedBox(height: 6),
                      note(
                        trf('Publicado em {0} no {1}.', [
                          MaterialLocalizations.of(context).formatShortDate(_cfg.at!),
                          _cfg.host?.label ?? '',
                        ]),
                      ),
                    ],
                  ]),
                ],
                const SizedBox(height: 16),
                group(tr('Domínio do site'), [
                  PublishDomainPanel(
                    // Another host, account or publication reads its own domains.
                    key: ValueKey((_host, key, _cfg.host, _cfg.site, _cfg.siteId)),
                    host: _host,
                    account: key,
                    site: _publishedSite,
                    siteId: _cfg.host == _host ? _cfg.siteId : '',
                    projectId: account?.projectId ?? '',
                    published: _cfg.host == _host && _cfg.url.isNotEmpty,
                  ),
                ]),
                const SizedBox(height: 14),
                note(
                  tr(
                    'Cada publicação substitui a anterior no mesmo endereço. Links diretos para '
                    'páginas (ex.: /produto) já funcionam: o Flutteryx manda todo endereço para o app.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
