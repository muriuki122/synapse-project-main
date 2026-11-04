// lib/services/pdf_service.dart
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/models/invoice_item.dart';
import 'package:invoicesnap/models/invoice_status.dart';
import 'package:invoicesnap/utils/image_source.dart';

/// Generates professional, brand-styled invoice and receipt PDFs.
///
/// The layout uses the InvoiceSnap blue-green palette so printed documents
/// match the app. Logo/signature/address images are cached and loaded in
/// parallel so sharing feels fast.
class PdfService {
  // Brand palette (mirrors lib/core/app_colors.dart).
  static const PdfColor _deepBlue = PdfColor.fromInt(0xFF1E3A8A);
  static const PdfColor _primary = PdfColor.fromInt(0xFF2563EB);
  static const PdfColor _primaryDark = PdfColor.fromInt(0xFF1D4ED8);
  static const PdfColor _primaryLight = PdfColor.fromInt(0xFFDBEAFE);
  static const PdfColor _accentGreen = PdfColor.fromInt(0xFF10B981);
  static const PdfColor _greenDark = PdfColor.fromInt(0xFF059669);
  static const PdfColor _greenLight = PdfColor.fromInt(0xFFD1FAE5);
  static const PdfColor _warning = PdfColor.fromInt(0xFFD97706);
  static const PdfColor _warningLight = PdfColor.fromInt(0xFFFEF3C7);
  static const PdfColor _error = PdfColor.fromInt(0xFFDC2626);
  static const PdfColor _errorLight = PdfColor.fromInt(0xFFFEE2E2);
  static const PdfColor _slate = PdfColor.fromInt(0xFF94A3B8);
  static const PdfColor _ink = PdfColor.fromInt(0xFF0F172A);
  static const PdfColor _inkSoft = PdfColor.fromInt(0xFF475569);
  static const PdfColor _border = PdfColor.fromInt(0xFFE2E8F0);
  static const PdfColor _muted = PdfColor.fromInt(0xFFF1F5F9);
  static const PdfColor _paper = PdfColor.fromInt(0xFFF8FAFC);
  static const PdfColor _white = PdfColor.fromInt(0xFFFFFFFF);

  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  // Tiny cache so repeated shares skip re-reading the same image files.
  static final Map<String, pw.MemoryImage> _imageCache = {};
  static const int _imageCacheMax = 24;
  static const int _rowsPerTable = 10;

  static Future<Uint8List> generateInvoicePdf(Invoice invoice) =>
      _buildDocument(invoice: invoice, isReceipt: false);

  static Future<Uint8List> generateReceiptPdf(Invoice invoice) =>
      _buildDocument(invoice: invoice, isReceipt: true);

