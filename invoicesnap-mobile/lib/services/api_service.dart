import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;
import 'package:invoicesnap/core/api_config.dart';

class ApiService {
  // --- CONFIGURABLE BASE URL ---
  // IMPORTANT: For physical device, you need to use your computer's actual IP address
  // To find it: Run 'ipconfig' (Windows) or 'ifconfig' (Mac/Linux) in terminal
  // Look for IPv4 Address on your WiFi/Ethernet adapter
  // Example: 'http://192.168.0.101:8000' (replace with YOUR IP)
  static String get _baseUrl => ApiConfig.baseUrl;

  // --- REGISTRATION METHOD (Corrected) ---
  static Future<Map<String, dynamic>> register({
    required String name, // Added missing fields
    required String email,
    required String username,
    required String password,
    required String phone,
  }) async {
    // The full, correct URL is now built here
    final url = Uri.parse('$_baseUrl/api/v1/auth/register');
    developer.log('--- REGISTER REQUEST ---');
    developer.log('URL: $url', name: 'ApiService');
    final body = json.encode({
      'name': name,
      'email': email,
      'username': username,
      'password': password,
      'phone': phone,
    });
    developer.log('Body: $body', name: 'ApiService');

    try {
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 10));

      developer.log('--- REGISTER RESPONSE ---');
      developer.log('Status: ${response.statusCode}', name: 'ApiService');
      developer.log('Body: ${response.body}', name: 'ApiService');

      if (response.statusCode == 201) {
        // 201 is the correct code for "Created"
        return {'success': true, 'data': json.decode(response.body)};
      } else {
        final errorBody = json.decode(response.body);
        return {
          'success': false,
          'error': errorBody['detail'] ?? 'Registration failed.'
        };
      }
    } catch (e) {
      developer.log('Error: $e', name: 'ApiService');
      return {'success': false, 'error': 'Network error. Please try again.'};
    }
  }

  // --- LOGIN METHOD (Also Corrected) ---
  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final url = Uri.parse('$_baseUrl/api/v1/auth/login');
    developer.log('--- LOGIN REQUEST ---');
    developer.log('URL: $url', name: 'ApiService');
    final body = json.encode({
      'email': email,
      'password': password,
    });
    developer.log('Body: $body', name: 'ApiService');

    try {
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 10));

      developer.log('--- LOGIN RESPONSE ---');
      developer.log('Status: ${response.statusCode}', name: 'ApiService');
      developer.log('Body: ${response.body}', name: 'ApiService');

      if (response.statusCode == 200) {
        return {'success': true, 'data': json.decode(response.body)};
      } else {
        final errorBody = json.decode(response.body);
        return {
          'success': false,
          'error': errorBody['detail'] ?? 'Login failed.'
        };
      }
    } catch (e) {
      developer.log('Error: $e', name: 'ApiService');
      return {'success': false, 'error': 'Network error. Please try again.'};
    }
  }
}
