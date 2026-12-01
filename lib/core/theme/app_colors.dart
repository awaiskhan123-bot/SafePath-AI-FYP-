import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // ── Brand ──────────────────────────────────────────────
  static const Color purple = Color(0xFF6A4CF5); // white text = 5.3:1
  static const Color purpleLight = Color(0xFFB4A5FF);
  static const Color purpleDark = Color(0xFF4B2FD0);
  static const Color cyan = Color(0xFF22D3EE);
  static const Color cyanDark = Color(0xFF0E7490);

  // ── Dark ───────────────────────────────────────────────
  static const Color darkBackground = Color(0xFF0A0A14);
  static const Color darkSurface = Color(0xFF121224);
  static const Color darkCard = Color(0xFF1A1A30);
  static const Color darkBorder = Color(0xFF34345A);
  static const Color darkText = Color(0xFFF8F7FF);
  static const Color darkSecondaryText = Color(0xFFC4C2DB);

  // ── Light ──────────────────────────────────────────────
  static const Color lightBackground = Color(0xFFF5F4FB);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFD2CEE6);
  static const Color lightText = Color(0xFF14102B);
  static const Color lightSecondaryText = Color(0xFF4B4663);

  // ── High contrast (black + yellow, best for low vision) ─
  static const Color hcBackground = Color(0xFF000000);
  static const Color hcCard = Color(0xFF0A0A0A);
  static const Color hcBorder = Color(0xFFFFFFFF);
  static const Color hcText = Color(0xFFFFFFFF);
  static const Color hcAccent = Color(0xFFFFE600);
  static const Color hcSecondary = Color(0xFF00E5FF);

  // ── Status ─────────────────────────────────────────────
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
  static const Color dangerDark = Color(0xFFB91C1C);
  static const Color info = Color(0xFF38BDF8);

  // ── Gradients (white text is readable on all of them) ──
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6A4CF5), Color(0xFF3B1FB8)],
  );
  static const LinearGradient sosGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFDC2626), Color(0xFF991B1B)],
  );
  static const LinearGradient tealGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0E7490), Color(0xFF155E75)],
  );
}