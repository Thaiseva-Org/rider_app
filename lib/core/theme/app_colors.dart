import 'package:flutter/material.dart';

/// Thaiseva brand tokens (main app `ColorHelper`: navy #0A2A66, orange
/// #FF9F2E) extended into a full rider palette.
class AppColors {
  AppColors._();

  // Brand navy
  static const navy950 = Color(0xFF050F26);
  static const navy900 = Color(0xFF0A2A66); // Thaiseva primary
  static const navy800 = Color(0xFF123A85);
  static const navy700 = Color(0xFF1B4BA3);
  static const navy600 = Color(0xFF2563EB);
  static const navy100 = Color(0xFFDCE6FB);
  static const navy50 = Color(0xFFEEF3FD);

  // Brand orange
  static const orange600 = Color(0xFFF08A12);
  static const orange500 = Color(0xFFFF9F2E); // Thaiseva secondary
  static const orange100 = Color(0xFFFFEBD3);
  static const orange50 = Color(0xFFFFF6EB);

  // Semantic
  static const success700 = Color(0xFF047857);
  static const success600 = Color(0xFF059669);
  static const success500 = Color(0xFF10B981);
  static const success100 = Color(0xFFD1FAE5);
  static const success50 = Color(0xFFECFDF5);

  static const warning700 = Color(0xFFB45309);
  static const warning600 = Color(0xFFD97706);
  static const warning500 = Color(0xFFF59E0B);
  static const warning100 = Color(0xFFFEF3C7);
  static const warning50 = Color(0xFFFFFBEB);

  static const danger700 = Color(0xFFB91C1C);
  static const danger600 = Color(0xFFDC2626);
  static const danger500 = Color(0xFFEF4444);
  static const danger100 = Color(0xFFFEE2E2);
  static const danger50 = Color(0xFFFEF2F2);

  static const violet600 = Color(0xFF7C3AED);
  static const violet100 = Color(0xFFEDE9FE);

  // Surfaces & ink
  static const page = Color(0xFFF4F6FB);
  static const card = Colors.white;
  static const border = Color(0xFFE3E8F2);
  static const borderSoft = Color(0xFFEEF1F7);
  static const ink = Color(0xFF0F172A);
  static const inkMuted = Color(0xFF475569);
  static const inkSubtle = Color(0xFF94A3B8);

  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy900, navy800, Color(0xFF1C3F8F)],
  );

  static const onlineGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF065F46), Color(0xFF059669)],
  );

  static const busyGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF9A3412), orange600],
  );

  static const accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [orange500, orange600],
  );

  static const cardShadow = [
    BoxShadow(color: Color(0x0D0F172A), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x0F0A2A66), blurRadius: 24, offset: Offset(0, 8)),
  ];
}

/// Background/foreground pair for pills, icon tiles and banners.
class Tone {
  final Color background;
  final Color foreground;
  const Tone(this.background, this.foreground);

  static const navy = Tone(AppColors.navy50, AppColors.navy800);
  static const orange = Tone(AppColors.orange100, AppColors.orange600);
  static const green = Tone(AppColors.success100, AppColors.success700);
  static const amber = Tone(AppColors.warning100, AppColors.warning700);
  static const red = Tone(AppColors.danger100, AppColors.danger700);
  static const violet = Tone(AppColors.violet100, AppColors.violet600);
  static const grey = Tone(Color(0xFFF1F5F9), AppColors.inkMuted);
}
