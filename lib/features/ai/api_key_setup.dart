import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ai/api_models.dart';
import '../../core/ai/api_providers.dart';
import '../../app/links.dart';
import 'api_keys.dart';

/// "Configure uma chave de API": Google Gemini recommended (free key, a
/// button straight to the page that shows it), or any other AI's key.
class ApiKeySetupCard extends ConsumerStatefulWidget {
  const ApiKeySetupCard({super.key, this.compact = false});

  /// In Configurações (no big title).
  final bool compact;

  @override
  ConsumerState<ApiKeySetupCard> createState() => _ApiKeySetupCardState();
}

class _ApiKeySetupCardState extends ConsumerState<ApiKeySetupCard> {
  ApiProvider _provider = ApiProvider.google;
  final _key = TextEditingController();
  final _base = TextEditingController();
  bool _show = false;

  /// The model chosen ('' = the provider's recommended one).
  String _model = '';

  @override
  void dispose() {
    _key.dispose();
    _base.dispose();
    super.dispose();
  }

  void _save() {
    final ctrl = ref.read(apiKeysProvider.notifier);
    if (_provider == ApiProvider.custom) {
      if (_base.text.trim().isEmpty || _model.trim().isEmpty) return;
      ctrl.setCustomBase(_base.text);
    }
    if (_model.trim().isNotEmpty) ctrl.setModel(_provider, _model);
    ctrl.setKey(_provider, _key.text);
    _key.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final p = _provider;
    return LoomCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.compact) ...[
            Row(
              children: [
                Icon(TablerIcons.key, size: 18, color: c.textSecondary),
                const SizedBox(width: 8),
                Text(
                  tr('Configure uma chave de API'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'Para usar a IA, cole a chave de API de uma IA. Recomendamos a do Google '
                '(Gemini): é grátis, sem cartão. A chave fica só neste computador, protegida '
                'pelo Windows.',
              ),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<ApiProvider>(
                  initialValue: p,
                  isExpanded: true,
                  isDense: true,
                  decoration: InputDecoration(labelText: tr('IA')),
                  items: [
                    for (final x in ApiProvider.values)
                      DropdownMenuItem(
                        value: x,
                        child: Text(
                          x.recommended ? '${tr(x.label)}  ·  ${tr('recomendado')}' : tr(x.label),
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _provider = v ?? ApiProvider.google;
                    _model = '';
                  }),
                ),
              ),
              const SizedBox(width: 10),
              if (p.keyPage.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => openUrl(p.keyPage),
                  icon: const Icon(TablerIcons.external_link, size: 15),
                  label: Text(
                    p == ApiProvider.google
                        ? tr('Pegar chave grátis do Google')
                        : tr('Pegar chave'),
                  ),
                ),
            ],
          ),
          if (p == ApiProvider.google) ...[
            const SizedBox(height: 6),
            Text(
              tr(
                'Abre o Google AI Studio: entre com sua conta Google, clique em "Create API '
                'key", copie e cole aqui.',
              ),
              style: TextStyle(fontSize: 11.5, color: c.textMuted),
            ),
          ],
          if (p == ApiProvider.custom) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _base,
              style: monoStyle(size: 12.5),
              decoration: InputDecoration(
                isDense: true,
                labelText: tr('Endereço da API (compatível com OpenAI)'),
                hintText: 'https://…/v1',
              ),
            ),
          ],
          const SizedBox(height: 10),
          ApiModelPicker(
            key: ValueKey('models:${p.name}'),
            provider: p,
            value: _model.isEmpty ? p.defaultModel : _model,
            onChanged: (m) => setState(() => _model = m),
            fetch: () => fetchApiModels(
              p,
              _key.text.trim(),
              p == ApiProvider.custom ? _base.text.trim() : p.baseUrl,
            ),
            canFetch: () => _key.text.trim().isNotEmpty,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _key,
                  obscureText: !_show,
                  style: monoStyle(size: 12.5),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: trf('Chave de API de {0}', [tr(p.label)]),
                    suffixIcon: IconButton(
                      iconSize: 16,
                      onPressed: () => setState(() => _show = !_show),
                      icon: Icon(_show ? TablerIcons.eye_off : TablerIcons.eye),
                    ),
                  ),
                  onSubmitted: (_) => _save(),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(onPressed: _save, child: Text(tr('Salvar'))),
            ],
          ),
        ],
      ),
    );
  }
}

