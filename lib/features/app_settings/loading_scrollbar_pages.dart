import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/edits/app_loading_codec.dart';
import '../../core/preview/app_widgets/app_loading_indicator.dart';
import '../../core/theme/scrollbar_theme.dart';
import '../../core/theme/theme_codec.dart' show themeColorLabel;
import '../editor/editor_controller.dart';
import '../properties/color_picker.dart';

/// Title, subtitle and content of a settings page.
class _SettingsScaffold extends StatelessWidget {
  const _SettingsScaffold({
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
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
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
                SectionPageHeader(icon: icon, title: title, subtitle: subtitle),
                for (final w in children) ...[w, const SizedBox(height: 16)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({this.title, required this.children});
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

/// A labeled number field that commits on Enter / focus loss.
class _NumberField extends StatefulWidget {
  const _NumberField({required this.label, required this.value, required this.onChanged});
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final _t = TextEditingController(text: _fmt(widget.value));
  final _focus = FocusNode();

  static String _fmt(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _NumberField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && old.value != widget.value) _t.text = _fmt(widget.value);
  }

  @override
  void dispose() {
    _t.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final v = double.tryParse(_t.text.replaceAll(',', '.'));
    if (v != null && v >= 0 && v != widget.value) widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: TextStyle(fontSize: 12, color: c.text2)),
        const SizedBox(height: 6),
        TextField(
          controller: _t,
          focusNode: _focus,
          style: monoStyle(size: 13),
          decoration: const InputDecoration(isDense: true),
          onSubmitted: (_) => _commit(),
        ),
      ],
    );
  }
}

/// A labeled color: chip that opens the picker, × to clear.
class _ColorField extends StatelessWidget {
  const _ColorField({
    required this.label,
    required this.color,
    required this.text,
    required this.onPick,
    this.onClear,
  });
  final String label;
  final Color? color;
  final String text;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: c.text2)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: ColorChip(color: color, label: text, onTap: onPick),
            ),
            if (onClear != null)
              IconButton(
                tooltip: tr('Usar o padrão'),
                iconSize: 16,
                onPressed: onClear,
                icon: const Icon(TablerIcons.x),
              ),
          ],
        ),
      ],
    );
  }
}

Widget _pair(Widget a, Widget b) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Expanded(child: a),
    const SizedBox(width: 16),
    Expanded(child: b),
  ],
);

/// The color a picked code stands for (a theme color or `Color(0x…)`).
Color? _colorOfCode(String code, Map<String, Color> project) {
  final t = code.replaceAll(RegExp(r'\s'), '');
  if (project[t] case final c?) return c;
  final hex = RegExp(r'Color\((0x[0-9A-Fa-f]+|\d+)\)').firstMatch(t)?[1];
  if (hex == null) return null;
  final v = hex.startsWith('0x') ? int.tryParse(hex.substring(2), radix: 16) : int.tryParse(hex);
  return v == null ? null : Color(v);
}

// ------------------------------------------------------------------ loading

/// Configurações do app › Indicador de carregamento: what the app shows
/// while a query or a page loads (FlutterFlow's "Loading indicator").
class LoadingIndicatorPage extends ConsumerStatefulWidget {
  const LoadingIndicatorPage({super.key});

  @override
  ConsumerState<LoadingIndicatorPage> createState() => _LoadingIndicatorPageState();
}

class _LoadingIndicatorPageState extends ConsumerState<LoadingIndicatorPage> {
  late final _ctrl = ref.read(editorProvider.notifier);

