import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/option_chain_api.dart';

class ChartScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final String instrumentKey;
  final Map<String, String> stats;

  const ChartScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.instrumentKey,
    this.stats = const {},
  });

  @override
  State<ChartScreen> createState() => _ChartScreenState();
}

class _ChartScreenState extends State<ChartScreen> {
  Timer? _timer;
  StreamSubscription<Map<String, dynamic>>? _liveSub;
  bool _loading = true;
  bool _showDrawingTools = false;
  String? _error;
  int _interval = 5;
  int _chartOffset = 0;
  double _dragCarry = 0;
  List<Map<String, dynamic>> _candles = [];

  @override
  void initState() {
    super.initState();
    _loadCandles();
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _loadCandles(silent: true),
    );
    _startLiveFeed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _liveSub?.cancel();
    super.dispose();
  }

  Future<void> _loadCandles({bool silent = false}) async {
    try {
      final result = await OptionChainApi.fetchCandles(
        instrumentKey: widget.instrumentKey,
        interval: _interval,
      );

      final candlesRaw = result['candles'];
      final candles = candlesRaw is List
          ? candlesRaw
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
          : <Map<String, dynamic>>[];

      if (!mounted) return;

      setState(() {
        _candles = candles;
        _chartOffset = _chartOffset.clamp(0, _maxChartOffset);
        _loading = false;
        _error = result['status'] == 'error'
            ? (result['message']?.toString() ?? 'Chart data error')
            : null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        if (!silent) _loading = false;
        _error = e.toString();
      });
    }
  }

  void _startLiveFeed() {
    _liveSub?.cancel();
    _liveSub = OptionChainApi.watchOptionChain().listen(
      _applyLiveFeed,
      onError: (_) {},
    );
  }

  void _applyLiveFeed(Map<String, dynamic> data) {
    final feeds = data['feeds'];
    if (feeds is! Map) return;

    final feed = feeds[widget.instrumentKey];
    if (feed is! Map) return;

    final ltp = _liveLtp(Map<String, dynamic>.from(feed));
    if (ltp == null || ltp <= 0) return;

    final ts = _feedDateTime(data['currentTs']);
    final bucket = _bucketTime(ts, _interval);
    final time = bucket.toIso8601String();
    final volume = _liveNumber(feed, 'vtt') ?? 0;
    final oi = _liveNumber(feed, 'oi') ?? 0;

    if (!mounted) return;

    setState(() {
      if (_candles.isEmpty || _candles.last['time']?.toString() != time) {
        _candles = [
          ..._candles,
          {
            'time': time,
            'open': ltp,
            'high': ltp,
            'low': ltp,
            'close': ltp,
            'volume': volume,
            'oi': oi,
          },
        ];
      } else {
        final last = Map<String, dynamic>.from(_candles.last);
        final high = _num(last['high']) ?? ltp;
        final low = _num(last['low']) ?? ltp;
        last['high'] = math.max(high, ltp);
        last['low'] = math.min(low, ltp);
        last['close'] = ltp;
        last['volume'] = math.max(_num(last['volume']) ?? 0, volume);
        last['oi'] = oi == 0 ? last['oi'] : oi;
        _candles = [..._candles.take(_candles.length - 1), last];
      }

      if (_candles.length > 1600) {
        _candles = _candles.sublist(_candles.length - 1400);
      }

      _chartOffset = _chartOffset.clamp(0, _maxChartOffset);
      _loading = false;
      _error = null;
    });
  }

  double? _liveLtp(Map<String, dynamic> feed) {
    final fullFeed = feed['fullFeed'];
    if (fullFeed is! Map) return _num(feed['ltp']);

    final ff = fullFeed['marketFF'] ?? fullFeed['indexFF'];
    if (ff is! Map) return null;

    final ltpc = ff['ltpc'];
    if (ltpc is Map) return _num(ltpc['ltp']);
    return null;
  }

  double? _liveNumber(Map feed, String key) {
    final fullFeed = feed['fullFeed'];
    if (fullFeed is! Map) return null;

    final ff = fullFeed['marketFF'] ?? fullFeed['indexFF'];
    if (ff is! Map) return null;
    return _num(ff[key]);
  }

  DateTime _feedDateTime(dynamic value) {
    if (value is num) {
      if (value > 100000000000) {
        return DateTime.fromMillisecondsSinceEpoch(value.toInt());
      }
      return DateTime.fromMillisecondsSinceEpoch((value * 1000).toInt());
    }

    final raw = value?.toString();
    if (raw != null && raw.isNotEmpty) {
      final numeric = int.tryParse(raw);
      if (numeric != null) {
        return numeric > 100000000000
            ? DateTime.fromMillisecondsSinceEpoch(numeric)
            : DateTime.fromMillisecondsSinceEpoch(numeric * 1000);
      }

      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.toLocal();
    }

    return DateTime.now();
  }

  DateTime _bucketTime(DateTime value, int interval) {
    final minute = (value.minute ~/ interval) * interval;
    return DateTime(value.year, value.month, value.day, value.hour, minute);
  }

  double? _num(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  String _fmt(double? value) {
    if (value == null) return '-';
    return value.toStringAsFixed(2);
  }

  String _fmtVolume(double? value) {
    if (value == null) return '-';
    if (value >= 10000000) return '${(value / 10000000).toStringAsFixed(2)} Cr';
    if (value >= 100000) return '${(value / 100000).toStringAsFixed(2)} L';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)} K';
    return value.toStringAsFixed(0);
  }

  double? _change() {
    if (_candles.length < 2) return null;
    final last = _num(_candles.last['close']);
    final previous = _num(_candles[_candles.length - 2]['close']);
    if (last == null || previous == null) return null;
    return last - previous;
  }

  double? _changePercent() {
    if (_candles.length < 2) return null;
    final previous = _num(_candles[_candles.length - 2]['close']);
    final change = _change();
    if (previous == null || previous == 0 || change == null) return null;
    return (change / previous) * 100;
  }

  bool get _isIndexChart => widget.stats.isEmpty;

  int get _visibleCandleCount => _isIndexChart ? 42 : 52;

  int get _maxChartOffset {
    final maxOffset = _candles.length - _visibleCandleCount;
    return maxOffset < 0 ? 0 : maxOffset;
  }

  void _panChart(double deltaDx) {
    if (_candles.length <= _visibleCandleCount) return;

    _dragCarry += deltaDx;
    final candleShift = (_dragCarry / 5).truncate();
    if (candleShift == 0) return;

    _dragCarry -= candleShift * 5;

    setState(() {
      _chartOffset = (_chartOffset + candleShift).clamp(0, _maxChartOffset);
    });
  }

  Map<String, dynamic>? get _lastCandle {
    if (_candles.isEmpty) return null;
    return _candles.last;
  }

  Widget _intervalButton(int interval) {
    final selected = _interval == interval;

    return InkWell(
      onTap: () {
        setState(() {
          _interval = interval;
          _loading = true;
        });
        _loadCandles();
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 34,
        width: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF5E2CA5) : const Color(0xFFF0F0F0),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '${interval}m',
          style: TextStyle(
            color: selected ? Colors.white : Colors.black87,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _summaryStrip() {
    final candle = _lastCandle;
    final open = _num(candle?['open']);
    final high = _num(candle?['high']);
    final low = _num(candle?['low']);
    final close = _num(candle?['close']);
    final volume = _num(candle?['volume']);
    final oi = _num(candle?['oi']);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: const BoxDecoration(
        color: Color(0xFFF7F7F7),
        border: Border(bottom: BorderSide(color: Color(0xFFE4E4E4))),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _metric('O', _fmt(open))),
              Expanded(child: _metric('H', _fmt(high))),
              Expanded(child: _metric('L', _fmt(low))),
              Expanded(child: _metric('C', _fmt(close))),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _metric('Vol', _fmtVolume(volume))),
              Expanded(child: _metric('OI', _fmtVolume(oi))),
              Expanded(child: _metric('Candles', _candles.length.toString())),
            ],
          ),
          if (widget.stats.isNotEmpty) ...[
            const SizedBox(height: 10),
            _statsGrid(),
          ],
        ],
      ),
    );
  }

  Widget _statsGrid() {
    final entries = widget.stats.entries.take(6).toList();

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: entries.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 42,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return _metric(entry.key, entry.value);
      },
    );
  }

  Widget _tabs() {
    return Container(
      height: 46,
      decoration: const BoxDecoration(
        color: Color(0xFFF4F4F4),
        border: Border(
          top: BorderSide(color: Color(0xFFE5E5E5)),
          bottom: BorderSide(color: Color(0xFFE0E0E0)),
        ),
      ),
      child: const Row(
        children: [
          _TopTab('Summary'),
          _TopTab('Charts', selected: true),
          _TopTab('Option chain'),
          _TopTab('Future ch'),
        ],
      ),
    );
  }

  Widget _chartOverlayHeader() {
    final close = _num(_lastCandle?['close']);
    final change = _change();
    final changePercent = _changePercent();
    final isUp = (change ?? 0) >= 0;
    final changeColor = isUp
        ? const Color(0xFF168A5B)
        : const Color(0xFFC84C4C);
    final exchange = widget.subtitle.contains('Nifty Bank') ? 'NSE' : 'NSE';

    return IgnorePointer(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 292),
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${widget.title} · ${_interval} · $exchange',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              change == null || changePercent == null
                  ? _fmt(close)
                  : '${_fmt(close)}  ${change.toStringAsFixed(2)} (${changePercent.toStringAsFixed(2)}%)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: changeColor,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              height: 36,
              width: 74,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFD7D7D7)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.keyboard_arrow_down, size: 22),
                  SizedBox(width: 4),
                  Text(
                    '2',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawingHandle() {
    return Positioned(
      left: 0,
      bottom: 42,
      child: InkWell(
        onTap: () {
          setState(() => _showDrawingTools = !_showDrawingTools);
        },
        child: Container(
          width: 18,
          height: 58,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFF5E2CA5),
            borderRadius: BorderRadius.only(
              topRight: Radius.circular(12),
              bottomRight: Radius.circular(12),
            ),
          ),
          child: Icon(
            _showDrawingTools ? Icons.chevron_left : Icons.chevron_right,
            color: Colors.white,
            size: 18,
          ),
        ),
      ),
    );
  }

  Widget _drawingTools() {
    final tools = [
      Icons.add,
      Icons.show_chart,
      Icons.tune,
      Icons.polyline,
      Icons.alt_route,
      Icons.gesture,
      Icons.text_fields,
      Icons.sentiment_satisfied_alt,
      Icons.straighten,
      Icons.zoom_in,
      Icons.all_inclusive,
      Icons.edit,
      Icons.lock_outline,
      Icons.visibility_outlined,
      Icons.delete_outline,
    ];

    return AnimatedPositioned(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      top: 14,
      bottom: 0,
      left: _showDrawingTools ? 0 : -92,
      child: Container(
        width: 88,
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(right: BorderSide(color: Color(0xFFE0E3EA), width: 2)),
        ),
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: tools.length,
          separatorBuilder: (context, index) {
            return index == 6 || index == 9 || index == 13
                ? const Divider(height: 18, indent: 14, endIndent: 14)
                : const SizedBox(height: 10);
          },
          itemBuilder: (context, index) {
            return SizedBox(
              height: 38,
              child: Icon(tools[index], color: Colors.black87, size: 26),
            );
          },
        ),
      ),
    );
  }

  Widget _chartArea() {
    return Padding(
      padding: EdgeInsets.fromLTRB(_isIndexChart ? 0 : 10, 8, 0, 0),
      child: Stack(
        children: [
          AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(left: _showDrawingTools ? 88 : 0),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => _dragCarry = 0,
              onHorizontalDragUpdate: (details) {
                _panChart(details.delta.dx);
              },
              onDoubleTap: () {
                setState(() => _chartOffset = 0);
              },
              child: CustomPaint(
                painter: CandleChartPainter(
                  _candles,
                  visibleCount: _visibleCandleCount,
                  offsetFromEnd: _chartOffset,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          if (_isIndexChart) ...[
            AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              left: _showDrawingTools ? 88 : 0,
              top: 0,
              child: _chartOverlayHeader(),
            ),
            _drawingTools(),
            _drawingHandle(),
          ],
        ],
      ),
    );
  }

  Widget _toolBar() {
    return Container(
      height: 48,
      color: Colors.white,
      child: Row(
        children: [
          const SizedBox(width: 8),
          Text(
            '${_interval}m',
            style: const TextStyle(
              color: Colors.black87,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 18),
          const Icon(Icons.candlestick_chart, color: Colors.black87),
          const SizedBox(width: 18),
          const Text(
            'fx',
            style: TextStyle(fontSize: 24, color: Colors.black87),
          ),
          const SizedBox(width: 18),
          const Icon(Icons.grid_view_rounded, color: Colors.black87),
          const SizedBox(width: 18),
          const Icon(Icons.open_in_full, color: Colors.black87),
          const SizedBox(width: 18),
          const Icon(Icons.refresh, color: Colors.black87),
          const SizedBox(width: 18),
          const Icon(Icons.undo, color: Colors.black87),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE0E0E0))),
      ),
      child: Row(
        children: [
          const Text(
            'Date Range',
            style: TextStyle(
              color: Colors.black87,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Icon(Icons.keyboard_arrow_down, color: Colors.black87),
          const Spacer(),
          Text(
            TimeOfDay.now().format(context),
            style: const TextStyle(
              color: Colors.black87,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 10),
          const Text('log', style: TextStyle(color: Colors.black54)),
          const SizedBox(width: 10),
          const Text('auto', style: TextStyle(color: Color(0xFF5E2CA5))),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.black54,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.black87,
            fontSize: 14,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final close = _num(_lastCandle?['close']);
    final change = _change();
    final changePercent = _changePercent();
    final changeColor = (change ?? 0) >= 0
        ? const Color(0xFF168A5B)
        : const Color(0xFFC84C4C);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        title: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    widget.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _fmt(close),
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  change == null || changePercent == null
                      ? '-'
                      : '${change.toStringAsFixed(2)} (${changePercent.toStringAsFixed(2)}%)',
                  style: TextStyle(
                    color: changeColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          _tabs(),
          _toolBar(),
          if (!_isIndexChart) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Row(
                children: [
                  _intervalButton(1),
                  const SizedBox(width: 8),
                  _intervalButton(3),
                  const SizedBox(width: 8),
                  _intervalButton(5),
                  const SizedBox(width: 8),
                  _intervalButton(15),
                ],
              ),
            ),
            _summaryStrip(),
          ],
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  )
                : _candles.isEmpty
                ? const Center(child: Text('No chart data'))
                : _chartArea(),
          ),
          _bottomBar(),
        ],
      ),
    );
  }
}

