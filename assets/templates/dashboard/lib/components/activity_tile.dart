import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class ActivityTile extends StatefulWidget {
  const ActivityTile({
    super.key,
    this.title = 'Activity',
    this.subtitle = 'Details',
    this.time = 'now',
  });

  final String title;
  final String subtitle;
  final String time;

  @override
  State<ActivityTile> createState() => _ActivityTileState();
}

class _ActivityTileState extends State<ActivityTile> {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: AppTheme.of(context).primary, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  widget.subtitle,
                  style: TextStyle(color: AppTheme.of(context).secondaryText, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            widget.time,
            style: TextStyle(color: AppTheme.of(context).secondaryText, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
