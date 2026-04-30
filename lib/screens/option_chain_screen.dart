import 'dart:async';
import 'package:flutter/material.dart';
import 'chart_screen.dart';
import '../services/option_chain_api.dart';

class OptionChainScreen extends StatefulWidget {
  final String? type;

  const OptionChainScreen({super.key, this.type});

  @override
  State<OptionChainScreen> createState() => _OptionChainScreenState();
}

class _OptionChainScreenState extends State<OptionChainScreen> {
  static const double _rowHeight = 64;
  static const double _cellWidth = 82;
  static const double _strikeWidth = 96;
  static const double _headerHeight = 42;

  final ScrollController _ceVerticalController = ScrollController();
  final ScrollController _strikeVerticalController = ScrollController();
  final ScrollController _peVerticalController = ScrollController();

  final ScrollController _ceHorizontalController = ScrollController();
  final ScrollController _peHorizontalController = ScrollController();

  bool _syncingVerticalScroll = false;
  bool _syncingHorizontalScroll = false;

  Timer? _timer;
  bool _loading = true;
  bool _fetching = false;
  String? _error;
  String _selected = 'NIFTY';
  String? _selectedChain;
  DateTime? _selectedExpiry;
  bool _didInitialAtmScroll = false;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();

    if (widget.type != null) {
      _selected = widget.type!;
      _selectedChain = widget.type!;
    }

    _ceVerticalController.addListener(() {
      _syncVerticalScroll(_ceVerticalController);
    });

    _strikeVerticalController.addListener(() {
      _syncVerticalScroll(_strikeVerticalController);
    });

    _peVerticalController.addListener(() {
      _syncVerticalScroll(_peVerticalController);
    });

    _ceHorizontalController.addListener(() {
      _syncHorizontalScroll(_ceHorizontalController, _peHorizontalController);
    });

    _peHorizontalController.addListener(() {
      _syncHorizontalScroll(_peHorizontalController, _ceHorizontalController);
    });

    _loadData();
    _timer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _loadData(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ceVerticalController.dispose();
    _strikeVerticalController.dispose();
    _peVerticalController.dispose();
    _ceHorizontalController.dispose();
    _peHorizontalController.dispose();
    super.dispose();
  }

  void _syncVerticalScroll(ScrollController source) {
    if (_syncingVerticalScroll || !source.hasClients) return;

    _syncingVerticalScroll = true;

    final offset = source.offset;
    final controllers = [
      _ceVerticalController,
      _strikeVerticalController,
      _peVerticalController,
    ];

    for (final controller in controllers) {
      if (controller == source || !controller.hasClients) continue;
      final maxScroll = controller.position.maxScrollExtent;
      controller.jumpTo(offset.clamp(0.0, maxScroll));
    }

    _syncingVerticalScroll = false;
  }

  void _syncHorizontalScroll(ScrollController source, ScrollController target) {
    if (_syncingHorizontalScroll || !source.hasClients || !target.hasClients) {
      return;
    }

    _syncingHorizontalScroll = true;

    final sourceMaxScroll = source.position.maxScrollExtent;
    final targetMaxScroll = target.position.maxScrollExtent;
    final sourceRatio = sourceMaxScroll == 0
        ? 0.0
        : source.offset / sourceMaxScroll;
    final targetOffset = targetMaxScroll - (sourceRatio * targetMaxScroll);

    target.jumpTo(targetOffset.clamp(0.0, targetMaxScroll));
    _syncingHorizontalScroll = false;
  }

