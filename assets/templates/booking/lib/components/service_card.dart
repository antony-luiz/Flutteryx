import 'package:flutter/material.dart';

import '../data/sample_data.dart';
import '../pages/service_page.dart';
import '../theme/app_theme.dart';

class ServiceCard extends StatefulWidget {
  const ServiceCard({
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
  State<ServiceCard> createState() => _ServiceCardState();
}

class _ServiceCardState extends State<ServiceCard> {
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ServicePage(service: widget.service)),
        );
      },
      child: Container(
        width: 150,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.of(context).secondaryBackground,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.of(context).alternate),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppTheme.of(context).accent1,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(widget.service.icon, color: AppTheme.of(context).primary),
            ),
            const Spacer(),
            Text(
              widget.service.name,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.of(context).primaryText,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${widget.service.duration} · ${widget.service.price}',
              style: TextStyle(fontSize: 12.5, color: AppTheme.of(context).secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}
