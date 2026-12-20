import 'package:flutter/material.dart';

import '../app_state.dart';
import 'login_page.dart';
import '../theme/app_theme.dart';
import '../theme/app_theme_mode.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: const Text('Profile'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Column(
                children: [
                  CircleAvatar(
                    radius: 44,
                    backgroundColor: AppTheme.of(context).accent1,
                    child: Icon(Icons.person, size: 44, color: AppTheme.of(context).primary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    AppState().userName,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.of(context).primaryText,
                    ),
                  ),
                  Text(
                    AppState().userEmail,
                    style: TextStyle(color: AppTheme.of(context).secondaryText),
                  ),
                ],
              ),
              const SizedBox(height: 24),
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
                secondary: const Icon(Icons.notifications_outlined),
                title: const Text('Appointment reminders'),
                value: AppState().reminders,
                onChanged: (value) {
                  AppState().reminders = value;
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
