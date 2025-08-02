import 'dart:io';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:typed_data';
import 'package:flutter/services.dart';

import 'dart:ui' as ui;

void main() {
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: FirebaseWebView(),
  ));
}

class FirebaseWebView extends StatefulWidget {
  const FirebaseWebView({Key? key}) : super(key: key);

  @override
  State<FirebaseWebView> createState() => _FirebaseWebViewState();
}

class _FirebaseWebViewState extends State<FirebaseWebView> {
  late final WebViewController _controller;
  BlueThermalPrinter bluetooth = BlueThermalPrinter.instance;
  BluetoothDevice? selectedPrinter;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'LogChannel',
        onMessageReceived: (JavaScriptMessage message) {
          debugPrint('🔥 JS Log: ${message.message}');
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) => debugPrint('Page loading: $url'),
          onPageFinished: (url) async {
            debugPrint('Page finished loading: $url');
            await _controller.runJavaScript('''
              const restaurantId = localStorage.getItem('restaurantId');
              const selectedRestaurant = localStorage.getItem('selectedRestaurant');
              LogChannel.postMessage("restaurantId: " + restaurantId);
              LogChannel.postMessage("selectedRestaurant: " + selectedRestaurant);
            ''');
          },
          onWebResourceError: (error) => debugPrint('WebView error: ${error.description}'),
        ),
      )
      ..loadRequest(Uri.parse('https://restaurant.bitepay.in'));

    _loadSavedPrinter();
  }

  Future<void> _loadSavedPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    String? address = prefs.getString('selected_printer_address');
    if (address != null) {
      List<BluetoothDevice> devices = await bluetooth.getBondedDevices();
      for (BluetoothDevice device in devices) {
        if (device.address == address) {
          setState(() {
            selectedPrinter = device;
          });
          break;
        }
      }
    }
  }

  Future<void> _selectPrinterDialog() async {
    List<BluetoothDevice> devices = await bluetooth.getBondedDevices();
    if (devices.isEmpty) {
      debugPrint("⚠️ No paired Bluetooth devices found.");
      return;
    }

    showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text("Select Printer"),
          content: SizedBox(
            height: 250,
            width: double.maxFinite,
            child: ListView.builder(
              itemCount: devices.length,
              itemBuilder: (_, index) {
                final d = devices[index];
                return ListTile(
                  title: Text(d.name ?? "Unknown"),
                  subtitle: Text(d.address ?? "No address"),
                  onTap: () async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setString('selected_printer_address', d.address!);
                    setState(() {
                      selectedPrinter = d;
                    });
                    Navigator.pop(context);
                    _printToSelectedPrinter(); // print immediately after selection
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> printReceipt() async {
    if (selectedPrinter == null) {
      await _selectPrinterDialog(); // show dialog and print inside it
    } else {
      _printToSelectedPrinter();
    }
  }

  Future<void> _printToSelectedPrinter() async {
    if (selectedPrinter == null) {
      debugPrint("❌ No printer selected.");
      return;
    }

    await bluetooth.connect(selectedPrinter!);
    bool isConnected = await bluetooth.isConnected ?? false;

    if (isConnected) {
      bluetooth.printNewLine();

      // ASCII-safe "logo" simulation
      bluetooth.printCustom("***** BITEPAY *****", 3, 1);
      bluetooth.printCustom("--- Serving Delicious Moments ---", 1, 1);

      bluetooth.printNewLine();
      bluetooth.printCustom("GSTIN: 09ABCDE1234F1Z5", 1, 1);
      bluetooth.printCustom("Table No: 5", 1, 1);
      bluetooth.printCustom("Order #1234", 1, 1);
      bluetooth.printCustom("Date: 02-Aug-2025 16:23", 1, 1);

      bluetooth.printNewLine();
      bluetooth.printLeftRight("Item", "Total", 1);
      bluetooth.printCustom("--------------------------------", 1, 1);
      bluetooth.printLeftRight("2 x Burger", "Rs. 200", 1);
      bluetooth.printLeftRight("1 x Fries", "Rs. 49", 1);
      bluetooth.printLeftRight("1 x Coke", "Rs. 50", 1);
      bluetooth.printCustom("--------------------------------", 1, 1);
      bluetooth.printLeftRight("Subtotal", "Rs. 299", 1);
      bluetooth.printLeftRight("GST (5%)", "Rs. 15", 1);
      bluetooth.printLeftRight("Total", "Rs. 314", 2);

      bluetooth.printNewLine();
      bluetooth.printCustom("Thanks for dining with us!", 1, 1);
      bluetooth.printCustom("www.bitepay.in", 1, 1);

      bluetooth.printNewLine();
      bluetooth.paperCut();
      bluetooth.disconnect();
    }

    else {
      debugPrint("❌ Could not connect to printer.");
    }
  }

  Future<bool> _onWillPop() async {
    if (await _controller.canGoBack()) {
      _controller.goBack();
      return false;
    }
    return true;
  }


  Future<ui.Image> getLogo() async {
    ByteData bytes = await rootBundle.load('assets/logo.png');
    Uint8List list = bytes.buffer.asUint8List();
    return await decodeImageFromList(list);
  }


  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
        appBar: AppBar(
          title: const Text("WebView + Print"),
          actions: [
            IconButton(
              icon: const Icon(Icons.print),
              onPressed: printReceipt,
            ),
          ],
        ),
        body: SafeArea(
          child: WebViewWidget(controller: _controller),
        ),
      ),
    );
  }
}
