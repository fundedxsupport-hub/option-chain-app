import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  double nifty = 0;
  double banknifty = 0;

  @override
  void initState() {
    super.initState();
    fetchData();
  }

  Future fetchData() async {
    try {
      final res = await http.get(
  Uri.parse("http://192.168.1.20:5000/option-chain"),
);

      final data = jsonDecode(res.body);

      setState(() {
        nifty = data["data"]["NSE_INDEX:Nifty 50"]["last_price"];
        banknifty = data["data"]["NSE_INDEX:Nifty Bank"]["last_price"];
      });

    } catch (e) {
      print("ERROR: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Live Market"),
        centerTitle: true,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [

            Text(
              "NIFTY",
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            Text(
              "$nifty",
              style: TextStyle(fontSize: 28),
            ),

            SizedBox(height: 20),

            Text(
              "BANKNIFTY",
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            Text(
              "$banknifty",
              style: TextStyle(fontSize: 28),
            ),

            SizedBox(height: 30),

            ElevatedButton(
              onPressed: fetchData,
              child: Text("Refresh"),
            )
          ],
        ),
      ),
    );
  }
}