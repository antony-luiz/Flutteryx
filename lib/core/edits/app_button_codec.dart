// The button of Flutteryx apps: like FlutterFlow's FFButtonWidget (hover
// color and border, a spinner while the click runs) but plain Flutter,
// written into the app as `lib/widgets/app_button.dart`.

import '../model/loom_node.dart';

const appButtonFile = 'lib/widgets/app_button.dart';

/// The AppButton whose `icon:` holds [n] (at any depth), if any.
LoomNode? appButtonOfIcon(LoomNode n) {
  for (var c = n; c.parent != null; c = c.parent!) {
    if (c.parent!.type == 'AppButton' && c.parentSlot == 'icon') return c.parent;
  }
  return null;
}

/// Code inserted by Adicionar › Botão.
const appButtonTemplate =
    "AppButton(text: 'Botão', icon: Icon(Icons.check), onPressed: () async {}, width: 160, "
    'height: 44, borderRadius: 8, showLoading: true)';

const appButtonSource = r'''
import 'dart:async';

import 'package:flutter/material.dart';

/// A button with hover colors and a loading spinner while [onPressed] runs
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppButton extends StatefulWidget {
  const AppButton({
    super.key,
    required this.text,
    this.onPressed,
    this.icon,
    this.color,
    this.textColor,
    this.hoverColor,
    this.hoverTextColor,
    this.borderColor,
    this.hoverBorderColor,
    this.borderWidth = 0,
    this.borderRadius = 8,
    this.width,
    this.height = 44,
    this.elevation = 0,
    this.fontSize = 14,
    this.iconSize = 18,
    this.showLoading = true,
  });

  final String text;
  final FutureOr<void> Function()? onPressed;

  /// Usually an `Icon(...)`; it takes the text color and [iconSize].
  final Widget? icon;
  final Color? color;
  final Color? textColor;
  final Color? hoverColor;
  final Color? hoverTextColor;
  final Color? borderColor;
  final Color? hoverBorderColor;
  final double borderWidth;
  final double borderRadius;
  final double? width;
  final double height;
  final double elevation;
  final double fontSize;
  final double iconSize;

  /// Shows a spinner (and ignores clicks) until [onPressed] finishes.
  final bool showLoading;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  bool _hover = false;
  bool _loading = false;

  Future<void> _tap() async {
    if (widget.showLoading) setState(() => _loading = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = (_hover ? widget.hoverColor : null) ?? widget.color ?? scheme.primary;
    final fg = (_hover ? widget.hoverTextColor : null) ?? widget.textColor ?? scheme.onPrimary;
    final border = (_hover ? widget.hoverBorderColor : null) ?? widget.borderColor;
    final enabled = widget.onPressed != null && !_loading;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: Material(
          color: bg,
          elevation: widget.elevation,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            side: border == null || widget.borderWidth <= 0
                ? BorderSide.none
                : BorderSide(color: border, width: widget.borderWidth),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? _tap : null,
            child: Center(
              child: _loading
                  ? SizedBox(
                      width: widget.fontSize + 4,
                      height: widget.fontSize + 4,
                      child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.icon != null) ...[
                          IconTheme.merge(
                            data: IconThemeData(color: fg, size: widget.iconSize),
                            child: widget.icon!,
                          ),
                          // No gap when the button has only the icon.
                          if (widget.text.isNotEmpty) const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            widget.text,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg,
                              fontSize: widget.fontSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
''';
