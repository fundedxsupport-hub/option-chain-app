import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/io.dart';

class WebSocketService {
  IOWebSocketChannel? channel;
  Timer? reconnectTimer;

  String token = "eyJ0eXAiOiJKV1QiLCJrZXlfaWQiOiJza192MS4wIiwiYWxnIjoiSFMyNTYifQ.eyJzdWIiOiIyREFNNDUiLCJqdGkiOiI2OWJiOWFlMmFhYWQwYzdmODdiNWQ1NTYiLCJpc011bHRpQ2xpZW50IjpmYWxzZSwiaXNQbHVzUGxhbiI6ZmFsc2UsImlhdCI6MTc3MzkwMjU2MiwiaXNzIjoidWRhcGktZ2F0ZXdheS1zZXJ2aWNlIiwiZXhwIjoxNzczOTU3NjAwfQ.Ib6ozWjTUE31e6Hy_oI9ySFz6ykqStLie8-hTAbrA7E";

  void connect(Function(dynamic) onData) {
    try {
      channel = IOWebSocketChannel.connect(
        Uri.parse("wss://api.upstox.com/v2/feed/market-data-feed"),
        headers: {
          "Authorization": "Bearer $token",
        },
      );

      final sub = {
        "guid": "123",
        "method": "sub",
        "data": {
          "mode": "full",
          "instrumentKeys": ["NSE_INDEX|Nifty 50"]
        }
      };

      channel!.sink.add(jsonEncode(sub));

      channel!.stream.listen(
        (msg) {
          final data = jsonDecode(msg);
          onData(data);
        },
        onDone: () {
          print("WS CLOSED → reconnecting...");
          reconnect(onData);
        },
        onError: (e) {
          print("WS ERROR → reconnecting...");
          reconnect(onData);
        },
      );
    } catch (e) {
      reconnect(onData);
    }
  }

  void reconnect(Function(dynamic) onData) {
    reconnectTimer?.cancel();

    reconnectTimer = Timer(const Duration(seconds: 3), () {
      print("Reconnecting...");
      connect(onData);
    });
  }

  void disconnect() {
    reconnectTimer?.cancel();
    channel?.sink.close();
  }
}