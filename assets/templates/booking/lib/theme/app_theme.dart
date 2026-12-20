// ignore_for_file: overridden_fields, annotate_overrides

import 'package:flutter/material.dart';

/// Colors of the app theme, light and dark (edited in Flutteryx › Tema).
/// Use them as `AppTheme.of(context).primary`.
abstract class AppTheme {
  static AppTheme of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? DarkModeTheme()
        : LightModeTheme();
  }

  late Color primary;
  late Color secondary;
  late Color tertiary;
  late Color alternate;
  late Color primaryText;
  late Color secondaryText;
  late Color primaryBackground;
  late Color secondaryBackground;
  late Color accent1;
  late Color accent2;
  late Color accent3;
  late Color accent4;
  late Color success;
  late Color warning;
  late Color error;
  late Color info;
}

class LightModeTheme extends AppTheme {
  late Color primary = const Color(0xFF7C3AED);
  late Color secondary = const Color(0xFFEC4899);
  late Color tertiary = const Color(0xFF06B6D4);
  late Color alternate = const Color(0xFFE9E5F5);
  late Color primaryText = const Color(0xFF1E1B2E);
  late Color secondaryText = const Color(0xFF6B6780);
  late Color primaryBackground = const Color(0xFFF7F5FC);
  late Color secondaryBackground = const Color(0xFFFFFFFF);
  late Color accent1 = const Color(0x267C3AED);
  late Color accent2 = const Color(0x26EC4899);
  late Color accent3 = const Color(0x2606B6D4);
  late Color accent4 = const Color(0xCCFFFFFF);
  late Color success = const Color(0xFF16A34A);
  late Color warning = const Color(0xFFF59E0B);
  late Color error = const Color(0xFFDC2626);
  late Color info = const Color(0xFFFFFFFF);
}

class DarkModeTheme extends AppTheme {
  late Color primary = const Color(0xFFA78BFA);
  late Color secondary = const Color(0xFFF472B6);
  late Color tertiary = const Color(0xFF22D3EE);
  late Color alternate = const Color(0xFF2B2640);
  late Color primaryText = const Color(0xFFF5F3FF);
  late Color secondaryText = const Color(0xFFA19DB8);
  late Color primaryBackground = const Color(0xFF100D1C);
  late Color secondaryBackground = const Color(0xFF1A162B);
  late Color accent1 = const Color(0x33A78BFA);
  late Color accent2 = const Color(0x33F472B6);
  late Color accent3 = const Color(0x3322D3EE);
  late Color accent4 = const Color(0xB21A162B);
  late Color success = const Color(0xFF4ADE80);
  late Color warning = const Color(0xFFFBBF24);
  late Color error = const Color(0xFFF87171);
  late Color info = const Color(0xFFFFFFFF);
}
