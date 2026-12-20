import 'package:flutter/material.dart';

/// A round picture of a person; without a picture it shows the initials of
/// [name] (written by Flutteryx; edit it in the Flutteryx panel).
class AppAvatar extends StatelessWidget {
  const AppAvatar({
    super.key,
    this.imageUrl = '',
    this.name = '',
    this.size = 48,
    this.fontSize,
    this.backgroundColor,
    this.textColor,
    this.borderColor,
    this.borderWidth = 0,
  });

  final String imageUrl;
  final String name;
  final double size;
  final double? fontSize;
  final Color? backgroundColor;
  final Color? textColor;
  final Color? borderColor;
  final double borderWidth;

  /// `Ana Maria Souza` → `AS`.
  static String initialsOf(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    final first = parts.first.characters.first;
    final last = parts.length > 1 ? parts.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initials = Text(
      initialsOf(name),
      style: TextStyle(
        fontSize: fontSize ?? size * 0.38,
        fontWeight: FontWeight.w600,
        color: textColor ?? scheme.onPrimaryContainer,
      ),
    );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: backgroundColor ?? scheme.primaryContainer,
        border: borderWidth <= 0
            ? null
            : Border.all(color: borderColor ?? scheme.outline, width: borderWidth),
      ),
      child: imageUrl.trim().isEmpty
          ? initials
          : Image.network(
              imageUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => initials,
            ),
    );
  }
}
