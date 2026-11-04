import 'dart:async'; // Added for TimeoutException
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:invoicesnap/models/user.dart';
import 'package:invoicesnap/core/api_config.dart';

class AuthService {
  static const String _tokenKey = 'auth_token';
  static const String _refreshTokenKey = 'refresh_token';
  static const String _userKey = 'user_data';
  static const String _userIdKey = 'user_id';
  String? _token;
  String? _refreshToken;

  // ===================================================================
  // PUBLIC API METHODS
  // ===================================================================

  /// Returns the active backend URL for this build.
  Future<String> getBaseUrl() async {
    return ApiConfig.resolveBaseUrl();
  }

  /// Logs in a user with their identifier (email) and password.
  /// Returns a [User] object on success.
  Future<User> login({
    required String identifier,
    required String password,
  }) async {
    Object? lastNetworkError;
    for (var attempt = 0; attempt < 2; attempt++) {
      // Discover (or, on retry, re-discover) the backend URL so login keeps
      // working when the USB/adb-reverse link drops or the Wi-Fi changes.
      final baseUrl = await ApiConfig.resolveBaseUrl(force: attempt > 0);
      final url = Uri.parse('$baseUrl/api/v1/auth/login');

      debugPrint('--- LOGIN REQUEST (attempt ${attempt + 1}) ---');
      debugPrint('URL: $url');
      debugPrint('Identifier: $identifier');
      debugPrint('------------------------');

      try {
        final response = await http
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'identifier': identifier,
                'password': password,
              }),
            )
            .timeout(const Duration(seconds: 10));

        debugPrint('--- LOGIN RESPONSE ---');
        debugPrint('Status: ${response.statusCode}');
        debugPrint('Body: ${response.body}');
        debugPrint('----------------------');

