import 'package:flutter/material.dart';

import '../data/sample_data.dart';
import '../theme/app_theme.dart';

class CustomerDetailsPage extends StatefulWidget {
  const CustomerDetailsPage({super.key, this.customer});

  final Customer? customer;

  @override
  State<CustomerDetailsPage> createState() => _CustomerDetailsPageState();
}

class _CustomerDetailsPageState extends State<CustomerDetailsPage> {
  @override
  Widget build(BuildContext context) {
    final c = widget.customer ?? sampleCustomers.first;
    return Scaffold(
      appBar: AppBar(title: Text(c.name), backgroundColor: AppTheme.of(context).primaryBackground),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.of(context).secondaryBackground,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 36,
                      backgroundColor: AppTheme.of(context).primary.withValues(alpha: 0.12),
                      child: Text(
                        c.name.substring(0, 1),
                        style: TextStyle(
                          fontSize: 28,
                          color: AppTheme.of(context).primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(c.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    Text(c.company, style: TextStyle(color: AppTheme.of(context).secondaryText)),
                    const SizedBox(height: 12),
                    Chip(
                      label: Text(c.active ? 'Active' : 'Inactive'),
                      backgroundColor: c.active
                          ? AppTheme.of(context).success.withValues(alpha: 0.15)
                          : AppTheme.of(context).error.withValues(alpha: 0.15),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Card(
                elevation: 0,
                color: AppTheme.of(context).secondaryBackground,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.mail_outline),
                      title: const Text('Email'),
                      subtitle: Text(c.email),
                    ),
                    ListTile(
                      leading: const Icon(Icons.payments_outlined),
                      title: const Text('Total purchased'),
                      subtitle: Text('\$ ${c.total.toStringAsFixed(2)}'),
                    ),
                    const ListTile(
                      leading: Icon(Icons.calendar_today_outlined),
                      title: Text('Customer since'),
                      subtitle: Text('March 2024'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.call_outlined),
                      label: const Text('Call'),
                      onPressed: () {},
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: AppTheme.of(context).primary),
                      icon: const Icon(Icons.send_outlined),
                      label: const Text('Send email'),
                      onPressed: () {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text('Email sent')));
                      },
                    ),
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
