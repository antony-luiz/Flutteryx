import 'package:flutter/material.dart';

import 'app_state.dart';
import 'pages/onboarding_page.dart';
import 'theme/app_theme.dart';
import 'theme/app_theme_mode.dart';

void main() {
  runApp(AppStateScope(
      child: ListenableBuilder(
          listenable: AppThemeMode.mode, builder: (context, _) => MyApp())));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Tasks',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: LightModeTheme().primary,
        scaffoldBackgroundColor: LightModeTheme().primaryBackground,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      home: const OnboardingPage(),
      darkTheme: ThemeData(
          colorSchemeSeed: LightModeTheme().primary,
          brightness: Brightness.dark,
          useMaterial3: true),
      themeMode: AppThemeMode.mode.value,
    );
  }
}
