import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/page_models.dart';
import '../ai/ai_controller.dart';
import '../../core/project/project_import.dart';
import 'editor_controller.dart';
import 'import_project_dialog.dart';

/// "Nova página" / "Novo componente": a blank one right away, or one made
/// by the AI (IA tab) from a model, a Figma frame or a description.
Future<void> showNewPageDialog(BuildContext context, WidgetRef ref, {required bool page}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _NewPageDialog(page: page),
    );

class _NewPageDialog extends ConsumerStatefulWidget {
  const _NewPageDialog({required this.page});
  final bool page;

  @override
  ConsumerState<_NewPageDialog> createState() => _NewPageDialogState();
}

class _NewPageDialogState extends ConsumerState<_NewPageDialog> {
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _page => widget.page;
  List<PageModel> get _models => _page ? pageModels : componentModels;

  void _blank() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final ctrl = ref.read(editorProvider.notifier);
    final made = _page ? ctrl.createPage(name) : ctrl.createComponent(name);
    if (made != null) Navigator.pop(context);
  }

  /// Hands [r] to the IA tab and shows it.
  void _toAi(AiRequest r) {
    ref.read(aiRequestProvider.notifier).set(r);
    ref.read(editorProvider.notifier).setView(EditorView.ai);
    Navigator.pop(context);
  }

  /// [m] written into the project straight from its code (no AI).
  Future<void> _fromModel(PageModel m) async {
    setState(() => _busy = true);
    try {
      final made = await ref.read(editorProvider.notifier).createFromModel(m, _name.text);
      if (made != null && mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Importar de outro projeto", on this kind.
  void _import() {
    // The dialog closes: the next one opens on the navigator's context.
    final outer = Navigator.of(context).context;
    Navigator.pop(context);
    showImportFromProjectDialog(outer, kind: _page ? ImportKind.page : ImportKind.component);
  }

  void _describe() {
    final name = _name.text.trim();
    final text = _page
        ? (name.isEmpty
              ? tr('Crie uma página nova neste projeto que ')
              : trf('Crie uma página nova neste projeto chamada "{0}" que ', [name]))
        : (name.isEmpty
              ? tr('Crie um componente novo neste projeto que ')
              : trf('Crie um componente novo neste projeto chamado "{0}" que ', [name]));
    _toAi(AiRequest.draft(text));
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 920, maxHeight: (size.height - 80).clamp(360, 760)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _page ? S.newPage : S.newComponent,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _name,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: _page ? tr('Nome da página') : tr('Nome do componente'),
                        hintText: _page ? S.pageNameHint : S.componentNameHint,
                      ),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _blank(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _name.text.trim().isEmpty || _busy ? null : _blank,
                    child: Text(tr('Criar em branco')),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SectionLabel(tr('COMEÇAR DE UM MODELO')),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(TablerIcons.sparkles, size: 14, color: c.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr(
                        'Os modelos são criados na hora, com as cores do tema do projeto. '
                        'Imagem, Figma e descrição usam a IA (aba IA), com o seu plano ou '
                        'créditos da IA configurada.',
                      ),
                      style: TextStyle(fontSize: 11.5, color: c.textMuted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: _page ? 170 : 280,
                    mainAxisExtent: _page ? 290 : 190,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: _models.length,
                  itemBuilder: (context, i) {
                    final m = _models[i];
                    return _ModelCard(model: m, onTap: _busy ? null : () => _fromModel(m));
                  },
                ),
              ),
              if (_busy) const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _toAi(
                                  AiRequest.figma(name: _name.text.trim(), component: !_page),
                                ),
                          icon: const Icon(TablerIcons.vector, size: 16),
                          label: Text(tr('Importar do Figma')),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _toAi(
                                  AiRequest.image(name: _name.text.trim(), component: !_page),
                                ),
                          icon: const Icon(TablerIcons.photo_plus, size: 16),
                          label: Text(tr('A partir de uma imagem')),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _import,
                          icon: const Icon(TablerIcons.download, size: 16),
                          label: Text(S.importFromProject),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _describe,
                          icon: const Icon(TablerIcons.sparkles, size: 16),
                          label: Text(tr('Descrever para a IA')),
                        ),
                      ],
                    ),
                  ),
                  TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A model: its picture, name and what it has.
class _ModelCard extends StatelessWidget {
  const _ModelCard({required this.model, required this.onTap});
  final PageModel model;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Tooltip(
      message: tr('Criar com a IA a partir deste modelo'),
      child: Material(
        color: c.surface2,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Container(
                    color: c.bg,
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                    alignment: model.component ? Alignment.center : Alignment.topCenter,
                    child: Image.asset(
                      model.preview,
                      fit: model.component ? BoxFit.contain : BoxFit.fitWidth,
                      alignment: Alignment.topCenter,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (context, error, stack) =>
                          Center(child: Icon(model.icon, size: 34, color: c.textMuted)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(model.icon, size: 14, color: c.textSecondary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              model.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        model.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: c.textMuted),
                      ),
                    ],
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