        if (response.statusCode == 200) {
          final responseData = jsonDecode(response.body);
          final token = responseData['access_token'];

          if (token == null) {
            throw Exception('Login failed. Please try again.');
          }

          final refreshToken = responseData['refresh_token'];
          final userId = responseData['user_id'];

          await _saveAuthData(token, refreshToken, userId);
          _token = token;
          _refreshToken = refreshToken;

          // Load the profile after login, but never let a profile fetch failure
          // undo a successful sign-in: fall back to a cached or minimal user.
          return await _resolveUserAfterLogin(
            userId: userId,
            fallbackIdentifier: identifier,
          );
        } else {
          _handleErrorResponse(response);
          throw Exception('Login failed. Please check your credentials.');
        }
      } on SocketException {
        lastNetworkError =
            Exception('Cannot reach the InvoiceSnap backend. Start it with '
                '"--host 0.0.0.0" so the phone can connect, or over USB run: '
                'adb reverse tcp:8000 tcp:8000');
        debugPrint('Login connection failed (attempt ${attempt + 1}) - '
            're-discovering backend URL and retrying once.');
      } on http.ClientException {
        lastNetworkError =
            Exception('Cannot reach the InvoiceSnap backend. Check that it is '
                'running and that this phone is on the same Wi-Fi, or run: '
                'adb reverse tcp:8000 tcp:8000');
        debugPrint('Connection failed (attempt ${attempt + 1}) - '
            're-discovering backend URL and retrying once.');
      } on TimeoutException {
        lastNetworkError = Exception('Network error. Please try again.');
        debugPrint('Login timed out (attempt ${attempt + 1}) - '
            're-discovering backend URL and retrying once.');
      }
    }
    throw lastNetworkError!;
  }

  /// Loads the signed-in user's profile after a successful login.
  ///
  /// A transient network failure must not block access after the credentials
  /// were accepted, so this falls back to the cached profile and finally to a
  /// minimal user built from the login response.
  Future<User> _resolveUserAfterLogin({
    required String? userId,
    required String fallbackIdentifier,
  }) async {
    try {
      final user = await getCurrentUser();
      await _saveUser(user);
      return user;
    } catch (e) {
      debugPrint('Profile fetch after login failed, using fallback: $e');
    }

    try {
      final cachedUser = await getCachedUser();
      if (cachedUser != null) {
        return cachedUser;
      }
    } catch (e) {
      debugPrint('Cached profile unavailable after login: $e');
    }

    final fallbackUser = User(
      id: userId ?? '',
      fullName: fallbackIdentifier,
      email: fallbackIdentifier,
      phoneNumber: '',
      username: fallbackIdentifier,
    );
    await _saveUser(fallbackUser);
    return fallbackUser;
  }

  /// Registers a new user and automatically logs them in.
  /// Returns a [User] object on success.
  Future<User> register({
    required String name,
    required String email,
    required String username,
    required String password,
    required String phone,
  }) async {
    Object? lastNetworkError;
    for (var attempt = 0; attempt < 2; attempt++) {
      // Discover (or, on retry, re-discover) the backend URL so registration
      // keeps working when the USB/adb-reverse link drops or the Wi-Fi changes.
      final baseUrl = await ApiConfig.resolveBaseUrl(force: attempt > 0);
      final url = Uri.parse('$baseUrl/api/v1/auth/register');

      final requestBody = jsonEncode({
        'name': name,
        'email': email,
        'username': username,
        'password': password,
        'phone': phone,
      });

      debugPrint('--- REGISTER REQUEST (attempt ${attempt + 1}) ---');
      debugPrint('URL: $url');
      debugPrint('Body: $requestBody');
      debugPrint('--------------------------');

      try {
        final response = await http
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: requestBody,
            )
            .timeout(const Duration(seconds: 10));

        debugPrint('--- REGISTER RESPONSE ---');
        debugPrint('Status: ${response.statusCode}');
        debugPrint('Body: ${response.body}');
        debugPrint('--------------------------');

        if (response.statusCode == 201) {
          // Registration was successful, now attempt to log in.
          debugPrint('Registration successful. Attempting auto-login...');
          try {
            return await login(identifier: email, password: password);
          } catch (e) {
            debugPrint('Auto-login after registration failed: $e');
            throw Exception(
              'Account created successfully. Please sign in with your new credentials.',
            );
          }
        } else {
          _handleErrorResponse(response);
          throw Exception('Registration failed. Please try again.');
        }
      } on SocketException {
        lastNetworkError =
            Exception('Cannot reach the InvoiceSnap backend. Start it with '
                '"--host 0.0.0.0" so the phone can connect, or over USB run: '
                'adb reverse tcp:8000 tcp:8000');
        debugPrint('Register connection failed (attempt ${attempt + 1}) - '
            're-discovering backend URL and retrying once.');
      } on http.ClientException {
        lastNetworkError =
            Exception('Cannot reach the InvoiceSnap backend. Check that it is '
                'running and that this phone is on the same Wi-Fi, or run: '
                'adb reverse tcp:8000 tcp:8000');
        debugPrint('Connection failed (attempt ${attempt + 1}) - '
            're-discovering backend URL and retrying once.');
      } on TimeoutException {
        lastNetworkError = Exception('Network error. Please try again.');
        debugPrint('Register timed out (attempt ${attempt + 1}) - '
            're-discovering backend URL and retrying once.');
      }
    }
    throw lastNetworkError!;
  }

  /// Fetches the current user's data from the server using the stored token.
  /// Returns a [User] object on success.
  Future<User> getCurrentUser({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final token = await getToken();
    if (token == null) {
      throw Exception('Please log in again.');
    }

    final baseUrl = await getBaseUrl();
    final url = Uri.parse('$baseUrl/api/v1/auth/me');

    debugPrint('Fetching user from: $url');

    try {
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(timeout);

      debugPrint(
          'User fetch response: ${response.statusCode} - ${response.body}');

      if (response.statusCode == 200) {
        final userData = jsonDecode(response.body);
        final user = User.fromJson(userData);
        await _saveUser(user);
        return user;
      } else if (response.statusCode == 401) {
        final success = await refreshToken();
        if (success) {
          final newToken = await getToken();
          final retryResponse = await http.get(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $newToken',
            },
          ).timeout(timeout);
          if (retryResponse.statusCode == 200) {
            final userData = jsonDecode(retryResponse.body);
            final user = User.fromJson(userData);
            await _saveUser(user);
            return user;
          }
        }
        throw Exception('Session expired. Please log in again.');
      } else {
        throw Exception('Failed to load profile.');
      }
    } catch (e) {
      debugPrint('Failed to fetch user: $e');
      rethrow;
    }
  }

  /// Refreshes the access token using the stored refresh token.
  Future<bool> refreshToken() async {
    final refreshToken = await getRefreshToken();
    final userId = await getUserId();

    if (refreshToken == null || userId == null) return false;

    final baseUrl = await getBaseUrl();
    final url = Uri.parse('$baseUrl/api/v1/auth/refresh');

    debugPrint('--- TOKEN REFRESH REQUEST ---');

    try {
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'refresh_token': refreshToken,
              'user_id': userId,
            }),
          )
          .timeout(const Duration(seconds: 10));

      debugPrint('--- TOKEN REFRESH RESPONSE ---');
      debugPrint('Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final responseData = jsonDecode(response.body);
        final newToken = responseData['access_token'];
        final newRefreshToken = responseData['refresh_token'];

        await _saveAuthData(newToken, newRefreshToken, userId);
        _token = newToken;
        _refreshToken = newRefreshToken;
        return true;
      } else {
        debugPrint('Refresh failed: ${response.body}');
        await logout(); // Clear everything if refresh fails
        return false;
      }
    } catch (e) {
      debugPrint('Refresh Error: $e');
      return false;
    }
  }

  /// Logs out the user by clearing the stored token.
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_refreshTokenKey);
    await prefs.remove(_userKey);
    await prefs.remove(_userIdKey);
    _token = null;
    _refreshToken = null;
    debugPrint('Logged out. Tokens cleared.');
  }

  /// Updates the user's profile information.
  Future<User> updateProfile(Map<String, dynamic> updateData) async {
    final token = await getToken();
    if (token == null) {
      throw Exception('Please log in again.');
    }

    final baseUrl = await getBaseUrl();
    final url = Uri.parse('$baseUrl/api/v1/auth/update-profile');

    debugPrint('Updating profile at: $url');
    debugPrint('Data: $updateData');

    try {
      final response = await http
          .patch(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(updateData),
          )
          .timeout(const Duration(seconds: 10));

      debugPrint(
          'Profile update response: ${response.statusCode} - ${response.body}');

      if (response.statusCode == 200) {
        final userData = jsonDecode(response.body);
        final user = User.fromJson(userData);
        await _saveUser(user);
        return user;
      } else if (response.statusCode == 401) {
        final success = await refreshToken();
        if (success) {
          final newToken = await getToken();
          final retryResponse = await http
              .patch(
                url,
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $newToken',
                },
                body: jsonEncode(updateData),
              )
              .timeout(const Duration(seconds: 10));
          if (retryResponse.statusCode == 200) {
            final userData = jsonDecode(retryResponse.body);
            final user = User.fromJson(userData);
            await _saveUser(user);
            return user;
          }
        }
        throw Exception('Session expired. Please log in again.');
      } else {
        _handleErrorResponse(response);
        throw Exception('Failed to update profile.');
      }
    } catch (e) {
      debugPrint('Failed to update profile: $e');
      rethrow;
    }
  }

  /// Checks if a user is currently authenticated (a token exists).
  Future<bool> isAuthenticated() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  Future<User?> getCachedUser() async {
    final prefs = await SharedPreferences.getInstance();
    final String? userJson = prefs.getString(_userKey);
    if (userJson != null) {
      return User.fromJson(jsonDecode(userJson));
    }
    return null;
  }

  Future<void> _saveUser(User user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(user.toJson()));
  }

  // ===================================================================
  // PRIVATE HELPER METHODS
  // ===================================================================

  /// Handles HTTP error responses and throws a user-friendly exception.
  void _handleErrorResponse(http.Response response) {
    debugPrint('Error response: ${response.statusCode} - ${response.body}');

    try {
      final errorData = jsonDecode(response.body);
      String message = 'An unknown error occurred.';

      if (response.statusCode == 401) {
        message =
            'Invalid credentials. Please check your email/username and password.';
      } else if (response.statusCode == 400 || response.statusCode == 422) {
        message =
            errorData['detail'] ?? errorData['message'] ?? 'Invalid input.';
      } else if (response.statusCode == 409) {
        message = 'User already exists with this email or username.';
      } else if (response.statusCode == 500) {
        message = 'Server error. Please try again later or contact support.';
      } else {
        message = 'Server error: ${response.statusCode}. ${response.body}';
      }
      throw Exception(message);
    } catch (e) {
      // If JSON decoding fails, throw a generic error with the status code.
      throw Exception('An error occurred. Please try again.');
    }
  }

  Future<void> _saveAuthData(
      String token, String refreshToken, String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_refreshTokenKey, refreshToken);
    await prefs.setString(_userIdKey, userId);
  }

  /// Retrieves the authentication token from local storage.
  Future<String?> getToken() async {
    if (_token != null) return _token;

    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_tokenKey);
    return _token;
  }

  Future<String?> getRefreshToken() async {
    if (_refreshToken != null) return _refreshToken;

    final prefs = await SharedPreferences.getInstance();
    _refreshToken = prefs.getString(_refreshTokenKey);
    return _refreshToken;
  }

  Future<String?> getUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_userIdKey);
  }
}
