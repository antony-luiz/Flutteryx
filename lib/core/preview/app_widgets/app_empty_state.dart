import 'package:flutter/material.dart';

/// What a screen shows when there is nothing to list: an icon, a title, a
/// message and an optional button (written by Flutteryx; edit it in the
/// Flutteryx panel).
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    this.icon = Icons.inbox_outlined,
    this.title = '',
    this.message = '',
    this.buttonText = '',
    this.iconSize = 56,
    this.titleSize = 17,
    this.messageSize = 13.5,
    this.spacing = 8,
    this.padding = 24,
    this.iconColor,
    this.titleColor,
    this.messageColor,
    this.buttonColor,
    this.buttonTextColor,
    this.onPressed,
  });

  final IconData icon;
  final String title;
  final String message;

  /// Empty hides the button.
  final String buttonText;
  final double iconSize;
  final double titleSize;
  final double messageSize;
  final double spacing;
  final double padding;
  final Color? iconColor;
  final Color? titleColor;
  final Color? messageColor;
  final Color? buttonColor;
  final Color? buttonTextColor;

  /// Actions of the button.
  final Future<void> Function()? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.all(padding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: iconSize, color: iconColor ?? scheme.outline),
          if (title.isNotEmpty) ...[
            SizedBox(height: spacing * 1.5),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: titleSize,
                fontWeight: FontWeight.w600,
                color: titleColor ?? scheme.onSurface,
              ),
            ),
          ],
          if (message.isNotEmpty) ...[
            SizedBox(height: spacing),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: messageSize,
                height: 1.4,
                color: messageColor ?? scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (buttonText.isNotEmpty) ...[
            SizedBox(height: spacing * 2),
            FilledButton(
              onPressed: onPressed == null ? null : () => onPressed!(),
              style: FilledButton.styleFrom(
                backgroundColor: buttonColor,
                foregroundColor: buttonTextColor,
              ),
              child: Text(buttonText),
            ),
          ],
        ],
      ),
    );
  }
}
