import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter/foundation.dart'; // For debugPrint
import 'package:invoicesnap/services/invoice_service.dart';
import 'package:invoicesnap/services/invoice_sharing_service.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  // Initialization method - FIXED
  Future<void> initialize() async {
    tz.initializeTimeZones();

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('launcher_icon');

    final DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    final InitializationSettings initializationSettings =
        InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
      macOS: initializationSettingsDarwin,
    );

    // FIX: 'initialize' now requires named parameters.
    await flutterLocalNotificationsPlugin.initialize(
      settings: initializationSettings, // <-- Changed from positional to named
      onDidReceiveNotificationResponse: (NotificationResponse response) async {
        debugPrint('Notification tapped: ${response.payload}');
        if (response.payload != null &&
            response.payload!.startsWith('share|')) {
          final parts = response.payload!.split('|');
          if (parts.length >= 3) {
            final intent = parts[1];
            final invoiceId = parts[2];

            _handleShareNotification(intent, invoiceId);
          }
        }
      },
    );

    // Request permissions for Android 13+
    await requestPermissions();
  }

  // Request permissions method
  Future<void> requestPermissions() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final AndroidFlutterLocalNotificationsPlugin? androidImplementation =
          flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidImplementation?.requestNotificationsPermission();
    } else if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      await flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          );
      await flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          );
    }
  }

  // Show an instant notification (for testing)
  Future<void> showInstantNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    const AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
      'test_channel',
      'Test Notifications',
      channelDescription: 'Notifications for app testing',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
    );
    const NotificationDetails platformChannelSpecifics =
        NotificationDetails(android: androidPlatformChannelSpecifics);
    await flutterLocalNotificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: platformChannelSpecifics,
      payload: payload,
    );
  }

  // Show a notification about an invoice send outcome (sent / failed /
  // pending while offline). Uses its own channel so it never clashes with
  // invoice reminders.
  Future<void> showSendStatusNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    try {
      const AndroidNotificationDetails androidPlatformChannelSpecifics =
          AndroidNotificationDetails(
        'send_status',
        'Invoice Sends',
        channelDescription: 'Confirmations and failures when sharing invoices',
        importance: Importance.max,
        priority: Priority.high,
        showWhen: true,
      );
      const NotificationDetails platformChannelSpecifics =
          NotificationDetails(android: androidPlatformChannelSpecifics);
      await flutterLocalNotificationsPlugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: platformChannelSpecifics,
        payload: payload,
      );
    } catch (e) {
      debugPrint('Error showing send status notification: $e');
    }
  }

  // Scheduling method - FIXED
  Future<void> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
  }) async {
    try {
      if (scheduledDate.isBefore(DateTime.now())) {
        if (kDebugMode) {
          print('Skipping notification for past date: $scheduledDate');
        }
        return;
      }

      // FIX: 'zonedSchedule' now requires named parameters.
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: id, // <-- Named
        title: title, // <-- Named
        body: body, // <-- Named
        scheduledDate: tz.TZDateTime.from(scheduledDate, tz.local), // <-- Named
        notificationDetails: const NotificationDetails(
          // <-- Named
          android: AndroidNotificationDetails(
            'invoice_reminders',
            'Invoice Reminders',
            channelDescription: 'Reminders for invoice due dates',
            importance: Importance.max,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );

      if (kDebugMode) {
        print('Scheduled notification: $title at $scheduledDate');
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error scheduling notification: $e');
      }
    }
  }

  // Handle Share Notification
  Future<void> _handleShareNotification(String intent, String invoiceId) async {
    try {
      final invoiceService = InvoiceService();
      final invoice = await invoiceService.getInvoiceById(invoiceId);

      if (invoice != null) {
        if (intent == 'whatsapp') {
          await InvoiceSharingService.shareViaWhatsApp(invoice);
        } else if (intent == 'email') {
          await InvoiceSharingService.shareViaEmail(invoice);
        }
      }
    } catch (e) {
      debugPrint('Error handling share notification: $e');
    }
  }

  // Cancellation method - FIXED
  Future<void> cancelNotification(int id) async {
    // FIX: 'cancel' now requires a named parameter.
    await flutterLocalNotificationsPlugin.cancel(
        id: id); // <-- Changed from positional to named
  }
}
