import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../core/theme/theme_codec.dart' show themeColorLabel;
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/codec/dart_writer.dart';
import '../../core/codec/material_names.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';

import '../../app/i18n.dart';

/// Opens the picker; returns Dart source for the chosen color.
Future<String?> pickColor(
  BuildContext context, {
  Color? initial,
  ThemeData? projectTheme,
  bool showProjectColors = true,
}) {
  // Project palette (theme colors or AppColors), as Dart code → color, and
  // the dark side of the theme colors when the project has dark mode.
  var project = const <String, Color>{};
  var dark = const <String, Color>{};
  EditorController? ctrl;
  if (showProjectColors) {
    try {
      final ed = ProviderScope.containerOf(context, listen: false).read(editorProvider.notifier);
      project = ed.projectColors;
      dark = ed.projectDarkColors;
      ctrl = ed;
    } catch (_) {}
  }
  return showDialog<String>(
    context: context,
    builder: (_) => _ColorPickerDialog(
      initial: initial ?? Colors.blue,
      theme: projectTheme,
      project: project,
      dark: dark,
      ctrl: ctrl,
    ),
  );
}

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.initial,
    this.theme,
    this.project = const {},
    this.dark = const {},
    this.ctrl,
  });
  final Color initial;
  final ThemeData? theme;
  final Map<String, Color> project;

  /// Dark-mode value of a theme color (same keys as [project]).
  final Map<String, Color> dark;

  /// Set when the picked color can be saved into the project's theme.
  final EditorController? ctrl;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late final _hex = TextEditingController(text: _hexOf(widget.initial));

  static String _hexOf(Color c) => c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();

  Color get _color => _hsv.toColor();

  void _set(HSVColor h) {
    setState(() => _hsv = h);
    _hex.text = _hexOf(h.toColor());
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  /// Saves the current color as a named theme color and picks it.
  Future<void> _saveToTheme() async {
    final name = await showTextInput(
      context,
      tr('Salvar cor no tema'),
      hint: 'ex.: destaque',
      action: tr('Salvar'),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final code = widget.ctrl!.themeAddColor(name, _color.toARGB32());
    if (code != null && mounted) Navigator.pop(context, code);
  }

  Widget _title(String text, {String? hint}) {
    final c = LoomColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Text(text.toUpperCase(), style: sectionHeaderStyle(c)),
          if (hint != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hint,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.textMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Grid of [count] cells as wide as the space allows.
  Widget _grid(int perRow, double gap, List<Widget> cells) => LayoutBuilder(
    builder: (context, box) {
      final w = (box.maxWidth - gap * (perRow - 1)) / perRow;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final x in cells) SizedBox(width: w, child: x)],
      );
    },
  );

  Widget _picker(LoomColors c) {
    final col = _color;
    final argb = col.toARGB32();
    final r = (argb >> 16) & 0xFF, g = (argb >> 8) & 0xFF, b = argb & 0xFF;
    final alpha = ((argb >> 24) * 100 / 255).round();
    Widget sample(Color bg) => Expanded(
      child: Container(
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(
          'Aa',
          style: TextStyle(color: col, fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 1.25,
          child: LayoutBuilder(
            builder: (context, box) {
              void at(Offset o) => _set(
                _hsv
                    .withSaturation((o.dx / box.maxWidth).clamp(0, 1))
                    .withValue(1 - (o.dy / box.maxHeight).clamp(0, 1)),
              );
              return GestureDetector(
                onPanDown: (d) => at(d.localPosition),
                onPanUpdate: (d) => at(d.localPosition),
                child: CustomPaint(painter: _SvPainter(_hsv)),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        _HueSlider(hue: _hsv.hue, onChanged: (h) => _set(_hsv.withHue(h))),
        Row(
          children: [
            SizedBox(width: 44, child: Text(tr('Alfa'), style: const TextStyle(fontSize: 11.5))),
            Expanded(
              child: Slider(value: _hsv.alpha, onChanged: (a) => _set(_hsv.withAlpha(a))),
            ),
            SizedBox(
              width: 38,
              child: Text('$alpha%', textAlign: TextAlign.right, style: monoStyle(size: 11.5)),
            ),
          ],
        ),
        TextField(
          controller: _hex,
          style: monoStyle(size: 12.5),
          decoration: InputDecoration(prefixText: '0x', hintText: tr('AARRGGBB'), isDense: true),
          onSubmitted: (v) {
            var t = v.replaceAll('#', '').trim();
            if (t.length == 6) t = 'FF$t';
            final n = int.tryParse(t, radix: 16);
            if (n != null) _set(HSVColor.fromColor(Color(n)));
          },
        ),
        const SizedBox(height: 14),
        _title(tr('Cor escolhida')),
        Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: col,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.border),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
                    style: monoStyle(size: 14, color: c.textStrong),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'RGB $r, $g, $b · ${trf('opacidade {0}%', [alpha])}',
                    style: TextStyle(fontSize: 11.5, color: c.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            sample(Colors.white),
            const SizedBox(width: 6),
            sample(const Color(0xFF1D2428)),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    // Apps with theme colors (AppTheme) use only those: no Material scheme.
    final scheme = widget.project.keys.any((k) => k.startsWith('AppTheme.'))
        ? null
        : widget.theme?.colorScheme;
    final size = MediaQuery.sizeOf(context);
    final hasDark = widget.dark.isNotEmpty;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 880,
        height: (size.height - 48).clamp(420, 620).toDouble(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 290,
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
                    decoration: BoxDecoration(
                      border: Border(right: BorderSide(color: c.border)),
                    ),
                    child: SingleChildScrollView(child: _picker(c)),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
                      children: [
                        if (widget.project.isNotEmpty || widget.ctrl != null) ...[
                          _title(
                            tr('Cores do tema'),
                            hint: hasDark
                                ? tr('à esquerda o claro, à direita o escuro')
                                : tr('mudam em todo o app'),
                          ),
                          if (widget.project.isEmpty)
                            Text(
                              tr(
                                'Nenhuma ainda. Escolha uma cor e clique em "Salvar no tema" '
                                'para usá-la em todo o app.',
                              ),
                              style: TextStyle(fontSize: 11.5, color: c.textMuted),
                            )
                          else
                            _grid(3, 6, [
                              for (final e in widget.project.entries)
                                _NamedSwatch(
                                  color: e.value,
                                  dark: widget.dark[e.key],
                                  name: themeColorLabel(e.key),
                                  selected: e.value.toARGB32() == _color.toARGB32(),
                                  onTap: () => Navigator.pop(context, e.key),
                                ),
                            ]),
                          const SizedBox(height: 18),
                        ],
                        if (scheme != null) ...[
                          _title(tr('Esquema do MaterialApp')),
                          _grid(12, 6, [
                            for (final role in themeColorRoles.take(24))
                              _Swatch(
                                color: colorSchemeRole(scheme, role)!,
                                tooltip: role,
                                onTap: () =>
                                    Navigator.pop(context, 'Theme.of(context).colorScheme.$role'),
                              ),
                          ]),
                          const SizedBox(height: 18),
                        ],
                        _title(S.materialColors),
                        _grid(12, 6, [
                          for (final e in materialColors.entries)
                            _Swatch(
                              color: e.value,
                              tooltip: trf('Colors.{0}', [e.key]),
                              onTap: () => Navigator.pop(context, 'Colors.${e.key}'),
                            ),
                        ]),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Row(
                children: [
                  if (widget.ctrl != null)
                    OutlinedButton.icon(
                      onPressed: _saveToTheme,
                      icon: const Icon(TablerIcons.bookmark_plus, size: 15),
                      label: Text(tr('Salvar no tema')),
                    ),
                  const Spacer(),
                  TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, DartWriter.color(_color)),
                    child: Text(S.ok),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.tooltip, required this.onTap});
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: LoomColors.of(context).border),
          ),
        ),
      ),
    ),
  );
}

/// A theme color: swatch (light | dark when the project has dark mode) and
/// name, like FlutterFlow's theme colors.
class _NamedSwatch extends StatelessWidget {
  const _NamedSwatch({
    required this.color,
    required this.name,
    required this.onTap,
    this.dark,
    this.selected = false,
  });
  final Color color;
  final Color? dark;
  final String name;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    Widget half(Color col, BorderRadius r) => Expanded(
      child: Container(
        decoration: BoxDecoration(color: col, borderRadius: r),
      ),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: selected ? c.accent : c.border),
        ),
        child: Row(
          children: [
            Container(
              width: dark == null ? 26 : 40,
              height: 26,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: c.border),
              ),
              child: Row(
                children: [
                  half(
                    color,
                    dark == null
                        ? BorderRadius.circular(4)
                        : const BorderRadius.horizontal(left: Radius.circular(4)),
                  ),
                  if (dark != null)
                    half(dark!, const BorderRadius.horizontal(right: Radius.circular(4))),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(size: 11.5, color: c.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SvPainter extends CustomPainter {
  _SvPainter(this.hsv);
  final HSVColor hsv;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(r, Paint()..color = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor());
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(colors: [Colors.white, Color(0x00FFFFFF)]).createShader(r),
    );
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Colors.black],
        ).createShader(r),
    );
    canvas.restore();
    final o = Offset(hsv.saturation * size.width, (1 - hsv.value) * size.height);
    canvas.drawCircle(
      o,
      6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _SvPainter old) => old.hsv != hsv;
}

class _HueSlider extends StatelessWidget {
  const _HueSlider({required this.hue, required this.onChanged});
  final double hue;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void at(double x) => onChanged((x / box.maxWidth).clamp(0, 1) * 360);
      return GestureDetector(
        onPanDown: (d) => at(d.localPosition.dx),
        onPanUpdate: (d) => at(d.localPosition.dx),
        child: SizedBox(height: 14, child: CustomPaint(painter: _HuePainter(hue))),
      );
    },
  );
}

class _HuePainter extends CustomPainter {
  _HuePainter(this.hue);
  final double hue;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(7)),
      Paint()
        ..shader = LinearGradient(
          colors: [
            for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
          ],
        ).createShader(r),
    );
    canvas.drawCircle(
      Offset(hue / 360 * size.width, size.height / 2),
      7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _HuePainter old) => old.hue != hue;
}

/// Color chip that opens the picker.
class ColorChip extends StatelessWidget {
  const ColorChip({super.key, required this.color, required this.label, required this.onTap});
  final Color? color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: c.border),
              ),
              child: color == null ? Icon(TablerIcons.ban, size: 12, color: c.textMuted) : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontFamily: loomMono,
                  fontFamilyFallback: loomMonoFallback,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
