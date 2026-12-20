import 'package:flutter/material.dart';

import '../app_state.dart';
import '../components/booking_tile.dart';
import '../theme/app_theme.dart';

class BookingsPage extends StatefulWidget {
  const BookingsPage({super.key});

  @override
  State<BookingsPage> createState() => _BookingsPageState();
}

class _BookingsPageState extends State<BookingsPage> {
  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: const Text('My appointments'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 820,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              if (AppState().bookedServices.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 80),
                  child: Column(
                    children: [
                      Icon(Icons.event_busy, size: 56, color: AppTheme.of(context).secondaryText),
                      const SizedBox(height: 12),
                      Text(
                        'No appointments yet',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.of(context).primaryText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Book a service and it shows up here',
                        style: TextStyle(color: AppTheme.of(context).secondaryText),
                      ),
                    ],
                  ),
                ),
              for (final s in AppState().bookedServices)
                BookingTile(
                  service: s,
                  when: AppState().bookedTimes[AppState().bookedServices.indexOf(s)],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
