import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/deep_links.dart' show domainOf;
import '../../core/project/web_deploy.dart';
import '../editor/dialogs.dart';
import '../../app/links.dart';

/// How the hosts are called; replaced in tests.
final deploySendProvider = Provider<DeploySend>((ref) => httpSend);

/// Configurações do app › Publicar › Domínio: the person's own domain on the
/// published site, with the DNS records to create and whether it works yet.
/// Always has a way to the host's own page.
class PublishDomainPanel extends ConsumerStatefulWidget {
  const PublishDomainPanel({
    super.key,
    required this.host,
    required this.account,
    required this.site,
    this.siteId = '',
    this.projectId = '',
    required this.published,
  });

  final DeployHost host;

  /// The token (or Firebase's service account); null when not connected.
  final String? account;
  final String site;
  final String siteId;

  /// Firebase's project.
  final String projectId;

  /// The site is on [host] already (a domain needs a site to go to).
  final bool published;

  @override
  ConsumerState<PublishDomainPanel> createState() => _PublishDomainPanelState();
}

class _PublishDomainPanelState extends ConsumerState<PublishDomainPanel> {
  final _domain = TextEditingController();
  List<SiteDomain>? _domains;
  bool _busy = false;
  String? _error;

  bool get _ready => widget.published && widget.account != null;

  @override
  void initState() {
    super.initState();
    if (_ready) WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _domain.dispose();
    super.dispose();
  }

