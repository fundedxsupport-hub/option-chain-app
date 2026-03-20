import 'package:flutter/material.dart';
import '../models/option_model.dart';

class OptionChainController extends ChangeNotifier {
  List<OptionData> options = [];

  void start() {
    // 🔥 TEST DATA (UI check के लिए)
    options = [
      OptionData(
        strike: 24000,
        callLtp: 120,
        putLtp: 90,
        callDelta: 0.5,
        putDelta: -0.5,
      ),
      OptionData(
        strike: 24100,
        callLtp: 100,
        putLtp: 110,
        callDelta: 0.4,
        putDelta: -0.6,
      ),
      OptionData(
        strike: 24200,
        callLtp: 80,
        putLtp: 130,
        callDelta: 0.3,
        putDelta: -0.7,
      ),
    ];

    notifyListeners();
  }
}