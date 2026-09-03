import 'package:flutter/material.dart';
import 'package:invoicesnap/models/user.dart';

class UserProvider with ChangeNotifier {
  User? _user;
  final bool _isLoading = false; // Fixed: Made field final
  String? _errorMessage;

  User? get user => _user;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  void setUser(User user) {
    _user = user;
    notifyListeners();
  }

  void clearUser() {
    _user = null;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
