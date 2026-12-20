import 'package:flutter/material.dart';

import '../components/customer_tile.dart';
import '../data/sample_data.dart';
import '../theme/app_theme.dart';

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  String search = '';
  bool onlyActive = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customers'),
        backgroundColor: AppTheme.of(context).primaryBackground,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppTheme.of(context).primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt),
        label: const Text('New customer'),
        onPressed: () {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Connect a database to add customers')));
        },
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 820,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search customers',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) {
                  setState(() => search = value.toLowerCase());
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilterChip(
                    label: const Text('Only active'),
                    selected: onlyActive,
                    onSelected: (value) {
                      setState(() => onlyActive = value);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final customer in sampleCustomers)
                if ((!onlyActive || customer.active) &&
                    customer.name.toLowerCase().contains(search))
                  CustomerTile(customer: customer),
            ],
          ),
        ),
      ),
    );
  }
}
