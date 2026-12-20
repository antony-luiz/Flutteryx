import 'package:flutter/material.dart';

import '../app_state.dart';
import '../components/cart_item_tile.dart';
import '../data/sample_data.dart';
import 'checkout_page.dart';
import '../theme/app_theme.dart';

class CartPage extends StatefulWidget {
  const CartPage({super.key});

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    final items = AppState().cartItems.toSet().toList();
    final subtotal = AppState().cartItems.fold<double>(
      0,
      (sum, name) => sum + productNamed(name).price,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('My cart'),
        backgroundColor: AppTheme.of(context).primaryBackground,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 820,
          child: items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.shopping_cart_outlined,
                        size: 72,
                        color: AppTheme.of(context).secondaryText,
                      ),
                      SizedBox(height: 12),
                      Text('Your cart is empty', style: TextStyle(fontSize: 18)),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    for (final name in items)
                      CartItemTile(
                        productName: name,
                        quantity: AppState().cartItems.where((x) => x == name).length,
                      ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.of(context).secondaryBackground,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const Text('Subtotal'),
                              const Spacer(),
                              Text('\$ ${subtotal.toStringAsFixed(2)}'),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text('Shipping'),
                              Spacer(),
                              Text('Free', style: TextStyle(color: AppTheme.of(context).success)),
                            ],
                          ),
                          const Divider(height: 24),
                          Row(
                            children: [
                              const Text('Total', style: TextStyle(fontWeight: FontWeight.bold)),
                              const Spacer(),
                              Text(
                                '\$ ${subtotal.toStringAsFixed(2)}',
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
      bottomNavigationBar: Center(
        heightFactor: 1,
        child: SizedBox(
          width: 820,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.of(context).primary,
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: items.isEmpty
                    ? null
                    : () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const CheckoutPage()),
                        );
                      },
                child: const Text('Go to checkout'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
