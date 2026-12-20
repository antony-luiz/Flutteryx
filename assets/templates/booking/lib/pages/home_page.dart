import 'package:flutter/material.dart';

import '../app_state.dart';
import '../components/service_card.dart';
import '../data/sample_data.dart';
import 'bookings_page.dart';
import 'profile_page.dart';
import '../theme/app_theme.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: Text('Hello, ${AppState().userName.split(' ').first}'),
        actions: [
          IconButton(
            tooltip: 'My appointments',
            icon: const Icon(Icons.event_note_outlined),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const BookingsPage()));
            },
          ),
          IconButton(
            tooltip: 'Profile',
            icon: const Icon(Icons.person_outline),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfilePage()));
            },
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 960,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppTheme.of(context).primary, AppTheme.of(context).secondary],
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Next appointment',
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            AppState().bookedServices.isEmpty
                                ? 'Nothing booked yet'
                                : AppState().bookedServices.last,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            AppState().bookedTimes.isEmpty
                                ? 'Pick a service below'
                                : AppState().bookedTimes.last,
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.calendar_month, color: Colors.white, size: 44),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Services',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.of(context).primaryText,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 150,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final s in services)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: ServiceCard(service: s),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Professionals',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.of(context).primaryText,
                ),
              ),
              const SizedBox(height: 12),
              for (final p in professionals)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.of(context).secondaryBackground,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.of(context).alternate),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: AppTheme.of(context).accent3,
                        child: Icon(Icons.person, color: AppTheme.of(context).tertiary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.of(context).primaryText,
                              ),
                            ),
                            Text(
                              p.role,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.of(context).secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.star_rounded, size: 18, color: AppTheme.of(context).warning),
                      const SizedBox(width: 4),
                      Text(
                        p.rating,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppTheme.of(context).primaryText,
                        ),
                      ),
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
