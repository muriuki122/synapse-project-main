// lib/api/invoice_api.dart

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:invoicesnap/core/constants.dart';
import 'package:invoicesnap/models/invoice.dart'; // Import your Invoice model

class InvoiceApi {
  // --- CONFIGURATION ---
  // IMPORTANT: Replace with your actual API base URL
  static String get _baseUrl => Constants.baseUrl;

  // --- API ENDPOINTS ---

  /// Creates a new invoice by sending a POST request to the /invoices endpoint.
  /// Requires an [invoice] object and a valid [token].
  /// Returns the created invoice data from the server on success.
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<Map<String, dynamic>> createInvoice({
    required Invoice invoice,
    required String token,
  }) async {
    final url = Uri.parse('$_baseUrl/invoices');
    try {
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(invoice.toJson()),
      );

      return _handleResponse(response);
    } on SocketException {
      throw Exception('No Internet connection. Please check your network.');
    }
  }

  /// Fetches all invoices for the authenticated user.
  /// Requires a valid [token].
  /// Returns a list of invoice data from the server on success.
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<List<Map<String, dynamic>>> getInvoices(String token) async {
    final url = Uri.parse('$_baseUrl/invoices');
    try {
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      final responseData = _handleResponse(response);
      // Assuming the server returns a list of invoices
      return List<Map<String, dynamic>>.from(responseData['invoices'] ?? []);
    } on SocketException {
      throw Exception('No Internet connection. Please check your network.');
    }
  }

  /// Fetches a single invoice by its ID.
  /// Requires the invoice [id] and a valid [token].
  /// Returns the invoice data from the server on success.
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<Map<String, dynamic>> getInvoiceById({
    required String id,
    required String token,
  }) async {
    final url = Uri.parse('$_baseUrl/invoices/$id');
    try {
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      return _handleResponse(response);
    } on SocketException {
      throw Exception('No Internet connection. Please check your network.');
    }
  }

  /// Updates an existing invoice by sending a PUT request to the /invoices/{id} endpoint.
  /// Requires the invoice [id], the updated [invoice] object, and a valid [token].
  /// Returns the updated invoice data from the server on success.
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<Map<String, dynamic>> updateInvoice({
    required String id,
    required Invoice invoice,
    required String token,
  }) async {
    final url = Uri.parse('$_baseUrl/invoices/$id');
    try {
      final response = await http.put(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(invoice.toJson()),
      );

      return _handleResponse(response);
    } on SocketException {
      throw Exception('No Internet connection. Please check your network.');
    }
  }

  /// Deletes an invoice by sending a DELETE request to the /invoices/{id} endpoint.
  /// Requires the invoice [id] and a valid [token].
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<void> deleteInvoice({
    required String id,
    required String token,
  }) async {
    final url = Uri.parse('$_baseUrl/invoices/$id');
    try {
      final response = await http.delete(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return; // Success, no body to return
      } else {
        // --- THE FIX ---
        // Get the error message and throw it as an exception
        final errorMessage = _handleError(response);
        throw Exception(errorMessage);
      }
    } on SocketException {
      throw Exception('No Internet connection. Please check your network.');
    }
  }

  /// Updates the status of an invoice (e.g., mark as paid).
  /// Requires the invoice [id], the new [status], and a valid [token].
  /// Returns the updated invoice data from the server on success.
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<Map<String, dynamic>> updateInvoiceStatus({
    required String id,
    required String status,
    required String token,
  }) async {
    final url = Uri.parse('$_baseUrl/invoices/$id/status');
    try {
      final response = await http.patch(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'status': status}),
      );

      return _handleResponse(response);
    } on SocketException {
      throw Exception('No Internet connection. Please check your network.');
    }
  }

  // --- HELPER METHODS ---

  /// Handles the HTTP response, checking the status code.
  /// Returns the decoded JSON body for successful responses (2xx).
  /// Throws an [Exception] for error status codes.
  Map<String, dynamic> _handleResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      // Success: Decode and return the JSON body
      // For 204 No Content, the body might be empty, so handle that.
      if (response.body.isNotEmpty) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        // Return an empty map for 204 responses
        return {};
      }
    } else {
      // --- THE FIX ---
      // Get the error message and throw it as an exception
      final errorMessage = _handleError(response);
      throw Exception(errorMessage);
    }
  }

  /// A dedicated error handler that returns an error message string.
  /// This allows the calling method to decide how to handle the error.
  String _handleError(http.Response response) {
    if (response.statusCode == 401) {
      return 'Session expired. Please log in again.';
    } else if (response.statusCode == 403) {
      return 'You do not have permission to perform this action.';
    } else if (response.statusCode == 404) {
      return 'Invoice not found.';
    } else if (response.statusCode == 400) {
      final errorData = jsonDecode(response.body) as Map<String, dynamic>?;
      return errorData?['message'] ?? 'Invalid data provided.';
    } else {
      // This "catch-all" handles any other server error codes.
      return 'Server error: ${response.statusCode}. Please try again later.';
    }
  }
}
