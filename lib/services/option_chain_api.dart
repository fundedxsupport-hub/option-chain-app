import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class OptionChainApi {
  static const String baseUrl =
      'https://option-chain-backend-8518.onrender.com';
  static const String wsUrl =
      'wss://option-chain-backend-8518.onrender.com/ws/option-chain';

  static Future<Map<String, dynamic>> fetchOptionChain({
    String? symbol,
    String? expiry,
  }) async {
    final uri = Uri.parse('$baseUrl/option-chain').replace(
      queryParameters: {
        if (symbol != null && symbol.isNotEmpty) 'symbol': symbol,
        if (expiry != null && expiry.isNotEmpty) 'expiry': expiry,
      },
    );
    final response = await http.get(uri);

    if (response.statusCode != 200) {
      throw Exception('API error: ${response.statusCode}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> fetchCandles({
    required String instrumentKey,
    String unit = 'minutes',
    int interval = 1,
  }) async {
    final uri = Uri.parse('$baseUrl/candles').replace(
      queryParameters: {
        'instrument_key': instrumentKey,
        'unit': unit,
        'interval': interval.toString(),
        'history_days': '7',
      },
    );
    final response = await http.get(uri);

    if (response.statusCode != 200) {
      throw Exception('Candle API error: ${response.statusCode}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Stream<Map<String, dynamic>> watchOptionChain() async* {
    final socket = await WebSocket.connect(wsUrl);

    try {
      await for (final message in socket) {
        if (message is String) {
          yield jsonDecode(message) as Map<String, dynamic>;
        }
      }
    } finally {
      await socket.close();
    }
  }
}
