import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/services/auth_service.dart';

class InvoiceService {
  final AuthService _authService = AuthService();

  // Helper to get headers
  Future<Map<String, String>> _getHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  // Helper to get Base URL
  Future<String> _getBaseUrl() async {
    return await _authService.getBaseUrl();
  }

  Future<List<Invoice>> getInvoices() async {
    final baseUrl = await _getBaseUrl();
    final url = Uri.parse('$baseUrl/api/v1/invoices/');

    try {
      final response = await http.get(
        url,
        headers: await _getHeaders(),
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        return data.map((json) => Invoice.fromJson(json)).toList();
      } else if (response.statusCode == 401) {
        // Try to refresh token and retry
        final success = await _authService.refreshToken();
        if (success) {
          final retryResponse = await http.get(
            url,
            headers: await _getHeaders(),
          );
          if (retryResponse.statusCode == 200) {
            final List<dynamic> data = jsonDecode(retryResponse.body);
            return data.map((json) => Invoice.fromJson(json)).toList();
          }
        }
        throw Exception('Session expired. Please log in again.');
      } else {
        throw Exception('Failed to load invoices. Please try again.');
      }
    } catch (e) {
      debugPrint('Error fetching invoices: $e');
      rethrow;
    }
  }

  Future<Invoice> createInvoice(Invoice invoice) async {
    final baseUrl = await _getBaseUrl();
    final url =
        Uri.parse('$baseUrl/api/v1/invoices/'); // Trailing slash required

    try {
      final response = await http.post(
        url,
        headers: await _getHeaders(),
        body: jsonEncode(invoice.toJson()),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        return Invoice.fromJson(jsonDecode(response.body));
      } else if (response.statusCode == 401) {
        final success = await _authService.refreshToken();
        if (success) {
          final retryResponse = await http.post(
            url,
            headers: await _getHeaders(),
            body: jsonEncode(invoice.toJson()),
          );
          if (retryResponse.statusCode == 200 ||
              retryResponse.statusCode == 201) {
            return Invoice.fromJson(jsonDecode(retryResponse.body));
          }
        }
        throw Exception('Session expired. Please log in again.');
      } else {
        final detail = _extractServerError(response);
        throw Exception(
          detail.isNotEmpty
              ? 'Failed to create invoice. $detail'
              : 'Failed to create invoice. Please try again.',
        );
      }
    } catch (e) {
      debugPrint('Error creating invoice: $e');
      rethrow;
    }
  }

  Future<Invoice> updateInvoice(Invoice invoice) async {
    final baseUrl = await _getBaseUrl();
    final url = Uri.parse('$baseUrl/api/v1/invoices/${invoice.id}');

    try {
      final response = await http.put(
        url,
        headers: await _getHeaders(),
        body: jsonEncode(invoice.toJson()),
      );

      if (response.statusCode == 200) {
        return Invoice.fromJson(jsonDecode(response.body));
      } else if (response.statusCode == 401) {
        final success = await _authService.refreshToken();
        if (success) {
          final retryResponse = await http.put(
            url,
            headers: await _getHeaders(),
            body: jsonEncode(invoice.toJson()),
          );
          if (retryResponse.statusCode == 200) {
            return Invoice.fromJson(jsonDecode(retryResponse.body));
          }
        }
        throw Exception('Session expired. Please log in again.');
      } else {
        // If the server has no record for this invoice yet (e.g. it was
        // created while offline), promote the save to a create instead of
        // failing.
        if (response.statusCode == 404 &&
            (!invoice.isSynced || invoice.id.startsWith('local_'))) {
          debugPrint(
              'Invoice ${invoice.id} was not found on the server; creating it instead.');
          return await createInvoice(invoice);
        }
        final detail = _extractServerError(response);
        throw Exception(
          detail.isNotEmpty
              ? 'Failed to update invoice. $detail'
              : 'Failed to update invoice. Please try again.',
        );
      }
    } catch (e) {
      debugPrint('Error updating invoice: $e');
      rethrow;
    }
  }

  Future<void> deleteInvoice(String invoiceId) async {
    final baseUrl = await _getBaseUrl();
    final url = Uri.parse('$baseUrl/api/v1/invoices/$invoiceId');

    try {
      final response = await http.delete(
        url,
        headers: await _getHeaders(),
      );

      if (response.statusCode == 200 || response.statusCode == 204) {
        return;
      } else if (response.statusCode == 401) {
        final success = await _authService.refreshToken();
        if (success) {
          final retryResponse = await http.delete(
            url,
            headers: await _getHeaders(),
          );
          if (retryResponse.statusCode == 200 ||
              retryResponse.statusCode == 204) {
            return;
          }
        }
        throw Exception('Session expired. Please log in again.');
      } else {
        throw Exception('Failed to delete invoice. Please try again.');
      }
    } catch (e) {
      debugPrint('Error deleting invoice: $e');
      rethrow;
    }
  }

  Future<void> sendEmailViaCloud(String invoiceId) async {
    final baseUrl = await _getBaseUrl();
    final url = Uri.parse('$baseUrl/api/v1/invoices/$invoiceId/send-email');

    try {
      final response = await http.post(
        url,
        headers: await _getHeaders(),
      );

      if (response.statusCode == 200) {
        debugPrint(
            'Cloud email dispatched successfully for invoice $invoiceId');
        return;
      } else if (response.statusCode == 401) {
        final success = await _authService.refreshToken();
        if (success) {
          final retryResponse = await http.post(
            url,
            headers: await _getHeaders(),
          );
          if (retryResponse.statusCode == 200) {
            debugPrint(
                'Cloud email dispatched successfully for invoice $invoiceId');
            return;
          }
        }
        throw Exception('Session expired. Please log in again.');
      } else {
        throw Exception('Failed to send email. Please try again.');
      }
    } catch (e) {
      debugPrint('Error dispatching cloud email: $e');
      rethrow;
    }
  }

  Future<Invoice?> getInvoiceById(String invoiceId) async {
    final baseUrl = await _getBaseUrl();
    final url = Uri.parse('$baseUrl/api/v1/invoices/$invoiceId');

    try {
      final response = await http.get(
        url,
        headers: await _getHeaders(),
      );

      if (response.statusCode == 200) {
        return Invoice.fromJson(jsonDecode(response.body));
      } else if (response.statusCode == 404) {
        return null;
      } else {
        throw Exception('Failed to load invoice. Please try again.');
      }
    } catch (e) {
      debugPrint('Error fetching invoice $invoiceId: $e');
      rethrow;
    }
  }

  // Best-effort extraction of the FastAPI 'detail' field from error bodies so
  // the real reason (validation, not found, server error) reaches the user.
  String _extractServerError(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map<String, dynamic>) {
        final detail = body['detail'];
        if (detail is String && detail.trim().isNotEmpty) {
          return detail.trim();
        }
        if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
        }
      }
    } catch (_) {
      // Response body is not JSON - fall back to the generic message.
    }
    return '';
  }
}
