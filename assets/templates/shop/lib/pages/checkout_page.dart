import 'package:flutter/material.dart';

import '../app_state.dart';
import 'order_success_page.dart';
import '../theme/app_theme.dart';

class CheckoutPage extends StatefulWidget {
  const CheckoutPage({super.key});

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final addressController = TextEditingController();
  final cityController = TextEditingController();
  final zipController = TextEditingController();
  String payment = 'card';

  @override
  void dispose() {
    addressController.dispose();
    cityController.dispose();
    zipController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Checkout'),
        backgroundColor: AppTheme.of(context).primaryBackground,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Delivery address',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: addressController,
                decoration: const InputDecoration(
                  labelText: 'Street and number',
                  prefixIcon: Icon(Icons.home_outlined),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: cityController,
                      decoration: const InputDecoration(labelText: 'City'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: zipController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'ZIP code'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const Text(
                'Payment method',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: payment,
                onChanged: (value) {
                  setState(() => payment = value ?? 'card');
                },
                child: const Column(
                  children: [
                    RadioListTile(
                      value: 'card',
                      title: Text('Credit card'),
                      secondary: Icon(Icons.credit_card),
                    ),
                    RadioListTile(
                      value: 'pix',
                      title: Text('Instant transfer'),
                      secondary: Icon(Icons.qr_code_2),
                    ),
                    RadioListTile(
                      value: 'cash',
                      title: Text('Cash on delivery'),
                      secondary: Icon(Icons.payments_outlined),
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
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.of(context).primary,
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () {
                  AppState().cartItems = [];
                  AppState().update(() {});
                  Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (_) => const OrderSuccessPage()),
                    (route) => route.isFirst,
                  );
                },
                child: const Text('Place order'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