  /// Does [change] and reads the domains again.
  Future<bool> _run([Future<void> Function(WebDeployer d)? change]) async {
    if (!mounted || _busy) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    var ok = false;
    try {
      final d = WebDeployer(send: ref.read(deploySendProvider));
      if (change != null) await change(d);
      ok = true;
      final list = await d.domains(
        widget.host,
        key: widget.account!,
        site: widget.site,
        siteId: widget.siteId,
      );
      if (mounted) setState(() => _domains = list);
    } on DeployException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on SocketException {
      if (mounted) setState(() => _error = tr('Sem internet: não deu para falar com o serviço.'));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return ok;
  }

  Future<void> _add() async {
    final domain = domainOf(_domain.text);
    final error = domainError(domain);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final ok = await _run(
      (d) => d.addDomain(
        widget.host,
        domain,
        key: widget.account!,
        site: widget.site,
        siteId: widget.siteId,
      ),
    );
    if (ok && mounted) _domain.clear();
  }

  Future<void> _remove(SiteDomain x) async {
    final ok = await confirm(
      context,
      '${tr('Remover')} ${x.name}?',
      tr('O site deixa de abrir por esse domínio. O endereço gratuito continua funcionando.'),
    );
    if (!ok) return;
    await _run(
      (d) => d.removeDomain(
        widget.host,
        x.name,
        key: widget.account!,
        site: widget.site,
        siteId: widget.siteId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    Widget note(String t) => Text(t, style: TextStyle(fontSize: 12, color: c.textMuted));
    void openHost() => openUrl(
      widget.host.domainPage(switch (widget.host) {
        DeployHost.firebase => widget.projectId,
        _ => widget.published ? widget.site : '',
      }),
    );
    final openLabel = Text(trf('Configurar em {0}', [widget.host.label]));
    if (!_ready) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          note(
            widget.account == null
                ? tr('Conecte a conta e publique o site; depois coloque aqui o seu domínio.')
                : tr('Publique o site primeiro; depois coloque aqui o seu domínio.'),
          ),
          if (widget.host != DeployHost.firebase || widget.projectId.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton(onPressed: openHost, child: openLabel),
          ],
        ],
      );
    }
    final domains = _domains ?? const <SiteDomain>[];
    final pending = domains.any((d) => !d.active);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        note(tr('Use um domínio seu no lugar do endereço gratuito.')),
        const SizedBox(height: 10),
        Row(
          children: [
            SizedBox(
              width: 320,
              child: TextField(
                key: const ValueKey('domain-field'),
                controller: _domain,
                style: monoStyle(size: 13),
                decoration: const InputDecoration(isDense: true, hintText: 'www.seusite.com.br'),
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: _busy ? null : _add, child: Text(tr('Adicionar domínio'))),
            const SizedBox(width: 4),
            TextButton(onPressed: openHost, child: openLabel),
            if (_busy) ...[
              const SizedBox(width: 10),
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          SelectableText(_error!, style: const TextStyle(fontSize: 12.5, color: Loom.error)),
        ],
        for (final d in domains) ..._domainRows(d, c, note),
        if (pending) ...[
          const SizedBox(height: 12),
          note(
            tr(
              'Crie esses registros na página de DNS de onde você comprou o domínio (Registro.br, '
              'GoDaddy, Hostinger…). Costuma levar alguns minutos, mas pode chegar a 48 horas.',
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _run,
              icon: const Icon(TablerIcons.refresh, size: 14),
              label: Text(tr('Verificar de novo')),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _domainRows(SiteDomain d, LoomColors c, Widget Function(String) note) => [
    const SizedBox(height: 12),
    Divider(height: 1, color: c.border),
    const SizedBox(height: 8),
    Row(
      children: [
        StatusDot(color: d.active ? Loom.success : Loom.warning),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  d.name,
                  overflow: TextOverflow.ellipsis,
                  style: monoStyle(size: 13, color: c.textStrong),
                ),
              ),
              const SizedBox(width: 10),
              note(d.active ? tr('Funcionando') : tr('Esperando o DNS')),
            ],
          ),
        ),
        if (d.active)
          PanelIconButton(
            icon: TablerIcons.external_link,
            tooltip: tr('Abrir'),
            onPressed: () => openUrl('https://${d.name}'),
          ),
        PanelIconButton(
          icon: TablerIcons.trash,
          tooltip: tr('Remover'),
          onPressed: _busy ? null : () => _remove(d),
        ),
      ],
    ),
    if (!d.active && d.records.isEmpty)
      Padding(
        padding: const EdgeInsets.only(left: 14, top: 4),
        child: note(
          trf('{0} ainda está preparando este domínio. Verifique de novo em um minuto.', [
            widget.host.label,
          ]),
        ),
      ),
    if (!d.active && d.records.isNotEmpty) ...[
      const SizedBox(height: 6),
      Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Column(
          children: [
            _recordRow(c, [tr('Tipo'), tr('Nome'), tr('Valor')]),
            for (final r in d.records)
              _recordRow(c, [r.type, r.hostOf(d.apex), r.value], record: r),
          ],
        ),
      ),
    ],
  ];

  /// Type, name and value; [record] null is the header.
  Widget _recordRow(LoomColors c, List<String> cells, {DnsRecord? record}) {
    final style = record == null
        ? TextStyle(fontSize: 12, color: c.textMuted)
        : monoStyle(size: 12, color: c.text);
    Widget copy(String v) => PanelIconButton(
      icon: TablerIcons.copy,
      tooltip: S.copy,
      onPressed: () => Clipboard.setData(ClipboardData(text: v)),
    );
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(width: 70, child: Text(cells[0], style: style)),
          SizedBox(
            width: 210,
            child: Row(
              children: [
                Flexible(
                  child: Tooltip(
                    message: record == null ? '' : cells[1],
                    child: Text(cells[1], overflow: TextOverflow.ellipsis, style: style),
                  ),
                ),
                if (record != null) copy(cells[1]),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Tooltip(
                    message: record == null ? '' : cells[2],
                    child: Text(cells[2], overflow: TextOverflow.ellipsis, style: style),
                  ),
                ),
                if (record != null) copy(cells[2]),
                if (record?.remove ?? false) ...[
                  const SizedBox(width: 8),
                  Text(
                    tr('apague este registro'),
                    style: const TextStyle(fontSize: 12, color: Loom.warning),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
