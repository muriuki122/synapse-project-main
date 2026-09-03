// lib/services/send_history_service.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:invoicesnap/services/notification_service.dart';

/// Keeps a permanent, per-device history of every invoice/receipt share
/// attempt (WhatsApp or email) together with its outcome.
///
/// Status meanings:
/// - `sent`: the WhatsApp/email share sheet was opened for the invoice.
/// - `pending`: the share sheet was opened while the device was offline, so
///   delivery could not be confirmed. The user is reminded via the bell.
/// - `failed`: an error happened before the share sheet opened.
/// - `dismissed`: the share sheet was opened but closed before sending.
class SendHistoryService {
  SendHistoryService._();

  static const String dbName = 'send_history.db';
  static const int dbVersion = 1;

  static Database? _database;
  static bool _loaded = false;

  /// Number of share events that need the user's attention (pending/failed
  /// and not yet seen). Drives the notification bell badge.
  static final ValueNotifier<int> pendingBadgeCount = ValueNotifier<int>(0);

  static Future<Database> get _db async {
    _database ??= await _open();
    return _database!;
  }

  static Future<Database> _open() async {
    final String dbPath = await getDatabasesPath();
    final String path = '$dbPath/$dbName';
    return openDatabase(
      path,
      version: dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE send_history(
            id TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            invoice_id TEXT,
            invoice_number TEXT NOT NULL,
            client_name TEXT,
            channel TEXT NOT NULL,
            status TEXT NOT NULL,
            message TEXT,
            amount REAL,
            currency TEXT,
            snapshot TEXT,
            created_at INTEGER NOT NULL,
            is_read INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute(
            'CREATE INDEX idx_send_history_created ON send_history(created_at DESC)');
      },
    );
  }

  /// Loads the persisted badge count so the bell shows the right number as
  /// soon as the dashboard appears. Safe to call more than once.
  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    try {
      await _db;
      await _refreshBadge();
    } catch (e) {
      debugPrint('SendHistoryService: load failed: $e');
    } finally {
      _loaded = true;
    }
  }

  /// Appends one share event to the history.
  static Future<void> record({
    required String type, // 'invoice' or 'receipt'
    String? invoiceId,
    required String invoiceNumber,
    String? clientName,
    double? amount,
    String? currency,
    required String channel, // 'whatsapp' or 'email'
    required String status, // sent | pending | failed | dismissed
    String? message,
    Map<String, dynamic>? snapshot,
  }) async {
    try {
      final db = await _db;
      final int now = DateTime.now().millisecondsSinceEpoch;
      await db.insert(
        'send_history',
        {
          'id': '$now-$channel-${invoiceNumber.hashCode}',
          'type': type,
          'invoice_id': invoiceId,
          'invoice_number': invoiceNumber,
          'client_name': clientName,
          'channel': channel,
          'status': status,
          'message': message,
          'amount': amount,
          'currency': currency,
          'snapshot': snapshot != null ? jsonEncode(snapshot) : null,
          'created_at': now,
          'is_read': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      // Keep only the most recent 300 events.
      final List<Map<String, dynamic>> old = await db.query(
        'send_history',
        columns: ['id'],
        orderBy: 'created_at DESC',
        offset: 300,
      );
      for (final Map<String, dynamic> row in old) {
        await db
            .delete('send_history', where: 'id = ?', whereArgs: [row['id']]);
      }
      await _refreshBadge();
    } catch (e) {
      debugPrint('SendHistoryService: record failed: $e');
    }
  }

  /// Returns the newest share events first.
  static Future<List<Map<String, dynamic>>> getHistory() async {
    try {
      final db = await _db;
      final List<Map<String, dynamic>> rows = await db.query(
        'send_history',
        orderBy: 'created_at DESC',
        limit: 300,
      );
      return rows.map(_decodeRow).toList();
    } catch (e) {
      debugPrint('SendHistoryService: getHistory failed: $e');
      return [];
    }
  }

  /// Marks every event as read (used when the notification bell is opened).
  static Future<void> markAllRead() async {
    try {
      final db = await _db;
      await db.update(
        'send_history',
        {'is_read': 1},
        where: 'is_read = 0',
      );
      await _refreshBadge();
    } catch (e) {
      debugPrint('SendHistoryService: markAllRead failed: $e');
    }
  }

  /// Deletes a single history entry.
  static Future<void> removeEntry(String id) async {
    try {
      final db = await _db;
      await db.delete('send_history', where: 'id = ?', whereArgs: [id]);
      await _refreshBadge();
    } catch (e) {
      debugPrint('SendHistoryService: removeEntry failed: $e');
    }
  }

  /// Clears the whole history.
  static Future<void> clearAll() async {
    try {
      final db = await _db;
      await db.delete('send_history');
      await _refreshBadge();
    } catch (e) {
      debugPrint('SendHistoryService: clearAll failed: $e');
    }
  }

  /// Recomputes the bell badge from events that still need attention.
  static Future<void> refreshBadge() async {
    try {
      await _db;
      await _refreshBadge();
    } catch (e) {
      debugPrint('SendHistoryService: refreshBadge failed: $e');
    }
  }

  static Future<void> _refreshBadge() async {
    final db = await _db;
    final List<Map<String, dynamic>> results = await db.rawQuery(
      "SELECT COUNT(*) AS count FROM send_history "
      "WHERE status IN ('pending', 'failed') AND is_read = 0",
    );
    final int count = Sqflite.firstIntValue(results) ?? 0;
    pendingBadgeCount.value = count;
  }

  /// Fires one local notification telling the user that some invoices were
  /// not successfully sent. Called when connectivity returns so pending
  /// sends are not forgotten.
  static Future<void> notifyPendingSends() async {
    try {
      final List<Map<String, dynamic>> history = await getHistory();
      final int attention = history
          .where((e) => e['status'] == 'pending' || e['status'] == 'failed')
          .length;
      if (attention == 0) return;

      final bool hasWhatsApp = history.any((e) =>
          (e['status'] == 'pending' || e['status'] == 'failed') &&
          e['channel'] == 'whatsapp');
      final String channelHint = hasWhatsApp ? 'WhatsApp/email' : 'email';

      await NotificationService().showSendStatusNotification(
        id: 9001,
        title: 'Invoice send needs attention',
        body: '$attention invoice(s) were not successfully sent via '
            '$channelHint. Open the bell icon to review and retry.',
      );
    } catch (e) {
      debugPrint('SendHistoryService: notifyPendingSends failed: $e');
    }
  }

  static Map<String, dynamic> _decodeRow(Map<String, dynamic> row) {
    final Object? snapshotRaw = row['snapshot'];
    return {
      'id': row['id'],
      'type': row['type'],
      'invoiceId': row['invoice_id'],
      'invoiceNumber': row['invoice_number'],
      'clientName': row['client_name'],
      'channel': row['channel'],
      'status': row['status'],
      'message': row['message'],
      'amount': row['amount'],
      'currency': row['currency'],
      'createdAt': row['created_at'],
      'isRead': (row['is_read'] as int? ?? 0) == 1,
      'snapshot':
          snapshotRaw != null ? jsonDecode(snapshotRaw as String) : null,
    };
  }
}
