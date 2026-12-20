import 'package:flutter/material.dart';

/// Sample catalog shown by the template. Replace with your API or database.
class Product {
  const Product({
    required this.name,
    required this.category,
    required this.price,
    required this.rating,
    required this.icon,
    required this.color,
    required this.description,
  });

  final String name;
  final String category;
  final double price;
  final double rating;
  final IconData icon;
  final Color color;
  final String description;
}

const categories = ['All', 'Shoes', 'Clothes', 'Accessories', 'Tech'];

const sampleProducts = [
  Product(
    name: 'Running Sneakers',
    category: 'Shoes',
    price: 89.90,
    rating: 4.7,
    icon: Icons.directions_run,
    color: Color(0xFFFFE4D6),
    description: 'Light and comfortable sneakers for daily runs, with breathable mesh.',
  ),
  Product(
    name: 'Denim Jacket',
    category: 'Clothes',
    price: 129.00,
    rating: 4.5,
    icon: Icons.checkroom,
    color: Color(0xFFDBEAFE),
    description: 'Classic denim jacket with a modern fit. Goes with everything.',
  ),
  Product(
    name: 'Leather Watch',
    category: 'Accessories',
    price: 159.50,
    rating: 4.8,
    icon: Icons.watch,
    color: Color(0xFFFEF3C7),
    description: 'Elegant watch with a genuine leather strap and water resistance.',
  ),
  Product(
    name: 'Wireless Headphones',
    category: 'Tech',
    price: 199.90,
    rating: 4.6,
    icon: Icons.headphones,
    color: Color(0xFFE0E7FF),
    description: 'Noise cancelling headphones with 30 hours of battery.',
  ),
  Product(
    name: 'Canvas Backpack',
    category: 'Accessories',
    price: 74.00,
    rating: 4.4,
    icon: Icons.backpack,
    color: Color(0xFFDCFCE7),
    description: 'Durable backpack with a padded laptop pocket.',
  ),
  Product(
    name: 'Sunglasses',
    category: 'Accessories',
    price: 49.90,
    rating: 4.3,
    icon: Icons.wb_sunny,
    color: Color(0xFFFCE7F3),
    description: 'UV400 protection with a light frame.',
  ),
];

/// Finds a product by name (used by the cart).
Product productNamed(String name) =>
    sampleProducts.firstWhere((p) => p.name == name, orElse: () => sampleProducts.first);
