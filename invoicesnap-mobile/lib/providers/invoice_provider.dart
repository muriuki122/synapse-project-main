import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/services/invoice_service.dart';
import 'package:invoicesnap/services/offline_queue_service.dart'; // Added

class InvoiceProvider with ChangeNotifier {
  final InvoiceService _invoiceService = InvoiceService();

  List<Invoice> _invoices = [];
  bool _isLoading = false;
  String? _error;

  // Getters
  List<Invoice> get invoices => _invoices;
  bool get isLoading => _isLoading;
  String? get error => _error;

  // Fetch invoices from the service
  Future<void> fetchInvoices() async {
    _setLoading(true);
    _error = null;

    try {
      _invoices = await _invoiceService.getInvoices();
      notifyListeners();
    } catch (e) {
      _error = 'Failed to load invoices. Please try again.';
      notifyListeners();
    } finally {
      _setLoading(false);
    }
  }

  // Added method to match what DashboardScreen is calling
  Future<void> loadInvoices() async {
    // Just call the fetchInvoices method
    return fetchInvoices();
  }

  // Create a new invoice
  Future<Invoice?> createInvoice(Invoice invoice) async {
    _setLoading(true);
    _error = null;

    try {
      final newInvoice = await _invoiceService.createInvoice(invoice);
      _invoices.insert(0, newInvoice);
      notifyListeners();
      return newInvoice;
    } on SocketException {
      // Offline Mode
      _error = 'No internet connection. Invoice saved offline.';

      // Create an optimistic local copy with specific ID and synced status
      final offlineInvoice = invoice.copyWith(
        id: 'local_${DateTime.now().millisecondsSinceEpoch}',
        isSynced: false,
      );

      await OfflineQueueService.addToQueue(
          'invoice', 'create', offlineInvoice.toJson());

      _invoices.insert(0, offlineInvoice);
      notifyListeners();
      return offlineInvoice;
    } catch (e) {
      _error = 'Failed to create invoice. Please try again.';
      notifyListeners();
      rethrow;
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
      notifyListeners();
      return updatedInvoice;
    } on SocketException {
      _error = 'No internet connection. Update saved offline.';

      final offlineInvoice = invoice.copyWith(isSynced: false);
      await OfflineQueueService.addToQueue(
          'invoice', 'update', offlineInvoice.toJson());

      // Optimistic Update
      final index = _invoices.indexWhere((inv) => inv.id == invoice.id);
      if (index != -1) {
        _invoices[index] = offlineInvoice;
        notifyListeners();
      }
      return offlineInvoice;
    } catch (e) {
      _error = 'Failed to update invoice. Please try again.';
      notifyListeners();
      rethrow;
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
    } on SocketException {
      _error = 'No internet connection. Action saved offline.';
      await OfflineQueueService.addToQueue(
          'invoice', 'delete', {'id': invoiceId});

      // Optimistic Update
      _invoices.removeWhere((inv) => inv.id == invoiceId);
      notifyListeners();
    } catch (e) {
      _error = 'Failed to delete invoice. Please try again.';
      notifyListeners();
      rethrow;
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
}
