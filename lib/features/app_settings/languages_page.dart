import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/i18n/translations.dart';
import '../ai/ai_complete.dart';
import '../editor/editor_controller.dart';
import '../editor/widgets.dart' show SyncedTextField;

/// Configurações do app › Idiomas: the app's languages, the primary one, the
/// texts of every page and component in each language, and "Traduzir tudo"
/// with the AI (FlutterFlow's App Settings › Languages).
class LanguagesPage extends ConsumerStatefulWidget {
  const LanguagesPage({super.key});

  @override
  ConsumerState<LanguagesPage> createState() => _LanguagesPageState();
}

class _LanguagesPageState extends ConsumerState<LanguagesPage> {
  late final _ctrl = ref.read(editorProvider.notifier);
  String _first = 'pt';
  String _second = 'en';
  bool _translating = false;
  String _filter = '';
  final _open = <String>{};

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _translateAll(Translations t) async {
    if (!aiConnected(ref.read)) {
      _snack(tr('Configure uma chave de API em Configurações › IA para traduzir.'));
      return;
    }
    final from = t.languages.first;
    setState(() => _translating = true);
    try {
      for (final to in t.languages.skip(1)) {
        final missing = <String, String>{
          for (final g in t.groups)
            for (final x in g.texts)
              if ((x.values[from] ?? '').trim().isNotEmpty && (x.values[to] ?? '').trim().isEmpty)
                x.key: x.values[from]!,
        };
        if (missing.isEmpty) continue;
        final done = await aiTranslate(ref.read, missing, from: from, to: to);
        if (done.isNotEmpty) _ctrl.applyTranslations(to, done);
      }
      _snack(tr('Textos traduzidos.'));
    } catch (e) {
      _snack(trf('Não deu para traduzir: {0}', [e]));
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(editorProvider.select((s) => s.revision));
    final c = LoomColors.of(context);
    final t = _ctrl.translations;
    final ff = _ctrl.isFlutterFlowProject;
    return Container(
      color: c.bg,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionPageHeader(
                  icon: TablerIcons.language,
                  title: tr('Idiomas'),
                  subtitle: tr('Escolha os idiomas do app e traduza os textos de cada tela.'),
                ),
                if (t == null) ..._enable(c, ff) else ..._languages(c, t),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _enable(LoomColors c, bool ff) => [
    _Box(
      title: tr('Ativar idiomas'),
      children: [
        Text(
          ff
              ? tr(
                  'Este projeto do FlutterFlow não tem lib/flutter_flow/internationalization.dart.',
                )
              : tr(
                  'O Flutteryx cria lib/l10n/app_translations.dart (Flutter puro, sem pacote) e '
                  'liga o app no main.dart. Depois os textos de cada tela podem ser traduzidos.',
                ),
          style: TextStyle(fontSize: 12.5, color: c.textMuted),
        ),
        if (!ff) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _langDropdown(
                  tr('Idioma principal'),
                  _first,
                  (v) => setState(() => _first = v),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _langDropdown(
                  tr('Segundo idioma'),
                  _second,
                  (v) => setState(() => _second = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _first == _second
                  ? null
                  : () {
                      final e = _ctrl.enableLanguages([_first, _second]);
                      if (e != null) _snack(e);
                    },
              icon: const Icon(TablerIcons.language, size: 16),
              label: Text(tr('Ativar idiomas')),
            ),
          ),
        ],
      ],
    ),
  ];

  Widget _langDropdown(String label, String value, ValueChanged<String> on, {Set<String>? only}) {
    final c = LoomColors.of(context);
    final codes = only ?? knownLanguages.keys.toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: c.text2)),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: ValueKey('$label:$value'),
          initialValue: codes.contains(value) ? value : null,
          isDense: true,
          isExpanded: true,
          items: [
            for (final code in codes)
              DropdownMenuItem(value: code, child: Text('${languageName(code)} ($code)')),
          ],
          onChanged: (v) {
            if (v != null) on(v);
          },
        ),
      ],
    );
  }

  List<Widget> _languages(LoomColors c, Translations t) {
    final primary = t.languages.first;
    final addable = knownLanguages.keys.where((k) => !t.languages.contains(k)).toSet();
    final s = ref.read(editorProvider);
    final pages = s.classes.values.where((x) => s.isDesignFile(x.file));
    final fixed = [
      for (final p in pages)
        if (_ctrl.fixedTextsOf(p.name) case final n when n > 0) (p.name, n),
    ];
    final total = t.groups.fold(0, (a, g) => a + g.texts.length);
    return [
      _Box(
        title: tr('Idiomas do app'),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final l in t.languages)
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                  decoration: BoxDecoration(
                    color: c.surface2,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: l == primary ? c.accent : c.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${languageName(l)} ($l)'),
                      if (l == primary) ...[
                        const SizedBox(width: 6),
                        Text(tr('Principal'), style: TextStyle(fontSize: 11, color: c.accent)),
                      ],
                      if (t.languages.length > 1)
                        IconButton(
                          tooltip: tr('Remover idioma'),
                          iconSize: 14,
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _ctrl.removeLanguage(l),
                          icon: const Icon(TablerIcons.x),
                        ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _langDropdown(
                  tr('Idioma principal'),
                  primary,
                  _ctrl.setPrimaryLanguage,
                  only: t.languages.toSet(),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _langDropdown(
                  tr('Idioma exibido no editor'),
                  _ctrl.previewLanguage.isEmpty ? primary : _ctrl.previewLanguage,
                  _ctrl.setPreviewLanguage,
                  only: t.languages.toSet(),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: addable.isEmpty
                    ? const SizedBox()
                    : _langDropdown(tr('Adicionar idioma'), '', _ctrl.addLanguage, only: addable),
              ),
            ],
          ),
        ],
      ),
      if (fixed.isNotEmpty)
        _Box(
          title: tr('Textos fixos'),
          children: [
            Text(
              tr(
                'Estes textos ainda estão escritos direto no código e não mudam com o idioma. '
                'Torne-os traduzíveis para editar cada idioma aqui.',
              ),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
            const SizedBox(height: 8),
            for (final (name, n) in fixed)
              Row(
                children: [
                  ListDot(
                    active: false,
                    square: !(ref.read(editorProvider).classes[name]?.isPage ?? true),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(name)),
                  Text(trf('{0} texto(s)', [n]), style: monoStyle(size: 12, color: c.textMuted)),
                  TextButton(
                    onPressed: () {
                      final done = _ctrl.makeTextsTranslatable(name);
                      _snack(trf('{0} texto(s) agora traduzíveis.', [done]));
                    },
                    child: Text(tr('Tornar traduzíveis')),
                  ),
                ],
              ),
            if (fixed.length > 1)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () {
                    var done = 0;
                    for (final (name, _) in fixed) {
                      done += _ctrl.makeTextsTranslatable(name);
                    }
                    _snack(trf('{0} texto(s) agora traduzíveis.', [done]));
                  },
                  child: Text(tr('Tornar todos traduzíveis')),
                ),
              ),
          ],
        ),
      _Box(
        title: tr('Traduções'),
        trailing: FilledButton.icon(
          onPressed: _translating || t.languages.length < 2 ? null : () => _translateAll(t),
          icon: _translating
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(TablerIcons.language, size: 16),
          label: Text(tr('Traduzir tudo')),
        ),
        children: [
          Text(
            trf(
              '{0} texto(s). "Traduzir tudo" preenche com a IA os que faltam em cada idioma, '
              'a partir do idioma principal.',
              [total],
            ),
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
          const SizedBox(height: 10),
          TextField(
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(TablerIcons.search, size: 16),
              hintText: tr('Buscar texto'),
            ),
            onChanged: (v) => setState(() => _filter = v.toLowerCase()),
          ),
          const SizedBox(height: 10),
          for (final g in t.groups)
            if (g.texts.isNotEmpty) _group(c, t, g),
        ],
      ),
    ];
  }

  Widget _group(LoomColors c, Translations t, TranslationGroup g) {
    final texts = _filter.isEmpty
        ? g.texts
        : g.texts
              .where((x) => x.values.values.any((v) => v.toLowerCase().contains(_filter)))
              .toList();
    if (texts.isEmpty) return const SizedBox.shrink();
    final open = _open.contains(g.name) || _filter.isNotEmpty;
    final missing = texts.where((x) => t.languages.any((l) => (x.values[l] ?? '').isEmpty)).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => open ? _open.remove(g.name) : _open.add(g.name)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(
                children: [
                  Icon(open ? TablerIcons.chevron_down : TablerIcons.chevron_right, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      g.name.isEmpty ? tr('Sem nome') : g.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (missing > 0)
                    Text(
                      trf('{0} sem tradução', [missing]),
                      style: const TextStyle(fontSize: 11.5, color: Loom.warning),
                    ),
                  const SizedBox(width: 10),
                  Text('${texts.length}', style: monoStyle(size: 12, color: c.textMuted)),
                ],
              ),
            ),
          ),
          if (open)
            for (final x in texts)
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 90,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(x.key, style: monoStyle(size: 11, color: c.textMuted)),
                      ),
                    ),
                    for (final l in t.languages) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: SyncedTextField(
                          key: ValueKey('tr:${x.key}:$l'),
                          value: x.values[l] ?? '',
                          hint: languageName(l),
                          onChanged: (v) => _ctrl.setTranslation(x.key, l, v),
                        ),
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

class _Box extends StatelessWidget {
  const _Box({required this.title, required this.children, this.trailing});
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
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
          Row(
            children: [
              Expanded(child: SectionLabel(title)),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}
