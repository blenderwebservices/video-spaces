import 'package:flutter/material.dart';

/// TagSpaces-inspired design tokens and light/dark themes for VideoSpaces.
class AppColors {
  // Light theme tokens (from specification)
  static const Color lightSidebarBg = Color(0xFFF3F4F6);
  static const Color lightBorder = Color(0xFFE5E7EB);
  static const Color lightCanvasBg = Color(0xFFFFFFFF);
  static const Color lightSurfaceMuted = Color(0xFFF9FAFB);
  static const Color lightTextPrimary = Color(0xFF111827);
  static const Color lightTextSecondary = Color(0xFF6B7280);

  // Accent tokens (Emerald / Mint)
  static const Color accent = Color(0xFF10B981);
  static const Color accentHover = Color(0xFF00B894);
  static const Color accentSoftLight = Color(0xFFD1FAE5);
  static const Color accentSoftDark = Color(0xFF064E3B);

  // Dark theme tokens (cohesive neutral slate)
  static const Color darkSidebarBg = Color(0xFF16181D);
  static const Color darkBorder = Color(0xFF272B33);
  static const Color darkCanvasBg = Color(0xFF0F1115);
  static const Color darkSurfaceMuted = Color(0xFF1C2026);
  static const Color darkTextPrimary = Color(0xFFF3F4F6);
  static const Color darkTextSecondary = Color(0xFF9CA3AF);

  // Semantic colors
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
}

class AppTheme {
  static ThemeData light() {
    const colorScheme = ColorScheme.light(
      primary: AppColors.accent,
      onPrimary: Colors.white,
      secondary: AppColors.accentHover,
      onSecondary: Colors.white,
      surface: AppColors.lightCanvasBg,
      onSurface: AppColors.lightTextPrimary,
      outline: AppColors.lightBorder,
      error: AppColors.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.lightCanvasBg,
      dividerColor: AppColors.lightBorder,
      cardColor: AppColors.lightCanvasBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.lightCanvasBg,
        foregroundColor: AppColors.lightTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      textTheme: _buildTextTheme(
        AppColors.lightTextPrimary,
        AppColors.lightTextSecondary,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xFF1F2937),
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.lightSidebarBg,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.lightBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.lightBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
        ),
      ),
      extensions: const [
        VideoSpacesPalette(
          sidebarBg: AppColors.lightSidebarBg,
          canvasBg: AppColors.lightCanvasBg,
          surfaceMuted: AppColors.lightSurfaceMuted,
          border: AppColors.lightBorder,
          textPrimary: AppColors.lightTextPrimary,
          textSecondary: AppColors.lightTextSecondary,
          accent: AppColors.accent,
          accentSoft: AppColors.accentSoftLight,
        ),
      ],
    );
  }

  static ThemeData dark() {
    const colorScheme = ColorScheme.dark(
      primary: AppColors.accent,
      onPrimary: Colors.white,
      secondary: AppColors.accentHover,
      onSecondary: Colors.white,
      surface: AppColors.darkCanvasBg,
      onSurface: AppColors.darkTextPrimary,
      outline: AppColors.darkBorder,
      error: AppColors.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.darkCanvasBg,
      dividerColor: AppColors.darkBorder,
      cardColor: AppColors.darkSurfaceMuted,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.darkCanvasBg,
        foregroundColor: AppColors.darkTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      textTheme: _buildTextTheme(
        AppColors.darkTextPrimary,
        AppColors.darkTextSecondary,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xFF374151),
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.darkSurfaceMuted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.darkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
        ),
      ),
      extensions: const [
        VideoSpacesPalette(
          sidebarBg: AppColors.darkSidebarBg,
          canvasBg: AppColors.darkCanvasBg,
          surfaceMuted: AppColors.darkSurfaceMuted,
          border: AppColors.darkBorder,
          textPrimary: AppColors.darkTextPrimary,
          textSecondary: AppColors.darkTextSecondary,
          accent: AppColors.accent,
          accentSoft: AppColors.accentSoftDark,
        ),
      ],
    );
  }

  static TextTheme _buildTextTheme(Color primary, Color secondary) {
    return TextTheme(
      titleLarge: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.2,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      titleSmall: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      bodyMedium: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: primary,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: secondary,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: secondary,
        letterSpacing: 0.4,
      ),
    );
  }
}

@immutable
class VideoSpacesPalette extends ThemeExtension<VideoSpacesPalette> {
  const VideoSpacesPalette({
    required this.sidebarBg,
    required this.canvasBg,
    required this.surfaceMuted,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accentSoft,
  });

  final Color sidebarBg;
  final Color canvasBg;
  final Color surfaceMuted;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color accentSoft;

  static VideoSpacesPalette of(BuildContext context) {
    return Theme.of(context).extension<VideoSpacesPalette>() ??
        const VideoSpacesPalette(
          sidebarBg: AppColors.lightSidebarBg,
          canvasBg: AppColors.lightCanvasBg,
          surfaceMuted: AppColors.lightSurfaceMuted,
          border: AppColors.lightBorder,
          textPrimary: AppColors.lightTextPrimary,
          textSecondary: AppColors.lightTextSecondary,
          accent: AppColors.accent,
          accentSoft: AppColors.accentSoftLight,
        );
  }

  @override
  VideoSpacesPalette copyWith({
    Color? sidebarBg,
    Color? canvasBg,
    Color? surfaceMuted,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? accentSoft,
  }) {
    return VideoSpacesPalette(
      sidebarBg: sidebarBg ?? this.sidebarBg,
      canvasBg: canvasBg ?? this.canvasBg,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
    );
  }

  @override
  VideoSpacesPalette lerp(
    covariant ThemeExtension<VideoSpacesPalette>? other,
    double t,
  ) {
    if (other is! VideoSpacesPalette) return this;
    return VideoSpacesPalette(
      sidebarBg: Color.lerp(sidebarBg, other.sidebarBg, t)!,
      canvasBg: Color.lerp(canvasBg, other.canvasBg, t)!,
      surfaceMuted: Color.lerp(surfaceMuted, other.surfaceMuted, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
    );
  }
}
