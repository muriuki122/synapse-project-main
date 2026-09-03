import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:workmanager/workmanager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'package:invoicesnap/app.dart';
import 'package:invoicesnap/core/api_config.dart';
import 'package:invoicesnap/providers/auth_provider.dart';
import 'package:invoicesnap/providers/invoice_provider.dart';
import 'package:invoicesnap/providers/company_provider.dart'; // FIX 1: Added this import
import 'package:invoicesnap/services/offline_queue_service.dart';
import 'package:invoicesnap/services/notification_service.dart';
import 'package:invoicesnap/services/send_history_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart'; // Added

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      developer.log("WorkManager task executed: $task");
      await OfflineQueueService.processQueue();
      // await NotificationService().checkDueInvoices(); // To be implemented
      return true;
    } catch (e) {
      developer.log('Error in background task: $e', name: 'WorkManager');
      return false;
    }
  });
}

@pragma('vm:entry-point')
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Keep the first frame fast: only apply orientation and system UI chrome
  // before the app renders.
  try {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
    );
  } catch (e, stackTrace) {
    debugPrint('CRITICAL STARTUP ERROR: $e');
    debugPrint(stackTrace.toString());
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => InvoiceProvider()),
        ChangeNotifierProvider(create: (_) => CompanyProvider()),
      ],
      child: const InvoiceSnapApp(),
    ),
  );

  // Initialize platform services in the background so they never delay the
  // first frame: the login/dashboard UI appears immediately.
  _startupServices();
}

/// Initializes database factories, notifications, background sync and the
/// offline queue without blocking the first frame.
void _startupServices() {
  // Warm up backend URL discovery (USB/adb-reverse vs LAN) in the background
  // so the first login/register request already knows the right server.
  Future.microtask(() async {
    try {
      await ApiConfig.resolveBaseUrl();
    } catch (e) {
      developer.log('Backend discovery failed: $e', name: 'Main');
    }
  });

  if (kIsWeb) {
    try {
      databaseFactory = databaseFactoryFfiWeb;
    } catch (e) {
      developer.log('Web database factory failed: $e', name: 'Main');
    }
    return;
  }

  try {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      // Only use FFI on desktop platforms.
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  } catch (e) {
    developer.log('Desktop database factory failed: $e', name: 'Main');
  }

  // Mobile-only services.
  Future.microtask(() async {
    try {
      await NotificationService().initialize();
    } catch (e) {
      developer.log('Notifications failed: $e', name: 'Main');
    }
  });

  Future.microtask(() async {
    try {
      Workmanager().initialize(callbackDispatcher);
      Workmanager().registerPeriodicTask(
        'processOfflineQueue',
        'processOfflineQueue',
        frequency: const Duration(minutes: 15),
        constraints: Constraints(
          networkType: NetworkType.connected,
        ),
      );
    } catch (e) {
      developer.log('Workmanager failed: $e', name: 'Main');
    }
  });

  // Offline queue database (lazy, initialized in the background).
  Future.microtask(() async {
    try {
      await OfflineQueueService.database;
    } catch (e) {
      developer.log(
        'Offline queue database failed to initialize: $e',
        name: 'Main',
      );
    }
  });

  // Listen for network changes to trigger sync immediately.
  Connectivity()
      .onConnectivityChanged
      .listen((List<ConnectivityResult> results) {
    // results is a List<ConnectivityResult> in newer versions.
    if (results.contains(ConnectivityResult.mobile) ||
        results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet)) {
      developer.log('Network connected. Triggering offline sync...');
      SendHistoryService.notifyPendingSends();
      OfflineQueueService.processQueue();
    }
  });
}
