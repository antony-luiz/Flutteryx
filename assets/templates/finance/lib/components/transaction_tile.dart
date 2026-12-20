import 'package:flutter/material.dart';

import '../data/sample_data.dart';
import '../theme/app_theme.dart';

class TransactionTile extends StatefulWidget {
  const TransactionTile({
    super.key,
    this.transaction = const Transaction(
      title: 'Transaction',
      category: 'Food',
      date: 'Today',
      amount: -10,
    ),
  });

  final Transaction transaction;

  @override
  State<TransactionTile> createState() => _TransactionTileState();
}

class _TransactionTileState extends State<TransactionTile> {
  @override
  Widget build(BuildContext context) {
    final income = widget.transaction.amount >= 0;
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
              color: income ? AppTheme.of(context).accent1 : AppTheme.of(context).accent3,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              income ? Icons.south_west : Icons.north_east,
              color: income ? AppTheme.of(context).primary : AppTheme.of(context).tertiary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.transaction.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.of(context).primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${widget.transaction.category} · ${widget.transaction.date}',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.of(context).secondaryText),
                ),
              ],
            ),
          ),
          Text(
            money(widget.transaction.amount),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: income ? AppTheme.of(context).success : AppTheme.of(context).primaryText,
            ),
          ),
        ],
      ),
    );
  }
}
