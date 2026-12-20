/// Sample data shown by the template. Replace with your API or database.
class Transaction {
  const Transaction({
    required this.title,
    required this.category,
    required this.date,
    required this.amount,
  });

  final String title;
  final String category;
  final String date;

  /// Negative for an expense, positive for income.
  final double amount;
}

class DaySpending {
  const DaySpending(this.day, this.amount);
  final String day;
  final double amount;
}

/// `1234.5` → `$ 1,234.50`.
String money(double value) {
  final fixed = value.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (m) => ',',
  );
  return '${value < 0 ? '- ' : ''}\$ $whole.${parts.last}';
}

const sampleTransactions = [
  Transaction(title: 'Salary', category: 'Income', date: 'Today', amount: 4200),
  Transaction(title: 'Supermarket', category: 'Food', date: 'Today', amount: -182.4),
  Transaction(title: 'Electricity bill', category: 'Home', date: 'Yesterday', amount: -96.75),
  Transaction(title: 'Freelance project', category: 'Income', date: 'Yesterday', amount: 850),
  Transaction(title: 'Streaming', category: 'Leisure', date: 'Mon', amount: -29.9),
  Transaction(title: 'Fuel', category: 'Transport', date: 'Mon', amount: -120),
  Transaction(title: 'Pharmacy', category: 'Health', date: 'Sun', amount: -54.3),
];

const weekSpending = [
  DaySpending('Mon', 150),
  DaySpending('Tue', 60),
  DaySpending('Wed', 210),
  DaySpending('Thu', 95),
  DaySpending('Fri', 180),
  DaySpending('Sat', 240),
  DaySpending('Sun', 54),
];

const categories = ['Food', 'Home', 'Transport', 'Leisure', 'Health', 'Income'];
