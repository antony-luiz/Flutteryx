import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class StatCard extends StatefulWidget {
  const StatCard({
    super.key,
    this.title = 'Revenue',
    this.value = r'$ 0',
    this.change = '+0%',
    this.icon = Icons.attach_money,
    this.color,
  });

  final String title;
  final String value;
  final String change;
  final IconData icon;

  /// Accent of the card; the theme's primary color when null.
  final Color? color;

  @override
  State<StatCard> createState() => _StatCardState();
}

class _StatCardState extends State<StatCard> {
  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? AppTheme.of(context).primary;
    return Container(
      width: 160,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.of(context).secondaryBackground,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(widget.icon, color: color, size: 20),
          ),
          const SizedBox(height: 12),
          Text(
            widget.title,
            style: TextStyle(color: AppTheme.of(context).secondaryText, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            widget.value,
            style: TextStyle(
              color: AppTheme.of(context).primaryText,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(widget.change, style: TextStyle(color: AppTheme.of(context).success, fontSize: 12)),
        ],
      ),
    );
  }
}
