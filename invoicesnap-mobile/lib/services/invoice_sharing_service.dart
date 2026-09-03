// lib/services/invoice_sharing_service.dart
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart'; // For PdfPageFormat
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/services/pdf_service.dart';
import 'package:flutter/foundation.dart';
import 'package:invoicesnap/services/invoice_share_stats.dart';
import 'package:invoicesnap/services/send_history_service.dart';
import 'package:invoicesnap/services/notification_service.dart';

/// Shares invoice/receipt PDFs to WhatsApp or the email/OS share sheet.
///
/// Every attempt is written to [SendHistoryService] so the user keeps a
/// history of what was sent (channel chosen, date, result). Outcomes:
/// - sent: WhatsApp/email share sheet was opened for the invoice.
/// - pending: opened while offline, delivery could not be confirmed - the
///   bell reminds the user to confirm once they are back online.
/// - failed: an error prevented the share sheet from opening - a local
///   notification is raised so the user knows it was not sent.
/// - dismissed: the share sheet was closed before sending.
class InvoiceSharingService {
  static const String _channelWhatsApp = 'whatsapp';
  static const String _channelEmail = 'email';

  static Future<void> shareViaWhatsApp(Invoice invoice) => _shareDocument(
        invoice: invoice,
        type: 'invoice',
        channel: _channelWhatsApp,
      );

  static Future<void> shareViaEmail(Invoice invoice) => _shareDocument(
        invoice: invoice,
        type: 'invoice',
        channel: _channelEmail,
      );

  static Future<void> shareReceiptViaWhatsApp(Invoice invoice) =>
      _shareDocument(
        invoice: invoice,
        type: 'receipt',
        channel: _channelWhatsApp,
      );

  static Future<void> shareReceiptViaEmail(Invoice invoice) => _shareDocument(
        invoice: invoice,
        type: 'receipt',
        channel: _channelEmail,
      );

