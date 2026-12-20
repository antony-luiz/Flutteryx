import 'package:flutter/material.dart';

import '../app_state.dart';
import 'onboarding_page.dart';
import '../theme/app_theme.dart';
import '../theme/app_theme_mode.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        backgroundColor: AppTheme.of(context).primaryBackground,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                elevation: 0,
                color: AppTheme.of(context).secondaryBackground,
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppTheme.of(context).primary,
                    child: Icon(Icons.person, color: Colors.white),
                  ),
                  title: Text(AppState().userName),
                  subtitle: Text(AppState().userEmail),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                elevation: 0,
                color: AppTheme.of(context).secondaryBackground,
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.dark_mode_outlined),
                      title: const Text('Dark mode'),
                      value: Theme.of(context).brightness == Brightness.dark,
                      onChanged: (value) {
                        AppThemeMode.set(value ? ThemeMode.dark : ThemeMode.light);
                      },
                    ),
                    SwitchListTile(
                      title: const Text('Reminders'),
                      subtitle: const Text('Get notified before tasks are due'),
                      value: AppState().reminders,
                      onChanged: (value) {
                        AppState().reminders = value;
                        AppState().update(() {});
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.restart_alt),
                      title: const Text('Clear completed tasks'),
                      onTap: () {
                        AppState().doneTasks = [];
                        AppState().update(() {});
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.of(context).high,
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.logout),
                label: const Text('Sign out'),
                onPressed: () {
                  Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (_) => const OnboardingPage()),
                    (route) => false,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
