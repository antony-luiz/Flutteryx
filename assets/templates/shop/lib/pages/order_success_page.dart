import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class OrderSuccessPage extends StatefulWidget {
  const OrderSuccessPage({super.key});

  @override
  State<OrderSuccessPage> createState() => _OrderSuccessPageState();
}

class _OrderSuccessPageState extends State<OrderSuccessPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 480,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.check_circle, size: 96, color: AppTheme.of(context).success),
                  const SizedBox(height: 20),
                  const Text(
                    'Order placed!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Thank you for your purchase. We will send the tracking code to your email.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.of(context).secondaryText),
                  ),
                  const SizedBox(height: 32),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.of(context).primary,
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    child: const Text('Continue shopping'),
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