  @override
  Widget build(BuildContext context) {
    ref.watch(editorProvider.select((s) => s.revision));
    final c = LoomColors.of(context);
    final ff = _ctrl.isFlutterFlowProject;
    final ffl = ff ? _ctrl.ffLoading : null;
    final s = ff
        ? LoadingSettings(type: ffl?.type ?? 'foldingCube', size: ffl?.size ?? 50)
        : _ctrl.loadingSettings;
    final project = _ctrl.projectColors;
    final Color? color = ff
        ? (ffl == null ? null : _colorOfCode(ffl.color, project))
        : (s.color == null ? null : Color(s.color!));
    final colorText = ff
        ? (ffl == null ? '—' : themeColorLabel(ffl.color))
        : (s.color == null
              ? tr('Cor primária do tema')
              : '#${s.color!.toRadixString(16).toUpperCase()}');
    final preview = color ?? Theme.of(context).colorScheme.primary;
    return _SettingsScaffold(
      icon: TablerIcons.refresh,
      title: tr('Indicador de carregamento'),
      subtitle: tr('O que o app mostra enquanto uma consulta ou uma tela carrega.'),
      children: [
        if (ff && ffl == null)
          Text(
            tr(
              'Este projeto ainda não tem consultas com indicador. As novas usam o '
              'escolhido aqui.',
            ),
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
        _Box(
          title: tr('Indicador'),
          children: [
            _pair(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Tipo'), style: TextStyle(fontSize: 12, color: c.text2)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    key: ValueKey('loading-type:${s.type}'),
                    initialValue: s.type,
                    isDense: true,
                    isExpanded: true,
                    items: [
                      for (final e in loadingTypes.entries)
                        if (!ff || e.key != 'linear')
                          DropdownMenuItem(value: e.key, child: Text(tr(e.value))),
                    ],
                    onChanged: (t) {
                      if (t != null) _ctrl.setLoading(s.copyWith(type: t));
                    },
                  ),
                ],
              ),
              _ColorField(
                label: tr('Cor'),
                color: color,
                text: colorText,
                onPick: () async {
                  final code = await pickColor(context, initial: color);
                  if (code == null) return;
                  if (ff) {
                    _ctrl.setLoading(s, ffColor: code);
                  } else {
                    final v = _colorOfCode(code, project);
                    if (v != null) _ctrl.setLoading(s.copyWith(color: v.toARGB32()));
                  }
                },
                onClear: !ff && s.color != null
                    ? () => _ctrl.setLoading(s.copyWith(clearColor: true))
                    : null,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 220,
              child: _NumberField(
                label: tr('Tamanho (diâmetro)'),
                value: s.size,
                onChanged: (v) => _ctrl.setLoading(s.copyWith(size: v.clamp(8, 400))),
              ),
            ),
          ],
        ),
        _Box(
          title: tr('Prévia'),
          children: [
            Container(
              height: 140,
              decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(8)),
              alignment: Alignment.center,
              child: AppLoadingIndicator(
                key: ValueKey('${s.type}:${s.size}:${preview.toARGB32()}'),
                type: s.type == 'linear' ? 'linear' : s.type,
                size: s.size,
                color: preview,
              ),
            ),
          ],
        ),
        Text(
          ff
              ? tr(
                  'Muda o indicador de todas as consultas do projeto, como no FlutterFlow. '
                  'Consultas novas (tabelas, listas, ao carregar a página) já usam este.',
                )
              : tr(
                  'Fica em lib/widgets/app_loading_indicator.dart (Flutter puro, sem pacote). '
                  'Consultas de tabelas, listas e ao carregar a página usam este indicador.',
                ),
          style: TextStyle(fontSize: 12, color: c.textMuted),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- scrollbar

/// Configurações do app › Barra de rolagem: colors, size and behavior of
/// the scrollbars of the whole app (ThemeData.scrollbarTheme).
class ScrollbarSettingsPage extends ConsumerStatefulWidget {
  const ScrollbarSettingsPage({super.key});

  @override
  ConsumerState<ScrollbarSettingsPage> createState() => _ScrollbarSettingsPageState();
}

class _ScrollbarSettingsPageState extends ConsumerState<ScrollbarSettingsPage> {
  late final _ctrl = ref.read(editorProvider.notifier);
  final _previewScroll = ScrollController();

  @override
  void dispose() {
    _previewScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(editorProvider.select((s) => s.revision));
    final c = LoomColors.of(context);
    final cur = _ctrl.scrollbarSettings;
    final s = cur ?? const ScrollbarSettings();
    void set(ScrollbarSettings v) => _ctrl.setScrollbar(v);
    final project = _ctrl.projectColors;

    Widget color(String label, int? v, void Function(int) on, VoidCallback clear) => _ColorField(
      label: label,
      color: v == null ? null : Color(v),
      text: v == null ? tr('Padrão') : '#${v.toRadixString(16).toUpperCase()}',
      onPick: () async {
        final code = await pickColor(context, initial: v == null ? null : Color(v));
        final col = code == null ? null : _colorOfCode(code, project);
        if (col != null) on(col.toARGB32());
      },
      onClear: v == null ? null : clear,
    );

    Widget toggle(String label, bool v, ValueChanged<bool> on) => Row(
      children: [
        Expanded(child: Text(label)),
        LoomSwitch(value: v, onChanged: on),
      ],
    );

    if (!_ctrl.hasThemeData) {
      return _SettingsScaffold(
        icon: TablerIcons.grip_vertical,
        title: tr('Barra de rolagem'),
        subtitle: tr('Cores, tamanho e comportamento das barras de rolagem do app.'),
        children: [
          Text(
            tr('O main.dart não tem um ThemeData para receber a barra de rolagem.'),
            style: TextStyle(color: c.textMuted),
          ),
        ],
      );
    }
    final thumb = s.thumbColor == null ? null : Color(s.thumbColor!);
    return _SettingsScaffold(
      icon: TablerIcons.grip_vertical,
      title: tr('Barra de rolagem'),
      subtitle: tr('Cores, tamanho e comportamento das barras de rolagem do app.'),
      children: [
        _Box(
          title: tr('Cores'),
          children: [
            _pair(
              color(
                tr('Cor da barra'),
                s.thumbColor,
                (v) => set(s.copyWith(thumbColor: v)),
                () => set(s.copyWith(clearThumb: true)),
              ),
              color(
                tr('Cor ao passar o mouse'),
                s.hoverColor,
                (v) => set(s.copyWith(hoverColor: v)),
                () => set(s.copyWith(clearHover: true)),
              ),
            ),
            const SizedBox(height: 12),
            _pair(
              color(
                tr('Cor ao arrastar'),
                s.dragColor,
                (v) => set(s.copyWith(dragColor: v)),
                () => set(s.copyWith(clearDrag: true)),
              ),
              const SizedBox(),
            ),
          ],
        ),
        _Box(
          title: tr('Tamanho'),
          children: [
            _pair(
              _NumberField(
                label: tr('Espessura'),
                value: s.thickness,
                onChanged: (v) => set(s.copyWith(thickness: v)),
              ),
              _NumberField(
                label: tr('Arredondamento'),
                value: s.radius,
                onChanged: (v) => set(s.copyWith(radius: v)),
              ),
            ),
            const SizedBox(height: 12),
            _pair(
              _NumberField(
                label: tr('Comprimento mínimo da barra'),
                value: s.minThumbLength,
                onChanged: (v) => set(s.copyWith(minThumbLength: v)),
              ),
              _NumberField(
                label: tr('Margem nas pontas'),
                value: s.mainAxisMargin,
                onChanged: (v) => set(s.copyWith(mainAxisMargin: v)),
              ),
            ),
            const SizedBox(height: 12),
            _pair(
              _NumberField(
                label: tr('Margem lateral'),
                value: s.crossAxisMargin,
                onChanged: (v) => set(s.copyWith(crossAxisMargin: v)),
              ),
              const SizedBox(),
            ),
          ],
        ),
        _Box(
          title: tr('Comportamento'),
          children: [
            toggle(
              tr('Barra sempre visível'),
              s.thumbVisible,
              (v) => set(s.copyWith(thumbVisible: v)),
            ),
            toggle(
              tr('Trilho sempre visível'),
              s.trackVisible,
              (v) => set(s.copyWith(trackVisible: v)),
            ),
            toggle(
              tr('Interativa (dá para arrastar a barra)'),
              s.interactive,
              (v) => set(s.copyWith(interactive: v)),
            ),
          ],
        ),
        _Box(
          title: tr('Prévia'),
          children: [
            Container(
              height: 120,
              decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(8)),
              child: RawScrollbar(
                controller: _previewScroll,
                thumbVisibility: true,
                trackVisibility: s.trackVisible,
                thickness: s.thickness,
                radius: Radius.circular(s.radius),
                thumbColor: thumb ?? c.textMuted,
                minThumbLength: s.minThumbLength.clamp(1, 400),
                mainAxisMargin: s.mainAxisMargin,
                crossAxisMargin: s.crossAxisMargin,
                interactive: s.interactive,
                child: ListView(
                  controller: _previewScroll,
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < 12; i++)
                      SizedBox(
                        width: 110,
                        child: Center(
                          child: Text('$i', style: TextStyle(color: c.text, fontSize: 18)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                cur == null
                    ? tr('O app usa a barra de rolagem padrão do Flutter.')
                    : tr('Fica no ThemeData do main.dart (tema claro e escuro).'),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
            ),
            if (cur != null)
              TextButton(
                onPressed: () => _ctrl.setScrollbar(null),
                child: Text(tr('Voltar ao padrão')),
              ),
          ],
        ),
      ],
    );
  }
}
