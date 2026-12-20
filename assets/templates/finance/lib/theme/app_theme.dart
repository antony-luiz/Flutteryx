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
  late Color primary = const Color(0xFF0F9D7A);
  late Color secondary = const Color(0xFF2563EB);
  late Color tertiary = const Color(0xFFF59E0B);
  late Color alternate = const Color(0xFFE2E8F0);
  late Color primaryText = const Color(0xFF0F172A);
  late Color secondaryText = const Color(0xFF64748B);
  late Color primaryBackground = const Color(0xFFF4F7F9);
  late Color secondaryBackground = const Color(0xFFFFFFFF);
  late Color accent1 = const Color(0x330F9D7A);
  late Color accent2 = const Color(0x332563EB);
  late Color accent3 = const Color(0x33F59E0B);
  late Color accent4 = const Color(0xCCFFFFFF);
  late Color success = const Color(0xFF16A34A);
  late Color warning = const Color(0xFFF59E0B);
  late Color error = const Color(0xFFDC2626);
  late Color info = const Color(0xFFFFFFFF);
}

class DarkModeTheme extends AppTheme {
  late Color primary = const Color(0xFF34D399);
  late Color secondary = const Color(0xFF60A5FA);
  late Color tertiary = const Color(0xFFFBBF24);
  late Color alternate = const Color(0xFF263241);
  late Color primaryText = const Color(0xFFF1F5F9);
  late Color secondaryText = const Color(0xFF94A3B8);
  late Color primaryBackground = const Color(0xFF0B1220);
  late Color secondaryBackground = const Color(0xFF141D2B);
  late Color accent1 = const Color(0x3334D399);
  late Color accent2 = const Color(0x3360A5FA);
  late Color accent3 = const Color(0x33FBBF24);
  late Color accent4 = const Color(0xB2141D2B);
  late Color success = const Color(0xFF4ADE80);
  late Color warning = const Color(0xFFFBBF24);
  late Color error = const Color(0xFFF87171);
  late Color info = const Color(0xFFFFFFFF);
}
