/// Sample data shown by the template. Replace with your API or database.
class Customer {
  const Customer({
    required this.name,
    required this.email,
    required this.company,
    required this.total,
    required this.active,
  });

  final String name;
  final String email;
  final String company;
  final double total;
  final bool active;
}

class Activity {
  const Activity({required this.title, required this.subtitle, required this.time});

  final String title;
  final String subtitle;
  final String time;
}

const sampleCustomers = [
  Customer(
    name: 'Carlos Lima',
    email: 'carlos@lima.com',
    company: 'Lima Tech',
    total: 12450,
    active: true,
  ),
  Customer(
    name: 'Beatriz Rocha',
    email: 'bia@rocha.com',
    company: 'Rocha & Filhos',
    total: 8320,
    active: true,
  ),
  Customer(
    name: 'Diego Martins',
    email: 'diego@martins.io',
    company: 'Martins Studio',
    total: 4210,
    active: false,
  ),
  Customer(
    name: 'Fernanda Alves',
    email: 'fe@alves.com',
    company: 'Alves Market',
    total: 15890,
    active: true,
  ),
  Customer(
    name: 'Gustavo Pereira',
    email: 'gus@pereira.dev',
    company: 'Pereira Dev',
    total: 2730,
    active: false,
  ),
];

const sampleActivities = [
  Activity(title: 'New order #1045', subtitle: 'Fernanda Alves', time: '5 min'),
  Activity(title: 'Payment received', subtitle: 'Lima Tech', time: '1 h'),
  Activity(title: 'New customer', subtitle: 'Martins Studio', time: '3 h'),
  Activity(title: 'Report exported', subtitle: 'Monthly sales', time: 'Yesterday'),
];

/// Sales of the last 7 days (thousands).
const weeklySales = [4.2, 6.8, 5.1, 8.4, 7.2, 9.6, 6.3];
