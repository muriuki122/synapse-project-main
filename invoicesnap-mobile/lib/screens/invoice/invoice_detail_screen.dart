import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:invoicesnap/models/company_info.dart';
import 'package:invoicesnap/models/etims.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/models/invoice_status.dart';
import 'package:invoicesnap/providers/company_provider.dart';
import 'package:invoicesnap/providers/invoice_provider.dart';
import 'package:invoicesnap/screens/invoice/create_invoice_screen.dart'; // Added
import 'package:invoicesnap/services/invoice_sharing_service.dart';
import 'package:invoicesnap/services/invoice_share_stats.dart';
import 'package:invoicesnap/services/etims_service.dart';
import 'package:invoicesnap/widgets/common/custom_button.dart';
import 'package:invoicesnap/widgets/common/stored_image.dart';

class InvoiceDetailScreen extends StatefulWidget {
  final Invoice invoice;

  const InvoiceDetailScreen({super.key, required this.invoice});

  @override
  State<InvoiceDetailScreen> createState() => _InvoiceDetailScreenState();
}

class _InvoiceDetailScreenState extends State<InvoiceDetailScreen> {
  late Invoice _invoice;
  Invoice get invoice => _invoice;
  EtimsSubmission? _latestSubmission;
  bool _etimsBusy = false;

  EtimsSubmission? get _submission =>
      _latestSubmission ?? invoice.etimsSubmission;

  @override
  void initState() {
    super.initState();
    _invoice = widget.invoice;
    _latestSubmission = invoice.etimsSubmission;
  }

