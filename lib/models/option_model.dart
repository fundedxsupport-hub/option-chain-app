class OptionData {
  final double strike;
  final double callLtp;
  final double putLtp;
  final double callDelta;
  final double putDelta;

  OptionData({
    required this.strike,
    required this.callLtp,
    required this.putLtp,
    required this.callDelta,
    required this.putDelta,
  });
}