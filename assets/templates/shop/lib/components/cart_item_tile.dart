import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/sample_data.dart';
import '../theme/app_theme.dart';

class CartItemTile extends StatefulWidget {
  const CartItemTile({super.key, this.productName = 'Product', this.quantity = 1});

  final String productName;
  final int quantity;

  @override
  State<CartItemTile> createState() => _CartItemTileState();
}

class _CartItemTileState extends State<CartItemTile> {
  @override
  Widget build(BuildContext context) {
    final product = productNamed(widget.productName);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.of(context).secondaryBackground,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: product.color,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(product.icon, color: AppTheme.of(context).primaryText),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  '${widget.quantity} x \$ ${product.price.toStringAsFixed(2)}',
                  style: TextStyle(color: AppTheme.of(context).secondaryText),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.delete_outline, color: AppTheme.of(context).error),
            onPressed: () {
              AppState().removeFromCartItems(widget.productName);
              AppState().update(() {});
            },
          ),
        ],
      ),
    );
  }
}