  Future<void> _queueEtimsSubmission() async {
    if (_etimsBusy) return;
    setState(() => _etimsBusy = true);
    try {
      final submission = await EtimsService().queueSubmission(invoice.id);
      if (!mounted) return;
      setState(() => _latestSubmission = submission);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Invoice queued for eTIMS. You can continue working normally.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.orange,
        ),
      );
    } finally {
      if (mounted) setState(() => _etimsBusy = false);
    }
  }

  Future<void> _refreshEtimsStatus() async {
    if (_etimsBusy) return;
    setState(() => _etimsBusy = true);
    try {
      final submission = await EtimsService().getSubmission(invoice.id);
      if (!mounted) return;
      setState(() => _latestSubmission = submission);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not refresh eTIMS status: $error')),
      );
    } finally {
      if (mounted) setState(() => _etimsBusy = false);
    }
  }

  // Helper to format currency
  String _formatCurrency(double amount, String currencyCode) {
    final format = NumberFormat.currency(
      locale: 'en_US', // You can make this dynamic
      symbol: _getCurrencySymbol(currencyCode),
      decimalDigits: 2,
    );
    return format.format(amount);
  }

  // Helper to get currency symbol (you might have a more robust service for this)
  String _getCurrencySymbol(String currencyCode) {
    switch (currencyCode) {
      case 'USD':
        return '\$';
      case 'EUR':
        return '€';
      case 'GBP':
        return '£';
      case 'NGN':
        return '₦';
      default:
        return '\$'; // Default to dollar
    }
  }

  // Action handlers (placeholders for now)
  void _editInvoice(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => CreateInvoiceScreen(editingInvoice: invoice),
    ));
  }

  void _deleteInvoice(BuildContext context) {
    // Show a confirmation dialog
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Invoice'),
        content: const Text('Are you sure you want to delete this invoice?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              // FIX 2: Replaced with a placeholder. Implement this method in your InvoiceProvider.
              // Provider.of<InvoiceProvider>(context, listen: false).deleteInvoice(invoice.id);
              Navigator.of(ctx).pop(); // Close dialog
              Navigator.of(context).pop(); // Go back to list
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Invoice deleted (placeholder)')),
              );
            },
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _shareInvoice(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Share Invoice',
              style: GoogleFonts.inter(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            FutureBuilder<int>(
              future: InvoiceShareStats.countFor(invoice.invoiceNumber),
              builder: (context, snapshot) {
                final sent = snapshot.data ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    sent > 0
                        ? 'This invoice has been sent $sent time${sent == 1 ? '' : 's'}.'
                        : 'This invoice has not been sent yet.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: Colors.grey[600],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.blue
                      .withValues(alpha: 0.1), // Fixed: replaced withOpacity
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.email, color: Colors.blue),
              ),
              title: Text(
                'Share PDF via Email',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
              onTap: () {
                Navigator.pop(context);
                _performShare(
                    () => InvoiceSharingService.shareViaEmail(invoice));
              },
            ),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green
                      .withValues(alpha: 0.1), // Fixed: replaced withOpacity
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.chat, color: Colors.green),
              ),
              title: Text(
                'Share via WhatsApp',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
              onTap: () {
                Navigator.pop(context);
                _performShare(
                    () => InvoiceSharingService.shareViaWhatsApp(invoice));
              },
            ),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey
                      .withValues(alpha: 0.1), // Fixed: replaced withOpacity
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.print, color: Colors.black87),
              ),
              title: Text(
                'Print Invoice',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
              onTap: () {
                Navigator.pop(context);
                _performAction(
                    () => InvoiceSharingService.printInvoice(invoice));
              },
            ),

            // Receipt Options (Only if Paid)
            if (invoice.status == InvoiceStatus.paid) ...[
              const Divider(height: 32),
              Text(
                'Share Receipt',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey[700],
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.purple
                        .withValues(alpha: 0.1), // Fixed: replaced withOpacity
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.receipt, color: Colors.purple),
                ),
                title: Text(
                  'Share Receipt via Email',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _performShare(() =>
                      InvoiceSharingService.shareReceiptViaEmail(invoice));
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.teal
                        .withValues(alpha: 0.1), // Fixed: replaced withOpacity
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child:
                      const Icon(Icons.chat_bubble_outline, color: Colors.teal),
                ),
                title: Text(
                  'Share Receipt via WhatsApp',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _performShare(() =>
                      InvoiceSharingService.shareReceiptViaWhatsApp(invoice));
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _performShare(
      Future<InvoiceShareOutcome> Function() action) async {
    try {
      final InvoiceShareOutcome outcome = await action();
      if (!mounted) return;
      Provider.of<InvoiceProvider>(context, listen: false)
          .replaceInvoice(outcome.invoice);
      setState(() => _invoice = outcome.invoice);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(outcome.message)),
      );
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

  Future<void> _performAction(Future<void> Function() action) async {
    try {
      await action();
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

  Future<void> _markAsPaid(BuildContext context) async {
    try {
      final updatedInvoice = invoice.copyWith(status: InvoiceStatus.paid);
      final savedInvoice =
          await Provider.of<InvoiceProvider>(context, listen: false)
              .updateInvoice(updatedInvoice);

      if (!context.mounted) return;
      setState(() => _invoice = savedInvoice ?? updatedInvoice);
      _showReceiptDialog(context, _invoice);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9), // Slate 100
      appBar: AppBar(
        title: Text(
          'Receipt Detail',
          style: GoogleFonts.outfit(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined),
            onPressed: () => _shareInvoice(context),
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _editInvoice(context),
          ),
        ],
      ),
      body: Consumer<CompanyProvider>(
        builder: (context, companyProvider, child) {
          final CompanyInfo? companyInfo = companyProvider.companyInfo;
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              children: [
                // Physical Receipt Card
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // 1. Company Header
                            _buildCompanyHeader(companyInfo),
                            const SizedBox(height: 16),
                            _buildDashedDivider(),
                            const SizedBox(height: 16),

                            // 2. Receipt Details
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('RECEIPT NO:',
                                    style: GoogleFonts.inter(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12)),
                                Text('#${invoice.invoiceNumber}',
                                    style: GoogleFonts.inter(fontSize: 12)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('DATE:',
                                    style: GoogleFonts.inter(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12)),
                                Text(
                                    DateFormat('dd MMM yyyy, HH:mm')
                                        .format(invoice.createdAt),
                                    style: GoogleFonts.inter(fontSize: 12)),
                              ],
                            ),
                            const SizedBox(height: 16),
                            _buildDashedDivider(),
                            const SizedBox(height: 16),

                            // 3. Client Information
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('BILL TO:',
                                      style: GoogleFonts.inter(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                  const SizedBox(height: 4),
                                  Text(invoice.clientName,
                                      style: GoogleFonts.inter(
                                          fontWeight: FontWeight.w600)),
                                  Text(invoice.clientEmail,
                                      style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: Colors.grey[600])),
                                  if ((invoice.clientKraPin ?? '')
                                      .trim()
                                      .isNotEmpty)
                                    Text(
                                      'KRA PIN: ${invoice.clientKraPin}',
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        color: Colors.grey[600],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            _buildDashedDivider(),
                            const SizedBox(height: 16),

                            // 4. Invoice Items Table
                            _buildItemsTable(),
                            const SizedBox(height: 16),
                            _buildDashedDivider(),
                            const SizedBox(height: 16),

                            // 5. Totals Section
                            _buildTotalsSection(context),
                            const SizedBox(height: 16),

                            // 6. Independent eTIMS submission status
                            _buildDashedDivider(),
                            const SizedBox(height: 16),
                            _buildEtimsSection(),
                            const SizedBox(height: 16),

                            // 7. Notes
                            if (invoice.notes.isNotEmpty) ...[
                              _buildDashedDivider(),
                              const SizedBox(height: 12),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text('NOTES:',
                                    style: GoogleFonts.inter(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 10)),
                              ),
                              const SizedBox(height: 4),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(invoice.notes,
                                    style: GoogleFonts.inter(
                                        fontSize: 11,
                                        fontStyle: FontStyle.italic)),
                              ),
                              const SizedBox(height: 16),
                            ],

                            // 8. Signature Section
                            _buildSignatureSection(companyInfo),

                            const SizedBox(height: 24),
                            Text('THANK YOU FOR YOUR BUSINESS!',
                                style: GoogleFonts.outfit(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    letterSpacing: 1.2)),
                            const SizedBox(height: 8),
                            Text('InvoiceSnap - Professional Invoicing',
                                style: GoogleFonts.inter(
                                    fontSize: 10, color: Colors.grey[500])),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 32),

                // 8. Action Buttons (Outside the receipt card)
                _buildActionButtons(context),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildDashedDivider() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final boxWidth = constraints.constrainWidth();
        const dashWidth = 5.0;
        const dashHeight = 1.0;
        final dashCount = (boxWidth / (2 * dashWidth)).floor();
        return Flex(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          direction: Axis.horizontal,
          children: List.generate(dashCount, (_) {
            return const SizedBox(
              width: dashWidth,
              height: dashHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0xFFE2E8F0)),
              ),
            );
          }),
        );
      },
    );
  }

  Widget _buildEtimsSection() {
    final submission = _submission;
    final certified = submission?.isCertified == true;
    final warning = submission?.needsAttention == true;
    final color = certified
        ? Colors.green
        : warning
            ? Colors.orange
            : Colors.blueGrey;
    final title = certified
        ? 'KRA eTIMS CERTIFIED'
        : submission == null
            ? 'eTIMS NOT SUBMITTED'
            : 'eTIMS ${submission.displayStatus.toUpperCase()}';

    return Column(
      children: [
        Text(title,
            style: GoogleFonts.inter(
                fontWeight: FontWeight.bold, fontSize: 10, color: color)),
        const SizedBox(height: 4),
        if (certified && submission?.controlUnitNumber != null)
          Text('Control Unit: ${submission!.controlUnitNumber}',
              style: GoogleFonts.inter(fontSize: 10)),
        if (certified && submission?.kraReceiptNumber != null)
          Text('KRA Receipt: ${submission!.kraReceiptNumber}',
              style: GoogleFonts.inter(fontSize: 10)),
        if (certified && submission?.signature != null) ...[
          const SizedBox(height: 2),
          Text('Signature: ${submission!.signature}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontSize: 8)),
        ],
        if (warning && submission?.lastError != null) ...[
          const SizedBox(height: 4),
          Text(
            submission!.lastError!,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 9, color: Colors.orange[900]),
          ),
        ],
        if (certified && submission?.qrCode != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.black),
            ),
            child: const Icon(Icons.qr_code_2, size: 60),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            if (submission == null || submission.canRetry)
              TextButton.icon(
                onPressed: _etimsBusy ? null : _queueEtimsSubmission,
                icon: _etimsBusy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_upload_outlined, size: 16),
                label: Text(
                  submission == null ? 'Submit to eTIMS' : 'Retry submission',
                ),
              ),
            if (submission != null || certified)
              TextButton.icon(
                onPressed: _etimsBusy ? null : _refreshEtimsStatus,
                icon: const Icon(Icons.sync, size: 16),
                label: const Text('Check status'),
              ),
          ],
        ),
        Text(
          'eTIMS is optional and does not affect invoice editing or sharing.',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(fontSize: 8, color: Colors.grey[600]),
        ),
      ],
    );
  }

  // Widget to build the company header
  Widget _buildCompanyHeader(CompanyInfo? companyInfo) {
    final businessName = companyInfo?.companyName ?? invoice.businessName;
    final businessAddress = companyInfo?.address ?? invoice.businessAddress;
    final logoPath = companyInfo?.logoPath ?? invoice.businessLogoUrl;
    final logoBytes = companyInfo?.logoBytes;
    final hasLogo =
        logoBytes != null || (logoPath != null && logoPath.isNotEmpty);

    return Column(
      children: [
        if (hasLogo)
          StoredImage(
            source: logoPath,
            imageBytes: logoBytes,
            height: 50,
          ),
        const SizedBox(height: 12),
        Text(
          businessName.toUpperCase(),
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          businessAddress,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(fontSize: 12, color: Colors.grey[700]),
        ),
      ],
    );
  }

  // Widget to build the items table
  Widget _buildItemsTable() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Invoice Items',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        // Table Header
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Colors.grey)),
          ),
          child: Row(
            children: [
              Expanded(
                  flex: 3,
                  child: Text('Description',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w600))),
              Expanded(
                  child: Text('Qty',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                      textAlign: TextAlign.center)),
              Expanded(
                  child: Text('Price',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                      textAlign: TextAlign.right)),
              Expanded(
                  child: Text('Total',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                      textAlign: TextAlign.right)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Table Rows
        // FIX 5: Removed the unnecessary .toList() call
        ...invoice.items.map((item) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Row(
              children: [
                Expanded(flex: 3, child: Text(item.description)),
                Expanded(
                    child: Text(item.quantity.toString(),
                        textAlign: TextAlign.center)),
                Expanded(
                    child: Text(_formatCurrency(item.price, invoice.currency),
                        textAlign: TextAlign.right)),
                Expanded(
                    child: Text(
                        _formatCurrency(
                            item.quantity * item.price, invoice.currency),
                        textAlign: TextAlign.right)),
              ],
            ),
          );
        }),
      ],
    );
  }

  // Widget to build the totals section
  // FIX: Added BuildContext context as a parameter
  Widget _buildTotalsSection(BuildContext context) {
    return Container(
      alignment: Alignment.centerRight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
              'Subtotal: ${_formatCurrency(invoice.subtotal, invoice.currency)}'),
          const SizedBox(height: 4),
          Text(
              'Tax (${invoice.taxRate}%): ${_formatCurrency(invoice.taxAmount, invoice.currency)}'),
          const Divider(height: 24),
          Text(
            'Total: ${_formatCurrency(invoice.total, invoice.currency)}',
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).primaryColor, // Now context is available
            ),
          ),
        ],
      ),
    );
  }

  // Widget to build the signature section
  Widget _buildSignatureSection(CompanyInfo? companyInfo) {
    final signaturePath =
        companyInfo?.signaturePath ?? invoice.businessSignatureUrl;
    final signatureBytes = companyInfo?.signatureBytes;

    if (signatureBytes == null &&
        (signaturePath == null || signaturePath.isEmpty)) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Authorized Signature',
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        StoredImage(
          source: signaturePath,
          imageBytes: signatureBytes,
          height: 60,
        ),
      ],
    );
  }

  // FIX 6: Added BuildContext context as a parameter
  Widget _buildActionButtons(BuildContext context) {
    return Column(
      children: [
        if (invoice.status != InvoiceStatus.paid)
          Padding(
            padding: const EdgeInsets.only(bottom: 12.0),
            child: SizedBox(
              width: double.infinity,
              child: CustomButton(
                text: 'Mark as Paid',
                onPressed: () => _markAsPaid(context),
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _editInvoice(context),
                child: const Text('Edit'),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red,
                  side: const BorderSide(color: Colors.red),
                ),
                onPressed: () => _deleteInvoice(context),
                child: const Text('Delete'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // --- Receipt Dialog ---
  void _showReceiptDialog(BuildContext context, Invoice invoice) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.verified, color: Colors.green, size: 28),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Payment Confirmed!',
                  style: GoogleFonts.inter(fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'A receipt has been generated for invoice #${invoice.invoiceNumber}. Share it now?',
                style: GoogleFonts.inter(color: Colors.grey[700]),
              ),
              const SizedBox(height: 24),
              // WhatsApp Share
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _performShare(() =>
                        InvoiceSharingService.shareReceiptViaWhatsApp(invoice));
                  },
                  icon: const Icon(Icons.chat_bubble, color: Colors.white),
                  label: const Text('Share Receipt via WhatsApp'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Email Share
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _performShare(() =>
                        InvoiceSharingService.shareReceiptViaEmail(invoice));
                  },
                  icon: const Icon(Icons.email, color: Colors.white),
                  label: const Text('Share Receipt via Email'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF9333EA),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Close',
                style: GoogleFonts.inter(
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
