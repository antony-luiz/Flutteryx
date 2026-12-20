import 'package:flutter/material.dart';

/// Options with a checkbox each; several can be ticked
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppCheckboxGroup extends StatefulWidget {
  const AppCheckboxGroup({
    super.key,
    required this.options,
    this.initialValues = const [],
    this.horizontal = false,
    this.spacing = 4,
    this.fontSize = 14,
    this.activeColor,
    this.checkColor,
    this.borderColor,
    this.textColor,
    this.onChanged,
    this.onSelected,
  });

  final List<String> options;
  final List<String> initialValues;

  /// Options side by side instead of one under the other.
  final bool horizontal;
  final double spacing;
  final double fontSize;
  final Color? activeColor;
  final Color? checkColor;
  final Color? borderColor;
  final Color? textColor;

  /// Keeps the ticked options in the page (widget state).
  final ValueChanged<List<String>>? onChanged;

  /// Actions to run when the ticked options change.
  final Future<void> Function(List<String> values)? onSelected;

  @override
  State<AppCheckboxGroup> createState() => _AppCheckboxGroupState();
}

class _AppCheckboxGroupState extends State<AppCheckboxGroup> {
  late List<String> _ticked = [...widget.initialValues];

  void _toggle(String option) {
    final next = _ticked.contains(option)
        ? _ticked.where((x) => x != option).toList()
        : [..._ticked, option];
    setState(() => _ticked = next);
    widget.onChanged?.call(next);
    widget.onSelected?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      direction: widget.horizontal ? Axis.horizontal : Axis.vertical,
      spacing: widget.spacing,
      runSpacing: widget.spacing,
      children: [
        for (final option in widget.options)
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _toggle(option),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: _ticked.contains(option),
                  onChanged: (_) => _toggle(option),
                  activeColor: widget.activeColor,
                  checkColor: widget.checkColor,
                  side: widget.borderColor == null
                      ? null
                      : BorderSide(color: widget.borderColor!, width: 2),
                  visualDensity: VisualDensity.compact,
                ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      option,
                      style: TextStyle(
                        fontSize: widget.fontSize,
                        color: widget.textColor ?? scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
