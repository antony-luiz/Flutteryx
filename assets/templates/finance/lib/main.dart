import 'package:flutter/material.dart';

import 'app_state.dart';
import 'pages/login_page.dart';
import 'theme/app_theme.dart';
import 'theme/app_theme_mode.dart';

void main() {
  runApp(
    AppStateScope(
      child: ListenableBuilder(
        listenable: AppThemeMode.mode,
        builder: (context, _) => MyApp(),
      ),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Personal Finance',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: LightModeTheme().primary,
        scaffoldBackgroundColor: LightModeTheme().primaryBackground,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: LightModeTheme().secondaryBackground,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: LightModeTheme().primary,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: DarkModeTheme().primaryBackground,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: DarkModeTheme().secondaryBackground,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      themeMode: AppThemeMode.mode.value,
      home: const LoginPage(),
    );
  }
}
