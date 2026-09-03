import 'package:flutter/material.dart';

/// Central brand palette for InvoiceSnap.
///
/// Professional blue is the primary action/brand colour, with emerald green
/// used for success/send states and subtle tints for surfaces. Neutral ink
/// tones keep text and layout calm and readable.
class AppColors {
  AppColors._();

  /// Primary brand color - professional blue (Blue 600).
  static const Color primary = Color(0xFF2563EB);

  /// Deeper blue for gradients, pressed states and dark accents (Blue 700).
  static const Color primaryDark = Color(0xFF1D4ED8);

  /// Deepest blue used at the top of hero gradients (Blue 900).
  static const Color deepBlue = Color(0xFF1E3A8A);

  /// Soft blue tint for selected surfaces (Blue 100).
  static const Color primaryLight = Color(0xFFDBEAFE);

  /// Emerald green accent for success / sent / active states (Emerald 500).
  static const Color accentGreen = Color(0xFF10B981);

  /// Stronger green for text/icon contrast on light surfaces (Emerald 600).
  static const Color accentGreenDark = Color(0xFF059669);

  /// Semantic success green (Green 600).
  static const Color success = Color(0xFF16A34A);

  /// Semantic warning amber (Amber 600).
  static const Color warning = Color(0xFFD97706);

  /// Semantic error red (Red 600).
  static const Color error = Color(0xFFDC2626);

  /// Neutral ink used for headings and primary text (Slate 900).
  static const Color ink = Color(0xFF0F172A);

  /// Softer ink for secondary text (Slate 700/800).
  static const Color inkSoft = Color(0xFF1E293B);

  /// App background (Slate 50).
  static const Color background = Color(0xFFF8FAFC);

  /// Card / surface background.
  static const Color surface = Colors.white;

  /// Hairline borders on cards and inputs (Slate 200).
  static const Color border = Color(0xFFE2E8F0);

  /// Fill for inputs and quiet surfaces (Slate 100).
  static const Color surfaceMuted = Color(0xFFF1F5F9);
}
