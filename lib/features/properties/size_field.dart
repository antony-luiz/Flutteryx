import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/edits/size_value.dart';
import '../editor/widgets.dart';

/// Width or height in pixels, in % of the screen or filling all the space
/// (`120`, `MediaQuery.sizeOf(context).width * 0.7`, `double.infinity`).
class SizeField extends StatefulWidget {
  const SizeField({super.key, required this.axis, required this.value, required this.onSet});

  /// `width` or `height`.
  final String axis;
  final SizeValue value;

  /// New source (null removes the argument); [typing] while the number is
  /// being typed.
  final void Function(String? source, {bool typing}) onSet;

  @override
  State<SizeField> createState() => _SizeFieldState();
}

class _SizeFieldState extends State<SizeField> {
  /// Unit picked while the field is still empty.
  late SizeUnit _unit = widget.value.unit;

  @override
  void didUpdateWidget(covariant SizeField old) {
    super.didUpdateWidget(old);
    if (widget.value.value != null || widget.value.unit == SizeUnit.infinity) {
      _unit = widget.value.unit;
    }
  }

  void _setUnit(SizeUnit u) {
    if (u == _unit) return;
    final cur = widget.value.value;
    setState(() => _unit = u);
    // Keep a sensible number when switching: 100% ↔ the device size isn't
    // known here, so the value carries over only between px and %.
    final next = switch (u) {
      SizeUnit.infinity => null,
      SizeUnit.percent => cur == null || cur > 100 ? 100.0 : cur,
      SizeUnit.px => cur,
    };
    widget.onSet(sizeValueCode(u, next, widget.axis));
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final inf = _unit == SizeUnit.infinity;
    return Row(
      children: [
        Expanded(
          child: inf
              ? Container(
                  height: 32,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    tr('Todo o espaço'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.textMuted),
                  ),
                )
              : NumberField(
                  value: widget.value.value,
                  hint: _unit == SizeUnit.percent ? '70' : null,
                  onChanged: (n) =>
                      widget.onSet(sizeValueCode(_unit, n?.toDouble(), widget.axis), typing: true),
                ),
        ),
        const SizedBox(width: 6),
        Segmented<SizeUnit>(
          value: _unit,
          onChanged: _setUnit,
          items: [
            Segment(SizeUnit.px, const Text('px'), tooltip: tr('Pixels')),
            Segment(
              SizeUnit.percent,
              const Text('%'),
              tooltip: widget.axis == 'width'
                  ? tr('Porcentagem da largura da tela')
                  : tr('Porcentagem da altura da tela'),
            ),
            Segment(SizeUnit.infinity, const Text('∞'), tooltip: tr('Todo o espaço')),
          ],
        ),
      ],
    );
  }
}