  Future<void> _loadData() async {
    if (_fetching) return;
    _fetching = true;

    try {
      final result = await OptionChainApi.fetchOptionChain(
        symbol: _selectedChain,
        expiry: _apiExpiry(_selectedExpiry),
      );

      if (!mounted) return;

      var shouldReloadForExpiry = false;

      setState(() {
        _data = result;
        _loading = false;
        _error = null;

        if (_selectedChain != null) {
          final previousExpiry = _selectedExpiry;
          _ensureSelectedExpiry();
          shouldReloadForExpiry =
              previousExpiry == null && _selectedExpiry != null;
        }
      });

      if (shouldReloadForExpiry) {
        _fetching = false;
        await _loadData();
        return;
      }

      if (_selectedChain != null && !_didInitialAtmScroll) {
        _didInitialAtmScroll = true;
        _scrollToAtm();
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    } finally {
      _fetching = false;
    }
  }

  double? _num(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  Map<String, dynamic> _marketFF(Map<String, dynamic> feed) {
    final fullFeed = feed['fullFeed'];
    if (fullFeed is! Map) return {};

    final marketFF = fullFeed['marketFF'];
    if (marketFF is Map) return Map<String, dynamic>.from(marketFF);

    final indexFF = fullFeed['indexFF'];
    if (indexFF is Map) return Map<String, dynamic>.from(indexFF);

    return {};
  }

  Map<String, double?> _ltpc(Map<String, dynamic> feed) {
    final ff = _marketFF(feed);
    final ltpc = ff['ltpc'];

    if (ltpc is! Map) return {'ltp': null, 'cp': null};

    return {'ltp': _num(ltpc['ltp']), 'cp': _num(ltpc['cp'])};
  }

  Map<String, double?> _greeks(Map<String, dynamic> feed) {
    final ff = _marketFF(feed);
    final greeks = ff['optionGreeks'];

    final result = <String, double?>{
      'delta': null,
      'gamma': null,
      'theta': null,
      'vega': null,
      'rho': null,
      'iv': _num(ff['iv']),
      'oi': _num(ff['oi']),
      'volume': _num(ff['vtt']),
    };

    if (greeks is Map) {
      result['delta'] = _num(greeks['delta']);
      result['gamma'] = _num(greeks['gamma']);
      result['theta'] = _num(greeks['theta']);
      result['vega'] = _num(greeks['vega']);
      result['rho'] = _num(greeks['rho']);
      result['iv'] = _num(greeks['iv']) ?? result['iv'];
    }

    return result;
  }

  Map<String, double?> _ohlc(Map<String, dynamic> feed) {
    final ff = _marketFF(feed);
    final marketOhlc = ff['marketOHLC'];
    final ohlcList = marketOhlc is Map ? marketOhlc['ohlc'] : null;
    Map? selected;

    if (ohlcList is List && ohlcList.isNotEmpty) {
      selected =
          ohlcList.firstWhere(
                (item) => item is Map && item['interval']?.toString() == 'I1',
                orElse: () => ohlcList.first,
              )
              as Map?;
    }

    selected ??= ff['ohlc'] is Map ? ff['ohlc'] as Map : null;

    return {
      'open': _num(selected?['open']),
      'high': _num(selected?['high']),
      'low': _num(selected?['low']),
      'close': _num(selected?['close']),
    };
  }

  double? _ltp(Map<String, dynamic> feed) {
    return _ltpc(feed)['ltp'];
  }

  double? _indexSpot() {
    final feeds = _data['feeds'];
    if (feeds is! Map) return null;

    final key = _selected == 'BANKNIFTY'
        ? 'NSE_INDEX|Nifty Bank'
        : 'NSE_INDEX|Nifty 50';

    final feed = feeds[key];
    if (feed is! Map) return null;

    return _ltp(Map<String, dynamic>.from(feed));
  }

  Map<String, double?> _indexLtpc(String type) {
    final feeds = _data['feeds'];
    if (feeds is! Map) return {'ltp': null, 'cp': null};

    final key = type == 'BANKNIFTY'
        ? 'NSE_INDEX|Nifty Bank'
        : 'NSE_INDEX|Nifty 50';

    final feed = feeds[key];
    if (feed is! Map) return {'ltp': null, 'cp': null};

    return _ltpc(Map<String, dynamic>.from(feed));
  }

  DateTime? _expiryDate(Map meta) {
    final value =
        meta['expiry'] ??
        meta['expiry_date'] ??
        meta['expiryDate'] ??
        meta['expiry_timestamp'] ??
        meta['expiryTimestamp'];

    if (value == null) return null;

    if (value is DateTime) {
      return DateTime(value.year, value.month, value.day);
    }

    if (value is int) {
      final date = value > 100000000000
          ? DateTime.fromMillisecondsSinceEpoch(value)
          : DateTime.fromMillisecondsSinceEpoch(value * 1000);
      return DateTime(date.year, date.month, date.day);
    }

    final parsed = DateTime.tryParse(value.toString());
    if (parsed == null) return null;

    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  bool _sameDate(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  String? _apiExpiry(DateTime? date) {
    if (date == null) return null;

    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  List<DateTime> _availableExpiries() {
    final expiryData = _data['expiries'];
    if (expiryData is Map) {
      final values = expiryData[_selected];
      if (values is List) {
        final expiries = values
            .map((value) => DateTime.tryParse(value.toString()))
            .whereType<DateTime>()
            .map((date) => DateTime(date.year, date.month, date.day))
            .toSet()
            .toList();

        expiries.sort();
        if (expiries.isNotEmpty) return expiries;
      }
    }

    final instruments = _data['instruments'];
    if (instruments is! Map) return [];

    final expiries = <DateTime>{};
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    instruments.forEach((key, meta) {
      if (meta is! Map) return;

      final symbol = meta['tradingsymbol']?.toString() ?? '';
      if (!_matchSymbol(symbol)) return;

      final expiry = _expiryDate(meta);
      if (expiry == null || expiry.isBefore(today)) return;

      expiries.add(expiry);
    });

    final list = expiries.toList();
    list.sort();
    return list;
  }

  void _ensureSelectedExpiry() {
    final expiries = _availableExpiries();
    if (expiries.isEmpty) {
      _selectedExpiry = null;
      return;
    }

    if (_selectedExpiry == null ||
        !expiries.any((expiry) => _sameDate(expiry, _selectedExpiry!))) {
      _selectedExpiry = expiries.first;
    }
  }

  String _fmtExpiry(DateTime? date) {
    if (date == null) return '-';

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return '${date.day.toString().padLeft(2, '0')} ${months[date.month - 1]}';
  }

  bool _matchSymbol(String symbol) {
    if (_selected == 'BANKNIFTY') {
      return symbol.startsWith('BANKNIFTY');
    }

    return symbol.startsWith('NIFTY') &&
        !symbol.startsWith('BANKNIFTY') &&
        !symbol.startsWith('FINNIFTY') &&
        !symbol.startsWith('MIDCPNIFTY');
  }

  List<Map<String, dynamic>> _chainRows() {
    final feeds = _data['feeds'];
    final instruments = _data['instruments'];

    if (instruments is! Map) return [];

    final feedMapByKey = feeds is Map ? feeds : {};
    final byStrike = <double, Map<String, dynamic>>{};

    instruments.forEach((key, meta) {
      if (meta is! Map) return;

      final symbol = meta['tradingsymbol']?.toString() ?? '';
      final type = meta['option_type']?.toString() ?? '';
      final strike = _num(meta['strike']);
      final expiry = _expiryDate(meta);

      if (strike == null || !_matchSymbol(symbol)) return;

      if (_selectedExpiry != null) {
        if (expiry == null || !_sameDate(expiry, _selectedExpiry!)) return;
      }

      final row = byStrike.putIfAbsent(strike, () {
        return {
          'strike': strike,
          'ceKey': null,
          'ceSymbol': null,
          'ceLtp': null,
          'ceCp': null,
          'ceGreeks': <String, double?>{},
          'ceOhlc': <String, double?>{},
          'peKey': null,
          'peSymbol': null,
          'peLtp': null,
          'peCp': null,
          'peGreeks': <String, double?>{},
          'peOhlc': <String, double?>{},
        };
      });

      final feed = feedMapByKey[key];
      final feedMap = feed is Map
          ? Map<String, dynamic>.from(feed)
          : <String, dynamic>{};

      final ltpc = _ltpc(feedMap);
      final greeks = _greeks(feedMap);
      final ohlc = _ohlc(feedMap);

      if (type == 'CE') {
        row['ceKey'] = key.toString();
        row['ceSymbol'] = symbol;
        row['ceLtp'] = ltpc['ltp'];
        row['ceCp'] = ltpc['cp'];
        row['ceGreeks'] = greeks;
        row['ceOhlc'] = ohlc;
      }

      if (type == 'PE') {
        row['peKey'] = key.toString();
        row['peSymbol'] = symbol;
        row['peLtp'] = ltpc['ltp'];
        row['peCp'] = ltpc['cp'];
        row['peGreeks'] = greeks;
        row['peOhlc'] = ohlc;
      }
    });

    final rows = byStrike.values.toList();

    rows.sort(
      (a, b) => (a['strike'] as double).compareTo(b['strike'] as double),
    );

    return rows;
  }

  int _atmIndex(List<Map<String, dynamic>> rows) {
    final spot = _indexSpot();
    if (spot == null || rows.isEmpty) return 0;

    var bestIndex = 0;
    var bestDistance = double.infinity;

    for (var i = 0; i < rows.length; i++) {
      final strike = rows[i]['strike'] as double;
      final distance = (strike - spot).abs();

      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }

    return bestIndex;
  }

  void _scrollToAtm() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final rows = _chainRows();
      if (rows.isEmpty) return;

      final index = _atmIndex(rows);
      final controllers = [
        _ceVerticalController,
        _strikeVerticalController,
        _peVerticalController,
      ];

      for (final controller in controllers) {
        if (!controller.hasClients) continue;

        final viewport = controller.position.viewportDimension;
        final target = (index * _rowHeight) - (viewport / 2) + (_rowHeight / 2);
        final maxScroll = controller.position.maxScrollExtent;
        final offset = target.clamp(0.0, maxScroll);

        controller.jumpTo(offset);
      }

      if (_ceHorizontalController.hasClients) {
        _ceHorizontalController.jumpTo(
          _ceHorizontalController.position.maxScrollExtent,
        );
      }

      if (_peHorizontalController.hasClients) {
        _peHorizontalController.jumpTo(0);
      }
    });
  }

  String _fmt(double? value, {int digits = 2}) {
    if (value == null) return '-';
    return value.toStringAsFixed(digits);
  }

  String _fmtPercent(double? value) {
    if (value == null) return '-';
    final sign = value > 0 ? '+' : '';
    return '$sign${value.toStringAsFixed(2)}%';
  }

  String _fmtIndexChange(double? ltp, double? cp) {
    if (ltp == null || cp == null || cp == 0) return '-';

    final change = ltp - cp;
    final percent = (change / cp) * 100;
    final sign = change >= 0 ? '+' : '';

    return '$sign${change.toStringAsFixed(2)} (${sign}${percent.toStringAsFixed(2)}%)';
  }

  String _fmtVolume(double? value) {
    if (value == null) return '-';
    if (value >= 10000000) return '${(value / 10000000).toStringAsFixed(2)} Cr';
    if (value >= 100000) return '${(value / 100000).toStringAsFixed(2)} L';
    return value.toStringAsFixed(0);
  }

  String _fmtOiLakhs(double? value) {
    if (value == null) return '-';
    return (value / 100000).toStringAsFixed(2);
  }

  String _fmtSignedPercent(double? value) {
    if (value == null) return '-';
    final sign = value >= 0 ? '+' : '';
    return '$sign${value.toStringAsFixed(2)}%';
  }

  double? _changePercent(double? ltp, double? cp) {
    if (ltp == null || cp == null || cp == 0) return null;
    return ((ltp - cp) / cp) * 100;
  }

  Color _indexChangeColor(double? ltp, double? cp) {
    if (ltp == null || cp == null) return Colors.black54;
    return ltp >= cp ? const Color(0xFF168A5B) : const Color(0xFFC84C4C);
  }

  double? _pcr(Map<String, dynamic> row) {
    final ceGreeks = Map<String, double?>.from(row['ceGreeks'] as Map);
    final peGreeks = Map<String, double?>.from(row['peGreeks'] as Map);

    final ceOi = ceGreeks['oi'];
    final peOi = peGreeks['oi'];

    if (ceOi == null || peOi == null || ceOi == 0) return null;
    return peOi / ceOi;
  }

  void _openChart({
    required String title,
    required String subtitle,
    required String instrumentKey,
    Map<String, String> stats = const {},
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChartScreen(
          title: title,
          subtitle: subtitle,
          instrumentKey: instrumentKey,
          stats: stats,
        ),
      ),
    );
  }

  Map<String, String> _optionStatsFor(Map<String, dynamic> row, String side) {
    final isCall = side == 'CE';
    final strike = row['strike'] as double?;
    final ltp = row[isCall ? 'ceLtp' : 'peLtp'] as double?;
    final cp = row[isCall ? 'ceCp' : 'peCp'] as double?;
    final greeks = Map<String, double?>.from(
      row[isCall ? 'ceGreeks' : 'peGreeks'] as Map,
    );
    final change = _changePercent(ltp, cp);

    return {
      'Strike': strike == null ? '-' : strike.toStringAsFixed(0),
      'Type': isCall ? 'Call' : 'Put',
      'LTP': _fmt(ltp),
      'Ch. in LTP': _fmtSignedPercent(change),
      'OI': _fmtVolume(greeks['oi']),
      'IV': _fmt(greeks['iv']),
    };
  }

  void _openOptionChart(
    Map<String, dynamic> row,
    String side, {
    bool closeSheet = false,
  }) {
    final isCall = side == 'CE';
    final key = row[isCall ? 'ceKey' : 'peKey']?.toString();
    final symbol = row[isCall ? 'ceSymbol' : 'peSymbol']?.toString();

    if (key == null || symbol == null || key.isEmpty) return;

    if (closeSheet) Navigator.pop(context);

    _openChart(
      title: symbol,
      subtitle: key,
      instrumentKey: key,
      stats: _optionStatsFor(row, side),
    );
  }

  void _openIndexChart(String type) {
    final isBankNifty = type == 'BANKNIFTY';
    _openChart(
      title: isBankNifty ? 'BANKNIFTY' : 'NIFTY',
      subtitle: isBankNifty ? 'NSE_INDEX|Nifty Bank' : 'NSE_INDEX|Nifty 50',
      instrumentKey: isBankNifty
          ? 'NSE_INDEX|Nifty Bank'
          : 'NSE_INDEX|Nifty 50',
    );
  }

  Map<String, dynamic> _latestRow(Map<String, dynamic> row) {
    final strike = row['strike'] as double?;
    if (strike == null) return row;

    for (final liveRow in _chainRows()) {
      if (liveRow['strike'] == strike) return liveRow;
    }

    return row;
  }

  void _showOptionSheet(Map<String, dynamic> row, String side) {
    Timer? sheetTimer;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            sheetTimer ??= Timer.periodic(const Duration(milliseconds: 500), (
              _,
            ) {
              if (context.mounted) setSheetState(() {});
            });

            final liveRow = _latestRow(row);
            final strike = liveRow['strike'] as double;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '${_selectedChain ?? _selected} ${strike.toStringAsFixed(0)} $side',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.black87,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      _fmtExpiry(_selectedExpiry),
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Row(
                      children: [
                        _SheetTab(label: 'Stats', selected: true),
                        _SheetTab(label: 'Depth'),
                        _SheetTab(label: 'Orders'),
                        _SheetTab(label: 'Positions'),
                      ],
                    ),
                    const Divider(height: 22),
                    _optionDetailCard(row: liveRow, side: side, compact: true),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() => sheetTimer?.cancel());
  }

