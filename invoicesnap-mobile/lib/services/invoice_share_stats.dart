import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tracks how many times invoices were sent/shared (WhatsApp/Email) and
/// exposes the total number of distinct invoices sent at least once.
///
/// Counts are stored per device so they keep working offline and for
/// invoices that are still pending an eTIMS signature or server sync.
class InvoiceShareStats {
  static const String _key = 'invoice_sent_counts_v1';

  /// Total number of invoices that have been sent at least once.
  static final ValueNotifier<int> totalInvoicesSent = ValueNotifier<int>(0);

  static Map<String, int> _counts = {};
  static bool _loaded = false;
  static Future<void>? _loading;

  static Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= _load();
  }

  static Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _counts = decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
      }
      totalInvoicesSent.value = _counts.values.where((c) => c > 0).length;
    } catch (_) {
      _counts = {};
    } finally {
      _loaded = true;
    }
  }

  /// Records one send for the given invoice number and returns its new count.
  static Future<int> recordShare(String invoiceNumber) async {
    await ensureLoaded();
    final current = _counts[invoiceNumber] ?? 0;
    _counts[invoiceNumber] = current + 1;
    totalInvoicesSent.value = _counts.values.where((c) => c > 0).length;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(_counts));
    } catch (_) {
      // Best-effort persistence only.
    }
    return _counts[invoiceNumber]!;
  }

  /// How many times a specific invoice number was sent.
  static Future<int> countFor(String invoiceNumber) async {
    await ensureLoaded();
    return _counts[invoiceNumber] ?? 0;
  }
}
