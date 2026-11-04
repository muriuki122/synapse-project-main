import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:invoicesnap/core/app_colors.dart';

typedef AuthCardBuilder = Widget Function(BuildContext context, bool compact);

class AuthShell extends StatelessWidget {
  const AuthShell({super.key, required this.cardBuilder});

  final AuthCardBuilder cardBuilder;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final height = size.height;
    final compact = width < 980;
    final phone = width < 600;
    final densePhone = phone && height < 760;
    final leftInset = phone
        ? (width * 0.045).clamp(14.0, 20.0).toDouble()
        : (width * 0.06).clamp(24.0, 112.0).toDouble();
    final rightInset =
        compact ? leftInset : (width * 0.03).clamp(20.0, 58.0).toDouble();
    final contentGap = (width * 0.045).clamp(32.0, 82.0).toDouble();
    final topInset = densePhone ? 10.0 : (phone ? 14.0 : 22.0);
    final bottomInset = densePhone ? 14.0 : (phone ? 18.0 : 32.0);
    final shellGap = densePhone ? 12.0 : (phone ? 16.0 : 22.0);

    return Scaffold(
      backgroundColor: const Color(0xFFEFF6FF),
      body: Stack(
        children: [
          const Positioned.fill(child: _AuthBackdrop()),
          SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                  child: compact
                      ? LayoutBuilder(
                          builder: (context, viewport) {
                            final minHeight =
                                (viewport.maxHeight - topInset - bottomInset)
                                    .clamp(0.0, double.infinity);
                            return SingleChildScrollView(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              physics: const BouncingScrollPhysics(),
                              padding: EdgeInsets.fromLTRB(
                                leftInset,
                                topInset,
                                rightInset,
                                bottomInset,
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: minHeight,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _CompactHeader(dense: densePhone),
                                    SizedBox(height: shellGap),
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: phone ? 500 : 540,
                                      ),
                                      child: cardBuilder(context, true),
                                    ),
                                    SizedBox(height: shellGap),
                                    const _TrustFooter(),
                                  ],
                                ),
                              ),
                            );
                          },
                        )
                      : Padding(
                          padding: EdgeInsets.fromLTRB(
                            leftInset,
                            28,
                            rightInset,
                            24,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Expanded(
                                child: SingleChildScrollView(
                                  physics: BouncingScrollPhysics(),
                                  child: Align(
                                    alignment: Alignment.topLeft,
                                    child: _ShowcasePanel(),
                                  ),
                                ),
                              ),
                              SizedBox(width: contentGap),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 48),
                                  child: Align(
                                    alignment: Alignment.center,
                                    child: SingleChildScrollView(
                                      physics: const BouncingScrollPhysics(),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 820,
                                        ),
                                        child: cardBuilder(context, false),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                if (!compact)
                  Positioned(
                    right: rightInset + 12,
                    bottom: 10,
                    child: const _TrustFooter(onDark: true),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AuthCard extends StatelessWidget {
  const AuthCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final phone = width < 600;
    final narrow = width < 430;
    final horizontal = (width * 0.025).clamp(24.0, 44.0).toDouble();
    final vertical = (width * 0.019).clamp(24.0, 34.0).toDouble();
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: phone ? 18 : (narrow ? 22 : horizontal),
        vertical:
            phone ? (size.height < 760 ? 18 : 22) : (narrow ? 24 : vertical),
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(phone ? 24 : 30),
        border: Border.all(color: Colors.white.withValues(alpha: 0.92)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0A3C78).withValues(alpha: 0.16),
            blurRadius: 56,
            offset: const Offset(0, 24),
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.65),
            blurRadius: 18,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: child,
    );
  }
}

