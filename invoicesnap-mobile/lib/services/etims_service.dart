import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:invoicesnap/models/etims.dart';
import 'package:invoicesnap/services/auth_service.dart';

/// Optional KRA eTIMS integration.
///
/// Saving and invoicing never wait for KRA. Only [verifyConfiguration] contacts
/// KRA, and [queueSubmission] merely enqueues background work.
class EtimsService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 35),
    ),
  );
  final AuthService _authService = AuthService();

  Future<Map<String, String>> _headers() async {
    final token = await _authService.getToken();
    return {
      if (token != null) 'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
  }

  String _detail(Object? data, String fallback) {
    if (data is Map) {
      final detail = data['detail'];
      if (detail is String && detail.trim().isNotEmpty) return detail.trim();
      if (detail is List && detail.isNotEmpty) {
        final first = detail.first;
        if (first is Map && first['msg'] != null) {
          return first['msg'].toString();
        }
      }
      if (data['message'] != null) return data['message'].toString();
    }
    return fallback;
  }

  Future<T> _request<T>(
    Future<Response<dynamic>> Function(String baseUrl) request,
    T Function(dynamic data) parse,
  ) async {
    try {
      final baseUrl = await _authService.getBaseUrl();
      final response = await request(baseUrl);
      return parse(response.data);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        final refreshed = await _authService.refreshToken();
        if (refreshed) {
          final baseUrl = await _authService.getBaseUrl();
          final response = await request(baseUrl);
          return parse(response.data);
        }
        throw Exception('Session expired. Please log in again.');
      }
      throw Exception(
        _detail(
          error.response?.data,
          'The eTIMS service could not be reached. Normal invoicing is unaffected.',
        ),
      );
    }
  }

  Future<EtimsConfiguration> getConfiguration() async {
    return _request(
      (baseUrl) async => _dio.get(
        '$baseUrl/api/v1/etims/config',
        options: Options(headers: await _headers()),
      ),
      (data) => EtimsConfiguration.fromJson(
        Map<String, dynamic>.from(data as Map),
      ),
    );
  }

  Future<EtimsConfiguration> saveConfiguration({
    required bool enabled,
    required String kraPin,
    required String branchId,
    required String deviceSerial,
    String environment = 'sandbox',
    String integrationMethod = 'OSCU',
    String? taxpayerName,
    String? apiBaseUrl,
    String defaultTaxType = 'D',
    bool clearCredentials = false,
  }) async {
    return _request(
      (baseUrl) async => _dio.put(
        '$baseUrl/api/v1/etims/config',
        data: {
          'enabled': enabled,
          'environment': environment,
          'integration_method': integrationMethod,
          'kra_pin': kraPin,
          'branch_id': branchId,
          'device_serial': deviceSerial,
          'taxpayer_name': taxpayerName,
          'api_base_url': apiBaseUrl,
          'default_tax_type': defaultTaxType,
          'clear_credentials': clearCredentials,
        },
        options: Options(headers: await _headers()),
      ),
      (data) => EtimsConfiguration.fromJson(
        Map<String, dynamic>.from(data as Map),
      ),
    );
  }

  Future<EtimsVerificationResult> verifyConfiguration() async {
    return _request(
      (baseUrl) async => _dio.post(
        '$baseUrl/api/v1/etims/config/verify',
        options: Options(headers: await _headers()),
      ),
      (data) => EtimsVerificationResult.fromJson(
        Map<String, dynamic>.from(data as Map),
      ),
    );
  }

  Future<EtimsScanResult> extractScanText(
    String text, {
    String source = 'camera',
  }) async {
    return _request(
      (baseUrl) async => _dio.post(
        '$baseUrl/api/v1/etims/scan/extract',
        data: {'text': text, 'source': source},
        options: Options(headers: await _headers()),
      ),
      (data) => EtimsScanResult.fromJson(
        Map<String, dynamic>.from(data as Map),
      ),
    );
  }

  Future<EtimsScanResult> extractScanDocument({
    required String filename,
    required Uint8List bytes,
  }) async {
    final headers = await _headers();
    headers.remove('Content-Type');
    return _request(
      (baseUrl) async => _dio.post(
        '$baseUrl/api/v1/etims/scan/extract-document',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(bytes, filename: filename),
        }),
        options: Options(headers: headers),
      ),
      (data) => EtimsScanResult.fromJson(
        Map<String, dynamic>.from(data as Map),
      ),
    );
  }

  Future<EtimsSubmission> getSubmission(String invoiceId) async {
    return _request(
      (baseUrl) async => _dio.get(
        '$baseUrl/api/v1/etims/invoices/$invoiceId/submission',
        options: Options(headers: await _headers()),
      ),
      (data) => EtimsSubmission.fromJson(
        Map<String, dynamic>.from(data as Map),
      ),
    );
  }

  Future<EtimsSubmission> queueSubmission(String invoiceId) async {
    return _request(
      (baseUrl) async => _dio.post(
        '$baseUrl/api/v1/etims/invoices/$invoiceId/submit',
        options: Options(headers: await _headers()),
      ),
      (data) => EtimsSubmission.fromJson(
        Map<String, dynamic>.from(data as Map),
      ),
    );
  }
}
