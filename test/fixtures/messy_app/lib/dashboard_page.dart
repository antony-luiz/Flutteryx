import 'package:flutter/material.dart';
import 'widgets/stat_card.dart';

// Dashboard with real-world mess: helpers, if/for, ternaries, comments.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  bool _loading = false;
  final List<String> _items = ['Alpha', 'Beta', 'Gama'];
  int _selected = 0;

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      color: theme.colorScheme.primaryContainer,
      child: Row(children: [
        const Icon(Icons.dashboard,size: 32),
        const SizedBox(width: 12),
        Text('Painel', style: theme.textTheme.headlineSmall),
        const Spacer(),
        // refresh button
        IconButton(onPressed: () { setState(() { _loading = !_loading; }); }, icon: const Icon(Icons.refresh)),
      ]),
    );
  }

  Widget _buildStats() => const Padding(
        padding: EdgeInsets.all(8.0),
        child: Row(
          children: [
            Expanded(child: StatCard(title: 'Vendas', value: '128')),
            Expanded(child: StatCard(title: 'Clientes', value: '42', color: Colors.teal)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(title: Text(_loading ? 'Carregando…' : 'Dashboard'), actions: [
        IconButton(icon: const Icon(Icons.settings), onPressed: () {}),
      ]),
      body: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(context),
          _buildStats(),
          if (_loading) const LinearProgressIndicator() else const SizedBox(height: 4),
          /* list of items */
          for (final item in _items)
            ListTile(title: Text(item), leading: const Icon(Icons.label),
              selected: _items.indexOf(item) == _selected,
              onTap: () => setState(() => _selected = _items.indexOf(item))),
          ..._items.map((e) => Chip(label: Text(e))),
          _selected > 0 ? const Text('Selecionado') : const Text('Nenhum'),
          const Padding(padding: EdgeInsets.all(16), child: Column(children: [
            Text('Nested const'),
            SizedBox(height: 8),
            Text('Mais texto', style: TextStyle(fontStyle: FontStyle.italic)),
          ])),
          Container(margin: const EdgeInsets.all(16), width: double.infinity, height: 80,
            color: Colors.amber,
            child: const Center(child: Text('Caixa amarela'))),
        ],
      )),
    );
  }
}
