import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:invoicesnap/services/account_scope.dart';
import 'package:invoicesnap/services/send_history_service.dart';

/// Tracks how many distinct invoices the signed-in account has shared.
///
/// Counts are stored in a per-account preferences key so switching businesses
/// on the same device cannot carry over another account's dashboard totals.
class InvoiceShareStats {
  static const String _keyPrefix = 'invoice_sent_counts_v2';

  /// Total number of invoices sent at least once by the current account.
  static final ValueNotifier<int> totalInvoicesSent = ValueNotifier<int>(0);

  static Map<String, int> _counts = {};
  static String? _loadedForUserId;
  static Future<void>? _loading;

  static Future<void> ensureLoaded() async {
    final String? owner = await AccountScope.currentUserId();
    if (_loadedForUserId == owner) return;
    return _loading ??= _load(owner);
  }

  static Future<void> _load(String? owner) async {
    try {
      _counts = {};
      totalInvoicesSent.value = 0;
      if (owner != null) {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('$_keyPrefix:$owner');
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw) as Map<String, dynamic>;
          _counts = decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
        }
      }
      totalInvoicesSent.value = _counts.values.where((c) => c > 0).length;
      _loadedForUserId = owner;
    } catch (_) {
      _counts = {};
      totalInvoicesSent.value = 0;
    } finally {
      _loading = null;
    }
  }

  /// Records one send for the current account and returns its new count.
  static Future<int> recordShare(String invoiceNumber) async {
    await ensureLoaded();
    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return 0;

    final current = _counts[invoiceNumber] ?? 0;
    _counts[invoiceNumber] = current + 1;
    totalInvoicesSent.value = _counts.values.where((c) => c > 0).length;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_keyPrefix:$owner', jsonEncode(_counts));
    } catch (_) {
      // Best-effort persistence only.
    }
    return _counts[invoiceNumber]!;
  }

  /// How many times a specific invoice number was sent by this account.
  static Future<int> countFor(String invoiceNumber) async {
    final List<Map<String, dynamic>> history =
        await SendHistoryService.getHistory();
    return history
        .where((event) =>
            event['status'] == 'sent' &&
            event['invoiceNumber']?.toString() == invoiceNumber)
        .length;
  }
}
