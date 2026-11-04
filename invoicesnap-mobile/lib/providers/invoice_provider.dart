import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/models/invoice_status.dart';
import 'package:invoicesnap/services/account_scope.dart';
import 'package:invoicesnap/services/invoice_service.dart';
import 'package:invoicesnap/services/invoice_status_service.dart';
import 'package:invoicesnap/services/offline_queue_service.dart';
import 'package:invoicesnap/services/send_history_service.dart';
import 'package:http/http.dart' as http;

class InvoiceProvider with ChangeNotifier {
  final InvoiceService _invoiceService = InvoiceService();

  List<Invoice> _invoices = [];
  bool _isLoading = false;
  String? _error;
  String? _ownerId;
  int _fetchGeneration = 0;

  // Getters
  List<Invoice> get invoices => _invoices;
  bool get isLoading => _isLoading;
  String? get error => _error;

  // Fetch invoices from the service
  Future<void> fetchInvoices() async {
    _setLoading(true);
    _error = null;

    final String? owner = await AccountScope.currentUserId();
    if (owner != _ownerId) {
      // Never keep one business's dashboard visible while another account is
      // signing in. The backend remains the source of truth for each owner.
      _invoices = [];
      _ownerId = owner;
    }
    final int generation = ++_fetchGeneration;

    // Keep already-confirmed server invoices available if connectivity drops
    // during a refresh. Offline queue entries are merged below.
    List<Invoice> loaded =
        _invoices.where((invoice) => invoice.isSynced).toList();
    try {
      loaded = await _invoiceService.getInvoices();
    } catch (e) {
      if (!_isCurrentFetch(owner, generation)) return;
      if (!_isNetworkFailure(e)) {
        _error = 'Failed to load invoices. Please try again.';
      }
    }

    try {
      final QueuedInvoiceChanges queued =
          await OfflineQueueService.getQueuedInvoiceChanges();
      if (!_isCurrentFetch(owner, generation)) return;
      _invoices = _sortNewestFirst(
        await _reconcileShareHistory(
          _mergeQueuedInvoices(loaded, queued),
          owner,
          generation,
        ),
      );
      if (!_isCurrentFetch(owner, generation)) return;
      notifyListeners();
    } catch (e) {
      if (!_isCurrentFetch(owner, generation)) return;
      debugPrint('Invoice queue merge failed: $e');
      _invoices = _sortNewestFirst(loaded);
      notifyListeners();
    } finally {
      if (_isCurrentFetch(owner, generation)) {
        _setLoading(false);
      }
    }
  }

  bool _isCurrentFetch(String? owner, int generation) {
    return _ownerId == owner && generation == _fetchGeneration;
  }

  List<Invoice> _mergeQueuedInvoices(
    List<Invoice> serverInvoices,
    QueuedInvoiceChanges queued,
  ) {
    final List<Invoice> merged = serverInvoices
        .where((invoice) => !queued.deletedInvoiceIds.contains(invoice.id))
        .toList();

    for (final Invoice queuedInvoice in queued.invoices) {
      final int index = merged.indexWhere(
        (invoice) =>
            (invoice.id.isNotEmpty &&
                queuedInvoice.id.isNotEmpty &&
                invoice.id == queuedInvoice.id) ||
            (invoice.invoiceNumber.isNotEmpty &&
                queuedInvoice.invoiceNumber.isNotEmpty &&
                invoice.invoiceNumber == queuedInvoice.invoiceNumber),
      );
      if (index == -1) {
        merged.add(queuedInvoice);
      } else {
        merged[index] = queuedInvoice;
      }
    }
    return _sortNewestFirst(merged);
  }

  List<Invoice> _sortNewestFirst(List<Invoice> invoices) {
    final List<Invoice> sorted = List<Invoice>.of(invoices);
    sorted.sort((a, b) {
      final int byDate = b.createdAt.compareTo(a.createdAt);
      if (byDate != 0) return byDate;
      return b.id.compareTo(a.id);
    });
    return sorted;
  }

  // Added method to match what DashboardScreen is calling
  Future<void> loadInvoices() async {
    // Just call the fetchInvoices method
    return fetchInvoices();
  }

  /// Reconciles older records where a share succeeded but the invoice was
  /// never moved out of draft. Only invoices with a recorded successful or
  /// previously "opened while offline" share are changed.
  Future<List<Invoice>> _reconcileShareHistory(
    List<Invoice> loaded,
    String? owner,
    int generation,
  ) async {
    try {
      final history = await SendHistoryService.getHistory();
      if (!_isCurrentFetch(owner, generation)) return loaded;
      if (history.isEmpty) return loaded;

      final Set<String> sharedReferences = {};
      for (final event in history) {
        final status = event['status']?.toString();
        if (status != 'sent' && status != 'pending') continue;
        final id = event['invoiceId']?.toString().trim() ?? '';
        final number = event['invoiceNumber']?.toString().trim() ?? '';
        if (id.isNotEmpty) sharedReferences.add('id:$id');
        if (number.isNotEmpty) sharedReferences.add('number:$number');
      }
      if (sharedReferences.isEmpty) return loaded;

      final reconciled = <Invoice>[];
      for (final invoice in loaded) {
        if (!_isCurrentFetch(owner, generation)) return loaded;
        final wasShared = sharedReferences.contains('id:${invoice.id}') ||
            sharedReferences.contains('number:${invoice.invoiceNumber}');
        if (invoice.status == InvoiceStatus.draft && wasShared) {
          final Invoice updated = await InvoiceStatusService.markSent(invoice);
          if (!_isCurrentFetch(owner, generation)) return loaded;
          reconciled.add(updated);
        } else {
          reconciled.add(invoice);
        }
      }
      return reconciled;
    } catch (error) {
      debugPrint('Invoice status reconciliation skipped: $error');
      return loaded;
    }
  }

