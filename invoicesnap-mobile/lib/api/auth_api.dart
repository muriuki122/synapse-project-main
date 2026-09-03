// lib/api/auth_api.dart

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:invoicesnap/core/constants.dart';

class AuthApi {
  // --- CONFIGURATION ---
  // IMPORTANT: Use the correct URL for YOUR local backend

  // For development - connect to your local FastAPI backend
  // Options:
  // 1. For Android Emulator: 'http://10.0.2.2:8000'
  // 2. For iOS Simulator: 'http://localhost:8000'
  // 3. For Physical Device: 'http://<YOUR_PC_IP>:8000'
  static String get _baseUrl => Constants.baseUrl;

  // API prefix from YOUR backend (based on your main.py)
  static const String _apiPrefix = '/api/v1/auth';

  // Full API URL
  static String get _apiUrl => '$_baseUrl$_apiPrefix';

  // --- TEST CONNECTION METHOD ---

  /// Tests connection to YOUR local backend
  /// Returns [true] if connection is successful, [false] otherwise
  static Future<bool> testConnection() async {
    try {
      // Test the endpoint from YOUR main.py
      final response = await http.get(
        Uri.parse('$_baseUrl/test-cors'),
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode == 200) {
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  // --- API ENDPOINTS ---
  // These should match YOUR backend endpoints from main.py

  /// Logs in a user
  /// Throws [Exception] on failure with user-friendly message
  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    // This should match YOUR actual login endpoint
    final url = Uri.parse('$_apiUrl/login');

    try {
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': email,
          'password': password,
        }),
      );

      return _handleResponse(response);
    } on SocketException {
      throw Exception('Cannot connect to backend. Please check:'
          '\n1. Backend is running on port 8000'
          '\n2. For Android Emulator, use: http://10.0.2.2:8000'
          '\n3. For Physical Device, use your PC IP address');
    } catch (e) {
      throw Exception('Login failed: ${e.toString()}');
    }
  }

  /// Registers a new user
  /// Throws [Exception] on failure with user-friendly message
  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String password,
    required String phone,
  }) async {
    // Adjust to match YOUR register endpoint
    final url = Uri.parse('$_apiUrl/register');

    try {
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'name': name,
          'email': email,
          'password': password,
          'phone': phone,
        }),
      );

      return _handleResponse(response);
    } on SocketException {
      throw Exception(
          'Cannot connect to backend. Please check your network connection.');
    } catch (e) {
      throw Exception('Registration failed: ${e.toString()}');
    }
  }

  /// Fetches current user data
  /// Requires a valid [token]
  /// Throws [Exception] on failure
  Future<Map<String, dynamic>> getCurrentUser(String token) async {
    final url = Uri.parse('$_apiUrl/me');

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
      throw Exception('No internet connection');
    } catch (e) {
      throw Exception('Failed to fetch user data: ${e.toString()}');
    }
  }

  /// Creates a test user (matches your FastAPI endpoint in main.py)
  Future<Map<String, dynamic>> createTestUser({
    String email = "test@example.com",
  }) async {
    final url = Uri.parse('$_baseUrl/create-test-user/');

    try {
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': email,
        }),
      );

      return _handleResponse(response);
    } on SocketException {
      throw Exception('Cannot connect to backend');
    } catch (e) {
      throw Exception('Failed to create test user: ${e.toString()}');
    }
  }

  // --- HELPER METHOD ---

  /// Handles HTTP response and throws appropriate exceptions
  Map<String, dynamic> _handleResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      // Success: Decode and return JSON
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else if (response.statusCode == 401) {
      throw Exception('Invalid credentials. Please log in again.');
    } else if (response.statusCode == 400) {
      // Try to parse error message from server
      try {
        final errorData = jsonDecode(response.body) as Map<String, dynamic>?;
        final message =
            errorData?['message'] ?? errorData?['detail'] ?? 'Invalid input.';
        throw Exception(message);
      } catch (_) {
        throw Exception('Invalid input. Please check your data.');
      }
    } else if (response.statusCode == 404) {
      throw Exception('Server endpoint not found. Please check configuration.');
    } else if (response.statusCode == 500) {
      throw Exception('Server error. Please try again later.');
    } else {
      throw Exception('Server returned error ${response.statusCode}');
    }
  }
}
