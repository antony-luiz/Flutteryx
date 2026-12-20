import 'package:flutter/material.dart';

/// A box that opens a list of options to pick one (written by Flutteryx;
/// edit it in the Flutteryx panel).
class AppDropdown extends StatefulWidget {
  const AppDropdown({
    super.key,
    required this.options,
    this.initialValue,
    this.hintText = '',
    this.width = 220,
    this.height = 48,
    this.fontSize = 14,
    this.borderRadius = 8,
    this.borderWidth = 1,
    this.horizontalPadding = 12,
    this.fillColor,
    this.textColor,
    this.hintColor,
    this.iconColor,
    this.borderColor,
    this.menuColor,
    this.onChanged,
    this.onSelected,
  });

  final List<String> options;
  final String? initialValue;

  /// Shown while nothing is picked.
  final String hintText;
  final double width;
  final double height;
  final double fontSize;
  final double borderRadius;
  final double borderWidth;
  final double horizontalPadding;
  final Color? fillColor;
  final Color? textColor;
  final Color? hintColor;
  final Color? iconColor;
  final Color? borderColor;
  final Color? menuColor;

  /// Keeps the picked option in the page (widget state).
  final ValueChanged<String?>? onChanged;

  /// Actions to run when an option is picked.
  final Future<void> Function(String value)? onSelected;

  @override
  State<AppDropdown> createState() => _AppDropdownState();
}

class _AppDropdownState extends State<AppDropdown> {
  late String? _value = widget.initialValue;

  @override
  void didUpdateWidget(AppDropdown old) {
    super.didUpdateWidget(old);
    if (old.initialValue != widget.initialValue) {
      _value = widget.initialValue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = TextStyle(
      fontSize: widget.fontSize,
      color: widget.textColor ?? theme.colorScheme.onSurface,
    );
    return Container(
      width: widget.width,
      height: widget.height,
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      decoration: BoxDecoration(
        color: widget.fillColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: widget.borderWidth <= 0
            ? null
            : Border.all(
                color: widget.borderColor ?? theme.dividerColor,
                width: widget.borderWidth,
              ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          // A value that is not among the options would break the menu.
          value: widget.options.contains(_value) ? _value : null,
          isExpanded: true,
          dropdownColor: widget.menuColor,
          style: text,
          icon: Icon(Icons.keyboard_arrow_down_rounded, color: widget.iconColor),
          hint: Text(
            widget.hintText,
            overflow: TextOverflow.ellipsis,
            style: text.copyWith(color: widget.hintColor ?? theme.hintColor),
          ),
          items: [
            for (final o in widget.options.toSet())
              DropdownMenuItem(
                value: o,
                child: Text(o, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            setState(() => _value = v);
            widget.onChanged?.call(v);
            if (v != null) widget.onSelected?.call(v);
          },
        ),
      ),
    );
  }
}
