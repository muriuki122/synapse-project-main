import 'package:invoicesnap/models/invoice_item.dart';
import 'package:invoicesnap/models/invoice_status.dart';
import 'package:invoicesnap/models/etims.dart';

class Invoice {
  final String id;
  final String invoiceNumber;
  final DateTime createdAt;
  final DateTime dueDate;
  final InvoiceStatus status;
  final String clientName;
  final String clientEmail;
  final String clientPhone;
  final String clientAddress;
  final String? clientKraPin;
  final List<InvoiceItem> items;
  final double subtotal;
  final double taxRate;
  final double taxAmount;
  final double total;
  final String notes;
  final String currency;
  final String businessName;
  final String businessEmail;
  final String businessPhone;
  final String businessAddress;
  final String? businessLogoUrl;
  final String? businessSignatureUrl;
  final String? businessAddressImageUrl;

  // eTIMS Fields
  final String? etimsSignature;
  final String? etimsCuNumber;
  final String? etimsQrCode;
  final String? etimsStatus;
  final EtimsSubmission? etimsSubmission;
  final bool isSynced;

  Invoice({
    required this.id,
    required this.invoiceNumber,
    required this.createdAt,
    required this.dueDate,
    required this.status,
    required this.clientName,
    required this.clientEmail,
    required this.clientPhone,
    required this.clientAddress,
    this.clientKraPin,
    required this.items,
    required this.subtotal,
    required this.taxRate,
    required this.taxAmount,
    required this.total,
    required this.notes,
    required this.currency,
    required this.businessName,
    required this.businessEmail,
    required this.businessPhone,
    required this.businessAddress,
    this.businessLogoUrl,
    this.businessSignatureUrl,
    this.businessAddressImageUrl,
    this.etimsSignature,
    this.etimsCuNumber,
    this.etimsQrCode,
    this.etimsStatus,
    this.etimsSubmission,
    this.isSynced = true,
  });

  factory Invoice.fromJson(Map<String, dynamic> json) {
    return Invoice(
      id: json['id'] ?? '',
      invoiceNumber: json['invoice_number'] ?? '',
      createdAt: DateTime.parse(json['created_at']),
      dueDate: DateTime.parse(json['due_date']),
      status: InvoiceStatus.fromString(json['status']),
      clientName: json['client_name'] ?? '',
      clientEmail: json['client_email'] ?? '',
      clientPhone: json['client_phone'] ?? '',
      clientAddress: json['client_address'] ?? '',
      clientKraPin: json['client_kra_pin']?.toString(),
      items: (json['items'] as List<dynamic>?)
              ?.map((item) => InvoiceItem.fromJson(item))
              .toList() ??
          [],
      subtotal: (json['subtotal'] ?? 0.0).toDouble(),
      taxRate: (json['tax_rate'] ?? 0.0).toDouble(),
      taxAmount: (json['tax_amount'] ?? 0.0).toDouble(),
      total: (json['total'] ?? 0.0).toDouble(),
      notes: json['notes'] ?? '',
      currency: json['currency'] ?? 'KES',
      businessName: json['business_name'] ?? '',
      businessEmail: json['business_email'] ?? '',
      businessPhone: json['business_phone'] ?? '',
      businessAddress: json['business_address'] ?? '',
      businessLogoUrl: json['business_logo_url'],
      businessSignatureUrl: json['business_signature_url'],
      businessAddressImageUrl: json['business_address_image_url'],
      etimsSignature: json['etims_signature'],
      etimsCuNumber: json['etims_cu_number'],
      etimsQrCode: json['etims_qr_code'],
      etimsStatus: json['etims_status'] ?? 'pending',
      etimsSubmission: json['etims_submission'] is Map
          ? EtimsSubmission.fromJson(
              Map<String, dynamic>.from(json['etims_submission'] as Map),
            )
          : null,
      isSynced: json['is_synced'] ?? true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'invoice_number': invoiceNumber,
      'created_at': createdAt.toIso8601String(),
      'due_date': dueDate.toIso8601String(),
      'status': status.name,
      'client_name': clientName,
      'client_email': clientEmail,
      'client_phone': clientPhone,
      'client_address': clientAddress,
      'client_kra_pin': clientKraPin,
      'items': items.map((item) => item.toJson()).toList(),
      'subtotal': subtotal,
      'tax_rate': taxRate,
      'tax_amount': taxAmount,
      'total': total,
      'notes': notes,
      'currency': currency,
      'business_name': businessName,
      'business_email': businessEmail,
      'business_phone': businessPhone,
      'business_address': businessAddress,
      'business_logo_url': businessLogoUrl,
      'business_signature_url': businessSignatureUrl,
      'business_address_image_url': businessAddressImageUrl,
      'etims_signature': etimsSignature,
      'etims_cu_number': etimsCuNumber,
      'etims_qr_code': etimsQrCode,
      'etims_status': etimsStatus,
      'is_synced': isSynced,
    };
  }

  Invoice copyWith({
    String? id,
    String? invoiceNumber,
    DateTime? createdAt,
    DateTime? dueDate,
    InvoiceStatus? status,
    String? clientName,
    String? clientEmail,
    String? clientPhone,
    String? clientAddress,
    String? clientKraPin,
    List<InvoiceItem>? items,
    double? subtotal,
    double? taxRate,
    double? taxAmount,
    double? total,
    String? notes,
    String? currency,
    String? businessName,
    String? businessEmail,
    String? businessPhone,
    String? businessAddress,
    String? businessLogoUrl,
    String? businessSignatureUrl,
    String? businessAddressImageUrl,
    String? etimsSignature,
    String? etimsCuNumber,
    String? etimsQrCode,
    String? etimsStatus,
    EtimsSubmission? etimsSubmission,
    bool? isSynced,
  }) {
    return Invoice(
      id: id ?? this.id,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      createdAt: createdAt ?? this.createdAt,
      dueDate: dueDate ?? this.dueDate,
      status: status ?? this.status,
      clientName: clientName ?? this.clientName,
      clientEmail: clientEmail ?? this.clientEmail,
      clientPhone: clientPhone ?? this.clientPhone,
      clientAddress: clientAddress ?? this.clientAddress,
      clientKraPin: clientKraPin ?? this.clientKraPin,
      items: items ?? this.items,
      subtotal: subtotal ?? this.subtotal,
      taxRate: taxRate ?? this.taxRate,
      taxAmount: taxAmount ?? this.taxAmount,
      total: total ?? this.total,
      notes: notes ?? this.notes,
      currency: currency ?? this.currency,
      businessName: businessName ?? this.businessName,
      businessEmail: businessEmail ?? this.businessEmail,
      businessPhone: businessPhone ?? this.businessPhone,
      businessAddress: businessAddress ?? this.businessAddress,
      businessLogoUrl: businessLogoUrl ?? this.businessLogoUrl,
      businessSignatureUrl: businessSignatureUrl ?? this.businessSignatureUrl,
      businessAddressImageUrl:
          businessAddressImageUrl ?? this.businessAddressImageUrl,
      etimsSignature: etimsSignature ?? this.etimsSignature,
      etimsCuNumber: etimsCuNumber ?? this.etimsCuNumber,
      etimsQrCode: etimsQrCode ?? this.etimsQrCode,
      etimsStatus: etimsStatus ?? this.etimsStatus,
      etimsSubmission: etimsSubmission ?? this.etimsSubmission,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  bool get isEtimsCertified =>
      etimsSubmission?.isCertified == true &&
      etimsSubmission?.status == 'certified';
}
