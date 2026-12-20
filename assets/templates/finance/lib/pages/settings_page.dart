import 'package:flutter/material.dart';

import '../app_state.dart';
import 'login_page.dart';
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
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: const Text('Settings'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.of(context).secondaryBackground,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppTheme.of(context).alternate),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: AppTheme.of(context).accent1,
                      child: Icon(Icons.person, color: AppTheme.of(context).primary),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppState().userName,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.of(context).primaryText,
                            ),
                          ),
                          Text(
                            AppState().userEmail,
                            style: TextStyle(color: AppTheme.of(context).secondaryText),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Dark mode'),
                value: Theme.of(context).brightness == Brightness.dark,
                onChanged: (value) {
                  AppThemeMode.set(value ? ThemeMode.dark : ThemeMode.light);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.visibility_off_outlined),
                title: const Text('Hide balance'),
                value: AppState().hideBalance,
                onChanged: (value) {
                  AppState().hideBalance = value;
                  AppState().update(() {});
                },
              ),
              const Divider(height: 32),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.logout, color: AppTheme.of(context).error),
                title: Text('Sign out', style: TextStyle(color: AppTheme.of(context).error)),
                onTap: () {
                  Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (_) => const LoginPage()),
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