  void _showStrikeSheet(Map<String, dynamic> row) {
    final strike = row['strike'] as double;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_selectedChain ?? _selected} ${strike.toStringAsFixed(0)}',
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      _fmtExpiry(_selectedExpiry),
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Row(
                  children: [
                    _SheetTab(label: 'Stats', selected: true),
                    _SheetTab(label: 'Depth'),
                    _SheetTab(label: 'Orders'),
                    _SheetTab(label: 'Positions'),
                  ],
                ),
                const Divider(height: 24),
                _optionDetailCard(row: row, side: 'CE'),
                const SizedBox(height: 12),
                _optionDetailCard(row: row, side: 'PE'),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _optionDetailCard({
    required Map<String, dynamic> row,
    required String side,
    bool compact = false,
  }) {
    final isCall = side == 'CE';
    final key = row[isCall ? 'ceKey' : 'peKey']?.toString();
    final symbol = row[isCall ? 'ceSymbol' : 'peSymbol']?.toString() ?? side;
    final ltp = row[isCall ? 'ceLtp' : 'peLtp'] as double?;
    final cp = row[isCall ? 'ceCp' : 'peCp'] as double?;
    final greeks = Map<String, double?>.from(
      row[isCall ? 'ceGreeks' : 'peGreeks'] as Map,
    );
    final ohlc = Map<String, double?>.from(
      row[isCall ? 'ceOhlc' : 'peOhlc'] as Map? ?? {},
    );
    final change = _changePercent(ltp, cp);
    final color = isCall ? const Color(0xFFC84C4C) : const Color(0xFF168A5B);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9F9F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E2E2)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  symbol,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                _fmt(ltp),
                style: TextStyle(
                  color: color,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          if (compact) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _detailMetric('Open', _fmt(ohlc['open']))),
                Expanded(child: _detailMetric('High', _fmt(ohlc['high']))),
                Expanded(child: _detailMetric('Low', _fmt(ohlc['low']))),
                Expanded(child: _detailMetric('Prev. close', _fmt(cp))),
              ],
            ),
            const Divider(height: 26),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _detailMetric('LTP', _fmt(ltp))),
              Expanded(
                child: _detailMetric(
                  'Ch. in LTP (%)',
                  _fmtSignedPercent(change),
                ),
              ),
              Expanded(child: _detailMetric('OI', _fmtVolume(greeks['oi']))),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _detailMetric('IV', _fmt(greeks['iv']))),
              Expanded(
                child: _detailMetric('Delta', _fmt(greeks['delta'], digits: 4)),
              ),
              Expanded(
                child: _detailMetric('Gamma', _fmt(greeks['gamma'], digits: 4)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _detailMetric('Theta', _fmt(greeks['theta'], digits: 4)),
              ),
              Expanded(
                child: _detailMetric('Vega', _fmt(greeks['vega'], digits: 4)),
              ),
              Expanded(
                child: _detailMetric('Rho', _fmt(greeks['rho'], digits: 4)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: key == null
                      ? null
                      : () => _openOptionChart(
                          _latestRow(row),
                          side,
                          closeSheet: true,
                        ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5E2CA5),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Chart'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {},
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF168A5B),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Buy'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {},
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE34D28),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Sell'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _detailMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.black54,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.black87,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  void _showExpirySheet() {
    final expiries = _availableExpiries();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (context) {
        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            shrinkWrap: true,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Select Expiry',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              if (expiries.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    'No expiry found',
                    style: TextStyle(fontSize: 16, color: Colors.black54),
                  ),
                ),
              for (final expiry in expiries)
                RadioListTile<DateTime>(
                  value: expiry,
                  groupValue: _selectedExpiry,
                  activeColor: Colors.black87,
                  title: Text(
                    _fmtExpiry(expiry),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onChanged: (value) {
                    if (value == null) return;

                    setState(() {
                      _selectedExpiry = value;
                      _didInitialAtmScroll = false;
                    });

                    Navigator.pop(context);
                    _loadData();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _expiryControlSection() {
    return Container(
      height: 58,
      color: const Color(0xFFF7F7F7),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          InkWell(
            onTap: _showExpirySheet,
            child: Row(
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Expiry',
                      style: TextStyle(
                        color: Colors.black54,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _fmtExpiry(_selectedExpiry),
                      style: const TextStyle(
                        color: Colors.black87,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 6),
                const Icon(Icons.keyboard_arrow_down, size: 24),
              ],
            ),
          ),
          const SizedBox(width: 26),
          const SizedBox(
            height: 36,
            child: VerticalDivider(width: 1, color: Color(0xFFD8D8D8)),
          ),
          const SizedBox(width: 24),
          const Text(
            'View\nCall & Put',
            style: TextStyle(
              color: Colors.black87,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _indexSummaryCard({required String type, required String title}) {
    final data = _indexLtpc(type);
    final ltp = data['ltp'];
    final cp = data['cp'];
    final color = _indexChangeColor(ltp, cp);

    return Expanded(
      child: InkWell(
        onTap: () => _openIndexChart(type),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 70,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE0E0E0)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.black87,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    ltp == null ? '-' : ltp.toStringAsFixed(2),
                    style: TextStyle(
                      color: color,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  _fmtIndexChange(ltp, cp),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _indexSummarySection() {
    return Container(
      color: const Color(0xFFF8F8F8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      child: Row(
        children: [
          _indexSummaryCard(type: 'NIFTY', title: 'NIFTY 50'),
          const SizedBox(width: 10),
          _indexSummaryCard(type: 'BANKNIFTY', title: 'BANKNIFTY'),
        ],
      ),
    );
  }

  Widget _optionChainBox({required String type, required String title}) {
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _selected = type;
            _selectedChain = type;
            _selectedExpiry = null;
            _didInitialAtmScroll = false;
            _ensureSelectedExpiry();
          });
          _loadData();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE0E0E0)),
          ),
          child: Center(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _optionChainSelectorSection() {
    return Container(
      color: const Color(0xFFF8F8F8),
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Row(
        children: [
          _optionChainBox(type: 'NIFTY', title: 'Nifty option chain'),
          const SizedBox(width: 10),
          _optionChainBox(type: 'BANKNIFTY', title: 'Bank Nifty option chain'),
        ],
      ),
    );
  }

  Widget _emptyChainState() {
    return const Center(
      child: Text(
        'Select option chain',
        style: TextStyle(
          color: Colors.black54,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _cell(String text, {Color? color, FontWeight? weight}) {
    return SizedBox(
      width: _cellWidth,
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: color ?? Colors.black87,
            fontSize: 13,
            fontWeight: weight ?? FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _ltpCell(double? ltp, double? cp, Color color, {VoidCallback? onTap}) {
    final percent = _changePercent(ltp, cp);

    return SizedBox(
      width: _cellWidth,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _fmt(ltp),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _fmtPercent(percent),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.black54,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _headerCell(String text, {double width = _cellWidth}) {
    return SizedBox(
      width: width,
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.black54,
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  Widget _strikeCell(
    Map<String, dynamic> row,
    bool isAtm, {
    VoidCallback? onTap,
  }) {
    final pcr = _pcr(row);

    return SizedBox(
      width: _strikeWidth,
      height: _rowHeight,
      child: InkWell(
        onTap: onTap,
        child: Container(
          color: isAtm ? const Color(0xFFFFF4CC) : const Color(0xFFF2F2F2),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  (row['strike'] as double).toStringAsFixed(0),
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  pcr == null ? 'PCR: -' : 'PCR: ${pcr.toStringAsFixed(2)}',
                  style: const TextStyle(
                    color: Colors.black54,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _ceHeader() {
    return Container(
      height: _headerHeight,
      color: const Color(0xFFF7F7F7),
      child: Row(
        children: [
          _headerCell('Volume'),
          _headerCell('IV'),
          _headerCell('Vega'),
          _headerCell('Gamma'),
          _headerCell('Theta'),
          _headerCell('Delta'),
          _headerCell('OI Chg'),
          _headerCell('OI L'),
          _headerCell('LTP'),
        ],
      ),
    );
  }

  Widget _strikeHeader() {
    return Container(
      height: _headerHeight,
      color: const Color(0xFFEFEFEF),
      child: Row(
        children: [
          _headerCell('Strike', width: _strikeWidth - 28),
          const Icon(Icons.search, size: 19, color: Colors.black54),
        ],
      ),
    );
  }

  Widget _peHeader() {
    return Container(
      height: _headerHeight,
      color: const Color(0xFFF7F7F7),
      child: Row(
        children: [
          _headerCell('LTP'),
          _headerCell('OI L'),
          _headerCell('OI Chg'),
          _headerCell('Delta'),
          _headerCell('Theta'),
          _headerCell('Gamma'),
          _headerCell('Vega'),
          _headerCell('IV'),
          _headerCell('Volume'),
        ],
      ),
    );
  }

  Widget _ceRow(Map<String, dynamic> row) {
    final ceGreeks = Map<String, double?>.from(row['ceGreeks'] as Map);
    final ceLtp = row['ceLtp'] as double?;
    final ceCp = row['ceCp'] as double?;

    return Container(
      height: _rowHeight,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE7E7E7))),
      ),
      child: Row(
        children: [
          _cell(_fmtVolume(ceGreeks['volume'])),
          _cell(_fmt(ceGreeks['iv'])),
          _cell(_fmt(ceGreeks['vega'], digits: 3)),
          _cell(_fmt(ceGreeks['gamma'], digits: 4)),
          _cell(_fmt(ceGreeks['theta'], digits: 3)),
          _cell(_fmt(ceGreeks['delta'], digits: 3)),
          _cell('-'),
          _cell(_fmtOiLakhs(ceGreeks['oi'])),
          _ltpCell(
            ceLtp,
            ceCp,
            const Color(0xFFC84C4C),
            onTap: () => _showOptionSheet(row, 'CE'),
          ),
        ],
      ),
    );
  }

  Widget _strikeRow(Map<String, dynamic> row, bool isAtm) {
    return Container(
      height: _rowHeight,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE7E7E7))),
      ),
      child: _strikeCell(row, isAtm, onTap: () => _showStrikeSheet(row)),
    );
  }

  Widget _peRow(Map<String, dynamic> row) {
    final peGreeks = Map<String, double?>.from(row['peGreeks'] as Map);
    final peLtp = row['peLtp'] as double?;
    final peCp = row['peCp'] as double?;

    return Container(
      height: _rowHeight,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE7E7E7))),
      ),
      child: Row(
        children: [
          _ltpCell(
            peLtp,
            peCp,
            const Color(0xFF168A5B),
            onTap: () => _showOptionSheet(row, 'PE'),
          ),
          _cell(_fmtOiLakhs(peGreeks['oi'])),
          _cell('-'),
          _cell(_fmt(peGreeks['delta'], digits: 3)),
          _cell(_fmt(peGreeks['theta'], digits: 3)),
          _cell(_fmt(peGreeks['gamma'], digits: 4)),
          _cell(_fmt(peGreeks['vega'], digits: 3)),
          _cell(_fmt(peGreeks['iv'])),
          _cell(_fmtVolume(peGreeks['volume'])),
        ],
      ),
    );
  }

  double? _spotMarkerTop(List<Map<String, dynamic>> rows) {
    final spot = _indexSpot();
    if (spot == null || rows.isEmpty) return null;

    final atmIndex = _atmIndex(rows);
    final offset = _strikeVerticalController.hasClients
        ? _strikeVerticalController.offset
        : 0.0;

    return _headerHeight + (atmIndex * _rowHeight) + (_rowHeight / 2) - offset;
  }

  Widget _livePriceMarker(List<Map<String, dynamic>> rows) {
    final spot = _indexSpot();
    final top = _spotMarkerTop(rows);

    if (spot == null || top == null) return const SizedBox.shrink();

    return Positioned(
      left: 0,
      right: 0,
      top: top - 1,
      child: IgnorePointer(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(height: 1.4, color: const Color(0xFF5E2CA5)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF5E2CA5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                spot.toStringAsFixed(2),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _optionChainView(List<Map<String, dynamic>> rows) {
    final atmIndex = _atmIndex(rows);

    return AnimatedBuilder(
      animation: _strikeVerticalController,
      builder: (context, child) {
        return Stack(
          children: [
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    controller: _ceHorizontalController,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: _cellWidth * 9,
                      child: Column(
                        children: [
                          _ceHeader(),
                          Expanded(
                            child: ListView.builder(
                              controller: _ceVerticalController,
                              itemExtent: _rowHeight,
                              itemCount: rows.length,
                              itemBuilder: (context, index) {
                                return _ceRow(rows[index]);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: _strikeWidth,
                  child: Column(
                    children: [
                      _strikeHeader(),
                      Expanded(
                        child: ListView.builder(
                          controller: _strikeVerticalController,
                          itemExtent: _rowHeight,
                          itemCount: rows.length,
                          itemBuilder: (context, index) {
                            return _strikeRow(rows[index], index == atmIndex);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _peHorizontalController,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: _cellWidth * 9,
                      child: Column(
                        children: [
                          _peHeader(),
                          Expanded(
                            child: ListView.builder(
                              controller: _peVerticalController,
                              itemExtent: _rowHeight,
                              itemCount: rows.length,
                              itemBuilder: (context, index) {
                                return _peRow(rows[index]);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            _livePriceMarker(rows),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _selectedChain == null
        ? <Map<String, dynamic>>[]
        : _chainRows();

    final spot = _selectedChain == null ? null : _indexSpot();

    return WillPopScope(
      onWillPop: () async {
        if (_selectedChain != null) {
          setState(() {
            _selectedChain = null;
            _selectedExpiry = null;
            _didInitialAtmScroll = false;
          });
          return false;
        }

        return true;
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: InkWell(
            onTap: _selectedChain == null
                ? null
                : () => _openIndexChart(_selectedChain!),
            child: Text(
              _selectedChain ?? 'Options',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          elevation: 0,
          actions: [
            if (spot != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    spot.toStringAsFixed(2),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                ),
              ),
            IconButton(
              onPressed: () {
                _didInitialAtmScroll = false;
                _loadData();
              },
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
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
            : _selectedChain == null
            ? Column(
                children: [
                  _indexSummarySection(),
                  _optionChainSelectorSection(),
                  Expanded(child: _emptyChainState()),
                ],
              )
            : Column(
                children: [
                  _expiryControlSection(),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(child: Text('No option chain data'))
                        : _optionChainView(rows),
                  ),
                ],
              ),
      ),
    );
  }
}

class _SheetTab extends StatelessWidget {
  final String label;
  final bool selected;

  const _SheetTab({required this.label, this.selected = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.black87 : Colors.black54,
              fontSize: 15,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 2,
            width: 42,
            color: selected ? Colors.black87 : Colors.transparent,
          ),
        ],
      ),
    );
  }
}
