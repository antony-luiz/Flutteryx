import 'package:flutter/material.dart';

import '../app_state.dart';
import '../components/transaction_tile.dart';
import '../data/sample_data.dart';
import '../theme/app_theme.dart';

class TransactionsPage extends StatefulWidget {
  const TransactionsPage({super.key});

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  String filter = 'All';

  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: const Text('Transactions'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 820,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final f in const ['All', 'Income', 'Expenses'])
                    ChoiceChip(
                      label: Text(f),
                      selected: filter == f,
                      onSelected: (_) {
                        setState(() => filter = f);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              for (final title in AppState().addedTitles)
                TransactionTile(
                  transaction: Transaction(
                    title: title,
                    category: 'New',
                    date: 'Today',
                    amount: AppState().addedAmounts[AppState().addedTitles.indexOf(title)],
                  ),
                ),
              for (final t in sampleTransactions)
                if (filter == 'All' ||
                    (filter == 'Income' && t.amount > 0) ||
                    (filter == 'Expenses' && t.amount < 0))
                  TransactionTile(transaction: t),
            ],
          ),
        ),
      ),
    );
  }
}