class _TopTab extends StatelessWidget {
  final String label;
  final bool selected;

  const _TopTab(this.label, {this.selected = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? Colors.black87 : Colors.black54,
              fontSize: 15,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            height: 3,
            width: 88,
            color: selected ? Colors.black87 : Colors.transparent,
          ),
        ],
      ),
    );
  }
}

class CandleChartPainter extends CustomPainter {
  final List<Map<String, dynamic>> candles;
  final int visibleCount;
  final int offsetFromEnd;

  CandleChartPainter(
    this.candles, {
    this.visibleCount = 74,
    this.offsetFromEnd = 0,
  });

  double _num(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty || size.width <= 0 || size.height <= 0) return;

    const rightAxisWidth = 78.0;
    final chartWidth = math.max(40.0, size.width - rightAxisWidth);
    final chartHeight = size.height * 0.76;
    final volumeTop = chartHeight + 18;
    final volumeHeight = math.max(36.0, size.height - volumeTop - 8);
    final safeOffset = offsetFromEnd
        .clamp(0, math.max(0, candles.length - 1))
        .toInt();
    final end = math.max(0, candles.length - safeOffset);
    final start = math.max(0, end - visibleCount);
    final visible = candles.sublist(start, end);

    final highs = visible.map((candle) => _num(candle['high'])).toList();
    final lows = visible.map((candle) => _num(candle['low'])).toList();
    final volumes = visible.map((candle) => _num(candle['volume'])).toList();

