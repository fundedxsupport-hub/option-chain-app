import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../controllers/option_chain_controller.dart';
import '../widgets/option_row.dart';

class OptionChainScreen extends StatelessWidget {
  const OptionChainScreen({super.key});

  final double spot = 24000;

  @override
  Widget build(BuildContext context) {
    final controller = Provider.of<OptionChainController>(context);

    return Scaffold(
      appBar: AppBar(title: const Text("Option Chain")),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            color: Colors.black12,
            child: const Row(
              children: [
                Expanded(child: Center(child: Text("CALL"))),
                Expanded(child: Center(child: Text("STRIKE"))),
                Expanded(child: Center(child: Text("PUT"))),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: controller.options.length,
              itemBuilder: (context, index) {
                return OptionRow(
                  data: controller.options[index],
                  spot: spot,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}