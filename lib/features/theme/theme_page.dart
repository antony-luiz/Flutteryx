import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../app/ui_kit.dart';
import '../../app/theme.dart';
import '../../core/codec/expr_eval.dart';
import '../../core/parser/dart_parser.dart';
import '../../core/theme/theme_codec.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../properties/color_picker.dart';
import 'fonts_panel.dart';
import 'icon_packs_panel.dart';

import '../../app/i18n.dart';

/// Theme colors, like FlutterFlow's Theme Settings → Colors.
class ThemePage extends ConsumerWidget {
  const ThemePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    final ctrl = ref.read(editorProvider.notifier);
    final ff = ctrl.flutterFlowTheme;
    final appColors = ctrl.appColors;

    Future<void> pick(Color initial, void Function(int argb) onPicked) async {
      final r = await pickColor(context, initial: initial, showProjectColors: false);
      if (r == null) return;
      final col = evalAs<Color>(parseExpression(r), const EvalEnv());
      if (col != null) onPicked(col.toARGB32());
    }

    Future<void> add() async {
      final name = await showTextInput(
        context,
        tr('Nova cor'),
        hint: 'ex.: destaque',
        action: S.create,
      );
      if (name == null || name.trim().isEmpty || !context.mounted) return;
      await pick(const Color(0xFF22D3EE), (v) => ctrl.themeAddColor(name, v));
    }

    Future<void> remove(String name) async {
      final uses = ctrl.colorUsages(name);
      final ok = await confirm(
        context,
        trf('Remover a cor {0}?', [name]),
        uses == 0
            ? tr('A cor não é usada no código.')
            : trf('Ela é usada {0} vez(es); esses usos vão deixar de compilar.', [uses]),
      );
      if (ok) ctrl.themeRemoveColor(name);
    }

