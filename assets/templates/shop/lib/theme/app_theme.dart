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
  late Color star;
}

class LightModeTheme extends AppTheme {
  late Color primary = const Color(0xFFEA580C);
  late Color secondary = const Color(0xFF0F766E);
  late Color tertiary = const Color(0xFFEE8B60);
  late Color alternate = const Color(0xFFE0E3E7);
  late Color primaryText = const Color(0xFF1C1917);
  late Color secondaryText = const Color(0xFF78716C);
  late Color primaryBackground = const Color(0xFFFFF7F0);
  late Color secondaryBackground = const Color(0xFFFFFFFF);
  late Color accent1 = const Color(0x4C4B39EF);
  late Color accent2 = const Color(0x4D39D2C0);
  late Color accent3 = const Color(0x4DEE8B60);
  late Color accent4 = const Color(0xCCFFFFFF);
  late Color success = const Color(0xFF16A34A);
  late Color warning = const Color(0xFFF9CF58);
  late Color error = const Color(0xFFDC2626);
  late Color info = const Color(0xFFFFFFFF);
  late Color star = const Color(0xFFFBBF24);
}

class DarkModeTheme extends AppTheme {
  late Color primary = const Color(0xFFEA580C);
  late Color secondary = const Color(0xFF0F766E);
  late Color tertiary = const Color(0xFFEE8B60);
  late Color alternate = const Color(0xFF262D34);
  late Color primaryText = const Color(0xFFFFFFFF);
  late Color secondaryText = const Color(0xFF95A1AC);
  late Color primaryBackground = const Color(0xFF1D2428);
  late Color secondaryBackground = const Color(0xFF14181B);
  late Color accent1 = const Color(0x4C4B39EF);
  late Color accent2 = const Color(0x4D39D2C0);
  late Color accent3 = const Color(0x4DEE8B60);
  late Color accent4 = const Color(0xB2262D34);
  late Color success = const Color(0xFF16A34A);
  late Color warning = const Color(0xFFF9CF58);
  late Color error = const Color(0xFFDC2626);
  late Color info = const Color(0xFFFFFFFF);
  late Color star = const Color(0xFFFBBF24);
}
