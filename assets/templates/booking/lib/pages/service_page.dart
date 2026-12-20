import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/sample_data.dart';
import 'bookings_page.dart';
import '../theme/app_theme.dart';

class ServicePage extends StatefulWidget {
  const ServicePage({
    super.key,
    this.service = const Service(
      name: 'Service',
      description: 'Description',
      duration: '30 min',
      price: '\$ 10',
      icon: Icons.star_outline,
    ),
  });

  final Service service;

  @override
  State<ServicePage> createState() => _ServicePageState();
}

class _ServicePageState extends State<ServicePage> {
  String day = 'Mon 12';
  String time = '09:00';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: Text(widget.service.name),
      ),
      bottomNavigationBar: Center(
        heightFactor: 1,
        child: SizedBox(
          width: 720,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.of(context).primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () {
                  AppState().addToBookedServices(widget.service.name);
                  AppState().addToBookedTimes('$day · $time');
                  AppState().update(() {});
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const BookingsPage()),
                  );
                },
                child: Text('Book for ${widget.service.price}'),
              ),
            ),
          ),
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Container(
                height: 160,
                decoration: BoxDecoration(
                  color: AppTheme.of(context).accent1,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(widget.service.icon, size: 72, color: AppTheme.of(context).primary),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Icon(Icons.schedule, size: 18, color: AppTheme.of(context).secondaryText),
                  const SizedBox(width: 6),
                  Text(
                    widget.service.duration,
                    style: TextStyle(color: AppTheme.of(context).secondaryText),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                widget.service.description,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: AppTheme.of(context).primaryText,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Day',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.of(context).primaryText,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in days)
                    ChoiceChip(
                      label: Text(d),
                      selected: day == d,
                      onSelected: (_) {
                        setState(() => day = d);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Time',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.of(context).primaryText,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in times)
                    ChoiceChip(
                      label: Text(t),
                      selected: time == t,
                      onSelected: (_) {
                        setState(() => time = t);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
