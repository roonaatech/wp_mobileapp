import 'package:flutter/material.dart';

/// WorkPulse Design System — supports both Dark (Login-inspired Midnight Indigo)
/// and Light (Clean White & Indigo) themes.
class AppTheme {
  // Brand Gradient (matching Login Screen)
  static const Color brandBlue = Color(0xFF2563EB);
  static const Color brandIndigo = Color(0xFF4F46E5);
  static const Color brandPurple = Color(0xFF9333EA);
  static const Color brandIndigoLight = Color(0xFF818CF8);
  static const Color brandIndigoSoft = Color(0xFFA5B4FC);

  static const LinearGradient brandGradient = LinearGradient(
    colors: [brandBlue, brandIndigo, brandPurple],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Dark Palette (Midnight Navy / Slate)
  static const Color darkBgTop = Color(0xFF0B1120);
  static const Color darkBgMid = Color(0xFF0F172A);
  static const Color darkBgBottom = Color(0xFF17153B);
  static const Color darkSurface = Color(0xFF111827);
  static const Color darkSurfaceAlt = Color(0xFF0F172A);
  static const Color darkBorder = Color(0xFF1E293B);
  static const Color darkBorderStrong = Color(0xFF334155);
  static const Color darkIndigoBg = Color(0xFF1E1B4B);
  static const Color darkIndigoBorder = Color(0xFF4338CA);
  static const Color darkTextMuted = Color(0xFF94A3B8);
  static const Color darkTextSubtle = Color(0xFF64748B);

  // Light Palette (Pure White & Slate)
  static const Color obsidian = Color(0xFF111111);
  static const Color obsidianSoft = Color(0xFF27272A);
  static const Color mutedSlate = Color(0xFF6B7280);
  static const Color subtleSlate = Color(0xFF9CA3AF);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF3F4F6);
  static const Color hairline = Color(0xFFE5E7EB);

  // Legacy aliases kept for compatibility
  static const Color canvasTop = Color(0xFFFFFFFF);
  static const Color canvasMid = Color(0xFFFFFFFF);
  static const Color canvasBottom = Color(0xFFFFFFFF);

  // Accents
  static const Color accentBlue = Color(0xFF2563EB);
  static const Color accentTeal = Color(0xFF0D9488);
  static const Color accentEmerald = Color(0xFF059669);
  static const Color accentAmber = Color(0xFFD97706);
  static const Color accentRose = Color(0xFFDC2626);
  static const Color accentPurple = Color(0xFF7C3AED);

  static const LinearGradient canvasGradient = LinearGradient(
    colors: [surface, surface],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient darkCanvasGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [darkBgTop, darkBgMid, darkBgBottom],
  );

  // Context-aware helpers
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color bg(BuildContext context) =>
      isDark(context) ? darkBgMid : surface;

  static Color cardBg(BuildContext context) =>
      isDark(context) ? darkSurface : surface;

  static Color mutedBg(BuildContext context) =>
      isDark(context) ? darkSurface : surfaceMuted;

  static Color border(BuildContext context) =>
      isDark(context) ? darkBorder : hairline;

  static Color textPrimary(BuildContext context) =>
      isDark(context) ? Colors.white : obsidian;

  static Color textSecondary(BuildContext context) =>
      isDark(context) ? darkTextMuted : mutedSlate;

  static Color accentText(BuildContext context) =>
      isDark(context) ? brandIndigoSoft : brandIndigo;

  static BoxDecoration pageBackground(BuildContext context) {
    if (isDark(context)) {
      return const BoxDecoration(gradient: darkCanvasGradient);
    }
    return const BoxDecoration(color: surface);
  }

  /// Clean card with hairline border (light or dark)
  static BoxDecoration glassCard({
    double radius = 10,
    double opacity = 1.0,
    Color? borderColor,
    bool dark = false,
  }) {
    return BoxDecoration(
      color: dark ? darkSurface : surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: borderColor ?? (dark ? darkBorder : hairline),
        width: 1,
      ),
    );
  }

  /// Crisp square bordered icon button
  static BoxDecoration glassIconButton({double radius = 8, bool dark = false}) {
    return BoxDecoration(
      color: dark ? darkSurface : surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: dark ? darkBorder : hairline,
        width: 1,
      ),
    );
  }

  /// Signature WorkPulse gradient button (Blue -> Indigo -> Purple with soft glow)
  static Widget gradientButton({
    required VoidCallback? onPressed,
    required Widget child,
    double height = 50,
    double radius = 12,
    EdgeInsetsGeometry? padding,
  }) {
    final bool enabled = onPressed != null;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: brandGradient,
          borderRadius: BorderRadius.circular(radius),
          boxShadow: enabled
              ? const [
                  BoxShadow(
                    color: Color(0x554F46E5),
                    blurRadius: 14,
                    offset: Offset(0, 5),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(radius),
            child: Padding(
              padding: padding ?? const EdgeInsets.symmetric(horizontal: 20),
              child: Center(
                child: DefaultTextStyle(
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                  child: IconTheme(
                    data: const IconThemeData(color: Colors.white, size: 20),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// High-contrast primary tile/button
  static BoxDecoration obsidianTile({double radius = 8}) {
    return BoxDecoration(
      color: obsidian,
      borderRadius: BorderRadius.circular(radius),
    );
  }

  static ThemeData get lightTheme {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: brandIndigo,
        brightness: Brightness.light,
        primary: brandIndigo,
        secondary: brandBlue,
        surface: surface,
      ),
      scaffoldBackgroundColor: surface,
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: obsidian,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: obsidian,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        iconTheme: IconThemeData(color: obsidian),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: brandIndigo,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: hairline,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: hairline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: brandIndigo, width: 1.3),
        ),
      ),
    );
  }

  static ThemeData get darkTheme {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: brandIndigo,
        brightness: Brightness.dark,
        primary: brandIndigoLight,
        secondary: brandBlue,
        surface: darkSurface,
      ),
      scaffoldBackgroundColor: darkBgMid,
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: darkBgMid,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        iconTheme: IconThemeData(color: Colors.white),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: brandIndigo,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: darkBorder,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: darkSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: darkBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkSurface,
        labelStyle: const TextStyle(color: darkTextMuted),
        hintStyle: const TextStyle(color: darkTextSubtle),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: darkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: brandIndigoLight, width: 1.3),
        ),
      ),
    );
  }
}
