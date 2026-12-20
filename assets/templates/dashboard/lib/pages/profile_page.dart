import 'package:flutter/material.dart';

import '../app_state.dart';
import 'login_page.dart';
import 'settings_page.dart';
import '../theme/app_theme.dart';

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
        title: const Text('Profile'),
        backgroundColor: AppTheme.of(context).primaryBackground,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              CircleAvatar(
                radius: 44,
                backgroundColor: AppTheme.of(context).primary,
                child: Icon(Icons.person, size: 44, color: Colors.white),
              ),
              const SizedBox(height: 12),
              Text(
                AppState().userName,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              Text(
                AppState().userEmail,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.of(context).secondaryText),
              ),
              const SizedBox(height: 24),
              Card(
                elevation: 0,
                color: AppTheme.of(context).secondaryBackground,
                child: Column(
                  children: [
                    const ListTile(
                      leading: Icon(Icons.badge_outlined),
                      title: Text('Role'),
                      subtitle: Text('Administrator'),
                    ),
                    const ListTile(
                      leading: Icon(Icons.business_outlined),
                      title: Text('Company'),
                      subtitle: Text('My Company Ltd.'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.settings_outlined),
                      title: const Text('Settings'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const SettingsPage()),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.of(context).error,
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.logout),
                label: const Text('Sign out'),
                onPressed: () {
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
