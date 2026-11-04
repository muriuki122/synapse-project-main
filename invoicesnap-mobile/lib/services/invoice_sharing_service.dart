// lib/services/invoice_sharing_service.dart
import 'package:flutter/foundation.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/services/invoice_share_stats.dart';
import 'package:invoicesnap/services/invoice_status_service.dart';
import 'package:invoicesnap/services/notification_service.dart';
import 'package:invoicesnap/services/pdf_service.dart';
import 'package:invoicesnap/services/send_history_service.dart';
import 'package:invoicesnap/services/share_pdf_file.dart';
import 'package:pdf/pdf.dart'; // For PdfPageFormat
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shares invoice/receipt PDFs to WhatsApp or the email/OS share sheet.
///
/// Every attempt is written to [SendHistoryService] so the user keeps a
/// history of what was sent (channel chosen, date, result). Outcomes:
/// - sent: the PDF was handed to the chosen WhatsApp/email flow. Delivery
///   inside the selected external app cannot be observed by InvoiceSnap.
/// - failed: an error prevented the share sheet from opening - a local
///   notification is raised so the user knows it was not sent.
/// - dismissed: the share sheet was closed before sending.
class InvoiceSharingService {
  static const String _channelWhatsApp = 'whatsapp';
  static const String _channelEmail = 'email';

  static Future<InvoiceShareOutcome> shareViaWhatsApp(Invoice invoice) =>
      _shareDocument(
        invoice: invoice,
        type: 'invoice',
        channel: _channelWhatsApp,
      );

  static Future<InvoiceShareOutcome> shareViaEmail(Invoice invoice) =>
      _shareDocument(
        invoice: invoice,
        type: 'invoice',
        channel: _channelEmail,
      );

  static Future<InvoiceShareOutcome> shareReceiptViaWhatsApp(Invoice invoice) =>
      _shareDocument(
        invoice: invoice,
        type: 'receipt',
        channel: _channelWhatsApp,
      );

  static Future<InvoiceShareOutcome> shareReceiptViaEmail(Invoice invoice) =>
      _shareDocument(
        invoice: invoice,
        type: 'receipt',
        channel: _channelEmail,
      );

