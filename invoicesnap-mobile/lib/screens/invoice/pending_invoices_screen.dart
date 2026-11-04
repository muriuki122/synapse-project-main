import 'package:flutter/material.dart';
import 'package:invoicesnap/core/app_colors.dart';
import 'package:google_fonts/google_fonts.dart';
import 'dart:convert';
import 'package:invoicesnap/services/offline_queue_service.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/providers/invoice_provider.dart';
import 'package:invoicesnap/services/invoice_sharing_service.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class PendingInvoicesScreen extends StatefulWidget {
  const PendingInvoicesScreen({super.key});

  @override
  State<PendingInvoicesScreen> createState() => _PendingInvoicesScreenState();
}

class _PendingInvoicesScreenState extends State<PendingInvoicesScreen> {
  List<Map<String, dynamic>> _queuedItems = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  Future<void> _loadQueue() async {
    setState(() => _isLoading = true);
    final items = await OfflineQueueService.getQueuedItems();
    if (!mounted) return;
    setState(() {
      _queuedItems = items;
      _isLoading = false;
    });
  }

  Future<void> _syncNow() async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Starting sync...'), duration: Duration(seconds: 1)),
    );
    await OfflineQueueService.processQueue();
    await _loadQueue();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sync cycle completed.')),
      );
    }
  }

  /// Opens the pending (offline) invoice and lets the user share it via
  /// WhatsApp or Email right away. Sharing is generated locally from the
  /// saved invoice data, so it works even before the invoice is synced.
  void _openPendingInvoice(
      Map<String, dynamic> item, Map<String, dynamic> data) {
    Invoice? invoice;
    try {
      invoice = Invoice.fromJson(data);
    } catch (e) {
      debugPrint('Pending invoice data incomplete, sharing disabled: $e');
    }

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pending Invoice',
                  style: GoogleFonts.inter(
                      fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  '${data['client_name'] ?? 'Unknown Client'} - Invoice #${data['invoice_number'] ?? 'N/A'}',
                  style: GoogleFonts.inter(color: Colors.grey[700]),
                ),
                Text(
                  'Share this invoice now via WhatsApp or Email.',
                  style:
                      GoogleFonts.inter(fontSize: 12, color: Colors.grey[600]),
                ),
                const SizedBox(height: 24),
                if (invoice != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _shareInvoice(invoice!, whatsapp: true);
                      },
                      icon: const Icon(Icons.chat_bubble, color: Colors.white),
                      label: const Text('Share via WhatsApp'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 52),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _shareInvoice(invoice!, whatsapp: false);
                      },
                      icon: const Icon(Icons.email, color: Colors.white),
                      label: const Text('Share via Email'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 52),
                      ),
                    ),
                  ),
                ] else
                  Text(
                    'Full invoice details are missing, so sharing is unavailable.',
                    style: GoogleFonts.inter(color: Colors.red[400]),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      _syncNow();
                    },
                    icon: const Icon(Icons.sync),
                    label: const Text('Sync Now'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _shareInvoice(Invoice invoice, {required bool whatsapp}) async {
    try {
      final outcome = whatsapp
          ? await InvoiceSharingService.shareViaWhatsApp(invoice)
          : await InvoiceSharingService.shareViaEmail(invoice);
      if (!mounted) return;
      Provider.of<InvoiceProvider>(context, listen: false)
          .replaceInvoice(outcome.invoice);
      await _loadQueue();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(outcome.message)),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _confirmDelete(int id) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove from Queue?'),
        content: const Text('This invoice will not be synced to the server.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              final navigator = Navigator.of(context);
              await OfflineQueueService.deleteQueueItem(id);
              navigator.pop();
              _loadQueue();
            },
            child: const Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('Pending Invoices',
            style: GoogleFonts.outfit(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync, color: AppColors.primary),
            onPressed: _syncNow,
            tooltip: 'Sync Now',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _queuedItems.isEmpty
              ? _buildEmptyState()
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _queuedItems.length,
                  itemBuilder: (context, index) {
                    final item = _queuedItems[index];
                    final data = jsonDecode(item['data']);
                    final createdAt =
                        DateTime.fromMillisecondsSinceEpoch(item['created_at']);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ListTile(
                        onTap: () => _openPendingInvoice(item, data),
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.cloud_off,
                              color: AppColors.primary, size: 20),
                        ),
                        title: Text(
                          data['client_name'] ?? 'Unknown Client',
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Invoice #${data['invoice_number']}'),
                            Text(
                              'Saved on ${DateFormat('MMM dd, HH:mm').format(createdAt)}',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${data['currency']} ${data['total']}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: Colors.red, size: 20),
                              onPressed: () => _confirmDelete(item['id']),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.cloud_done_outlined, size: 64, color: Colors.green),
          const SizedBox(height: 16),
          Text(
            'All Clear!',
            style:
                GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text('No pending invoices in your queue.'),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back to Dashboard'),
          ),
        ],
      ),
    );
  }
}