    var maxPrice = highs.reduce(math.max);
    var minPrice = lows.reduce(math.min);
    if (maxPrice == minPrice) {
      maxPrice += 1;
      minPrice -= 1;
    }

    final maxVolume = volumes.isEmpty ? 1.0 : volumes.reduce(math.max);
    final priceRange = maxPrice - minPrice;
    final candleSlot = chartWidth / visible.length;
    final bodyWidth = math.max(3.0, math.min(9.0, candleSlot * 0.58));

    final gridPaint = Paint()
      ..color = const Color(0xFFECECEC)
      ..strokeWidth = 1;
    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    for (var i = 0; i <= 4; i++) {
      final y = (chartHeight / 4) * i;
      canvas.drawLine(Offset(0, y), Offset(chartWidth, y), gridPaint);

      final price = maxPrice - ((priceRange / 4) * i);
      textPainter.text = TextSpan(
        text: price.toStringAsFixed(2),
        style: const TextStyle(color: Colors.black45, fontSize: 10),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(chartWidth + 7, y + 2));
    }

    double priceToY(double price) {
      return ((maxPrice - price) / priceRange) * chartHeight;
    }

    final closes = visible.map((candle) => _num(candle['close'])).toList();
    final maFast = _movingAverage(closes, 9);
    final maSlow = _movingAverage(closes, 21);

