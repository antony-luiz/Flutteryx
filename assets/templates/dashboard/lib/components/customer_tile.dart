import 'package:flutter/material.dart';

import '../data/sample_data.dart';
import '../pages/customer_details_page.dart';
import '../theme/app_theme.dart';

class CustomerTile extends StatefulWidget {
  const CustomerTile({
    super.key,
    this.customer = const Customer(
      name: 'Customer',
      email: 'email@company.com',
      company: 'Company',
      total: 0,
      active: true,
    ),
  });

  final Customer customer;

  @override
  State<CustomerTile> createState() => _CustomerTileState();
}

class _CustomerTileState extends State<CustomerTile> {
  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: AppTheme.of(context).secondaryBackground,
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppTheme.of(context).primary.withValues(alpha: 0.12),
          child: Text(
            widget.customer.name.substring(0, 1),
            style: TextStyle(color: AppTheme.of(context).primary, fontWeight: FontWeight.bold),
          ),
        ),
        title: Text(widget.customer.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(widget.customer.company),
        trailing: Text(
          '\$ ${widget.customer.total.toStringAsFixed(0)}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => CustomerDetailsPage(customer: widget.customer)),
          );
        },
      ),
    );
  }
}
