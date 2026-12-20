import 'package:flutter/material.dart';

import '../app_state.dart';
import '../components/balance_card.dart';
import '../components/transaction_tile.dart';
import '../data/sample_data.dart';
import 'add_transaction_page.dart';
import 'settings_page.dart';
import 'transactions_page.dart';
import '../theme/app_theme.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    final added = AppState().addedAmounts.fold<double>(0, (a, b) => a + b);
    final income = sampleTransactions
        .where((t) => t.amount > 0)
        .fold<double>(0, (a, t) => a + t.amount);
    final expenses = sampleTransactions
        .where((t) => t.amount < 0)
        .fold<double>(0, (a, t) => a + t.amount);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: Text('Hello, ${AppState().userName.split(' ').first}'),
        actions: [
          IconButton(
            tooltip: 'Show or hide the balance',
            icon: Icon(AppState().hideBalance ? Icons.visibility_off : Icons.visibility),
            onPressed: () {
              AppState().hideBalance = !AppState().hideBalance;
              AppState().update(() {});
            },
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage()));
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppTheme.of(context).primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('New transaction'),
        onPressed: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const AddTransactionPage()));
        },
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 820,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
            children: [
              BalanceCard(
                balance: income + expenses + added,
                income: income,
                expenses: expenses,
                hidden: AppState().hideBalance,
              ),
              const SizedBox(height: 24),
              Text(
                'This week',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.of(context).primaryText,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                height: 170,
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
                decoration: BoxDecoration(
                  color: AppTheme.of(context).secondaryBackground,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppTheme.of(context).alternate),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final d in weekSpending)
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              width: 18,
                              height: d.amount / 240 * 104,
                              decoration: BoxDecoration(
                                color: d.amount >= 200
                                    ? AppTheme.of(context).primary
                                    : AppTheme.of(context).accent1,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              d.day,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.of(context).secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Recent transactions',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.of(context).primaryText,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const TransactionsPage()),
                      );
                    },
                    child: const Text('See all'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final t in sampleTransactions.take(4)) TransactionTile(transaction: t),
            ],
          ),
        ),
      ),
    );
  }
}