    void drawLineSeries(List<double?> values, Color color) {
      final path = Path();
      var started = false;
      for (var i = 0; i < values.length; i++) {
        final value = values[i];
        if (value == null) continue;

        final x = (i * candleSlot) + (candleSlot / 2);
        final y = priceToY(value);
        if (!started) {
          path.moveTo(x, y);
          started = true;
        } else {
          path.lineTo(x, y);
        }
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke,
      );
    }

    for (var i = 0; i < visible.length; i++) {
      final candle = visible[i];
      final open = _num(candle['open']);
      final high = _num(candle['high']);
      final low = _num(candle['low']);
      final close = _num(candle['close']);
      final volume = _num(candle['volume']);
      final x = (i * candleSlot) + (candleSlot / 2);
      final up = close >= open;
      final color = up ? const Color(0xFF168A5B) : const Color(0xFFC84C4C);
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.2;

      canvas.drawLine(
        Offset(x, priceToY(high)),
        Offset(x, priceToY(low)),
        paint,
      );

      final bodyTop = priceToY(math.max(open, close));
      final bodyBottom = priceToY(math.min(open, close));
      final bodyRect = Rect.fromLTRB(
        x - (bodyWidth / 2),
        bodyTop,
        x + (bodyWidth / 2),
        math.max(bodyTop + 1.5, bodyBottom),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bodyRect, const Radius.circular(1.5)),
        paint,
      );

