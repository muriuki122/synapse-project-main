import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:invoicesnap/core/app_colors.dart';
import 'package:invoicesnap/providers/auth_provider.dart';
import 'package:invoicesnap/utils/validators.dart' as auth_validators;
import 'package:invoicesnap/widgets/auth/auth_shell.dart';
import 'package:provider/provider.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  RegisterScreenState createState() => RegisterScreenState();
}

class RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _usernameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _usernameController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    HapticFeedback.lightImpact();

    try {
      await authProvider.register(
        name: _nameController.text.trim(),
        email: _emailController.text.trim(),
        username: _usernameController.text.trim(),
        password: _passwordController.text,
        phone: _phoneController.text.trim(),
      );

      if (authProvider.isAuthenticated && mounted) {
        // AuthWrapper now shows the dashboard on the first route as soon as
        // the auth state changes; unwind the pushed register route to reveal it.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      final errorMsg = e.toString().toLowerCase();
      debugPrint('Registration failed: $e');

      // EXCLUSIVELY detect "already exists" to show the premium helper dialog
      if (errorMsg.contains('already exists') ||
          errorMsg.contains('already taken') ||
          errorMsg.contains('conflict')) {
        if (mounted) {
          _showAccountExistsDialog(_emailController.text.trim());
        }
      }
    }
  }

  void _showAccountExistsDialog(String email) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            const Icon(
              Icons.info_outline_rounded,
              color: AppColors.primary,
              size: 28,
            ),
            const SizedBox(width: 12),
            Text(
              'Account Exists',
              style: GoogleFonts.outfit(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          'A workspace is already associated with $email. Would you like to sign in instead?',
          style: GoogleFonts.inter(
            color: const Color(0xFF475569),
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: const Color(0xFF94A3B8),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
            child: Text(
              'Login Now',
              style: GoogleFonts.inter(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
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
                title: 'Create Workspace',
                subtitle: 'Set up your professional invoicing workspace.',
                showLogo: !compact,
              ),
              SizedBox(height: compact ? 20 : 28),
              if (errorMessage != null) ...[
                AuthErrorBanner(
                  message: errorMessage,
                  onDismiss: authProvider.clearError,
                ),
                SizedBox(height: compact ? 14 : 18),
              ],
              LayoutBuilder(
                builder: (context, fieldConstraints) {
                  final twoColumn = compact && fieldConstraints.maxWidth >= 300;
                  final fieldGap = compact ? 12.0 : 18.0;
                  final fieldWidth = twoColumn
                      ? (fieldConstraints.maxWidth - fieldGap) / 2
                      : fieldConstraints.maxWidth;

                  final identityFields = <Widget>[
                    AuthTextField(
                      controller: _nameController,
                      label: 'Full Name',
                      hint: compact ? 'Full name' : 'John Doe',
                      icon: Icons.person_outline_rounded,
                      keyboardType: TextInputType.name,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      autofillHints: const [AutofillHints.name],
                      validator: auth_validators.Validators.validateName,
                    ),
                    AuthTextField(
                      controller: _usernameController,
                      label: 'Username',
                      hint: 'johndoe',
                      icon: Icons.alternate_email_rounded,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.newUsername],
                      validator: (value) => (value?.trim().length ?? 0) < 3
                          ? 'Username must be at least 3 characters'
                          : null,
                    ),
                    AuthTextField(
                      controller: _emailController,
                      label: 'Work Email',
                      hint: compact ? 'Email' : 'john@company.com',
                      icon: Icons.mail_outline_rounded,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      validator: auth_validators.Validators.validateEmail,
                    ),
                    AuthTextField(
                      controller: _phoneController,
                      label: 'Phone Number',
                      hint: compact ? 'Phone' : '+254 712 345 678',
                      icon: Icons.phone_outlined,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      validator: auth_validators.Validators.validatePhone,
                    ),
                  ];

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: fieldGap,
                        runSpacing: fieldGap,
                        children: [
                          for (final field in identityFields)
                            SizedBox(width: fieldWidth, child: field),
                        ],
                      ),
                      SizedBox(height: fieldGap),
                    ],
                  );
                },
              ),
              AuthTextField(
                controller: _passwordController,
                label: 'Password',
                hint: 'Create a secure password',
                icon: Icons.lock_outline_rounded,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                isPassword: true,
                obscureText: _obscurePassword,
                onToggleVisibility: () => setState(
                  () => _obscurePassword = !_obscurePassword,
                ),
                validator: auth_validators.Validators.validatePassword,
              ),
              SizedBox(height: compact ? 12 : 18),
              AuthTextField(
                controller: _confirmPasswordController,
                label: 'Confirm Password',
                hint: 'Re-enter your password',
                icon: Icons.verified_user_outlined,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                isPassword: true,
                obscureText: _obscureConfirmPassword,
                onToggleVisibility: () => setState(
                  () => _obscureConfirmPassword = !_obscureConfirmPassword,
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please confirm your password';
                  }
                  if (value != _passwordController.text) {
                    return 'Passwords do not match';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _register(),
              ),
              SizedBox(height: compact ? 20 : 28),
              AuthPrimaryButton(
                label: 'Create Workspace',
                icon: Icons.rocket_launch_rounded,
                isLoading: authProvider.isLoading,
                onPressed: _register,
              ),
              SizedBox(height: compact ? 16 : 22),
              const Divider(height: 1, color: Color(0xFFE7EEF7)),
              SizedBox(height: compact ? 12 : 16),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 2,
                runSpacing: 2,
                children: [
                  Text(
                    'Already have a workspace?',
                    style: GoogleFonts.inter(
                      color: const Color(0xFF52677E),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Sign In',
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
