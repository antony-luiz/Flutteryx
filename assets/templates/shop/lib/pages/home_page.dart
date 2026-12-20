import 'package:flutter/material.dart';

import '../app_state.dart';
import '../components/product_card.dart';
import '../data/sample_data.dart';
import 'cart_page.dart';
import 'profile_page.dart';
import '../theme/app_theme.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String category = 'All';
  String search = '';

  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: Text('Hi, ${AppState().userName.split(' ').first}'),
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: AppState().cartItems.isNotEmpty,
              label: Text('${AppState().cartItems.length}'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const CartPage()));
            },
          ),
          IconButton(
            icon: const Icon(Icons.person_outline),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfilePage()));
            },
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 1100,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search products',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) {
                  setState(() => search = value.toLowerCase());
                },
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.of(context).primary,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Summer sale',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Up to 40% off selected items',
                            style: TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.local_offer, color: Colors.white, size: 48),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final c in categories)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(c),
                          selected: category == c,
                          onSelected: (_) {
                            setState(() => category = c);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              GridView.count(
                // More columns on wider screens.
                crossAxisCount: MediaQuery.sizeOf(context).width >= 900
                    ? 4
                    : MediaQuery.sizeOf(context).width >= 600
                    ? 3
                    : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: MediaQuery.sizeOf(context).width >= 900
                    ? 0.95
                    : MediaQuery.sizeOf(context).width >= 600
                    ? 0.9
                    : 0.78,
                children: [
                  for (final product in sampleProducts)
                    if ((category == 'All' || product.category == category) &&
                        product.name.toLowerCase().contains(search))
                      ProductCard(product: product),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