class AuthCardHeader extends StatelessWidget {
  const AuthCardHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.showLogo = true,
  });

  final String title;
  final String subtitle;
  final bool showLogo;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < 600;
    final logoSize =
        phone ? 64.0 : (width * 0.0645).clamp(70.0, 112.0).toDouble();
    final titleSize =
        phone ? 26.0 : (width * 0.024).clamp(29.0, 42.0).toDouble();
    final subtitleSize =
        phone ? 12.5 : (width * 0.0107).clamp(12.5, 18.0).toDouble();

    return Column(
      children: [
        if (showLogo) ...[
          Container(
            width: logoSize,
            height: logoSize,
            padding: EdgeInsets.all(logoSize * 0.10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(logoSize * 0.26),
              border: Border.all(color: const Color(0xFFE6F0FB)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.10),
                  blurRadius: 26,
                  offset: const Offset(0, 11),
                ),
              ],
            ),
            child: Image.asset(
              'assets/images/logo.png',
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => Icon(
                Icons.receipt_long_rounded,
                color: AppColors.primary,
                size: logoSize * 0.46,
              ),
            ),
          ),
          SizedBox(height: (width * 0.0125).clamp(17.0, 22.0).toDouble()),
        ],
        Text(
          title,
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            color: const Color(0xFF082F63),
            fontSize: titleSize,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            color: const Color(0xFF64748B),
            fontSize: subtitleSize,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

class AuthTextField extends StatelessWidget {
  const AuthTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.isPassword = false,
    this.obscureText = false,
    this.onToggleVisibility,
    this.onFieldSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final bool isPassword;
  final bool obscureText;
  final VoidCallback? onToggleVisibility;
  final ValueChanged<String>? onFieldSubmitted;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final labelSize = (width * 0.0107).clamp(12.5, 18.0).toDouble();
    final fieldSize = (width * 0.0113).clamp(14.0, 19.0).toDouble();
    final verticalPadding = (width * 0.011).clamp(12.0, 18.0).toDouble();
    final iconSize = (width * 0.0126).clamp(19.0, 22.0).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            color: const Color(0xFF0B2B4D),
            fontSize: labelSize,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 9),
        TextFormField(
          controller: controller,
          validator: validator,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          textCapitalization: textCapitalization,
          autofillHints: autofillHints,
          obscureText: obscureText,
          onFieldSubmitted: onFieldSubmitted,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          style: GoogleFonts.inter(
            color: const Color(0xFF182B44),
            fontSize: fieldSize,
            fontWeight: FontWeight.w500,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.inter(
              color: const Color(0xFF98A8BA),
              fontSize: fieldSize - 1,
              fontWeight: FontWeight.w400,
            ),
            prefixIcon: Icon(
              icon,
              color: const Color(0xFF6F8197),
              size: iconSize,
            ),
            suffixIcon: isPassword
                ? IconButton(
                    tooltip: obscureText ? 'Show password' : 'Hide password',
                    onPressed: onToggleVisibility,
                    icon: Icon(
                      obscureText
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: const Color(0xFF6F8197),
                      size: iconSize,
                    ),
                  )
                : null,
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.62),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: verticalPadding,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFD3E0ED)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(
                color: AppColors.primary,
                width: 1.6,
              ),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFFCA5A5)),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(
                color: Color(0xFFDC2626),
                width: 1.6,
              ),
            ),
            errorStyle: GoogleFonts.inter(
              color: const Color(0xFFB91C1C),
              fontSize: 11.5,
            ),
          ),
        ),
      ],
    );
  }
}

class AuthPrimaryButton extends StatelessWidget {
  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final buttonHeight = (width * 0.04).clamp(50.0, 68.0).toDouble();
    final labelSize = (width * 0.012).clamp(14.5, 20.0).toDouble();
    final iconSize = (width * 0.013).clamp(18.0, 22.0).toDouble();