  void replaceInvoice(Invoice invoice) {
    final index = _invoices.indexWhere(
      (item) =>
          (item.id.isNotEmpty &&
              invoice.id.isNotEmpty &&
              item.id == invoice.id) ||
          (item.invoiceNumber.isNotEmpty &&
              invoice.invoiceNumber.isNotEmpty &&
              item.invoiceNumber == invoice.invoiceNumber),
    );
    if (index == -1) {
      _invoices.insert(0, invoice);
    } else {
      _invoices[index] = invoice;
    }
    _invoices = _sortNewestFirst(_invoices);
    notifyListeners();
  }

  void clear() {
    _invoices = [];
    _error = null;
    _isLoading = false;
    _ownerId = null;
    _fetchGeneration += 1;
    notifyListeners();
  }

  // Create a new invoice
  Future<Invoice?> createInvoice(Invoice invoice) async {
    _setLoading(true);
    _error = null;

    try {
      final newInvoice = await _invoiceService.createInvoice(invoice);
      _invoices.insert(0, newInvoice);
      _invoices = _sortNewestFirst(_invoices);
      notifyListeners();
      return newInvoice;
    } catch (e) {
      if (!_isNetworkFailure(e)) {
        _error = 'Failed to create invoice. Please try again.';
        notifyListeners();
        rethrow;
      }

      // Offline Mode
      _error = 'No internet connection. Invoice saved offline.';

      // Create an optimistic local copy with specific ID and synced status
      final offlineInvoice = invoice.copyWith(
        id: 'local_${DateTime.now().millisecondsSinceEpoch}',
        isSynced: false,
      );

      final queued = await OfflineQueueService.addToQueue(
          'invoice', 'create', offlineInvoice.toJson());
      if (!queued) {
        _error = 'Could not save the invoice offline.';
        notifyListeners();
        throw Exception(_error);
      }

      _invoices.insert(0, offlineInvoice);
      _invoices = _sortNewestFirst(_invoices);
      notifyListeners();
      return offlineInvoice;
    } finally {
      _setLoading(false);
    }
  }

  // Update an existing invoice
  Future<Invoice?> updateInvoice(Invoice invoice) async {
    _setLoading(true);
    _error = null;

    try {
      final updatedInvoice = await _invoiceService.updateInvoice(invoice);
      // Remove any local copies first: when the server did not know the
      // invoice (e.g. an offline save), the service promotes the update to a
      // create and the id changes.
      _invoices.removeWhere((inv) => inv.id == invoice.id);
      _invoices.insert(0, updatedInvoice);
      _invoices = _sortNewestFirst(_invoices);
      notifyListeners();
      return updatedInvoice;
    } catch (e) {
      if (!_isNetworkFailure(e)) {
        _error = 'Failed to update invoice. Please try again.';
        notifyListeners();
        rethrow;
      }

      _error = 'No internet connection. Update saved offline.';

      final offlineInvoice = invoice.copyWith(isSynced: false);
      final queued = await OfflineQueueService.addToQueue(
          'invoice', 'update', offlineInvoice.toJson());
      if (!queued) {
        _error = 'Could not save the update offline.';
        notifyListeners();
        throw Exception(_error);
      }

      // Optimistic Update
      final index = _invoices.indexWhere((inv) => inv.id == invoice.id);
      if (index != -1) {
        _invoices[index] = offlineInvoice;
        _invoices = _sortNewestFirst(_invoices);
        notifyListeners();
      }
      return offlineInvoice;
    } finally {
      _setLoading(false);
    }
  }

  // Delete an invoice
  Future<void> deleteInvoice(String invoiceId) async {
    _setLoading(true);
    _error = null;

    try {
      await _invoiceService.deleteInvoice(invoiceId);
      _invoices.removeWhere((inv) => inv.id == invoiceId);
      notifyListeners();
    } catch (e) {
      if (!_isNetworkFailure(e)) {
        _error = 'Failed to delete invoice. Please try again.';
        notifyListeners();
        rethrow;
      }

      _error = 'No internet connection. Action saved offline.';
      final queued = await OfflineQueueService.addToQueue(
          'invoice', 'delete', {'id': invoiceId});
      if (!queued) {
        _error = 'Could not save the delete action offline.';
        notifyListeners();
        throw Exception(_error);
      }

      // Optimistic Update
      _invoices.removeWhere((inv) => inv.id == invoiceId);
      notifyListeners();
    } finally {
      _setLoading(false);
    }
  }

  // Get a specific invoice by ID
  Invoice? getInvoiceById(String id) {
    try {
      return _invoices.firstWhere((invoice) => invoice.id == id);
    } catch (e) {
      return null;
    }
  }

  // Clear any errors
  void clearError() {
    _error = null;
    notifyListeners();
  }

  // Helper method to set loading state
  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  bool _isNetworkFailure(Object error) {
    final String text = error.toString().toLowerCase();
    return error is TimeoutException ||
        error is http.ClientException ||
        text.contains('socketexception') ||
        text.contains('connection refused') ||
        text.contains('failed host lookup') ||
        text.contains('network is unreachable') ||
        text.contains('network error');
  }
}
