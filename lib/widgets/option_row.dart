import 'package:flutter/material.dart';
import '../models/option_model.dart';

class OptionRow extends StatelessWidget {
  final OptionData data;
  final double spot;

  const OptionRow({super.key, required this.data, required this.spot});

  @override
  Widget build(BuildContext context) {
    bool isATM = data.strike == spot;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isATM ? Colors.yellow.shade200 : Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              children: [
                Text("${data.callLtp}"),
                Text("Δ ${data.callDelta}"),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                "${data.strike}",
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Text("${data.putLtp}"),
                Text("Δ ${data.putDelta}"),
              ],
            ),
          ),
        ],
      ),
    );
  }
}