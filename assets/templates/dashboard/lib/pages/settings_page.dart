import 'package:flutter/material.dart';

import '../app_state.dart';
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
              Text(
                'NOTIFICATIONS',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.of(context).secondaryText,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 8),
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
                      title: const Text('Push notifications'),
                      subtitle: const Text('Orders, payments and new customers'),
                      value: AppState().notifications,
                      onChanged: (value) {
                        AppState().notifications = value;
                        AppState().update(() {});
                      },
                    ),
                    SwitchListTile(
                      title: const Text('Weekly report by email'),
                      value: AppState().weeklyReport,
                      onChanged: (value) {
                        AppState().weeklyReport = value;
                        AppState().update(() {});
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'ABOUT',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.of(context).secondaryText,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                color: AppTheme.of(context).secondaryBackground,
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text('Version'),
                      trailing: Text('1.0.0'),
                    ),
                    ListTile(
                      leading: Icon(Icons.privacy_tip_outlined),
                      title: Text('Privacy policy'),
                    ),
                    ListTile(leading: Icon(Icons.help_outline), title: Text('Help center')),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