    Widget section(String title, List<Widget> cards) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(color: c.textMuted, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: cards),
        ],
      ),
    );

    final children = <Widget>[];
    if (ff != null) {
      for (final mode in ff.modes.entries) {
        final byName = {for (final e in mode.value) e.name: e};
        final grouped = <String>{};
        final sections = <Widget>[];
        for (final g in flutterFlowColorGroups.entries) {
          final items = [for (final n in g.value) ?byName[n]];
          grouped.addAll(g.value);
          if (items.isEmpty) continue;
          sections.add(
            section(tr(g.key), [
              for (final e in items)
                _ColorCard(
                  name: e.name,
                  color: Color(e.value),
                  onTap: () => pick(Color(e.value), (v) => ctrl.themeSetColor(mode.key, e.name, v)),
                ),
            ]),
          );
        }
        final custom = mode.value.where((e) => !grouped.contains(e.name)).toList();
        if (custom.isNotEmpty) {
          sections.add(
            section(tr('Cores personalizadas'), [
              for (final e in custom)
                _ColorCard(
                  name: e.name,
                  color: Color(e.value),
                  onTap: () => pick(Color(e.value), (v) => ctrl.themeSetColor(mode.key, e.name, v)),
                  onRemove: () => remove(e.name),
                ),
            ]),
          );
        }
        children.add(_Panel(title: mode.key, children: sections));
      }
    } else {
      children.add(
        _Panel(
          title: tr('Cores do tema (claro e escuro)'),
          children: [
            Text(
              tr(
                'Crie as cores do app: primary, secondary, textos, fundos… '
                'já com valores prontos para o tema claro (e para o escuro, com o modo escuro '
                'ligado). As páginas usam AppTheme.of(context).primary.',
              ),
              style: TextStyle(color: c.textMuted),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: ctrl.createAppTheme,
                icon: const Icon(TablerIcons.palette, size: 16),
                label: Text(tr('Criar cores do tema')),
              ),
            ),
            const SizedBox(height: 14),
          ],
        ),
      );
    }
    // Older Flutteryx apps kept colors in AppColors: one click moves them
    // into the theme, so the app has a single color system.
    if (!ctrl.isFlutterFlowProject && (appColors?.colors.isNotEmpty ?? false)) {
      children.add(
        _Panel(
          title: tr('Cores antigas (lib/theme/app_colors.dart)'),
          children: [
            Text(
              tr(
                'Estas cores não mudam com o modo escuro. Converta para usar só as cores do tema: '
                'background vira primaryBackground, text vira primaryText… e o código passa a usar '
                'AppTheme.of(context).',
              ),
              style: TextStyle(color: c.textMuted),
            ),
            const SizedBox(height: 10),
            section('', [
              for (final e in appColors!.colors)
                _ColorCard(
                  name: e.name,
                  color: Color(e.value),
                  onTap: () => pick(Color(e.value), (v) => ctrl.themeSetColor(null, e.name, v)),
                  onRemove: () => remove(e.name),
                ),
            ]),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () {
                  final kept = ctrl.migrateAppColorsToTheme();
                  if (kept > 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          trf(
                            '{0} uso(s) ficaram como AppColors (sem context, ex.: valor padrão de '
                            'parâmetro). Ajuste-os pela aba Código.',
                            [kept],
                          ),
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(TablerIcons.arrows_exchange, size: 16),
                label: Text(tr('Converter para o tema')),
              ),
            ),
            const SizedBox(height: 14),
          ],
        ),
      );
    }

    return Container(
      color: c.bg,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
            children: [
              SectionPageHeader(
                icon: TablerIcons.contrast,
                title: tr('Tema'),
                subtitle: tr('Fonte, ícones e cores usados em todo o app.'),
              ),
              const FontsPanel(),
              const IconPacksPanel(),
              _DarkModeCard(ctrl: ctrl),
              _Material3Card(ctrl: ctrl),
              const SizedBox(height: 18),
              Row(
                children: [
                  Text(
                    tr('Cores'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: add,
                    icon: const Icon(TablerIcons.plus, size: 16),
                    label: Text(tr('Adicionar cor')),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                ff != null
                    ? trf('Cores do tema do projeto ({0}). Clique numa cor para editar.', [
                        ctrl.isFlutterFlowProject
                            ? 'lib/flutter_flow/flutter_flow_theme.dart'
                            : 'lib/theme/app_theme.dart',
                      ])
                    : tr('Clique numa cor para editar.'),
                style: TextStyle(color: c.textMuted),
              ),
              const SizedBox(height: 18),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Tema › Material 3: the app's look (Material 3, Flutter's default, or the
/// older Material 2 FlutterFlow uses).
class _Material3Card extends StatelessWidget {
  const _Material3Card({required this.ctrl});
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final on = ctrl.material3;
    if (on == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: LoomCard(
        child: Row(
          children: [
            Icon(TablerIcons.sparkles, size: 20, color: c.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Material 3'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr(
                      'Ligado: botões, campos e cartões no visual Material 3 (padrão do Flutter). '
                      'Desligado: visual Material 2.',
                    ),
                    style: TextStyle(fontSize: 12, color: c.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            LoomSwitch(value: on, onChanged: ctrl.setMaterial3),
          ],
        ),
      ),
    );
  }
}

/// Tema › Modo escuro: turns the project's light/dark mode on or off.
class _DarkModeCard extends StatelessWidget {
  const _DarkModeCard({required this.ctrl});
  final EditorController ctrl;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final on = ctrl.darkModeEnabled;
    final ff = ctrl.isFlutterFlowProject;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(context, on, ff),
          if (on) ...[
            Divider(height: 22, color: c.border),
            Row(
              children: [
                Icon(TablerIcons.devices, size: 20, color: c.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Seguir o modo do aparelho'),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr(
                          'Ligado: o app abre claro ou escuro conforme o celular ou computador. '
                          'Desligado: abre no claro. A ação "Modo claro / escuro" troca nos dois casos.',
                        ),
                        style: TextStyle(fontSize: 12, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                LoomSwitch(value: ctrl.followsDevice, onChanged: ctrl.setFollowsDevice),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, bool on, bool ff) {
    final c = LoomColors.of(context);
    return Row(
      children: [
        Icon(on ? TablerIcons.moon : TablerIcons.moon, size: 20, color: c.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Modo escuro'),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                on
                    ? (ff
                          ? tr(
                              'O app tem tema claro e escuro: as cores atuais são do tema claro e o '
                              'tema escuro tem as próprias cores abaixo. Troque com a ação "Modo '
                              'claro / escuro" e veja no editor pelo botão de sol/lua.',
                            )
                          : tr(
                              'O app tem tema claro e escuro: as cores do tema (AppTheme) têm um '
                              'lado claro e um escuro, e o Material usa a mesma cor-semente. Troque '
                              'com a ação "Modo claro / escuro" e veja no editor pelo botão de '
                              'sol/lua.',
                            ))
                    : tr(
                        'Ative para o app ter tema claro e escuro. As cores atuais ficam no tema '
                        'claro.',
                      ),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        LoomSwitch(value: on, onChanged: ctrl.setDarkModeEnabled),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _ColorCard extends StatelessWidget {
  const _ColorCard({required this.name, required this.color, this.onTap, this.onRemove});
  final String name;
  final Color color;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 140,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 46,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: c.border),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: name,
                    child: Text(
                      themeColorLabel(name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                    ),
                  ),
                ),
                if (onRemove != null)
                  InkWell(
                    onTap: onRemove,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(TablerIcons.x, size: 14, color: c.textMuted),
                    ),
                  ),
              ],
            ),
            Text(
              '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}'
              '${(color.toARGB32() >> 24) == 0xFF ? '' : ' · ${((color.toARGB32() >> 24) * 100 / 255).round()}%'}',
              style: TextStyle(
                fontSize: 11,
                color: c.textMuted,
                fontFamily: loomMono,
                fontFamilyFallback: loomMonoFallback,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
