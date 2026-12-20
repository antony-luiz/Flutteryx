import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/sample_data.dart';
import 'cart_page.dart';
import '../theme/app_theme.dart';

class ProductPage extends StatefulWidget {
  const ProductPage({super.key, this.product});

  final Product? product;

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  int quantity = 1;

  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    final p = widget.product ?? sampleProducts.first;
    final favorite = AppState().favorites.contains(p.name);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.color,
        actions: [
          IconButton(
            icon: Icon(
              favorite ? Icons.favorite : Icons.favorite_border,
              color: AppTheme.of(context).error,
            ),
            onPressed: () {
              if (favorite) {
                AppState().removeFromFavorites(p.name);
              } else {
                AppState().addToFavorites(p.name);
              }
              AppState().update(() {});
            },
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            children: [
              Container(
                height: 260,
                color: p.color,
                child: Center(
                  child: Icon(p.icon, size: 120, color: AppTheme.of(context).primaryText),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.category.toUpperCase(),
                      style: TextStyle(color: AppTheme.of(context).secondaryText),
                    ),
                    const SizedBox(height: 6),
                    Text(p.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(Icons.star, color: AppTheme.of(context).star, size: 18),
                        const SizedBox(width: 4),
                        Text('${p.rating} (128 reviews)'),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(p.description, style: const TextStyle(height: 1.5)),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        const Text('Quantity', style: TextStyle(fontWeight: FontWeight.w600)),
                        const Spacer(),
                        IconButton.outlined(
                          icon: const Icon(Icons.remove),
                          onPressed: () {
                            if (quantity > 1) setState(() => quantity--);
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text('$quantity', style: const TextStyle(fontSize: 18)),
                        ),
                        IconButton.outlined(
                          icon: const Icon(Icons.add),
                          onPressed: () {
                            setState(() => quantity++);
                          },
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
          width: 720,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total', style: TextStyle(color: AppTheme.of(context).secondaryText)),
                      Text(
                        '\$ ${(p.price * quantity).toStringAsFixed(2)}',
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.of(context).primary,
                        minimumSize: const Size.fromHeight(52),
                      ),
                      icon: const Icon(Icons.add_shopping_cart),
                      label: const Text('Add to cart'),
                      onPressed: () {
                        for (var i = 0; i < quantity; i++) {
                          AppState().addToCartItems(p.name);
                        }
                        AppState().update(() {});
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const CartPage()),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
