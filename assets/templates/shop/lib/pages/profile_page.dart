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
        title: const Text('My account'),
        backgroundColor: AppTheme.of(context).primaryBackground,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: AppTheme.of(context).primary,
                    child: Icon(Icons.person, color: Colors.white, size: 32),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppState().userName,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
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
              const SizedBox(height: 24),
              Card(
                elevation: 0,
                color: AppTheme.of(context).secondaryBackground,
                child: Column(
                  children: [
                    const ListTile(
                      leading: Icon(Icons.receipt_long_outlined),
                      title: Text('My orders'),
                      subtitle: Text('3 orders'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                    ListTile(
                      leading: const Icon(Icons.favorite_border),
                      title: const Text('Favorites'),
                      subtitle: Text('${AppState().favorites.length} products'),
                      trailing: const Icon(Icons.chevron_right),
                    ),
                    const ListTile(
                      leading: Icon(Icons.location_on_outlined),
                      title: Text('Addresses'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                    const ListTile(
                      leading: Icon(Icons.credit_card),
                      title: Text('Payment methods'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                    SwitchListTile(
                      secondary: const Icon(Icons.dark_mode_outlined),
                      title: const Text('Dark mode'),
                      value: Theme.of(context).brightness == Brightness.dark,
                      onChanged: (value) {
                        AppThemeMode.set(value ? ThemeMode.dark : ThemeMode.light);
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
