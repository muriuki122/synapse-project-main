// lib/services/send_history_service.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:invoicesnap/services/account_scope.dart';
import 'package:invoicesnap/services/notification_service.dart';

/// Keeps a permanent, per-account history of every invoice/receipt share.
///
/// Status meanings:
/// - `sent`: the PDF was handed to the chosen WhatsApp/email flow.
/// - `failed`: an error happened before the share flow opened.
/// - `dismissed`: the share sheet was opened but closed before sending.
///
/// The app cannot observe final delivery inside WhatsApp or an email client, so
/// device connectivity alone must never turn a completed share into "pending".
class SendHistoryService {
  SendHistoryService._();

  static const String dbName = 'send_history.db';
  static const int dbVersion = 2;

  static Database? _database;
  static String? _loadedForUserId;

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
            owner_id TEXT,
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
          'CREATE INDEX idx_send_history_owner_created '
          'ON send_history(owner_id, created_at DESC)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE send_history ADD COLUMN owner_id TEXT',
          );
          final String? owner = await AccountScope.currentUserId();
          if (owner != null) {
            await db.update(
              'send_history',
              {'owner_id': owner},
              where: 'owner_id IS NULL',
            );
          }

          // Older versions labelled a successful share as "pending" only
          // because the phone was offline. The share flow had already opened,
          // so preserve the actual outcome instead of leaving false alerts.
          await db.update(
            'send_history',
            {'status': 'sent', 'is_read': 1},
            where: "status = 'pending'",
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_send_history_owner_created '
            'ON send_history(owner_id, created_at DESC)',
          );
        }
      },
      onOpen: (db) async {
        // Older builds wrote "pending" whenever connectivity was missing,
        // even though the WhatsApp/email handoff had already completed. Repair
        // those legacy rows on every launch, including databases that were
        // already upgraded once before this fix.
        await db.update(
          'send_history',
          {'status': 'sent', 'is_read': 1},
          where: "status = 'pending'",
        );
      },
    );
  }

  /// Loads the badge count for the signed-in account.
  static Future<void> ensureLoaded() async {
    try {
      final String? owner = await AccountScope.currentUserId();
      if (_loadedForUserId == owner) return;
      await _db;
      await _refreshBadge(owner);
      _loadedForUserId = owner;
    } catch (e) {
      debugPrint('SendHistoryService: load failed: $e');
      pendingBadgeCount.value = 0;
    }
  }

  /// Appends one share event to the current account's history.
  static Future<void> record({
    required String type,
    String? invoiceId,
    required String invoiceNumber,
    String? clientName,
    double? amount,
    String? currency,
    required String channel,
    required String status,
    String? message,
    Map<String, dynamic>? snapshot,
  }) async {
    try {
      final String? owner = await AccountScope.currentUserId();
      if (owner == null) return;
      final db = await _db;
      final int now = DateTime.now().millisecondsSinceEpoch;

      // A later successful share resolves an old pending/failed attempt for
      // the same invoice and channel instead of leaving contradictory badges.
      if (status == 'sent') {
        await db.update(
          'send_history',
          {'status': 'sent', 'is_read': 1},
          where:
              "owner_id = ? AND invoice_number = ? AND channel = ? AND status IN ('pending', 'failed')",
          whereArgs: [owner, invoiceNumber, channel],
        );
      }

      await db.insert(
        'send_history',
        {
          'id': '$now-$channel-${owner.hashCode}-${invoiceNumber.hashCode}',
          'owner_id': owner,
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
      final List<Map<String, dynamic>> old = await db.query(
        'send_history',
        columns: ['id'],
        where: 'owner_id = ?',
        whereArgs: [owner],
        orderBy: 'created_at DESC',
        offset: 300,
      );
      for (final Map<String, dynamic> row in old) {
        await db.delete(
          'send_history',
          where: 'id = ? AND owner_id = ?',
          whereArgs: [row['id'], owner],
        );
      }
      await _refreshBadge(owner);
      _loadedForUserId = owner;
    } catch (e) {
      debugPrint('SendHistoryService: record failed: $e');
    }
  }

  static Future<List<Map<String, dynamic>>> getHistory() async {
    try {
      final String? owner = await AccountScope.currentUserId();
      if (owner == null) return [];
      final db = await _db;
      final rows = await db.query(
        'send_history',
        where: 'owner_id = ?',
        whereArgs: [owner],
        orderBy: 'created_at DESC',
        limit: 300,
      );
      return rows.map(_decodeRow).toList();
    } catch (e) {
      debugPrint('SendHistoryService: getHistory failed: $e');
      return [];
    }
  }

  static Future<void> markAllRead() async {
    try {
      final String? owner = await AccountScope.currentUserId();
      if (owner == null) return;
      final db = await _db;
      await db.update(
        'send_history',
        {'is_read': 1},
        where: 'owner_id = ? AND is_read = 0',
        whereArgs: [owner],
      );
      await _refreshBadge(owner);
    } catch (e) {
      debugPrint('SendHistoryService: markAllRead failed: $e');
    }
  }

  static Future<void> removeEntry(String id) async {
    try {
      final String? owner = await AccountScope.currentUserId();
      if (owner == null) return;
      final db = await _db;
      await db.delete(
        'send_history',
        where: 'id = ? AND owner_id = ?',
        whereArgs: [id, owner],
      );
      await _refreshBadge(owner);
    } catch (e) {
      debugPrint('SendHistoryService: removeEntry failed: $e');
    }
  }

  static Future<void> clearAll() async {
    try {
      final String? owner = await AccountScope.currentUserId();
      if (owner == null) return;
      final db = await _db;
      await db.delete(
        'send_history',
        where: 'owner_id = ?',
        whereArgs: [owner],
      );
      await _refreshBadge(owner);
    } catch (e) {
      debugPrint('SendHistoryService: clearAll failed: $e');
    }
  }

  static Future<void> refreshBadge() async {
    try {
      final String? owner = await AccountScope.currentUserId();
      await _db;
      await _refreshBadge(owner);
      _loadedForUserId = owner;
    } catch (e) {
      debugPrint('SendHistoryService: refreshBadge failed: $e');
    }
  }

  static Future<void> _refreshBadge(String? owner) async {
    if (owner == null) {
      pendingBadgeCount.value = 0;
      return;
    }
    final db = await _db;
    final results = await db.rawQuery(
      "SELECT COUNT(*) AS count FROM send_history "
      "WHERE owner_id = ? AND status IN ('failed') AND is_read = 0",
      [owner],
    );
    pendingBadgeCount.value = Sqflite.firstIntValue(results) ?? 0;
  }

  /// Fires one local notification for failed shares. A completed share is
  /// never downgraded to pending merely because connectivity is unavailable.
  static Future<void> notifyPendingSends() async {
    try {
      final List<Map<String, dynamic>> history = await getHistory();
      final failed = history.where((e) => e['status'] == 'failed').toList();
      if (failed.isEmpty) return;

      final bool hasWhatsApp = failed.any((e) => e['channel'] == 'whatsapp');
      final String channelHint = hasWhatsApp ? 'WhatsApp/email' : 'email';

      await NotificationService().showSendStatusNotification(
        id: 9001,
        title: 'Invoice send needs attention',
        body: '${failed.length} invoice(s) could not be shared via '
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