  /// Generates the PDF locally and opens the OS share sheet for the exact
  /// channel the user chose, recording the outcome in the send history.
  static Future<InvoiceShareOutcome> _shareDocument({
    required Invoice invoice,
    required String type, // 'invoice' | 'receipt'
    required String channel, // 'whatsapp' | 'email'
  }) async {
    final String channelLabel =
        channel == _channelWhatsApp ? 'WhatsApp' : 'Email';

    try {
      final Uint8List pdfBytes = _ensurePdf(
        type == 'receipt'
            ? await PdfService.generateReceiptPdf(invoice)
            : await PdfService.generateInvoicePdf(invoice),
      );

      final String fileName = _pdfFileName(invoice, type);
      final XFile pdfFile = await createPdfShareFile(
        bytes: pdfBytes,
        fileName: fileName,
      );

      final String shareText =
          _buildMessage(invoice, type: type, channel: channel);
      final String? subject =
          channel == _channelEmail ? _buildSubject(invoice, type: type) : null;

      debugPrint('Sharing $type #${invoice.invoiceNumber} via '
          '$channelLabel...');

      final _ShareAttempt attempt = kIsWeb
          ? await _shareOnWeb(
              invoice: invoice,
              channel: channel,
              channelLabel: channelLabel,
              pdfBytes: pdfBytes,
              pdfFile: pdfFile,
              fileName: fileName,
              shareText: shareText,
              subject: subject,
            )
          : await _shareNative(
              pdfBytes: pdfBytes,
              pdfFile: pdfFile,
              fileName: fileName,
              shareText: shareText,
              subject: subject,
            );
      final ShareResult result = attempt.result;

      String status;
      String message;
      switch (result.status) {
        case ShareResultStatus.success:
          status = 'sent';
          message =
              'Invoice #${invoice.invoiceNumber} was handed to $channelLabel.';
          break;
        case ShareResultStatus.dismissed:
          status = 'dismissed';
          message = 'The share sheet was closed before Invoice '
              '#${invoice.invoiceNumber} was sent.';
          break;
        case ShareResultStatus.unavailable:
          // Platforms that cannot report a result: assume the sheet opened.
          status = 'sent';
          message = attempt.note ??
              'Invoice #${invoice.invoiceNumber} was handed to $channelLabel.';
          break;
      }

      final Invoice updatedInvoice = type == 'invoice' && status == 'sent'
          ? await InvoiceStatusService.markSent(invoice)
          : invoice;

      await SendHistoryService.record(
        type: type,
        invoiceId: updatedInvoice.id,
        invoiceNumber: updatedInvoice.invoiceNumber,
        clientName: updatedInvoice.clientName,
        amount: updatedInvoice.total,
        currency: updatedInvoice.currency,
        channel: channel,
        status: status,
        message: message,
        snapshot: status == 'sent' ? null : updatedInvoice.toJson(),
      );

      // Only count fully confirmed sends in the dashboard "Sent" stat.
      if (status == 'sent') {
        try {
          await InvoiceShareStats.recordShare(invoice.invoiceNumber);
        } catch (e) {
          debugPrint('Failed to record invoice send stat: $e');
        }
      }

      debugPrint('Share result: $status - $message');
      return InvoiceShareOutcome(
        status: status,
        message: message,
        invoice: updatedInvoice,
      );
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

  /// Ensures the generated bytes are a real PDF before they reach a share
  /// target. A missing or corrupt document fails loudly instead of being
  /// delivered to WhatsApp or email as an unreadable file.
  static Uint8List _ensurePdf(Uint8List bytes) {
    const List<int> header = <int>[0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
    if (bytes.length < header.length ||
        !listEquals(bytes.sublist(0, header.length), header)) {
      throw Exception(
        'The invoice could not be generated as a PDF. Please try again.',
      );
    }
    return bytes;
  }

  /// Native share path: hands the actual PDF file to the OS share sheet.
  ///
  /// If a vendor share target rejects the share_plus payload, retry through
  /// the platform PDF intent so the recipient still receives the document
  /// rather than a text-only message.
  static Future<_ShareAttempt> _shareNative({
    required Uint8List pdfBytes,
    required XFile pdfFile,
    required String fileName,
    required String shareText,
    required String? subject,
  }) async {
    try {
      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          files: [pdfFile],
          text: shareText,
          subject: subject,
        ),
      );
      return _ShareAttempt(result);
    } catch (error) {
      debugPrint('share_plus failed ($error); retrying with the system PDF '
          'share sheet.');
      final bool opened = await Printing.sharePdf(
        bytes: pdfBytes,
        filename: fileName,
        subject: subject,
        body: shareText,
      );
      if (!opened) {
        throw Exception('The invoice PDF could not be opened for sharing.');
      }
      return _ShareAttempt(
        const ShareResult('', ShareResultStatus.unavailable),
        note: 'The invoice PDF was opened in the system share sheet.',
      );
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

  /// Shares through the browser's Web Share API when it can attach files.
  ///
  /// Chrome may not expose a share target for PDFs (or may block the sheet
  /// after asynchronous PDF generation). In that case the PDF is downloaded
  /// and the WhatsApp/email link is opened so the user can attach it manually.
  static Future<_ShareAttempt> _shareOnWeb({
    required Invoice invoice,
    required String channel,
    required String channelLabel,
    required Uint8List pdfBytes,
    required XFile pdfFile,
    required String fileName,
    required String shareText,
    required String? subject,
  }) async {
    try {
      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          files: [pdfFile],
          text: shareText,
          subject: subject,
          // A silent download would look like the invoice was sent. Disable
          // it so this method can open the chosen app and explain the step.
          downloadFallbackEnabled: false,
          mailToFallbackEnabled: false,
        ),
      );
      return _ShareAttempt(result);
    } catch (error) {
      debugPrint('Browser share sheet unavailable ($error); '
          'falling back to download + $channelLabel link.');

      final bool downloaded = await Printing.sharePdf(
        bytes: pdfBytes,
        filename: fileName,
        subject: subject,
        body: shareText,
      );
      if (!downloaded) {
        throw Exception('The invoice PDF could not be downloaded.');
      }

      final Uri channelUri = _buildChannelUri(
        invoice: invoice,
        channel: channel,
        text: shareText,
        subject: subject,
      );
      final bool opened = await launchUrl(channelUri);
      if (!opened) {
        throw Exception(
          'The PDF was downloaded, but $channelLabel could not be opened. '
          'Attach the downloaded PDF manually.',
        );
      }

      return _ShareAttempt(
        const ShareResult('', ShareResultStatus.unavailable),
        note: 'Your invoice PDF was downloaded. $channelLabel opened with the '
            'message text - attach the downloaded PDF before sending.',
      );
    }
  }

  static Uri _buildChannelUri({
    required Invoice invoice,
    required String channel,
    required String text,
    required String? subject,
  }) {
    if (channel == _channelWhatsApp) {
      final String phone = _whatsAppNumber(invoice.clientPhone);
      return Uri.https(
        'wa.me',
        phone.isEmpty ? '/' : '/$phone',
        {'text': text},
      );
    }

    return Uri(
      scheme: 'mailto',
      path: invoice.clientEmail.trim(),
      queryParameters: {
        if (subject != null && subject.isNotEmpty) 'subject': subject,
        'body': text,
      },
    );
  }

  /// `wa.me` needs an international number. Local numbers (leading zero) are
  /// left blank so WhatsApp opens its contact picker instead of failing.
  static String _whatsAppNumber(String raw) {
    final String digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 8 || digits.startsWith('0')) {
      return '';
    }
    return digits;
  }

  static String _pdfFileName(Invoice invoice, String type) {
    final String raw = '${type}_${invoice.invoiceNumber}'.trim();
    final String safe = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final String base = safe.isEmpty ? '${type}_${invoice.id}' : safe;
    return base.toLowerCase().endsWith('.pdf') ? base : '$base.pdf';
  }

  static int _notificationId(String seed) => seed.hashCode & 0x7fffffff;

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

class _ShareAttempt {
  const _ShareAttempt(this.result, {this.note});

  final ShareResult result;
  final String? note;
}

class InvoiceShareOutcome {
  const InvoiceShareOutcome({
    required this.status,
    required this.message,
    required this.invoice,
  });

  final String status;
  final String message;
  final Invoice invoice;

  bool get isSent => status == 'sent';
}
