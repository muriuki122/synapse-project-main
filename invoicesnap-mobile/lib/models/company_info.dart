// lib/models/company_info.dart

import 'dart:convert'; // Required for Base64 encoding/decoding
import 'dart:typed_data';

class CompanyInfo {
  final String? logoPath;
  final Uint8List? logoBytes;
  final String companyName;
  final String address;
  final String? signaturePath;
  final Uint8List? signatureBytes;
  final String email;
  final String phone;

  CompanyInfo({
    this.logoPath,
    this.logoBytes,
    required this.companyName,
    required this.address,
    this.signaturePath,
    this.signatureBytes,
    required this.email,
    required this.phone,
  });

  CompanyInfo copyWith({
    String? logoPath,
    Uint8List? logoBytes,
    String? companyName,
    String? address,
    String? signaturePath,
    Uint8List? signatureBytes,
    String? email,
    String? phone,
  }) {
    return CompanyInfo(
      logoPath: logoPath ?? this.logoPath,
      logoBytes: logoBytes ?? this.logoBytes,
      companyName: companyName ?? this.companyName,
      address: address ?? this.address,
      signaturePath: signaturePath ?? this.signaturePath,
      signatureBytes: signatureBytes ?? this.signatureBytes,
      email: email ?? this.email,
      phone: phone ?? this.phone,
    );
  }

  // ==================== START: toJson Method ====================
  Map<String, dynamic> toJson() {
    return {
      'logoPath': logoPath,
      'logoBytes': logoBytes != null ? base64Encode(logoBytes!) : null,
      'companyName': companyName,
      'address': address,
      'signaturePath': signaturePath,
      'signatureBytes':
          signatureBytes != null ? base64Encode(signatureBytes!) : null,
      'email': email,
      'phone': phone,
    };
  }
  // ==================== END: toJson Method ====================

  // ==================== START: fromJson Factory ====================
  factory CompanyInfo.fromJson(Map<String, dynamic> json) {
    return CompanyInfo(
      logoPath: json['logoPath'],
      logoBytes:
          json['logoBytes'] != null ? base64Decode(json['logoBytes']) : null,
      companyName: json['companyName'] ?? '',
      address: json['address'] ?? '',
      signaturePath: json['signaturePath'],
      signatureBytes: json['signatureBytes'] != null
          ? base64Decode(json['signatureBytes'])
          : null,
      email: json['email'] ?? '',
      phone: json['phone'] ?? '',
    );
  }
  // ==================== END: fromJson Factory ====================
}
