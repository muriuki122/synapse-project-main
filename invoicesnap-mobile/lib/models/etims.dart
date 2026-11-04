class EtimsConfiguration {
  final String? id;
  final bool enabled;
  final String environment;
  final String integrationMethod;
  final String connectionState;
  final String? kraPin;
  final String branchId;
  final String? deviceSerial;
  final String? taxpayerName;
  final String? branchName;
  final String? deviceId;
  final String? sdcId;
  final String? mrcNo;
  final String? apiBaseUrl;
  final bool hasCmcKey;
  final bool hasSignKey;
  final bool hasIntrlKey;
  final String defaultTaxType;
  final int nextInvoiceNumber;
  final bool ready;
  final String? lastError;
  final DateTime? lastCheckedAt;
  final DateTime? lastVerifiedAt;

  const EtimsConfiguration({
    this.id,
    this.enabled = false,
    this.environment = 'sandbox',
    this.integrationMethod = 'OSCU',
    this.connectionState = 'INCOMPLETE',
    this.kraPin,
    this.branchId = '00',
    this.deviceSerial,
    this.taxpayerName,
    this.branchName,
    this.deviceId,
    this.sdcId,
    this.mrcNo,
    this.apiBaseUrl,
    this.hasCmcKey = false,
    this.hasSignKey = false,
    this.hasIntrlKey = false,
    this.defaultTaxType = 'D',
    this.nextInvoiceNumber = 1,
    this.ready = false,
    this.lastError,
    this.lastCheckedAt,
    this.lastVerifiedAt,
  });

  factory EtimsConfiguration.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(Object? value) {
      if (value == null || value.toString().isEmpty) return null;
      return DateTime.tryParse(value.toString());
    }

    return EtimsConfiguration(
      id: json['id']?.toString(),
      enabled: json['enabled'] == true,
      environment: json['environment']?.toString() ?? 'sandbox',
      integrationMethod:
          (json['integration_method']?.toString() ?? 'OSCU').toUpperCase(),
      connectionState:
          (json['connection_state']?.toString() ?? 'INCOMPLETE').toUpperCase(),
      kraPin: json['kra_pin']?.toString(),
      branchId: json['branch_id']?.toString() ?? '00',
      deviceSerial: json['device_serial']?.toString(),
      taxpayerName: json['taxpayer_name']?.toString(),
      branchName: json['branch_name']?.toString(),
      deviceId: json['device_id']?.toString(),
      sdcId: json['sdc_id']?.toString(),
      mrcNo: json['mrc_no']?.toString(),
      apiBaseUrl: json['api_base_url']?.toString(),
      hasCmcKey: json['has_cmc_key'] == true,
      hasSignKey: json['has_sign_key'] == true,
      hasIntrlKey: json['has_intrl_key'] == true,
      defaultTaxType: json['default_tax_type']?.toString() ?? 'D',
      nextInvoiceNumber:
          int.tryParse(json['next_invoice_number']?.toString() ?? '') ?? 1,
      ready: json['ready'] == true,
      lastError: json['last_error']?.toString(),
      lastCheckedAt: parseDate(json['last_checked_at']),
      lastVerifiedAt: parseDate(json['last_verified_at']),
    );
  }

  bool get isVerified => connectionState == 'VERIFIED' && ready;

  bool get needsVerification =>
      enabled &&
      (connectionState == 'CONFIGURED' || connectionState == 'ERROR');

  String get stateLabel {
    switch (connectionState) {
      case 'VERIFIED':
        return 'Verified with KRA';
      case 'CONFIGURED':
        return 'Saved - verification required';
      case 'PENDING_VERIFICATION':
        return 'Verifying with KRA';
      case 'ERROR':
        return 'Verification problem';
      case 'DISABLED':
        return 'Disabled';
      default:
        return 'Setup incomplete';
    }
  }
}

