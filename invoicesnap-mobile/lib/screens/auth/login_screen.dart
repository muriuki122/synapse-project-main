import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:invoicesnap/core/app_colors.dart';
import 'package:invoicesnap/providers/auth_provider.dart';
import 'package:invoicesnap/screens/auth/register_screen.dart';
import 'package:invoicesnap/utils/validators.dart' as auth_validators;
import 'package:invoicesnap/widgets/auth/auth_shell.dart';
import 'package:provider/provider.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  LoginScreenState createState() => LoginScreenState();
}

class LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (authProvider.isLoading) return;

    HapticFeedback.lightImpact();

    try {
      await authProvider.login(
        _emailController.text.trim(),
        _passwordController.text,
      );

      if (authProvider.isAuthenticated && mounted) {
        // AuthWrapper switches to the dashboard as soon as the auth state
        // changes, so we only need to unwind any pushed routes here.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      debugPrint('Login failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final errorMessage = authProvider.errorMessage;

    return AuthShell(
      cardBuilder: (context, compact) => AuthCard(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthCardHeader(
                title: compact ? 'Welcome Back' : 'InvoiceSnap',
                subtitle: compact
                    ? 'Sign in to your invoicing workspace.'
                    : 'Professional Invoicing. Evolved.',
                showLogo: !compact,
              ),
              SizedBox(height: compact ? 22 : 32),
              if (errorMessage != null) ...[
                AuthErrorBanner(
                  message: errorMessage,
                  onDismiss: authProvider.clearError,
                ),
                SizedBox(height: compact ? 14 : 20),
              ],
              AuthTextField(
                controller: _emailController,
                label: 'Email Address',
                hint: 'jane@company.com',
                icon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                validator: auth_validators.Validators.validateEmail,
              ),
              SizedBox(height: compact ? 16 : 22),
              AuthTextField(
                controller: _passwordController,
                label: 'Password',
                hint: 'Enter your password',
                icon: Icons.lock_outline_rounded,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                isPassword: true,
                obscureText: _obscurePassword,
                onToggleVisibility: () => setState(
                  () => _obscurePassword = !_obscurePassword,
                ),
                validator: auth_validators.Validators.validatePassword,
                onFieldSubmitted: (_) => _login(),
              ),
              SizedBox(height: compact ? 20 : 28),
              AuthPrimaryButton(
                label: 'Sign In to Workspace',
                icon: Icons.login_rounded,
                isLoading: authProvider.isLoading,
                onPressed: _login,
              ),
              SizedBox(height: compact ? 16 : 24),
              const Divider(height: 1, color: Color(0xFFE7EEF7)),
              SizedBox(height: compact ? 12 : 18),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 2,
                runSpacing: 2,
                children: [
                  Text(
                    'Need a workspace?',
                    style: GoogleFonts.inter(
                      color: const Color(0xFF52677E),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const RegisterScreen(),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Create Account',
                      style: GoogleFonts.inter(
                        color: AppColors.primary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