  static Future<Uint8List> _buildDocument({
    required Invoice invoice,
    required bool isReceipt,
  }) async {
    final _DocImages images = await _loadImages(invoice);
    final pw.Document doc = pw.Document();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(30, 26, 30, 30),
        footer: (pw.Context context) => _pageFooter(context),
        build: (pw.Context context) {
          return <pw.Widget>[
            _header(invoice, images, isReceipt),
            pw.SizedBox(height: 12),
            _metaRow(invoice, isReceipt),
            pw.SizedBox(height: 12),
            _partiesRow(invoice, isReceipt),
            pw.SizedBox(height: 16),
            ..._itemTables(invoice, isReceipt),
            pw.SizedBox(height: 14),
            _totalsAndExtras(invoice, images, isReceipt),
            if (invoice.notes.trim().isNotEmpty) ...[
              pw.SizedBox(height: 14),
              _notesBox(invoice),
            ],
            pw.SizedBox(height: 22),
            _signatureRow(invoice, images),
          ];
        },
      ),
    );

    return doc.save();
  }

  // ----------------------------------------------------------------------
  // Header band
  // ----------------------------------------------------------------------

  static pw.Widget _header(
    Invoice invoice,
    _DocImages images,
    bool isReceipt,
  ) {
    final List<PdfColor> band =
        isReceipt ? [_greenDark, _accentGreen] : [_deepBlue, _primaryDark];
    final String title = isReceipt ? 'PAYMENT RECEIPT' : 'INVOICE';
    final String docNumber =
        isReceipt ? 'R-${invoice.invoiceNumber}' : invoice.invoiceNumber;

    return pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: pw.BoxDecoration(
        gradient: pw.LinearGradient(
          begin: pw.Alignment.centerLeft,
          end: pw.Alignment.centerRight,
          colors: band,
        ),
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            flex: 4,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                _logoBadge(invoice, images, isReceipt),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        invoice.businessName.isNotEmpty
                            ? invoice.businessName
                            : 'InvoiceSnap',
                        style: pw.TextStyle(
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white,
                        ),
                      ),
                      if (images.address != null) ...[
                        pw.SizedBox(height: 5),
                        pw.Container(
                          height: 20,
                          width: 190,
                          alignment: pw.Alignment.centerLeft,
                          child: pw.Image(
                            images.address!,
                            fit: pw.BoxFit.contain,
                          ),
                        ),
                      ] else if (invoice.businessAddress.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 3),
                        pw.Text(
                          invoice.businessAddress.trim(),
                          maxLines: 2,
                          style: pw.TextStyle(
                            fontSize: 7.5,
                            color: PdfColors.white,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Expanded(
            flex: 2,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  title,
                  style: pw.TextStyle(
                    fontSize: 17,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                    letterSpacing: 1.6,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  docNumber,
                  style: pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.white,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                if (isReceipt)
                  _whitePill(_accentGreen, 'PAID IN FULL')
                else
                  pw.Text(
                    'Issued ${_dateShort(invoice.createdAt)}',
                    style: pw.TextStyle(
                      fontSize: 7.5,
                      color: PdfColors.white,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _logoBadge(
    Invoice invoice,
    _DocImages images,
    bool isReceipt,
  ) {
    if (images.logo != null) {
      return pw.Container(
        width: 46,
        height: 46,
        padding: const pw.EdgeInsets.all(4),
        decoration: pw.BoxDecoration(
          color: _white,
          borderRadius: pw.BorderRadius.circular(9),
        ),
        child: pw.Image(images.logo!, fit: pw.BoxFit.contain),
      );
    }
    return pw.Container(
      width: 46,
      height: 46,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: _white,
        borderRadius: pw.BorderRadius.circular(9),
      ),
      child: pw.Text(
        _initials(invoice.businessName),
        style: pw.TextStyle(
          fontSize: 16,
          fontWeight: pw.FontWeight.bold,
          color: isReceipt ? _greenDark : _primaryDark,
        ),
      ),
    );
  }

  static pw.Widget _whitePill(PdfColor color, String label) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: pw.BoxDecoration(
        color: _white,
        borderRadius: pw.BorderRadius.circular(20),
      ),
      child: pw.Text(
        label,
        style: pw.TextStyle(
          fontSize: 7.5,
          fontWeight: pw.FontWeight.bold,
          color: color,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  // ----------------------------------------------------------------------
  // Meta strip
  // ----------------------------------------------------------------------

  static pw.Widget _metaRow(Invoice invoice, bool isReceipt) {
    final InvoiceStatus status =
        isReceipt ? InvoiceStatus.paid : invoice.status;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _metaTile(
          isReceipt ? 'RECEIPT NUMBER' : 'INVOICE NUMBER',
          isReceipt ? 'R-${invoice.invoiceNumber}' : invoice.invoiceNumber,
          flex: 3,
        ),
        pw.SizedBox(width: 8),
        _metaTile('ISSUED', _dateShort(invoice.createdAt)),
        pw.SizedBox(width: 8),
        _metaTile('DUE DATE', _dateShort(invoice.dueDate)),
        pw.SizedBox(width: 8),
        _statusTile(status, isReceipt: isReceipt),
      ],
    );
  }

  static pw.Widget _metaTile(String label, String value, {int flex = 2}) {
    return pw.Expanded(
      flex: flex,
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: pw.BoxDecoration(
          color: _paper,
          borderRadius: pw.BorderRadius.circular(6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 6.5,
                fontWeight: pw.FontWeight.bold,
                color: _inkSoft,
                letterSpacing: 0.5,
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: _ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _statusTile(
    InvoiceStatus status, {
    required bool isReceipt,
  }) {
    final PdfColor base = isReceipt ? _accentGreen : _statusColor(status);
    final PdfColor tint = isReceipt ? _greenLight : _statusTint(status);
    final String label = isReceipt ? 'PAID' : _statusText(status);
    return pw.Expanded(
      flex: 2,
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: pw.BoxDecoration(
          color: tint,
          borderRadius: pw.BorderRadius.circular(6),
        ),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'STATUS',
              style: pw.TextStyle(
                fontSize: 6.5,
                fontWeight: pw.FontWeight.bold,
                color: base,
                letterSpacing: 0.5,
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: base,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ----------------------------------------------------------------------
  // Parties + amount summary
  // ----------------------------------------------------------------------

  static pw.Widget _partiesRow(Invoice invoice, bool isReceipt) {
    final PdfColor accent = isReceipt ? _greenDark : _primaryDark;
    final PdfColor tint = isReceipt ? _greenLight : _primaryLight;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 3,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: _paper,
              border: pw.Border.all(color: _border),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _boxLabel(isReceipt ? 'RECEIVED FROM' : 'BILL TO'),
                pw.SizedBox(height: 7),
                pw.Text(
                  invoice.clientName,
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: _ink,
                  ),
                ),
                if (invoice.clientAddress.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    invoice.clientAddress.trim(),
                    maxLines: 3,
                    style: pw.TextStyle(fontSize: 9, color: _inkSoft),
                  ),
                ],
                if (invoice.clientEmail.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    invoice.clientEmail.trim(),
                    style: pw.TextStyle(fontSize: 9, color: _inkSoft),
                  ),
                ],
                if (invoice.clientPhone.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    invoice.clientPhone.trim(),
                    style: pw.TextStyle(fontSize: 9, color: _inkSoft),
                  ),
                ],
                if ((invoice.clientKraPin ?? '').trim().isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'KRA PIN: ${invoice.clientKraPin!.trim()}',
                    style: pw.TextStyle(fontSize: 9, color: _inkSoft),
                  ),
                ],
              ],
            ),
          ),
        ),
        pw.SizedBox(width: 12),
        pw.Expanded(
          flex: 2,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: tint,
              border: pw.Border.all(color: _border),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _boxLabel(isReceipt ? 'TOTAL PAID' : 'AMOUNT DUE'),
                pw.SizedBox(height: 6),
                pw.Text(
                  _money(invoice.currency, invoice.total),
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                    color: accent,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Text(
                  isReceipt
                      ? 'For invoice ${invoice.invoiceNumber}'
                      : 'Due by ${_dateShort(invoice.dueDate)}',
                  style: pw.TextStyle(fontSize: 8.5, color: _inkSoft),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static pw.Widget _boxLabel(String text) {
    return pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 7.5,
        fontWeight: pw.FontWeight.bold,
        color: _inkSoft,
        letterSpacing: 1,
      ),
    );
  }

  // ----------------------------------------------------------------------
  // Line items table
  // ----------------------------------------------------------------------

  /// Splits the line items into chunks so even very long invoices flow
  /// onto extra pages instead of overflowing a single page.
  static List<pw.Widget> _itemTables(Invoice invoice, bool isReceipt) {
    final int count = invoice.items.length;
    if (count == 0) {
      return <pw.Widget>[_itemsTable(invoice, isReceipt, const [], 0)];
    }
    final List<pw.Widget> tables = <pw.Widget>[];
    int start = 0;
    int tableIndex = 0;
    while (start < count) {
      int end = start + _rowsPerTable;
      if (end > count) {
        end = count;
      }
      tables.add(
        _itemsTable(
            invoice, isReceipt, invoice.items.sublist(start, end), tableIndex),
      );
      start = end;
      tableIndex++;
      if (start < count) {
        tables.add(pw.SizedBox(height: 8));
      }
    }
    return tables;
  }

  static pw.Widget _itemsTable(
    Invoice invoice,
    bool isReceipt,
    List<InvoiceItem> rows,
    int tableIndex,
  ) {
    final PdfColor header = isReceipt ? _greenDark : _primaryDark;
    const double pad = 7;
    final int rowOffset = tableIndex * _rowsPerTable;
    return pw.Table(
      columnWidths: {
        0: const pw.FlexColumnWidth(0.6),
        1: const pw.FlexColumnWidth(4.4),
        2: const pw.FlexColumnWidth(1),
        3: const pw.FlexColumnWidth(1.8),
        4: const pw.FlexColumnWidth(1.9),
      },
      border: pw.TableBorder(
        horizontalInside: pw.BorderSide(color: _border, width: 0.6),
      ),
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: header),
          children: [
            _tableCell('NO',
                align: pw.TextAlign.center, header: true, pad: pad),
            _tableCell('DESCRIPTION', header: true, pad: pad),
            _tableCell('QTY',
                align: pw.TextAlign.center, header: true, pad: pad),
            _tableCell('UNIT PRICE',
                align: pw.TextAlign.right, header: true, pad: pad),
            _tableCell('AMOUNT',
                align: pw.TextAlign.right, header: true, pad: pad),
          ],
        ),
        if (rows.isEmpty)
          pw.TableRow(
            children: [
              _tableCell('', pad: pad),
              _tableCell('No line items', italic: true, pad: pad),
              _tableCell('', pad: pad),
              _tableCell('', pad: pad),
              _tableCell('', pad: pad),
            ],
          )
        else
          ...rows.asMap().entries.map((entry) {
            final int index = entry.key;
            final InvoiceItem item = entry.value;
            return pw.TableRow(
              decoration: pw.BoxDecoration(
                color: index.isEven ? _white : _muted,
              ),
              children: [
                _tableCell('${rowOffset + index + 1}',
                    align: pw.TextAlign.center, pad: pad),
                _tableCell(item.description, pad: pad),
                _tableCell(_qty(item.quantity),
                    align: pw.TextAlign.center, pad: pad),
                _tableCell(_money(invoice.currency, item.price),
                    align: pw.TextAlign.right, pad: pad),
                _tableCell(
                  _money(invoice.currency, item.quantity * item.price),
                  align: pw.TextAlign.right,
                  bold: true,
                  pad: pad,
                ),
              ],
            );
          }),
      ],
    );
  }

  static pw.Widget _tableCell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool header = false,
    bool bold = false,
    bool italic = false,
    required double pad,
  }) {
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(horizontal: 8, vertical: pad),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: header ? 8 : 9,
          fontWeight: header || bold ? pw.FontWeight.bold : null,
          fontStyle: italic ? pw.FontStyle.italic : null,
          color: header ? _white : _ink,
        ),
      ),
    );
  }

  // ----------------------------------------------------------------------
  // Totals + eTIMS / payment info
  // ----------------------------------------------------------------------

  static pw.Widget _totalsAndExtras(
    Invoice invoice,
    _DocImages images,
    bool isReceipt,
  ) {
    final bool hasEtims = invoice.isEtimsCertified;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 2,
          child: hasEtims
              ? _etimsCard(invoice)
              : _paymentTermsCard(invoice, isReceipt),
        ),
        pw.SizedBox(width: 14),
        pw.Expanded(flex: 2, child: _totalsCard(invoice, isReceipt)),
      ],
    );
  }

  static pw.Widget _paymentTermsCard(Invoice invoice, bool isReceipt) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: _paper,
        border: pw.Border.all(color: _border),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _boxLabel(isReceipt ? 'PAYMENT STATUS' : 'PAYMENT TERMS'),
          pw.SizedBox(height: 6),
          pw.Text(
            isReceipt
                ? 'This invoice has been settled in full. Thank you for your payment.'
                : 'Kindly settle this invoice by ${_dateShort(invoice.dueDate)}. '
                    'Reach out to us if you have any questions.',
            style: pw.TextStyle(
              fontSize: 8.5,
              color: _inkSoft,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _etimsCard(Invoice invoice) {
    final submission = invoice.etimsSubmission;
    return pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: _paper,
        border: pw.Border.all(color: _accentGreen),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            children: [
              pw.Container(
                width: 6,
                height: 6,
                decoration: const pw.BoxDecoration(
                  color: _accentGreen,
                  shape: pw.BoxShape.circle,
                ),
              ),
              pw.SizedBox(width: 5),
              pw.Text(
                'KRA eTIMS VERIFIED',
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _greenDark,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Control Unit: ${submission?.controlUnitNumber ?? invoice.etimsCuNumber ?? 'N/A'}',
            style: pw.TextStyle(fontSize: 8, color: _inkSoft),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'Signature: ${submission?.signature ?? invoice.etimsSignature ?? 'N/A'}',
            style: pw.TextStyle(fontSize: 7.5, color: _inkSoft),
          ),
          if ((submission?.qrCode ?? invoice.etimsQrCode) != null) ...[
            pw.SizedBox(height: 8),
            pw.Container(
              height: 64,
              width: 64,
              child: pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: submission?.qrCode ?? invoice.etimsQrCode!,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static pw.Widget _totalsCard(Invoice invoice, bool isReceipt) {
    final PdfColor barA = isReceipt ? _greenDark : _primaryDark;
    final PdfColor barB = isReceipt ? _accentGreen : _primary;
    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: _paper,
        border: pw.Border.all(color: _border),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _totalLine('Subtotal', _money(invoice.currency, invoice.subtotal)),
          if (invoice.taxAmount > 0) ...[
            pw.SizedBox(height: 6),
            _totalLine(
              'Tax (${_taxLabel(invoice.taxRate)})',
              _money(invoice.currency, invoice.taxAmount),
            ),
          ],
          pw.SizedBox(height: 8),
          pw.Divider(color: _border, thickness: 0.7),
          pw.SizedBox(height: 8),
          pw.Container(
            padding:
                const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: pw.BoxDecoration(
              gradient: pw.LinearGradient(
                begin: pw.Alignment.centerLeft,
                end: pw.Alignment.centerRight,
                colors: [barA, barB],
              ),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  isReceipt ? 'TOTAL PAID' : 'TOTAL DUE',
                  style: pw.TextStyle(
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                    color: _white,
                    letterSpacing: 0.5,
                  ),
                ),
                pw.Text(
                  _money(invoice.currency, invoice.total),
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                    color: _white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _totalLine(String label, String value) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(fontSize: 9, color: _inkSoft),
        ),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 9.5,
            fontWeight: pw.FontWeight.bold,
            color: _ink,
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------------------------
  // Notes / signature / footer
  // ----------------------------------------------------------------------

  static pw.Widget _notesBox(Invoice invoice) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: _paper,
        border: pw.Border.all(color: _border),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'NOTES',
            style: pw.TextStyle(
              fontSize: 7.5,
              fontWeight: pw.FontWeight.bold,
              color: _inkSoft,
              letterSpacing: 1,
            ),
          ),
          pw.SizedBox(height: 5),
          pw.Text(
            invoice.notes.trim(),
            style: pw.TextStyle(
              fontSize: 9,
              color: _inkSoft,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _signatureRow(Invoice invoice, _DocImages images) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (images.signature != null)
              pw.Container(
                height: 46,
                width: 150,
                alignment: pw.Alignment.centerLeft,
                child: pw.Image(
                  images.signature!,
                  fit: pw.BoxFit.contain,
                ),
              ),
            pw.SizedBox(height: 6),
            pw.Container(
              width: 170,
              padding: const pw.EdgeInsets.only(top: 2),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  top: pw.BorderSide(color: _inkSoft, width: 0.7),
                ),
              ),
              child: pw.Text(
                invoice.businessName.isNotEmpty
                    ? invoice.businessName
                    : 'Authorized Signature',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: _ink,
                ),
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              'Authorized Signature',
              style: pw.TextStyle(fontSize: 7.5, color: _inkSoft),
            ),
          ],
        ),
        pw.Text(
          'Generated by InvoiceSnap',
          style: pw.TextStyle(
            fontSize: 7.5,
            color: _inkSoft,
            fontStyle: pw.FontStyle.italic,
          ),
        ),
      ],
    );
  }

  static pw.Widget _pageFooter(pw.Context context) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Divider(color: _border, thickness: 0.7),
        pw.SizedBox(height: 4),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Thank you for your business',
              style: pw.TextStyle(fontSize: 8, color: _inkSoft),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: pw.TextStyle(fontSize: 8, color: _inkSoft),
            ),
          ],
        ),
      ],
    );
  }

  // ----------------------------------------------------------------------
  // Image loading + formatting helpers
  // ----------------------------------------------------------------------

  static Future<_DocImages> _loadImages(Invoice invoice) async {
    final List<pw.MemoryImage?> results = await Future.wait([
      _loadImage(invoice.businessLogoUrl),
      _loadImage(invoice.businessSignatureUrl),
      _loadImage(invoice.businessAddressImageUrl),
    ]);
    return _DocImages(
      logo: results[0],
      signature: results[1],
      address: results[2],
    );
  }

  static Future<pw.MemoryImage?> _loadImage(String? path) async {
    if (path == null || path.isEmpty) {
      return null;
    }
    final pw.MemoryImage? cached = _imageCache[path];
    if (cached != null) {
      return cached;
    }
    try {
      final Uint8List? bytes = await loadImageBytes(path);
      if (bytes != null && bytes.isNotEmpty) {
        final pw.MemoryImage image = pw.MemoryImage(bytes);
        if (_imageCache.length >= _imageCacheMax) {
          _imageCache.remove(_imageCache.keys.first);
        }
        _imageCache[path] = image;
        return image;
      }
    } catch (e) {
      debugPrint('Error loading pdf image: $e');
    }
    return null;
  }

  static String _money(String currency, double amount) {
    String code = currency.trim().toUpperCase();
    if (code == 'KSH' || code == 'KSHS') {
      code = 'KES';
    } else if (code == 'DOLLAR' || code == 'US\$') {
      code = 'USD';
    }
    final String formatted = _fmtAmount(amount);
    if (code.isEmpty) {
      return formatted;
    }
    if (code.length <= 3 && code.contains(String.fromCharCode(36))) {
      return '$code$formatted';
    }
    return '$code $formatted';
  }

  static String _fmtAmount(double amount) {
    final String fixed = amount.toStringAsFixed(2);
    final int dot = fixed.indexOf('.');
    final String whole = dot < 0 ? fixed : fixed.substring(0, dot);
    final String decimals = dot < 0 ? '00' : fixed.substring(dot + 1);
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(whole[i]);
    }
    buffer.write('.');
    buffer.write(decimals);
    return buffer.toString();
  }

  static String _qty(double quantity) {
    if (quantity == quantity.roundToDouble()) {
      return quantity.toInt().toString();
    }
    return quantity.toStringAsFixed(2);
  }

  static String _taxLabel(double rate) {
    if (rate == rate.roundToDouble()) {
      return rate.toInt().toString();
    }
    return rate.toStringAsFixed(2);
  }

  static String _dateShort(DateTime date) {
    return '${date.day} ${_months[date.month - 1]} ${date.year}';
  }

  static String _initials(String name) {
    final String clean = name.trim();
    if (clean.isEmpty) {
      return 'IS';
    }
    final List<String> words =
        clean.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.length == 1) {
      final String first = words.first;
      return first.length > 1
          ? first.substring(0, 2).toUpperCase()
          : first.toUpperCase();
    }
    return (words.first.substring(0, 1) + words.last.substring(0, 1))
        .toUpperCase();
  }

  static PdfColor _statusColor(InvoiceStatus status) {
    switch (status) {
      case InvoiceStatus.draft:
        return _warning;
      case InvoiceStatus.sent:
        return _primaryDark;
      case InvoiceStatus.paid:
        return _accentGreen;
      case InvoiceStatus.overdue:
        return _error;
      case InvoiceStatus.cancelled:
        return _slate;
    }
  }

  static PdfColor _statusTint(InvoiceStatus status) {
    switch (status) {
      case InvoiceStatus.draft:
        return _warningLight;
      case InvoiceStatus.sent:
        return _primaryLight;
      case InvoiceStatus.paid:
        return _greenLight;
      case InvoiceStatus.overdue:
        return _errorLight;
      case InvoiceStatus.cancelled:
        return _muted;
    }
  }

  static String _statusText(InvoiceStatus status) {
    switch (status) {
      case InvoiceStatus.draft:
        return 'DRAFT';
      case InvoiceStatus.sent:
        return 'SENT';
      case InvoiceStatus.paid:
        return 'PAID';
      case InvoiceStatus.overdue:
        return 'OVERDUE';
      case InvoiceStatus.cancelled:
        return 'CANCELLED';
    }
  }
}

class _DocImages {
  _DocImages({
    required this.logo,
    required this.signature,
    required this.address,
  });

  final pw.MemoryImage? logo;
  final pw.MemoryImage? signature;
  final pw.MemoryImage? address;
}
