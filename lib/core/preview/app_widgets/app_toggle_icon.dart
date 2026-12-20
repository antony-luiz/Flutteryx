import 'package:flutter/material.dart';

/// An icon that switches between two states when tapped, like a favorite
/// heart (written by Flutteryx; edit it in the Flutteryx panel).
class AppToggleIcon extends StatefulWidget {
  const AppToggleIcon({
    super.key,
    this.initialValue = false,
    this.onIcon = Icons.favorite,
    this.offIcon = Icons.favorite_border,
    this.size = 28,
    this.onColor,
    this.offColor,
    this.onChanged,
    this.onToggled,
  });

  final bool initialValue;
  final IconData onIcon;
  final IconData offIcon;
  final double size;
  final Color? onColor;
  final Color? offColor;

  /// Keeps on/off in the page (widget state).
  final ValueChanged<bool>? onChanged;

  /// Actions to run when it is switched.
  final Future<void> Function(bool value)? onToggled;

  @override
  State<AppToggleIcon> createState() => _AppToggleIconState();
}

class _AppToggleIconState extends State<AppToggleIcon> {
  late bool _on = widget.initialValue;

  @override
  void didUpdateWidget(AppToggleIcon old) {
    super.didUpdateWidget(old);
    if (old.initialValue != widget.initialValue) _on = widget.initialValue;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkResponse(
      radius: widget.size,
      onTap: () {
        setState(() => _on = !_on);
        widget.onChanged?.call(_on);
        widget.onToggled?.call(_on);
      },
      child: Icon(
        _on ? widget.onIcon : widget.offIcon,
        size: widget.size,
        color: _on ? widget.onColor ?? scheme.primary : widget.offColor ?? scheme.onSurfaceVariant,
      ),
    );
  }
}
