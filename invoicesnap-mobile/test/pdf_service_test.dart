import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/models/invoice_item.dart';
import 'package:invoicesnap/models/invoice_status.dart';
import 'package:invoicesnap/services/pdf_service.dart';
import 'package:invoicesnap/utils/image_source.dart';

Invoice _invoice({
  String clientName = 'Jane Wanjiku',
  String description = 'Web design',
  String notes = 'Thank you for your business.',
  String? logo,
  String? signature,
  String? addressImage,
}) {
  return Invoice(
    id: 'local_1',
    invoiceNumber: 'INV-0001',
    createdAt: DateTime(2026, 12, 24),
    dueDate: DateTime(2026, 12, 31),
    status: InvoiceStatus.draft,
    clientName: clientName,
    clientEmail: 'jane@example.com',
    clientPhone: '0700000000',
    clientAddress: 'Nairobi',
    items: [
      InvoiceItem(description: description, quantity: 1, price: 8000),
    ],
    subtotal: 8000,
    taxRate: 0,
    taxAmount: 0,
    total: 8000,
    notes: notes,
    currency: 'KES',
    businessName: 'Muriuki Studio',
    businessEmail: 'hello@example.com',
    businessPhone: '0711111111',
    businessAddress: 'Nairobi',
    businessLogoUrl: logo,
    businessSignatureUrl: signature,
    businessAddressImageUrl: addressImage,
    isSynced: false,
  );
}

void main() {
  test('generates an invoice PDF from an offline invoice', () async {
    final Uint8List pdf = await PdfService.generateInvoicePdf(
      _invoice(description: 'Logo design and printing'),
    );

    expect(pdf.length, greaterThan(1000));
    expect(ascii.decode(pdf.sublist(0, 5), allowInvalid: true), '%PDF-');
  });

  test('generates a PDF with common Unicode business text', () async {
    final Uint8List pdf = await PdfService.generateInvoicePdf(
      _invoice(
        clientName: 'Njeri & Sons – “Café” 🚀',
        description: 'Design — logo ✨',
        notes: 'Asante sana! 🙏',
      ),
    );

    expect(pdf.length, greaterThan(1000));
    expect(ascii.decode(pdf.sublist(0, 5), allowInvalid: true), '%PDF-');
  });

  test('generates a PDF with stored PNG business images', () async {
    final Uint8List png = await File('assets/images/logo.png').readAsBytes();
    final String source = inlineImageSource(png, name: 'logo.png');
    final Uint8List pdf = await PdfService.generateInvoicePdf(
      _invoice(logo: source, signature: source, addressImage: source),
    );

    expect(pdf.length, greaterThan(1000));
    expect(ascii.decode(pdf.sublist(0, 5), allowInvalid: true), '%PDF-');
  });

  test('generates a PDF with a stored WebP business image', () async {
    final Uint8List webp = base64Decode(
      'UklGRmIAAABXRUJQVlA4IFYAAADwAgCdASoMAAcAAgA0JbACdLoB8gFKA+wCuAAP'
      'QBPAQAD+zgeDPr1Nt++xzMd++pP/lXpu/V9e3k9vx/4zXuAijaP/6TI74hwoeND/'
      'W7C9rod3/GrgAA==',
    );
    final String source = inlineImageSource(webp, name: 'logo.webp');
    final Uint8List pdf = await PdfService.generateInvoicePdf(
      _invoice(logo: source),
    );

    expect(pdf.length, greaterThan(1000));
    expect(ascii.decode(pdf.sublist(0, 5), allowInvalid: true), '%PDF-');
  });
}
