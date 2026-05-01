import 'package:flutter/material.dart';
import 'screens/option_chain_screen.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Option Chain',
      theme: ThemeData.dark(useMaterial3: true),
      home: const OptionChainScreen(),
    );
  }
}