      final volumeRatio = maxVolume == 0 ? 0.0 : volume / maxVolume;
      final volumeBarHeight = volumeHeight * volumeRatio;
      final volumePaint = Paint()..color = color.withOpacity(0.35);
      canvas.drawRect(
        Rect.fromLTRB(
          x - (bodyWidth / 2),
          volumeTop + volumeHeight - volumeBarHeight,
          x + (bodyWidth / 2),
          volumeTop + volumeHeight,
        ),
        volumePaint,
      );
    }

    drawLineSeries(maFast, const Color(0xFFF2993A));
    drawLineSeries(maSlow, const Color(0xFF58A766));

    final lastClose = closes.isEmpty ? null : closes.last;
    if (lastClose != null) {
      final y = priceToY(lastClose);
      final dashPaint = Paint()
        ..color = const Color(0xFFC84C4C)
        ..strokeWidth = 1;
      for (var x = 0.0; x < chartWidth; x += 7) {
        canvas.drawLine(Offset(x, y), Offset(x + 3, y), dashPaint);
      }

      _drawPriceTag(
        canvas,
        Offset(chartWidth + 2, y - 17),
        lastClose.toStringAsFixed(2),
        const Color(0xFFE84454),
      );
    }

    final fastLast = maFast.whereType<double>().isEmpty
        ? null
        : maFast.whereType<double>().last;
    final slowLast = maSlow.whereType<double>().isEmpty
        ? null
        : maSlow.whereType<double>().last;
    if (fastLast != null) {
      _drawPriceTag(
        canvas,
        Offset(chartWidth + 2, priceToY(fastLast) - 15),
        fastLast.toStringAsFixed(2),
        const Color(0xFFF2993A),
      );
    }
    if (slowLast != null) {
      _drawPriceTag(
        canvas,
        Offset(chartWidth + 2, priceToY(slowLast) + 4),
        slowLast.toStringAsFixed(2),
        const Color(0xFF2BAE78),
      );
    }

    final indicatorTop = volumeTop + (volumeHeight * 0.48);
    final indicatorMid = indicatorTop + (volumeHeight * 0.32);
    canvas.drawLine(
      Offset(0, indicatorMid),
      Offset(chartWidth, indicatorMid),
      gridPaint,
    );

    for (var i = 0; i < visible.length; i++) {
      final fast = maFast[i];
      final slow = maSlow[i];
      if (fast == null || slow == null) continue;
      final diff = fast - slow;
      final barHeight =
          (diff.abs().clamp(0.0, priceRange) as num).toDouble() /
          priceRange *
          130;
      final x = (i * candleSlot) + (candleSlot / 2);
      final paint = Paint()
        ..color = diff >= 0
            ? const Color(0xFF1FB394).withOpacity(0.65)
            : const Color(0xFFFF5C64).withOpacity(0.35);
      canvas.drawRect(
        Rect.fromLTRB(
          x - (bodyWidth / 2),
          diff >= 0 ? indicatorMid - barHeight : indicatorMid,
          x + (bodyWidth / 2),
          diff >= 0 ? indicatorMid : indicatorMid + barHeight,
        ),
        paint,
      );
    }

    final borderPaint = Paint()
      ..color = const Color(0xFFCCCCCC)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(Rect.fromLTWH(0, 0, chartWidth, chartHeight), borderPaint);
  }

  List<double?> _movingAverage(List<double> values, int period) {
    final result = <double?>[];
    var sum = 0.0;

    for (var i = 0; i < values.length; i++) {
      sum += values[i];
      if (i >= period) sum -= values[i - period];
      result.add(i >= period - 1 ? sum / period : null);
    }

    return result;
  }

  void _drawPriceTag(Canvas canvas, Offset offset, String text, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = Rect.fromLTWH(offset.dx, offset.dy, painter.width + 10, 24);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(2)),
      Paint()..color = color,
    );
    painter.paint(canvas, Offset(offset.dx + 5, offset.dy + 5));
  }

  @override
  bool shouldRepaint(covariant CandleChartPainter oldDelegate) {
    return oldDelegate.candles != candles ||
        oldDelegate.visibleCount != visibleCount ||
        oldDelegate.offsetFromEnd != offsetFromEnd;
  }
}
