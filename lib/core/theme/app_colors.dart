import 'package:material_ui/material_ui.dart';

/// Mizan Design System color tokens — refined fintech palette with strong WCAG contrast.
class AppColors {
  const AppColors._();

  // Brand Core
  static const Color primary = Color(0xFF0F766E); // Deep Emerald Teal
  static const Color primaryLight = Color(0xFF14B8A6);
  static const Color primaryDark = Color(0xFF115E59);
  static const Color secondary = Color(0xFFD97706); // Warm Amber Gold
  static const Color tertiary = Color(0xFF0284C7); // Ocean Slate Blue

  // Semantic Financial Colors
  static const Color income = Color(0xFF059669);
  static const Color incomeSoft = Color(0xFFD1FAE5);
  static const Color expense = Color(0xFFDC2626);
  static const Color expenseSoft = Color(0xFFFEE2E2);
  static const Color transfer = Color(0xFF2563EB);
  static const Color transferSoft = Color(0xFFDBEAFE);
  static const Color warning = Color(0xFFD97706);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color debtOwedToMe = Color(0xFF0D9488);
  static const Color debtIOwe = Color(0xFFE11D48);

  // Light Surfaces
  static const Color lightBackground = Color(0xFFF8FAFC);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceVariant = Color(0xFFF1F5F9);
  static const Color lightBorder = Color(0xFFE2E8F0);
  static const Color lightTextPrimary = Color(0xFF0F172A);
  static const Color lightTextSecondary = Color(0xFF475569);

  // Dark Surfaces
  static const Color darkBackground = Color(0xFF0B1120);
  static const Color darkSurface = Color(0xFF111827);
  static const Color darkSurfaceVariant = Color(0xFF1E293B);
  static const Color darkBorder = Color(0xFF334155);
  static const Color darkTextPrimary = Color(0xFFF8FAFC);
  static const Color darkTextSecondary = Color(0xFF94A3B8);

  static Color parseHex(String? hex, {Color fallback = primary}) {
    if (hex == null || hex.isEmpty) return fallback;
    final clean = hex.replaceFirst('#', '');
    if (clean.length == 6) {
      final value = int.tryParse('FF$clean', radix: 16);
      if (value != null) return Color(value);
    } else if (clean.length == 8) {
      final value = int.tryParse(clean, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }
}
