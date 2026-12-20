import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class BookingTile extends StatefulWidget {
  const BookingTile({super.key, this.service = 'Service', this.when = 'Mon 12 · 09:00'});

  final String service;
  final String when;

  @override
  State<BookingTile> createState() => _BookingTileState();
}

class _BookingTileState extends State<BookingTile> {
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.of(context).secondaryBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.of(context).alternate),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppTheme.of(context).accent2,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.event_available, color: AppTheme.of(context).secondary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.service,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.of(context).primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.when,
                  style: TextStyle(fontSize: 12.5, color: AppTheme.of(context).secondaryText),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: AppTheme.of(context).secondaryText),
        ],
      ),
    );
  }
}
