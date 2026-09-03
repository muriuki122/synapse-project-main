// lib/services/etims_service.dart
import 'package:dio/dio.dart';
import 'package:invoicesnap/services/auth_service.dart';

class EtimsService {
  final Dio _dio = Dio();
  final AuthService _authService = AuthService();

  Future<String> _getBaseUrl() async {
    return await _authService.getBaseUrl();
  }

  // Submit invoice to ETIMS (Mocked through Backend)
  Future<Map<String, dynamic>> submitInvoice(
      Map<String, dynamic> invoiceData) async {
    try {
      final baseUrl = await _getBaseUrl();
      final token = await _authService.getToken();
      final response = await _dio.post(
        '$baseUrl/api/v1/auth/etims/sign',
        data: invoiceData,
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      if (response.statusCode == 200) {
        return response.data;
      } else {
        throw Exception('Failed to submit to eTIMS. Please try again.');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        final success = await _authService.refreshToken();
        if (success) {
          try {
            final baseUrl = await _getBaseUrl();
            final newToken = await _authService.getToken();
            final retryResponse = await _dio.post(
              '$baseUrl/api/v1/auth/etims/sign',
              data: invoiceData,
              options: Options(headers: {'Authorization': 'Bearer $newToken'}),
            );
            if (retryResponse.statusCode == 200) {
              return retryResponse.data;
            }
          } catch (_) {}
        }
        throw Exception('Session expired. Please log in again.');
      }
      throw Exception('eTIMS service error. Please try again.');
    }
  }

  // Fetch "detected" invoices from eTIMS
  Future<Map<String, dynamic>> syncInvoices() async {
    try {
      final baseUrl = await _getBaseUrl();
      final token = await _authService.getToken();
      final response = await _dio.post(
        '$baseUrl/api/v1/auth/etims/sync',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      if (response.statusCode == 200) {
        return response.data;
      } else {
        throw Exception('Failed to sync from eTIMS. Please try again.');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        final success = await _authService.refreshToken();
        if (success) {
          try {
            final baseUrl = await _getBaseUrl();
            final newToken = await _authService.getToken();
            final retryResponse = await _dio.post(
              '$baseUrl/api/v1/auth/etims/sync',
              options: Options(headers: {'Authorization': 'Bearer $newToken'}),
            );
            if (retryResponse.statusCode == 200) {
              return retryResponse.data;
            }
          } catch (_) {}
        }
        throw Exception('Session expired. Please log in again.');
      }
      throw Exception('eTIMS sync error. Please try again.');
    }
  }
}
