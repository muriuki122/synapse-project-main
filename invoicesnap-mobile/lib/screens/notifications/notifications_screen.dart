// lib/screens/notifications/notifications_screen.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:invoicesnap/core/app_colors.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/screens/invoice/pending_invoices_screen.dart';
import 'package:invoicesnap/services/invoice_sharing_service.dart';
import 'package:invoicesnap/services/offline_queue_service.dart';
import 'package:invoicesnap/services/send_history_service.dart';

/// Notification centre reachable from the dashboard bell.
///
/// Shows the share history (WhatsApp / email) with clear sent/pending/failed
/// states, reminds the user about invoices that were NOT successfully sent,
/// and lets them retry a failed or pending send straight from the list.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Map<String, dynamic>> _events = [];
  bool _isLoading = true;
  int _unsyncedCount = 0;
  String _filter = 'all'; // all | sent | attention

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final List<Map<String, dynamic>> history =
          await SendHistoryService.getHistory();
      final int unsynced = await OfflineQueueService.getQueueCount();
      await SendHistoryService.markAllRead();
      if (!mounted) return;
      setState(() {
        _events = history;
        _unsyncedCount = unsynced;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('NotificationsScreen: load failed: $e');
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  List<Map<String, dynamic>> get _visibleEvents {
    switch (_filter) {
      case 'sent':
        return _events.where((e) => e['status'] == 'sent').toList();
      case 'attention':
        return _events
            .where((e) =>
                e['status'] == 'pending' ||
                e['status'] == 'failed' ||
                e['status'] == 'dismissed')
            .toList();
      default:
        return _events;
    }
  }

  int get _attentionCount => _events
      .where((e) =>
          e['status'] == 'pending' ||
          e['status'] == 'failed' ||
          e['status'] == 'dismissed')
      .length;

  Future<void> _retry(Map<String, dynamic> event) async {
    final Object? snapshot = event['snapshot'];
    if (snapshot is! Map<String, dynamic>) {
      _toast('This entry can no longer be retried.');
      return;
    }

    final bool isWhatsApp = event['channel'] == 'whatsapp';
    final String channelLabel = isWhatsApp ? 'WhatsApp' : 'Email';
    final String invoiceNumber =
        event['invoiceNumber']?.toString() ?? 'unknown';

    setState(() => _isLoading = true);
    try {
      final Invoice invoice = Invoice.fromJson(snapshot);
      if (isWhatsApp) {
        await InvoiceSharingService.shareViaWhatsApp(invoice);
      } else {
        await InvoiceSharingService.shareViaEmail(invoice);
      }

      // Remove the old failed/pending entry: a fresh one was just recorded
      // by the sharing service with the latest outcome.
      await SendHistoryService.removeEntry(event['id'].toString());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text('Retrying Invoice #$invoiceNumber via $channelLabel...'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      await _load();
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _removeEntry(Map<String, dynamic> event) async {
    await SendHistoryService.removeEntry(event['id'].toString());
    await _load();
  }

  Future<void> _clearAll() async {
    await SendHistoryService.clearAll();
    await _load();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  String _formatTime(Object? createdAt) {
    if (createdAt is int && createdAt > 0) {
      return DateFormat('MMM dd, HH:mm')
          .format(DateTime.fromMillisecondsSinceEpoch(createdAt));
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('Notifications',
            style: GoogleFonts.outfit(fontWeight: FontWeight.bold)),
        actions: [
          if (_events.isNotEmpty)
            IconButton(
              tooltip: 'Clear history',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () async {
                final bool? confirm = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Clear send history?'),
                    content: const Text(
                        'This removes the record of every invoice you shared.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel')),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Clear',
                            style: TextStyle(color: Colors.red)),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await _clearAll();
                }
              },
            ),
        ],
      ),
      body: _isLoading && _events.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  _buildSummaryCard(),
                  const SizedBox(height: 16),
                  _buildFilterChips(),
                  const SizedBox(height: 8),
                  if (_visibleEvents.isEmpty)
                    _buildEmptyState()
                  else
                    ..._visibleEvents.map(_buildEventTile),
                ],
              ),
            ),
    );
  }

  Widget _buildSummaryCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _attentionCount > 0
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_outline,
                color: _attentionCount > 0 ? Colors.amber[800] : Colors.green,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _attentionCount > 0
                      ? '$_attentionCount send(s) need your attention'
                      : 'All invoice sends confirmed',
                  style: GoogleFonts.inter(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Invoices that were not successfully sent, were opened while '
            'offline, or were closed before sending appear here. Tap the '
            'retry icon to send them again via WhatsApp or email.',
            style: GoogleFonts.inter(fontSize: 12, color: Colors.grey[600]),
          ),
          if (_unsyncedCount > 0) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (context) => const PendingInvoicesScreen()),
                );
                await _load();
              },
              icon: const Icon(Icons.cloud_off, size: 18),
              label: Text(
                '$_unsyncedCount invoice(s) still pending server sync',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterChips() {
    return Row(
      children: [
        _filterChip('all', 'All'),
        const SizedBox(width: 8),
        _filterChip('sent', 'Sent'),
        const SizedBox(width: 8),
        _filterChip('attention', 'Not Sent'),
      ],
    );
  }

  Widget _filterChip(String value, String label) {
    final bool selected = _filter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _filter = value),
      labelStyle: GoogleFonts.inter(
        fontSize: 13,
        color: selected ? Colors.white : Colors.grey[700],
        fontWeight: FontWeight.w600,
      ),
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      side: BorderSide(color: Colors.grey[300]!),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
  }

  Widget _buildEventTile(Map<String, dynamic> event) {
    final String status = event['status']?.toString() ?? 'sent';
    final String channel = event['channel']?.toString() ?? 'email';
    final bool isWhatsApp = channel == 'whatsapp';
    final bool isSent = status == 'sent';

    final Color statusColor = isSent
        ? Colors.green
        : (status == 'failed' ? Colors.red : Colors.amber[800]!);
    final IconData statusIcon = isSent
        ? Icons.check_circle
        : (status == 'failed' ? Icons.cancel : Icons.schedule);

    final String statusLabel = isSent
        ? 'Sent'
        : (status == 'failed'
            ? 'Failed'
            : (status == 'dismissed' ? 'Not Sent' : 'Pending'));

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey[200]!),
      ),
      child: ListTile(
        onTap: () => _showActions(event),
        leading: CircleAvatar(
          backgroundColor:
              (isWhatsApp ? const Color(0xFF25D366) : AppColors.primary)
                  .withValues(alpha: 0.12),
          child: Icon(
            isWhatsApp ? Icons.chat_bubble : Icons.email,
            color: isWhatsApp ? const Color(0xFF25D366) : AppColors.primary,
            size: 20,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                'Invoice #${event['invoiceNumber']} '
                'via ${isWhatsApp ? 'WhatsApp' : 'Email'}',
                style: GoogleFonts.inter(
                    fontSize: 14, fontWeight: FontWeight.w700),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(statusIcon, size: 12, color: statusColor),
                  const SizedBox(width: 4),
                  Text(
                    statusLabel,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (event['clientName'] != null &&
                event['clientName'].toString().isNotEmpty)
              Text(
                event['clientName'].toString(),
                style: GoogleFonts.inter(fontSize: 12, color: Colors.grey[700]),
              ),
            Text(
              '${event['message'] ?? ''}  •  ${_formatTime(event['createdAt'])}',
              style: GoogleFonts.inter(fontSize: 12, color: Colors.grey[500]),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isSent && event['snapshot'] != null)
              IconButton(
                tooltip: 'Retry send',
                icon: const Icon(Icons.refresh, color: AppColors.primary),
                onPressed: () => _retry(event),
              ),
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close, size: 18, color: Colors.grey),
              onPressed: () => _removeEntry(event),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showActions(Map<String, dynamic> event) async {
    final bool isWhatsApp = event['channel'] == 'whatsapp';
    final bool canRetry = event['snapshot'] is Map<String, dynamic>;
    final String? action = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                leading: Icon(
                  isWhatsApp ? Icons.chat_bubble : Icons.email,
                  color:
                      isWhatsApp ? const Color(0xFF25D366) : AppColors.primary,
                ),
                title: Text(
                  'Invoice #${event['invoiceNumber']} '
                  'via ${isWhatsApp ? 'WhatsApp' : 'Email'}',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${event['message'] ?? ''}'),
              ),
              if (canRetry)
                ListTile(
                  leading: const Icon(Icons.refresh, color: AppColors.primary),
                  title: const Text('Retry send'),
                  onTap: () => Navigator.pop(sheetContext, 'retry'),
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Remove from history'),
                onTap: () => Navigator.pop(sheetContext, 'remove'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (action == 'retry') {
      await _retry(event);
    } else if (action == 'remove') {
      await _removeEntry(event);
    }
  }

  Widget _buildEmptyState() {
    final bool sentOnly = _filter == 'sent';
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          Icon(
            sentOnly ? Icons.done_all : Icons.notifications_none,
            size: 56,
            color: Colors.grey[400],
          ),
          const SizedBox(height: 12),
          Text(
            sentOnly
                ? 'No confirmed sends yet'
                : 'Nothing needs your attention',
            style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.grey[600]),
          ),
          const SizedBox(height: 4),
          Text(
            'Share an invoice via WhatsApp or email and it will appear here.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 13, color: Colors.grey[500]),
          ),
        ],
      ),
    );
  }
}
