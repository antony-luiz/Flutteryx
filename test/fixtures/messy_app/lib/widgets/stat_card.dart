import 'package:flutter/material.dart';

/// A small card showing a statistic.
class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.title, required this.value, this.color = Colors.indigo});
  final String title;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: TextStyle(color: color)),
        Text(value, style: const TextStyle(fontSize: 24,fontWeight: FontWeight.w700)),
      ])));
}
