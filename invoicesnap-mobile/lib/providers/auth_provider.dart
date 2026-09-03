import 'package:flutter/foundation.dart';
import 'package:invoicesnap/models/user.dart';
import 'package:invoicesnap/services/auth_service.dart';

class AuthProvider with ChangeNotifier {
  final AuthService _authService = AuthService();

  User? _user;
  bool _isAuthenticated = false;
  bool _isLoading = false;
  bool _isCheckingAuth = true;
  String? _errorMessage;

  User? get user => _user;
  bool get isAuthenticated => _isAuthenticated;
  bool get isLoading => _isLoading;
  bool get isCheckingAuth => _isCheckingAuth;
  String? get errorMessage => _errorMessage;

  // --- LOGIN METHOD ---
  Future<void> login(String identifier, String password) async {
    _setLoading(true);
    _errorMessage = null;

    try {
      final user = await _authService.login(
        identifier: identifier,
        password: password,
      );
      _user = user;
      _isAuthenticated = true;
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString();
      _isAuthenticated = false;
      notifyListeners();
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  // --- REGISTER METHOD ---
  Future<void> register({
    required String name,
    required String email,
    required String username,
    required String password,
    required String phone,
  }) async {
    _setLoading(true);
    _errorMessage = null;

    try {
      final user = await _authService.register(
        name: name, // ✅ FIXED: Changed from 'fullName' to 'name'
        email: email,
        username: username,
        password: password,
        phone: phone,
      );

      _user = user;
      _isAuthenticated = true;

      debugPrint('✅ Registration and auto-login successful.');
      notifyListeners();
    } catch (e) {
      debugPrint('❌ AuthProvider registration error: $e');
      _errorMessage = e.toString();
      _isAuthenticated = false;
      notifyListeners();
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  // --- LOGOUT METHOD ---
  Future<void> logout() async {
    await _authService.logout();
    _user = null;
    _isAuthenticated = false;
    _errorMessage = null;
    notifyListeners();
  }

  // --- CHECK AUTH STATUS METHOD ---
  Future<void> checkAuthStatus() async {
    _setLoading(true);

    try {
      final hasToken = await _authService.isAuthenticated();
      if (!hasToken) {
        _isAuthenticated = false;
        _user = null;
        notifyListeners();
        return;
      }

      // A token exists: open straight to the dashboard from the cached
      // profile so returning users are not blocked on the network.
      _isAuthenticated = true;
      try {
        _user = await _authService.getCachedUser();
      } catch (e) {
        debugPrint('Error reading cached user: $e');
        _user = null;
      }
      _isCheckingAuth = false;
      notifyListeners();

      // Refresh the profile in the background and update the dashboard when
      // the network responds (ignored failures keep the cached session).
      _refreshUserInBackground();
    } catch (e) {
      debugPrint('Check auth status error: $e');
      _isAuthenticated = false;
      _user = null;
      notifyListeners();
    } finally {
      _setLoading(false);
      _isCheckingAuth = false;
      notifyListeners();
    }
  }

  Future<void> _refreshUserInBackground() async {
    try {
      final freshUser = await _authService.getCurrentUser(
        timeout: const Duration(seconds: 4),
      );
      if (freshUser.id.isNotEmpty) {
        _user = freshUser;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Background profile refresh failed (offline?): $e');
    }
  }

  // --- CLEAR SESSION METHOD ---
  void clearSession() {
    _user = null;
    _isAuthenticated = false;
    _errorMessage = null;
    notifyListeners();
  }

  // --- UPDATE PROFILE METHOD ---
  Future<void> updateProfile(Map<String, dynamic> updateData) async {
    _setLoading(true);
    _errorMessage = null;

    try {
      final updatedUser = await _authService.updateProfile(updateData);
      _user = updatedUser;
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  // --- HELPER METHODS ---
  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
