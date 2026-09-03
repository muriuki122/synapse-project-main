// lib/services/offline_queue_service.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/services/invoice_service.dart';
import 'package:invoicesnap/services/notification_service.dart'; // Added
import 'package:sqflite/sqflite.dart';

class OfflineQueueService {
  static const String dbName = 'invoicesnap.db';
  static const int dbVersion = 1;

  static Database? _database;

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
            type TEXT NOT NULL,
            data TEXT NOT NULL,
            action TEXT NOT NULL,
            metadata TEXT,
            created_at INTEGER NOT NULL,
            retry_count INTEGER DEFAULT 0
          )
        ''');
      },
    );
  }

  // Add Item to Queue
  static Future<void> addToQueue(
      String type, String action, Map<String, dynamic> data,
      {Map<String, dynamic>? metadata}) async {
    final db = await database;
    try {
      await db.insert(
        'offline_queue',
        {
          'type': type,
          'action': action, // 'create', 'update', 'delete'
          'data': jsonEncode(data),
          'metadata': metadata != null ? jsonEncode(metadata) : null,
          'created_at': DateTime.now().millisecondsSinceEpoch,
          'retry_count': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      debugPrint(
          'Offline Queue: Added $action $type ${metadata != null ? "with metadata" : ""}');

      // Notify user immediately that it's queued
      NotificationService().showInstantNotification(
        id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title: 'Offline: Invoice Saved',
        body:
            'Invoice #${data['invoice_number']} saved to queue. It will sync automatically when you are online.',
      );
    } catch (e) {
      debugPrint('Offline Queue Error: $e');
    }
  }

  // Get current queue count
  static Future<int> getQueueCount() async {
    final db = await database;
    final results =
        await db.rawQuery('SELECT COUNT(*) as count FROM offline_queue');
    return Sqflite.firstIntValue(results) ?? 0;
  }

  // Get all queued items
  static Future<List<Map<String, dynamic>>> getQueuedItems() async {
    final db = await database;
    return await db.query('offline_queue', orderBy: 'created_at DESC');
  }

  // Update Metadata for the latest item (used for post-save intent capture)
  static Future<void> updateMetadataForLatestItem(
      Map<String, dynamic> metadata) async {
    final db = await database;
    try {
      final List<Map<String, dynamic>> maps = await db.query(
        'offline_queue',
        orderBy: 'created_at DESC',
        limit: 1,
      );

      if (maps.isNotEmpty) {
        final id = maps.first['id'];
        await db.update(
          'offline_queue',
          {'metadata': jsonEncode(metadata)},
          where: 'id = ?',
          whereArgs: [id],
        );
        debugPrint('Offline Queue: Updated metadata for latest item $id');
      }
    } catch (e) {
      debugPrint('Offline Queue Metadata Error: $e');
    }
  }

  // Process Queue
  static Future<void> processQueue() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'offline_queue',
      orderBy: 'created_at ASC',
    );

    if (maps.isEmpty) return;

    debugPrint('Offline Queue: Processing ${maps.length} items...');
    final InvoiceService invoiceService = InvoiceService();

    for (final map in maps) {
      final id = map['id'];
      final type = map['type'];
      final action = map['action'];

      try {
        final data = jsonDecode(map['data']);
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
          await db.delete('offline_queue', where: 'id = ?', whereArgs: [id]);
          debugPrint('Offline Queue: Successfully synced $type (id: $id)');

          if (syncedInvoice != null && action == 'create') {
            // 1. Trigger Backend Email Notification
            try {
              debugPrint(
                  'Offline Queue: Triggering email for invoice ${syncedInvoice.id}');
              await invoiceService.sendEmailViaCloud(syncedInvoice.id);
            } catch (e) {
              debugPrint('Offline Queue: Failed to trigger email: $e');
            }

            // 2. Trigger Local Push Notification for the User
            await NotificationService().showInstantNotification(
              id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
              title: 'Invoice Synced Successfully!',
              body:
                  'Invoice #${syncedInvoice.invoiceNumber} for ${syncedInvoice.clientName} is now online and email sent.',
              payload: 'invoice|${syncedInvoice.id}',
            );
          }

          // Legacy/Additional metadata handling
          if (map['metadata'] != null) {
            final metadata = jsonDecode(map['metadata']);
            if (metadata['share_intent'] != null) {
              final shareIntent = metadata['share_intent'];
              final invoiceNum = data['invoice_number'];

              await NotificationService().showInstantNotification(
                id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
                title: 'Ready to Share!',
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
          {'retry_count': (map['retry_count'] as int) + 1},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    }

    debugPrint('Offline Queue: Sync cycle completed.');
  }

  // Clear Queue
  static Future<void> clearQueue() async {
    final db = await database;
    try {
      await db.delete('offline_queue');
      debugPrint('Offline Queue: Cleared all items');
    } catch (e) {
      debugPrint('Offline Queue: Failed to clear queue: $e');
    }
  }
}
