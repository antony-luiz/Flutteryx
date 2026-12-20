import 'package:flutter/material.dart';

import '../data/sample_data.dart';
import '../pages/product_page.dart';
import '../theme/app_theme.dart';

class ProductCard extends StatefulWidget {
  const ProductCard({
    super.key,
    this.product = const Product(
      name: 'Product',
      category: 'Category',
      price: 0,
      rating: 5,
      icon: Icons.shopping_bag,
      color: Color(0xFFFFE4D6),
      description: 'Description',
    ),
  });

  final Product product;

  @override
  State<ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<ProductCard> {
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ProductPage(product: widget.product)),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.of(context).secondaryBackground,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Grows with the card on wider screens.
            AspectRatio(
              aspectRatio: 1.5,
              child: Container(
                decoration: BoxDecoration(
                  color: widget.product.color,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: Icon(
                    widget.product.icon,
                    size: 52,
                    color: AppTheme.of(context).primaryText,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              widget.product.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Icon(Icons.star, size: 14, color: AppTheme.of(context).star),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    widget.product.rating.toStringAsFixed(1),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppTheme.of(context).secondaryText),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '\$ ${widget.product.price.toStringAsFixed(2)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.of(context).primary),
            ),
          ],
        ),
      ),
    );
  }
}
