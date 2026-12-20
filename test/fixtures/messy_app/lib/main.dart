import 'package:flutter/material.dart';
import 'dashboard_page.dart';

void main() => runApp(const MessyApp());

class MessyApp extends StatelessWidget {
  const MessyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
      home: const DashboardPage());
  }
}
