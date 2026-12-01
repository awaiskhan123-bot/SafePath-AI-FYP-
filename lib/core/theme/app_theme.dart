import 'package:flutter/material.dart';
import 'app_colors.dart';

/// Design tokens shared by all screens.
class AppRadius {
  AppRadius._();
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

class AppSpacing {
  AppSpacing._();
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

class _Palette {
  const _Palette({
    required this.brightness,
    required this.primary,
    required this.accent,
    required this.secondary,
    required this.error,
    required this.background,
    required this.surface,
    required this.card,
    required this.border,
    required this.text,
    required this.textSecondary,
    this.borderWidth = 1.2,
  });

  final Brightness brightness;
  final Color primary; // fills (buttons, indicators)
  final Color accent; // text/icon highlights
  final Color secondary, error;
  final Color background, surface, card, border;
  final Color text, textSecondary;
  final double borderWidth;
}

class AppTheme {
  AppTheme._();

  static const _dark = _Palette(
    brightness: Brightness.dark,
    primary: AppColors.purple,
    accent: AppColors.purpleLight,
    secondary: AppColors.cyan,
    error: AppColors.danger,
    background: AppColors.darkBackground,
    surface: AppColors.darkSurface,
    card: AppColors.darkCard,
    border: AppColors.darkBorder,
    text: AppColors.darkText,
    textSecondary: AppColors.darkSecondaryText,
  );

  static const _light = _Palette(
    brightness: Brightness.light,
    primary: AppColors.purple,
    accent: AppColors.purpleDark,
    secondary: AppColors.cyanDark,
    error: AppColors.dangerDark,
    background: AppColors.lightBackground,
    surface: AppColors.lightSurface,
    card: AppColors.lightCard,
    border: AppColors.lightBorder,
    text: AppColors.lightText,
    textSecondary: AppColors.lightSecondaryText,
  );

  static const _highContrast = _Palette(
    brightness: Brightness.dark,
    primary: AppColors.hcAccent,
    accent: AppColors.hcAccent,
    secondary: AppColors.hcSecondary,
    error: Color(0xFFFF5252),
    background: AppColors.hcBackground,
    surface: AppColors.hcBackground,
    card: AppColors.hcCard,
    border: AppColors.hcBorder,
    text: AppColors.hcText,
    textSecondary: AppColors.hcText,
    borderWidth: 2.5,
  );

  static final ThemeData dark = _build(_dark);
  static final ThemeData light = _build(_light);
  static final ThemeData highContrast = _build(_highContrast);

  // Backward-compatible aliases
  static ThemeData get darkTheme => dark;
  static ThemeData get lightTheme => light;

  static Color _on(Color c) =>
      ThemeData.estimateBrightnessForColor(c) == Brightness.dark
          ? Colors.white
          : Colors.black;

  static ThemeData _build(_Palette p) {
    final onPrimary = _on(p.primary);
    final scheme = ColorScheme(
      brightness: p.brightness,
      primary: p.primary,
      onPrimary: onPrimary,
      secondary: p.secondary,
      onSecondary: _on(p.secondary),
      error: p.error,
      onError: _on(p.error),
      surface: p.surface,
      onSurface: p.text,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerHighest: p.card,
      outline: p.border,
      outlineVariant: p.border,
    );

    final side = BorderSide(color: p.border, width: p.borderWidth);
    final shape16 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
    );
    const btnSize = Size(88, 60); // large, easy tap target
    const btnText = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);

    OutlineInputBorder inputBorder(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: c, width: w),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.background,
      cardColor: p.card,
      dividerColor: p.border,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      focusColor: p.accent.withValues(alpha: 0.25),

      textTheme: _textTheme(p.text, p.textSecondary),

      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: p.text,
          fontSize: 24,
          fontWeight: FontWeight.w800,
        ),
        iconTheme: IconThemeData(color: p.text, size: 28),
      ),

      cardTheme: CardThemeData(
        color: p.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: side,
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: onPrimary,
          minimumSize: btnSize,
          elevation: 0,
          shape: shape16,
          textStyle: btnText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: onPrimary,
          minimumSize: btnSize,
          shape: shape16,
          textStyle: btnText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          minimumSize: btnSize,
          side: BorderSide(color: p.accent, width: p.borderWidth + 0.5),
          shape: shape16,
          textStyle: btnText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          minimumSize: const Size(64, 56),
          shape: shape16,
          textStyle: btnText,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: p.text,
          minimumSize: const Size(56, 56),
          iconSize: 28,
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.card,
        contentPadding:
        const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        hintStyle: TextStyle(color: p.textSecondary, fontSize: 18),
        labelStyle: TextStyle(color: p.textSecondary, fontSize: 18),
        border: inputBorder(p.border, p.borderWidth),
        enabledBorder: inputBorder(p.border, p.borderWidth),
        focusedBorder: inputBorder(p.accent, 3),
        errorBorder: inputBorder(p.error, 2),
        focusedErrorBorder: inputBorder(p.error, 3),
      ),

      navigationBarTheme: NavigationBarThemeData(
        height: 84,
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.primary.withValues(alpha: 0.28),
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          size: 28,
          color: s.contains(WidgetState.selected) ? p.accent : p.textSecondary,
        )),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: s.contains(WidgetState.selected) ? p.accent : p.textSecondary,
        )),
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.selected) ? onPrimary : p.textSecondary),
        trackColor: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.selected) ? p.primary : p.card),
        trackOutlineColor: WidgetStatePropertyAll(p.border),
      ),

      sliderTheme: SliderThemeData(
        trackHeight: 10,
        activeTrackColor: p.primary,
        inactiveTrackColor: p.border,
        thumbColor: p.accent,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 16),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 28),
        valueIndicatorTextStyle: TextStyle(color: _on(p.accent)),
      ),

      listTileTheme: ListTileThemeData(
        iconColor: p.accent,
        textColor: p.text,
        minVerticalPadding: 14,
        shape: shape16,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: side,
        ),
        titleTextStyle: TextStyle(
          color: p.text,
          fontSize: 24,
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: TextStyle(color: p.textSecondary, fontSize: 18),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius:
          BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.text,
        contentTextStyle: TextStyle(
          color: p.background,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
        shape: shape16,
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.border,
      ),

      dividerTheme: DividerThemeData(color: p.border, thickness: 1),
    );
  }

  static TextTheme _textTheme(Color primary, Color secondary) {
    TextStyle s(double size, FontWeight w, Color c, [double h = 1.35]) =>
        TextStyle(fontSize: size, fontWeight: w, color: c, height: h);

    return TextTheme(
      displaySmall: s(36, FontWeight.w800, primary, 1.2),
      headlineLarge: s(32, FontWeight.w800, primary, 1.25),
      headlineMedium: s(26, FontWeight.w800, primary, 1.25),
      headlineSmall: s(22, FontWeight.w700, primary),
      titleLarge: s(21, FontWeight.w700, primary),
      titleMedium: s(18, FontWeight.w700, primary),
      titleSmall: s(16, FontWeight.w600, primary),
      bodyLarge: s(18, FontWeight.w500, primary, 1.45),
      bodyMedium: s(16, FontWeight.w400, secondary, 1.45),
      bodySmall: s(14, FontWeight.w400, secondary, 1.4),
      labelLarge: s(17, FontWeight.w700, primary),
      labelMedium: s(14, FontWeight.w600, secondary),
    );
  }
}