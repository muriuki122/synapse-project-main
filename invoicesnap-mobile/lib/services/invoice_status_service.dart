import 'package:flutter/foundation.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/models/invoice_status.dart';
import 'package:invoicesnap/services/account_scope.dart';
import 'package:invoicesnap/services/invoice_service.dart';
import 'package:invoicesnap/services/offline_queue_service.dart';

/// Persists business-status changes without conflating them with server sync
/// status or KRA/eTIMS status.
class InvoiceStatusService {
  const InvoiceStatusService._();

  /// Marks a draft invoice as sent after the user completes a share flow.
  ///
  /// Offline invoices are updated inside the queued create/update payload, so
  /// they do not create a second invoice when connectivity returns.
  static Future<Invoice> markSent(Invoice invoice) async {
    if (invoice.status != InvoiceStatus.draft) return invoice;

    final String? owner = await AccountScope.currentUserId();
    if (owner == null) return invoice;

    final Invoice sent = invoice.copyWith(status: InvoiceStatus.sent);
    final bool localOnly = !invoice.isSynced || invoice.id.startsWith('local_');
    if (localOnly) {
      if (!await _sameOwner(owner)) return invoice;
      final bool updated = await OfflineQueueService.updateQueuedInvoice(sent);
      if (updated) return sent.copyWith(isSynced: false);

      // Defensive fallback for an optimistic invoice whose queue row was
      // removed before the share completed.
      if (!await _sameOwner(owner)) return invoice;
      await OfflineQueueService.addToQueue(
        'invoice',
        'create',
        sent.toJson(),
        notifyUser: false,
      );
      return sent.copyWith(isSynced: false);
    }

    try {
      return await InvoiceService().updateInvoice(sent);
    } catch (error) {
      // The external share already succeeded, so do not silently revert the
      // business status to draft. Persist the sent status locally and let the
      // background queue retry the server update.
      if (!await _sameOwner(owner)) return invoice;
      debugPrint('Invoice status update queued after failure: $error');
      await OfflineQueueService.addToQueue(
        'invoice',
        'update',
        sent.toJson(),
        notifyUser: false,
      );
      return sent.copyWith(isSynced: false);
    }
  }

  static Future<bool> _sameOwner(String owner) async {
    return await AccountScope.currentUserId() == owner;
  }
}