/// Configurações › IA › Chaves de API: the saved keys, which one is used,
/// and adding another.
class ApiKeysSection extends ConsumerWidget {
  const ApiKeysSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final s = ref.watch(apiKeysProvider);
    final ctrl = ref.read(apiKeysProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final pr in s.saved)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: pr == s.active ? c.accent : c.border),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: tr('Usar esta'),
                  iconSize: 18,
                  onPressed: () => ctrl.setActive(pr),
                  icon: Icon(
                    pr == s.active ? TablerIcons.circle_dot : TablerIcons.circle,
                    color: pr == s.active ? c.accent : c.textMuted,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr(pr.label), style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      ApiModelPicker(
                        key: ValueKey('saved-models:${pr.name}:${s.modelOf(pr)}'),
                        provider: pr,
                        value: s.modelOf(pr),
                        onChanged: (m) => ctrl.setModel(pr, m),
                        fetch: () => s.connections[pr]!.listModels(),
                        canFetch: () => s.connections[pr] != null,
                      ),
                    ],
                  ),
                ),
                if (pr == s.active)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(tr('em uso'), style: TextStyle(fontSize: 11.5, color: c.accent)),
                  ),
                IconButton(
                  tooltip: tr('Remover chave'),
                  iconSize: 16,
                  onPressed: () => ctrl.removeKey(pr),
                  icon: const Icon(TablerIcons.trash),
                ),
              ],
            ),
          ),
        const ApiKeySetupCard(compact: true),
      ],
    );
  }
}

/// The model of an API: the ones ready for code (recommended first), the
/// ones of the account ("Buscar modelos da conta") and any other name typed.
class ApiModelPicker extends StatefulWidget {
  const ApiModelPicker({
    super.key,
    required this.provider,
    required this.value,
    required this.onChanged,
    required this.fetch,
    required this.canFetch,
  });

  final ApiProvider provider;
  final String value;
  final ValueChanged<String> onChanged;
  final Future<List<String>> Function() fetch;
  final bool Function() canFetch;

  @override
  State<ApiModelPicker> createState() => _ApiModelPickerState();
}

class _ApiModelPickerState extends State<ApiModelPicker> {
  static const _other = '\u0000other';
  List<String> _account = const [];
  bool _loading = false;
  String? _error;
  late bool _typing = !_known.contains(widget.value) && widget.value.isNotEmpty;
  late final _typed = TextEditingController(text: _typing ? widget.value : '');

  List<ApiModel> get _presets => presetModels(widget.provider);

  Set<String> get _known => {for (final m in _presets) m.id, ..._account};

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!widget.canFetch()) {
      setState(() => _error = tr('Cole a chave primeiro.'));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.fetch();
      if (!mounted) return;
      setState(() {
        _account = list;
        if (list.isEmpty) _error = tr('A conta não tem modelos de código.');
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final presets = _presets;
    final extra = [
      for (final id in _account)
        if (!presets.any((m) => m.id == id)) id,
    ];
    final selected = _typing ? _other : (_known.contains(widget.value) ? widget.value : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('model:$selected:${_account.length}'),
                initialValue: selected,
                isExpanded: true,
                isDense: true,
                decoration: InputDecoration(labelText: tr('Modelo')),
                hint: Text(widget.value.isEmpty ? tr('Escolha o modelo') : widget.value),
                items: [
                  for (final m in presets)
                    DropdownMenuItem(
                      value: m.id,
                      child: Row(
                        children: [
                          Text(m.id, style: monoStyle(size: 12.5)),
                          if (m.recommended) ...[
                            const SizedBox(width: 8),
                            Text(
                              tr('recomendado'),
                              style: TextStyle(fontSize: 11, color: c.accent),
                            ),
                          ],
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              m.noteText,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: c.textMuted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  for (final id in extra)
                    DropdownMenuItem(
                      value: id,
                      child: Row(
                        children: [
                          Text(id, style: monoStyle(size: 12.5)),
                          const SizedBox(width: 10),
                          Text(
                            tr('da sua conta'),
                            style: TextStyle(fontSize: 11.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  DropdownMenuItem(
                    value: _other,
                    child: Text(tr('Outro modelo (digitar o nome)…')),
                  ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  if (v == _other) {
                    setState(() => _typing = true);
                    return;
                  }
                  setState(() => _typing = false);
                  widget.onChanged(v);
                },
              ),
            ),
            if (widget.provider != ApiProvider.custom) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: tr('Buscar os modelos da sua conta'),
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: _loading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(TablerIcons.refresh, size: 15),
                  label: Text(tr('Buscar na conta')),
                ),
              ),
            ],
          ],
        ),
        if (_typing) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _typed,
            autofocus: true,
            style: monoStyle(size: 12.5),
            decoration: InputDecoration(
              isDense: true,
              labelText: tr('Nome do modelo'),
              hintText: widget.provider.defaultModel.isEmpty
                  ? tr('nome do modelo')
                  : widget.provider.defaultModel,
            ),
            onChanged: (v) {
              if (v.trim().isNotEmpty) widget.onChanged(v.trim());
            },
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_error!, style: const TextStyle(fontSize: 11.5, color: Loom.error)),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            tr(
              'Use um modelo que leia código e use ferramentas; os da lista funcionam no Flutteryx.',
            ),
            style: TextStyle(fontSize: 11, color: c.textDim),
          ),
        ),
      ],
    );
  }
}