class EtimsSubmission {
  final String id;
  final String status;
  final String? traderInvoiceNumber;
  final int? kraInvoiceNumber;
  final String? kraReceiptNumber;
  final String? controlUnitNumber;
  final String? internalData;
  final String? signature;
  final String? qrCode;
  final int attempts;
  final String? lastError;
  final DateTime? submittedAt;
  final DateTime? certifiedAt;
  final DateTime? nextRetryAt;

  const EtimsSubmission({
    required this.id,
    required this.status,
    this.traderInvoiceNumber,
    this.kraInvoiceNumber,
    this.kraReceiptNumber,
    this.controlUnitNumber,
    this.internalData,
    this.signature,
    this.qrCode,
    this.attempts = 0,
    this.lastError,
    this.submittedAt,
    this.certifiedAt,
    this.nextRetryAt,
  });

  factory EtimsSubmission.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(Object? value) {
      if (value == null || value.toString().isEmpty) return null;
      return DateTime.tryParse(value.toString());
    }

    return EtimsSubmission(
      id: json['id']?.toString() ?? '',
      status: json['status']?.toString() ?? 'pending',
      traderInvoiceNumber: json['trader_invoice_number']?.toString(),
      kraInvoiceNumber:
          int.tryParse(json['kra_invoice_number']?.toString() ?? ''),
      kraReceiptNumber: json['kra_receipt_number']?.toString(),
      controlUnitNumber: json['control_unit_number']?.toString(),
      internalData: json['internal_data']?.toString(),
      signature: json['signature']?.toString(),
      qrCode: json['qr_code']?.toString(),
      attempts: int.tryParse(json['attempts']?.toString() ?? '') ?? 0,
      lastError: json['last_error']?.toString(),
      submittedAt: parseDate(json['submitted_at']),
      certifiedAt: parseDate(json['certified_at']),
      nextRetryAt: parseDate(json['next_retry_at']),
    );
  }

  bool get isCertified => status == 'certified';
  bool get isPending =>
      status == 'pending' || status == 'submitting' || status == 'submitted';
  bool get needsAttention =>
      status == 'failed' ||
      status == 'retry_scheduled' ||
      status == 'stale' ||
      status == 'not_configured';

  bool get canRetry => needsAttention && status != 'stale';

  String get displayStatus {
    switch (status) {
      case 'certified':
        return 'KRA certified';
      case 'submitted':
        return 'Accepted - certification pending';
      case 'submitting':
        return 'Submitting';
      case 'retry_scheduled':
        return 'Retry scheduled';
      case 'not_configured':
        return 'eTIMS not verified';
      case 'stale':
        return 'Changed after submission';
      case 'failed':
        return 'Submission failed';
      default:
        return 'Queued for eTIMS';
    }
  }
}

class EtimsScanResult {
  final Map<String, String> fields;
  final List<String> warnings;
  final bool invoiceQrDetected;
  final String detectedFormat;

  const EtimsScanResult({
    required this.fields,
    required this.warnings,
    required this.invoiceQrDetected,
    required this.detectedFormat,
  });

  factory EtimsScanResult.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    return EtimsScanResult(
      fields: rawFields is Map
          ? rawFields.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const {},
      warnings: (json['warnings'] as List<dynamic>?)
              ?.map((item) => item.toString())
              .toList() ??
          const [],
      invoiceQrDetected: json['invoice_qr_detected'] == true,
      detectedFormat: json['detected_format']?.toString() ?? 'text',
    );
  }
}

class EtimsVerificationResult {
  final bool success;
  final String state;
  final String message;
  final EtimsConfiguration configuration;

  const EtimsVerificationResult({
    required this.success,
    required this.state,
    required this.message,
    required this.configuration,
  });

  factory EtimsVerificationResult.fromJson(Map<String, dynamic> json) {
    return EtimsVerificationResult(
      success: json['success'] == true,
      state: json['state']?.toString() ?? 'ERROR',
      message: json['message']?.toString() ?? '',
      configuration: EtimsConfiguration.fromJson(
        Map<String, dynamic>.from(json['configuration'] as Map),
      ),
    );
  }
}