    return Container(
      width: double.infinity,
      height: buttonHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2563EB).withValues(alpha: 0.25),
            blurRadius: 22,
            offset: const Offset(0, 11),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.72),
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: isLoading
              ? Row(
                  key: const ValueKey('loading'),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Please wait...',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                )
              : Row(
                  key: const ValueKey('ready'),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: iconSize),
                    const SizedBox(width: 10),
                    Text(
                      label,
                      style: GoogleFonts.inter(
                        fontSize: labelSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({
    super.key,
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4F4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFDC2626),
            size: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.inter(
                color: const Color(0xFF991B1B),
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: onDismiss,
            icon: const Icon(
              Icons.close_rounded,
              color: Color(0xFFB91C1C),
              size: 17,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShowcasePanel extends StatelessWidget {
  const _ShowcasePanel();

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final indent = (width * 0.035).clamp(20.0, 60.0).toDouble();
    final kickerSize = (width * 0.018).clamp(22.0, 31.0).toDouble();
    final headlineSize = (width * 0.031).clamp(36.0, 53.0).toDouble();
    final easeSize = (width * 0.032).clamp(38.0, 55.0).toDouble();
    final bodySize = (width * 0.012).clamp(14.5, 20.0).toDouble();
    final brandGap = (width * 0.035).clamp(36.0, 64.0).toDouble();
    final copyWidth = (width * 0.32).clamp(360.0, 540.0).toDouble();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 650),
      child: Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            const _BrandLockup(),
            SizedBox(height: brandGap),
            Padding(
              padding: EdgeInsets.only(left: indent),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Create • Send • Track',
                    style: GoogleFonts.outfit(
                      color: const Color(0xFF0B3A70),
                      fontSize: kickerSize,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 10,
                    runSpacing: 3,
                    children: [
                      Text(
                        'Invoices with',
                        style: GoogleFonts.outfit(
                          color: const Color(0xFF0B3A70),
                          fontSize: headlineSize,
                          fontWeight: FontWeight.w900,
                          height: 1.02,
                          letterSpacing: -1.5,
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ease',
                            style: GoogleFonts.outfit(
                              color: AppColors.primary,
                              fontSize: easeSize,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                              letterSpacing: -1.5,
                            ),
                          ),
                          SizedBox(
                            width: easeSize * 1.9,
                            height: 10,
                            child: CustomPaint(
                              painter: _CurvedUnderlinePainter(),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: copyWidth),
                    child: Text(
                      'A smart and reliable invoicing solution for modern businesses.',
                      style: GoogleFonts.inter(
                        color: const Color(0xFF243B55),
                        fontSize: bodySize,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const _FeatureRow(
                    icon: Icons.bolt_rounded,
                    text: 'Generate professional invoices',
                  ),
                  const SizedBox(height: 16),
                  const _FeatureRow(
                    icon: Icons.bar_chart_rounded,
                    text: 'Track sales and payments',
                  ),
                  const SizedBox(height: 16),
                  const _FeatureRow(
                    icon: Icons.verified_user_rounded,
                    text: 'Stay compliant with eTIMS & KRA',
                    tint: Color(0xFF16A085),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CurvedUnderlinePainter extends CustomPainter {
  const _CurvedUnderlinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(2, 3)
      ..cubicTo(
        size.width * 0.30,
        size.height * 0.74,
        size.width * 0.66,
        size.height * 0.74,
        size.width - 4,
        1,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BrandLockup extends StatelessWidget {
  const _BrandLockup();

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final logoSize = (width * 0.063).clamp(68.0, 108.0).toDouble();
    final wordmarkSize = (width * 0.0215).clamp(27.0, 36.0).toDouble();
    final taglineSize = (width * 0.0081).clamp(11.0, 13.5).toDouble();
    final gap = (width * 0.0108).clamp(12.0, 18.0).toDouble();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: logoSize,
          height: logoSize,
          padding: EdgeInsets.all(logoSize * 0.11),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(logoSize * 0.27),
            border: Border.all(color: Colors.white),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0B3A70).withValues(alpha: 0.12),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Image.asset(
            'assets/images/logo.png',
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => Icon(
              Icons.receipt_long_rounded,
              color: AppColors.primary,
              size: logoSize * 0.51,
            ),
          ),
        ),
        SizedBox(width: gap),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'InvoiceSnap',
              style: GoogleFonts.outfit(
                color: const Color(0xFF06356B),
                fontSize: wordmarkSize,
                fontWeight: FontWeight.w900,
                letterSpacing: -1.2,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              'Professional Invoicing. Evolved.',
              style: GoogleFonts.inter(
                color: const Color(0xFF334D69),
                fontSize: taglineSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CompactHeader extends StatelessWidget {
  const _CompactHeader({this.dense = false});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final logoSize = dense ? 46.0 : 52.0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: logoSize,
          height: logoSize,
          padding: EdgeInsets.all(dense ? 6 : 7),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(dense ? 14 : 16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0B3A70).withValues(alpha: 0.12),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Image.asset(
            'assets/images/logo.png',
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Icon(
              Icons.receipt_long_rounded,
              color: AppColors.primary,
              size: 30,
            ),
          ),
        ),
        SizedBox(width: dense ? 11 : 13),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'InvoiceSnap',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  color: const Color(0xFF06356B),
                  fontSize: dense ? 21 : 24,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.8,
                ),
              ),
              Text(
                'Professional Invoicing. Evolved.',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  color: const Color(0xFF52677E),
                  fontSize: dense ? 10 : 10.8,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.text,
    this.tint = const Color(0xFF1677D2),
  });

  final IconData icon;
  final String text;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final circleSize = (width * 0.0225).clamp(30.0, 38.0).toDouble();
    final textSize = (width * 0.012).clamp(14.5, 20.0).toDouble();
    final gap = (width * 0.009).clamp(12.0, 15.0).toDouble();

    return Row(
      children: [
        Container(
          width: circleSize,
          height: circleSize,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.12),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.75)),
          ),
          child: Icon(icon, color: tint, size: circleSize * 0.53),
        ),
        SizedBox(width: gap),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.inter(
              color: const Color(0xFF243B55),
              fontSize: textSize,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _TrustFooter extends StatelessWidget {
  const _TrustFooter({this.onDark = false});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: onDark ? 0.10 : 0.54),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: Colors.white.withValues(alpha: onDark ? 0.22 : 0.72),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.verified_user_outlined,
            color: onDark ? Colors.white : const Color(0xFF0F5FAC),
            size: 18,
          ),
          const SizedBox(width: 8),
          Text(
            'Secure  •  Reliable  •  Compliant',
            style: GoogleFonts.inter(
              color: onDark ? Colors.white : const Color(0xFF163A60),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _AuthBackdrop extends StatelessWidget {
  const _AuthBackdrop();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final containBackdrop = constraints.maxWidth < 980;
        final showDeskScene = constraints.maxWidth >= 980;
        final deskWidth = constraints.maxWidth * 0.56;
        return Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFF9FCFF),
                    Color(0xFFEDF6FF),
                    Color(0xFFF7FBFF),
                  ],
                ),
              ),
            ),
            Opacity(
              opacity: 0.42,
              child: Image.asset(
                'assets/images/auth_office_backdrop.jpg',
                // Preserve the complete landscape artwork on portrait
                // phones instead of filling the screen and cropping it.
                fit: containBackdrop ? BoxFit.contain : BoxFit.cover,
                alignment: Alignment.center,
              ),
            ),
            const CustomPaint(painter: _AuthBackdropPainter()),
            if (showDeskScene)
              Positioned(
                left: 0,
                bottom: 0,
                width: deskWidth,
                height: deskWidth * (406 / 920),
                child: IgnorePointer(
                  child: Image.asset(
                    'assets/images/auth_desk.png',
                    fit: BoxFit.fill,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AuthBackdropPainter extends CustomPainter {
  const _AuthBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    _paintLeftWash(canvas, size);
    _paintCornerRibbons(canvas, size);
    _paintBottomWave(canvas, size);
    _paintSoftGlows(canvas, size);
  }

  void _paintLeftWash(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, 0, size.width * 0.76, size.height);
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xF7FFFFFF),
          Color(0xE8FFFFFF),
          Color(0x00FFFFFF),
        ],
        stops: [0, 0.58, 1],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  void _paintCornerRibbons(Canvas canvas, Size size) {
    final tealRibbon = Path()
      ..moveTo(size.width * 0.68, 0)
      ..cubicTo(
        size.width * 0.76,
        size.height * 0.075,
        size.width * 0.87,
        size.height * 0.075,
        size.width * 1.02,
        0,
      )
      ..close();
    final tealPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF21C7B5), Color(0xFF0C9F91)],
      ).createShader(
        Rect.fromLTWH(
          size.width * 0.68,
          0,
          size.width * 0.34,
          size.height * 0.09,
        ),
      );
    canvas.drawPath(tealRibbon, tealPaint);

    final blueRibbon = Path()
      ..moveTo(size.width * 0.84, 0)
      ..cubicTo(
        size.width * 0.93,
        size.height * 0.065,
        size.width,
        size.height * 0.085,
        size.width,
        size.height * 0.17,
      )
      ..lineTo(size.width, 0)
      ..close();
    final bluePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [Color(0xFF0B5BD3), Color(0xFF3A8DF1)],
      ).createShader(
        Rect.fromLTWH(
          size.width * 0.84,
          0,
          size.width * 0.16,
          size.height * 0.17,
        ),
      );
    canvas.drawPath(blueRibbon, bluePaint);
  }

  void _paintBottomWave(Canvas canvas, Size size) {
    final wave = Path()
      ..moveTo(size.width * 0.52, size.height * 1.03)
      ..cubicTo(
        size.width * 0.63,
        size.height * 0.91,
        size.width * 0.79,
        size.height * 0.92,
        size.width * 1.02,
        size.height * 0.94,
      )
      ..lineTo(size.width * 1.02, size.height * 1.03)
      ..close();
    final wavePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0B5BD3), Color(0xFF1779E6)],
      ).createShader(
        Rect.fromLTWH(
          size.width * 0.52,
          size.height * 0.91,
          size.width * 0.5,
          size.height * 0.12,
        ),
      );
    canvas.drawPath(wave, wavePaint);

    final accentEdge = Path()
      ..moveTo(size.width * 0.58, size.height * 0.995)
      ..cubicTo(
        size.width * 0.70,
        size.height * 0.945,
        size.width * 0.87,
        size.height * 0.952,
        size.width * 1.02,
        size.height * 0.982,
      );
    final edgePaint = Paint()
      ..color = const Color(0xFF21C7B5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(accentEdge, edgePaint);
  }

  void _paintSoftGlows(Canvas canvas, Size size) {
    final tealGlow = Paint()
      ..color = const Color(0xFF21C7B5).withValues(alpha: 0.12)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 46);
    canvas.drawCircle(
      Offset(size.width * 0.90, size.height * 0.02),
      size.width * 0.12,
      tealGlow,
    );

    final blueGlow = Paint()
      ..color = const Color(0xFF2D8CF0).withValues(alpha: 0.10)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 52);
    canvas.drawCircle(
      Offset(size.width * 0.83, size.height * 0.55),
      size.width * 0.16,
      blueGlow,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
