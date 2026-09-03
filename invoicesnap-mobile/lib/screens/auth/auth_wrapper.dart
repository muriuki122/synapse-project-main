// --- FIX: ADD ALL NECESSARY IMPORTS ---
import 'package:flutter/material.dart'; // For StatefulWidget, State, Widget, BuildContext, etc.
import 'package:provider/provider.dart'; // For the Consumer widget

// Import your providers and screens
import 'package:invoicesnap/providers/auth_provider.dart';
import 'package:invoicesnap/screens/auth/login_screen.dart';
import 'package:invoicesnap/screens/dashboard/dashboard_screen.dart';

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  @override
  void initState() {
    super.initState();
    // Call checkAuthStatus when the widget is first created
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Provider.of<AuthProvider>(context, listen: false).checkAuthStatus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AuthProvider>(
      builder: (context, authProvider, child) {
        // Only show a full-screen loader during the initial startup check.
        // Login/registration keep their forms visible with inline progress
        // so the screen never flashes to a blank loader mid-submit.
        if (authProvider.isCheckingAuth) {
          return _buildStartupLoader();
        }

        // If authenticated with a valid token, go straight to the dashboard.
        if (authProvider.isAuthenticated && authProvider.user != null) {
          return const DashboardScreen();
        }

        // NOT authenticated - show the login screen (which links to
        // registration).
        return const LoginScreen();
      },
    );
  }

  Widget _buildStartupLoader() {
    // Plain background while the stored session is loaded - no logo or
    // spinner, so the app jumps straight to the dashboard for logged-in users.
    return const Scaffold(
      backgroundColor: Color(0xFFF8FAFC),
      body: SizedBox.shrink(),
    );
  }
}
