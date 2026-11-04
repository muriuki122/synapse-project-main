// lib/services/offline_queue_service.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/services/account_scope.dart';
import 'package:invoicesnap/services/invoice_service.dart';
import 'package:invoicesnap/services/notification_service.dart';
import 'package:sqflite/sqflite.dart';

/// Account-scoped invoice changes that have not reached the server yet.
///
/// [invoices] are create/update payloads (the newest payload wins). The
/// deleted ids let the invoice list hide server records whose delete is still
/// queued, so a removed invoice does not briefly reappear after a refresh.
class QueuedInvoiceChanges {
  const QueuedInvoiceChanges({
    required this.invoices,
    required this.deletedInvoiceIds,
  });

  final List<Invoice> invoices;
  final Set<String> deletedInvoiceIds;
}

class OfflineQueueService {
  static const String dbName = 'invoicesnap.db';
  static const int dbVersion = 2;

  static Database? _database;

  /// Notifies screens when queue contents change so dashboards can reload the
  /// authoritative server invoices instead of keeping stale local copies.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<Database> get database async {
    if (_database != null) return _database!;

    _database = await _initDB();
    return _database!;
  }

  static Future<Database> _initDB() async {
    final String dbPath = await getDatabasesPath();
    final String path = '$dbPath/$dbName';

    return await openDatabase(
      path,
      version: dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE offline_queue(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            owner_id TEXT,
            type TEXT NOT NULL,
            data TEXT NOT NULL,
            action TEXT NOT NULL,
            metadata TEXT,
            created_at INTEGER NOT NULL,
            retry_count INTEGER DEFAULT 0
          )
        ''');
        await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_offline_queue_owner '
          'ON offline_queue(owner_id, created_at)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE offline_queue ADD COLUMN owner_id TEXT',
          );

          // Before per-account scoping, the queue belonged to whoever was
          // signed in on this device. Attribute those entries to that account
          // when one is still signed in; otherwise leave them unowned so they
          // can never appear in another account's dashboard.
          final String? owner = await AccountScope.currentUserId();
          if (owner != null) {
            await db.update(
              'offline_queue',
              {'owner_id': owner},
              where: 'owner_id IS NULL',
            );
          }
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_offline_queue_owner '
            'ON offline_queue(owner_id, created_at)',
          );
        }
      },
    );
  }

  static void _notifyChanged() {
    revision.value += 1;
  }

  static String? _identifier(Map<String, dynamic> data) {
    final String id = (data['id'] ?? '').toString().trim();
    if (id.isNotEmpty) return 'id:$id';
    final String invoiceNumber =
        (data['invoice_number'] ?? '').toString().trim();
    return invoiceNumber.isEmpty ? null : 'number:$invoiceNumber';
  }

  static Map<String, dynamic>? _decode(Map<String, dynamic> row) {
    try {
      final Object? value = jsonDecode(row['data'] as String);
      if (value is Map) return Map<String, dynamic>.from(value);
    } catch (_) {
      // Ignore corrupt legacy entries; processing will report the real error.
    }
    return null;
  }

  // Add item to the current account's queue.
  static Future<bool> addToQueue(
    String type,
    String action,
    Map<String, dynamic> data, {
    Map<String, dynamic>? metadata,
    bool notifyUser = true,
  }) async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) {
      debugPrint('Offline Queue: skipped because no account is signed in.');
      return false;
    }

    final db = await database;
    try {
      await db.transaction((txn) async {
        final String? identifier = _identifier(data);
        if (identifier != null) {
          final List<Map<String, dynamic>> rows = await txn.query(
            'offline_queue',
            where: 'owner_id = ? AND type = ?',
            whereArgs: [owner, type],
          );
          final matching = rows.where((row) {
            final decoded = _decode(row);
            return decoded != null && _identifier(decoded) == identifier;
          }).toList();

          if (matching.isNotEmpty) {
            if (action == 'update') {
              final createRows =
                  matching.where((row) => row['action'] == 'create').toList();
              final target = createRows.isNotEmpty
                  ? createRows.first
                  : matching.firstWhere(
                      (row) => row['action'] == 'update',
                      orElse: () => <String, dynamic>{},
                    );
              if (target.isNotEmpty) {
                await txn.update(
                  'offline_queue',
                  {
                    'data': jsonEncode(data),
                    'metadata': metadata != null ? jsonEncode(metadata) : null,
                    'retry_count': 0,
                  },
                  where: 'id = ? AND owner_id = ?',
                  whereArgs: [target['id'], owner],
                );
                for (final row in matching) {
                  if (row['id'] != target['id']) {
                    await txn.delete(
                      'offline_queue',
                      where: 'id = ? AND owner_id = ?',
                      whereArgs: [row['id'], owner],
                    );
                  }
                }
                return;
              }
            } else if (action == 'create') {
              for (final row in matching) {
                await txn.delete(
                  'offline_queue',
                  where: 'id = ? AND owner_id = ?',
                  whereArgs: [row['id'], owner],
                );
              }
            } else if (action == 'delete') {
              final bool onlyLocalCreate = matching.every(
                (row) => row['action'] == 'create',
              );
              for (final row in matching) {
                await txn.delete(
                  'offline_queue',
                  where: 'id = ? AND owner_id = ?',
                  whereArgs: [row['id'], owner],
                );
              }
              // A never-synced local invoice does not need a server delete.
              if (onlyLocalCreate) return;
            }
          }
        }

        await txn.insert('offline_queue', {
          'owner_id': owner,
          'type': type,
          'action': action,
          'data': jsonEncode(data),
          'metadata': metadata != null ? jsonEncode(metadata) : null,
          'created_at': DateTime.now().millisecondsSinceEpoch,
          'retry_count': 0,
        });
      });

      _notifyChanged();
      debugPrint(
        'Offline Queue: Added $action $type for account $owner'
        '${metadata != null ? " with metadata" : ""}',
      );

      if (notifyUser) {
        await NotificationService().showInstantNotification(
          id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
          title: 'Offline: Invoice Saved',
          body:
              'Invoice #${data['invoice_number']} saved to queue. It will sync automatically when you are online.',
        );
      }
      return true;
    } catch (e) {
      debugPrint('Offline Queue Error: $e');
      return false;
    }
  }

  /// Updates the queued copy of an offline-created/edited invoice in place.
  /// This keeps the latest business status without creating a second invoice.
  static Future<bool> updateQueuedInvoice(Invoice invoice) async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return false;

    final db = await database;
    final List<Map<String, dynamic>> rows = await db.query(
      'offline_queue',
      where: 'owner_id = ? AND type = ?',
      whereArgs: [owner, 'invoice'],
    );
    bool changed = false;
    for (final row in rows) {
      final data = _decode(row);
      if (data == null) continue;
      final bool sameId = (data['id'] ?? '').toString() == invoice.id;
      final bool sameNumber =
          (data['invoice_number'] ?? '').toString() == invoice.invoiceNumber;
      if (!sameId && !sameNumber) continue;

      await db.update(
        'offline_queue',
        {'data': jsonEncode(invoice.toJson()), 'retry_count': 0},
        where: 'id = ? AND owner_id = ?',
        whereArgs: [row['id'], owner],
      );
      changed = true;
    }
    if (changed) _notifyChanged();
    return changed;
  }

  static Future<int> getQueueCount() async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return 0;
    final db = await database;
    final results = await db.rawQuery(
      'SELECT COUNT(*) as count FROM offline_queue WHERE owner_id = ?',
      [owner],
    );
    return Sqflite.firstIntValue(results) ?? 0;
  }

  static Future<List<Map<String, dynamic>>> getQueuedItems() async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return [];
    final db = await database;
    return await db.query(
      'offline_queue',
      where: 'owner_id = ?',
      whereArgs: [owner],
      orderBy: 'created_at DESC',
    );
  }

  /// Returns the current account's unsynced invoice create/update payloads and
  /// queued deletions. Entries are replayed oldest-first so the latest status
  /// for an invoice is the one shown in the app.
  static Future<QueuedInvoiceChanges> getQueuedInvoiceChanges() async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) {
      return const QueuedInvoiceChanges(
        invoices: <Invoice>[],
        deletedInvoiceIds: <String>{},
      );
    }

    final db = await database;
    final List<Map<String, dynamic>> rows = await db.query(
      'offline_queue',
      where: 'owner_id = ? AND type = ?',
      whereArgs: [owner, 'invoice'],
      orderBy: 'created_at ASC, id ASC',
    );

    final List<Invoice> invoices = <Invoice>[];
    final Set<String> deletedInvoiceIds = <String>{};

    for (final Map<String, dynamic> row in rows) {
      final Map<String, dynamic>? data = _decode(row);
      if (data == null) continue;

      final String action = (row['action'] ?? '').toString();
      if (action == 'delete') {
        final String id = (data['id'] ?? '').toString().trim();
        if (id.isNotEmpty) deletedInvoiceIds.add(id);
        continue;
      }
      if (action != 'create' && action != 'update') continue;

      try {
        final Invoice invoice = Invoice.fromJson({
          ...data,
          'is_synced': false,
        });
        final int existingIndex = invoices.indexWhere(
          (item) => _sameInvoice(item, invoice),
        );
        if (existingIndex == -1) {
          invoices.add(invoice);
        } else {
          invoices[existingIndex] = invoice;
        }
      } catch (error) {
        debugPrint('Offline Queue: skipped invalid invoice payload: $error');
      }
    }

    invoices.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return QueuedInvoiceChanges(
      invoices: invoices,
      deletedInvoiceIds: deletedInvoiceIds,
    );
  }

  static bool _sameInvoice(Invoice a, Invoice b) {
    if (a.id.isNotEmpty && b.id.isNotEmpty && a.id == b.id) return true;
    return a.invoiceNumber.isNotEmpty &&
        b.invoiceNumber.isNotEmpty &&
        a.invoiceNumber == b.invoiceNumber;
  }

  static Future<void> updateMetadataForLatestItem(
    Map<String, dynamic> metadata,
  ) async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return;
    final db = await database;
    try {
      final maps = await db.query(
        'offline_queue',
        where: 'owner_id = ?',
        whereArgs: [owner],
        orderBy: 'created_at DESC',
        limit: 1,
      );
      if (maps.isNotEmpty) {
        await db.update(
          'offline_queue',
          {'metadata': jsonEncode(metadata)},
          where: 'id = ? AND owner_id = ?',
          whereArgs: [maps.first['id'], owner],
        );
        _notifyChanged();
      }
    } catch (e) {
      debugPrint('Offline Queue Metadata Error: $e');
    }
  }

  static Future<void> deleteQueueItem(int id) async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return;
    final db = await database;
    await db.delete(
      'offline_queue',
      where: 'id = ? AND owner_id = ?',
      whereArgs: [id, owner],
    );
    _notifyChanged();
  }

  // Process only the signed-in account's queue.
  static Future<void> processQueue() async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return;

    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'offline_queue',
      where: 'owner_id = ?',
      whereArgs: [owner],
      orderBy: 'created_at ASC',
    );
    if (maps.isEmpty) return;

    debugPrint('Offline Queue: Processing ${maps.length} items for $owner...');
    final InvoiceService invoiceService = InvoiceService();
    bool changed = false;

    for (final map in maps) {
      final id = map['id'];
      final type = map['type'];
      final action = map['action'];

      try {
        final data = jsonDecode(map['data'] as String) as Map<String, dynamic>;
        bool success = false;
        Invoice? syncedInvoice;

        if (type == 'invoice') {
          if (action == 'create') {
            syncedInvoice =
                await invoiceService.createInvoice(Invoice.fromJson(data));
            success = true;
          } else if (action == 'update') {
            syncedInvoice =
                await invoiceService.updateInvoice(Invoice.fromJson(data));
            success = true;
          } else if (action == 'delete') {
            await invoiceService.deleteInvoice(data['id']);
            success = true;
          }
        }

        if (success) {
          await db.delete(
            'offline_queue',
            where: 'id = ? AND owner_id = ?',
            whereArgs: [id, owner],
          );
          changed = true;
          debugPrint('Offline Queue: Successfully synced $type (id: $id)');

          if (syncedInvoice != null && action == 'create') {
            await NotificationService().showInstantNotification(
              id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
              title: 'Invoice Synced Successfully',
              body:
                  'Invoice #${syncedInvoice.invoiceNumber} for ${syncedInvoice.clientName} is now saved to your account.',
              payload: 'invoice|${syncedInvoice.id}',
            );
          }

          if (map['metadata'] != null) {
            final metadata = jsonDecode(map['metadata'] as String);
            if (metadata['share_intent'] != null) {
              final shareIntent = metadata['share_intent'];
              final invoiceNum = data['invoice_number'];

              await NotificationService().showInstantNotification(
                id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
                title: 'Invoice Ready to Share',
                body:
                    'Invoice #$invoiceNum synced. Tap to share via ${shareIntent.toString().toUpperCase()}.',
                payload:
                    'share|$shareIntent|${syncedInvoice?.id ?? data['id']}',
              );
            }
          }
        }
      } catch (e) {
        debugPrint('Offline Queue: Sync failed for $type (id: $id): $e');
        await db.update(
          'offline_queue',
          {'retry_count': (map['retry_count'] as int? ?? 0) + 1},
          where: 'id = ? AND owner_id = ?',
          whereArgs: [id, owner],
        );
      }
    }

    if (changed) _notifyChanged();
    debugPrint('Offline Queue: Sync cycle completed for $owner.');
  }

  static Future<void> clearQueue() async {
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return;
    final db = await database;
    try {
      await db.delete(
        'offline_queue',
        where: 'owner_id = ?',
        whereArgs: [owner],
      );
      _notifyChanged();
      debugPrint('Offline Queue: Cleared account $owner');
    } catch (e) {
      debugPrint('Offline Queue: Failed to clear queue: $e');
    }
  }
}