  /// Generates the PDF locally and opens the OS share sheet for the exact
  /// channel the user chose, recording the outcome in the send history.
  static Future<void> _shareDocument({
    required Invoice invoice,
    required String type, // 'invoice' | 'receipt'
    required String channel, // 'whatsapp' | 'email'
  }) async {
    final String channelLabel =
        channel == _channelWhatsApp ? 'WhatsApp' : 'Email';

    try {
      final Uint8List pdfBytes = type == 'receipt'
          ? await PdfService.generateReceiptPdf(invoice)
          : await PdfService.generateInvoicePdf(invoice);

      // Save PDF to temporary file
      final Directory tempDir = await getTemporaryDirectory();
      final String fileName = '${type}_${invoice.invoiceNumber}.pdf';
      final File pdfFile = File('${tempDir.path}/$fileName');
      await pdfFile.writeAsBytes(pdfBytes);

      final String shareText =
          _buildMessage(invoice, type: type, channel: channel);
      final String? subject =
          channel == _channelEmail ? _buildSubject(invoice, type: type) : null;

      final bool online = await _hasNetwork();

      debugPrint('Sharing $type #${invoice.invoiceNumber} via '
          '$channelLabel (online: $online)...');

      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(pdfFile.path)],
          text: shareText,
          subject: subject,
        ),
      );

      String status;
      String message;
      switch (result.status) {
        case ShareResultStatus.success:
          if (online) {
            status = 'sent';
            message =
                'Opened $channelLabel for Invoice #${invoice.invoiceNumber}.';
          } else {
            status = 'pending';
            message = 'Opened $channelLabel while offline - confirm Invoice '
                '#${invoice.invoiceNumber} was delivered once you are online.';
          }
          break;
        case ShareResultStatus.dismissed:
          status = 'dismissed';
          message = 'The share sheet was closed before Invoice '
              '#${invoice.invoiceNumber} was sent.';
          break;
        case ShareResultStatus.unavailable:
          // Platforms that cannot report a result: assume the sheet opened.
          status = 'sent';
          message =
              'Opened $channelLabel for Invoice #${invoice.invoiceNumber}.';
          break;
      }

      await SendHistoryService.record(
        type: type,
        invoiceId: invoice.id,
        invoiceNumber: invoice.invoiceNumber,
        clientName: invoice.clientName,
        amount: invoice.total,
        currency: invoice.currency,
        channel: channel,
        status: status,
        message: message,
        snapshot: status == 'sent' ? null : invoice.toJson(),
      );

      // Only count fully confirmed sends in the dashboard "Sent" stat.
      if (status == 'sent') {
        try {
          await InvoiceShareStats.recordShare(invoice.invoiceNumber);
        } catch (e) {
          debugPrint('Failed to record invoice send stat: $e');
        }
      } else if (status == 'pending') {
        // Delivery is unconfirmed because the phone is offline - tell the
        // user now so they can confirm/retry once back online.
        await NotificationService().showSendStatusNotification(
          id: _notificationId('$type|${invoice.invoiceNumber}|$channel'),
          title: 'Invoice Send Not Confirmed',
          body: 'Invoice #${invoice.invoiceNumber} was opened in '
              '$channelLabel while you were offline. Please confirm it was '
              'delivered when you are back online.',
        );
      }

      debugPrint('Share result: $status - $message');
    } catch (e) {
      // An exception here means the PDF or share sheet failed - this is a
      // real "not sent" case. Log it, notify the user, and surface the error.
      await SendHistoryService.record(
        type: type,
        invoiceId: invoice.id,
        invoiceNumber: invoice.invoiceNumber,
        clientName: invoice.clientName,
        amount: invoice.total,
        currency: invoice.currency,
        channel: channel,
        status: 'failed',
        message: 'Invoice #${invoice.invoiceNumber} was not sent via '
            '$channelLabel: $e',
        snapshot: invoice.toJson(),
      );

      await NotificationService().showSendStatusNotification(
        id: _notificationId('$type|${invoice.invoiceNumber}|$channel'),
        title: 'Invoice Not Sent',
        body: 'Invoice #${invoice.invoiceNumber} could not be shared via '
            '$channelLabel. Open the bell icon to review and retry.',
      );

      throw Exception('Failed to share via $channelLabel: $e');
    }
  }

  static String _buildMessage(
    Invoice invoice, {
    required String type,
    required String channel,
  }) {
    final String docLabel = type == 'receipt' ? 'receipt' : 'invoice';
    final String dueDate =
        '${invoice.dueDate.day}/${invoice.dueDate.month}/${invoice.dueDate.year}';
    final String amount =
        '${invoice.currency}${invoice.total.toStringAsFixed(2)}';

    final String message =
        'Dear ${invoice.clientName},\n\nPlease find attached your $docLabel '
        '#${invoice.invoiceNumber} for $amount.\n\nDue date: $dueDate.\n\n'
        'Thank you for your business!';
    if (channel == _channelEmail) {
      return '$message\n\nBest regards,\n${invoice.businessName}';
    }
    return message;
  }

  static String _buildSubject(Invoice invoice, {required String type}) {
    return type == 'receipt'
        ? 'Payment Receipt for Invoice #${invoice.invoiceNumber}'
        : 'Invoice #${invoice.invoiceNumber}';
  }

  static int _notificationId(String seed) => seed.hashCode & 0x7fffffff;

  static Future<bool> _hasNetwork() async {
    try {
      final List<ConnectivityResult> results =
          await Connectivity().checkConnectivity();
      return results.isNotEmpty &&
          results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      // If the check fails, be optimistic and allow the share attempt.
      return true;
    }
  }

  static Future<void> printInvoice(Invoice invoice) async {
    try {
      final Uint8List pdfBytes = await PdfService.generateInvoicePdf(invoice);
      await Printing.layoutPdf(
        onLayout: (PdfPageFormat format) async => pdfBytes,
        name: 'Invoice #${invoice.invoiceNumber}',
      );
    } catch (e) {
      throw Exception('Failed to print invoice: $e');
    }
  }

  static Future<void> printReceipt(Invoice invoice) async {
    try {
      final Uint8List pdfBytes = await PdfService.generateReceiptPdf(invoice);
      await Printing.layoutPdf(
        onLayout: (PdfPageFormat format) async => pdfBytes,
        name: 'Receipt #${invoice.invoiceNumber}',
      );
    } catch (e) {
      throw Exception('Failed to print receipt: $e');
    }
  }
}
