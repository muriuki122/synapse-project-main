// lib/api/user_api.dart

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:invoicesnap/core/constants.dart';

// --- FIX: Changed class name to follow the UpperCamelCase convention ---
class UserApi {
  // --- CONFIGURATION ---
  // IMPORTANT: Replace with your actual API base URL
  static String get _baseUrl => Constants.baseUrl;

  // --- API ENDPOINTS ---

  /// Fetches the current user's profile data.
  /// Requires a valid [token].
  /// Returns the user data from the server on success.
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<Map<String, dynamic>> getCurrentUser(String token) async {
    final url = Uri.parse('$_baseUrl/users/me');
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
      throw Exception('Network error. Please try again.');
    }
  }

  /// Updates the current user's profile data.
  /// Requires a [userData] map with the fields to update and a valid [token].
  /// Returns the updated user data from the server on success.
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<Map<String, dynamic>> updateProfile({
    required Map<String, dynamic> userData,
    required String token,
  }) async {
    final url = Uri.parse('$_baseUrl/users/me');
    try {
      final response = await http.put(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(userData),
      );

      return _handleResponse(response);
    } on SocketException {
      throw Exception('Network error. Please try again.');
    }
  }

  /// Uploads an image file (e.g., a logo or signature) for the user.
  /// Requires the [imageFile] to upload, the [fieldType] ('logo' or 'signature'),
  /// and a valid [token].
  /// Returns the updated user data (or just the image URL) from the server on success.
  /// Throws an [Exception] with a user-friendly message on failure.
  Future<Map<String, dynamic>> uploadImage({
    required File imageFile,
    required String fieldType, // e.g., 'logo' or 'signature'
    required String token,
  }) async {
    final url = Uri.parse('$_baseUrl/users/me/upload-$fieldType');

    // Create a multipart request
    final request = http.MultipartRequest('POST', url);

    // Add the authorization header
    request.headers.addAll({
      'Authorization': 'Bearer $token',
    });

    // Attach the file to the request
    final imageBytes = await imageFile.readAsBytes();
    final multipartFile = http.MultipartFile.fromBytes(
      'image', // The field name the server expects
      imageBytes,
      filename: '${fieldType}_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    request.files.add(multipartFile);

    try {
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      return _handleResponse(response);
    } on SocketException {
      throw Exception('Network error. Please try again.');
    }
  }

  // --- HELPER METHODS ---

  /// Handles the HTTP response, checking the status code.
  /// Returns the decoded JSON body for successful responses (2xx).
  /// Throws an [Exception] for error status codes.
  Map<String, dynamic> _handleResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      // Success: Decode and return the JSON body
      if (response.body.isNotEmpty) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        // Return an empty map for 204 No Content responses
        return {};
      }
    } else {
      // Get the error message and throw it as an exception
      final errorMessage = _handleError(response);
      throw Exception(errorMessage);
    }
  }

  /// A dedicated error handler that returns an error message string.
  String _handleError(http.Response response) {
    if (response.statusCode == 401) {
      return 'Session expired. Please log in again.';
    } else if (response.statusCode == 403) {
      return 'You do not have permission to perform this action.';
    } else if (response.statusCode == 404) {
      return 'User profile not found.';
    } else if (response.statusCode == 400) {
      final errorData = jsonDecode(response.body) as Map<String, dynamic>?;
      return errorData?['message'] ?? 'Invalid data provided.';
    } else {
      // This "catch-all" handles any other server error codes.
      return 'Server error: ${response.statusCode}. Please try again later.';
    }
  }
}
