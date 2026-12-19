import 'package:flutter/material.dart';
import '../models/kaza_models.dart';

class AppTheme {
  const AppTheme._();

  static const Color roseAccent = Color(0xFF881337);
  static const Color roseCanvas = Color(0xFFFAF5F4);
  static const Color roseSurface = Color(0xFFFFFCFB);
  static const Color roseBorder = Color(0xFFE7D8D6);

  static const Color midnightCanvas = Color(0xFF0E1117);
  static const Color midnightSurface = Color(0xFF161B24);
  static const Color midnightBorder = Color(0xFF2B3445);
  static const Color midnightAccent = Color(0xFFF0ABBF);

  static const Color emeraldAccent = Color(0xFF14532D);
  static const Color emeraldCanvas = Color(0xFFF3F7F4);
  static const Color emeraldSurface = Color(0xFFFCFEFC);
  static const Color emeraldBorder = Color(0xFFCDE0D2);

  static const Color paperCanvas = Color(0xFFF2EFE9);
  static const Color paperSurface = Color(0xFFFBF9F5);
  static const Color paperBorder = Color(0xFFD6D0C4);

  static const List<({String label, int hex})> penColors = [
    (label: 'Gül Kurusu', hex: 0xFF881337),
    (label: 'Zümrüt', hex: 0xFF14532D),
    (label: 'Lacivert', hex: 0xFF1E3A8A),
    (label: 'Mürdüm', hex: 0xFF581C87),
    (label: 'Kehribar', hex: 0xFF92400E),
    (label: 'Adaçayı', hex: 0xFF3F6212),
    (label: 'Bordo', hex: 0xFF7F1D1D),
    (label: 'Mürekkep', hex: 0xFF18181B),
  ];

  static const List<({String label, int hex})> accentPresets = [
    (label: 'Gül Kurusu', hex: 0xFF881337),
    (label: 'Zarif Pudra', hex: 0xFFBE185D),
    (label: 'Zümrüt', hex: 0xFF14532D),
    (label: 'Okyanus', hex: 0xFF1E3A8A),
    (label: 'Mürdüm', hex: 0xFF581C87),
    (label: 'Altın Kahve', hex: 0xFF92400E),
    (label: 'Kül Gri', hex: 0xFF334155),
  ];

  static ThemeData build(AppThemeChoice choice, {int? customAccentHex}) {
    final bool isDark = choice.isDark;

    final Color scaffoldBg = switch (choice) {
      AppThemeChoice.rose => roseCanvas,
      AppThemeChoice.midnight => midnightCanvas,
      AppThemeChoice.emerald => emeraldCanvas,
      AppThemeChoice.paper => paperCanvas,
      AppThemeChoice.light => const Color(0xFFF6F6F5),
      AppThemeChoice.dark => const Color(0xFF111214),
    };

    final Color surface = switch (choice) {
      AppThemeChoice.rose => roseSurface,
      AppThemeChoice.midnight => midnightSurface,
      AppThemeChoice.emerald => emeraldSurface,
      AppThemeChoice.paper => paperSurface,
      AppThemeChoice.light => Colors.white,
      AppThemeChoice.dark => const Color(0xFF1A1C1F),
    };

    final Color defaultPrimary = switch (choice) {
      AppThemeChoice.rose => roseAccent,
      AppThemeChoice.midnight => midnightAccent,
      AppThemeChoice.emerald => emeraldAccent,
      AppThemeChoice.paper => emeraldAccent,
      AppThemeChoice.light => emeraldAccent,
      AppThemeChoice.dark => const Color(0xFFFDA4AF),
    };

    final Color primary = customAccentHex != null ? Color(customAccentHex) : defaultPrimary;
    final bool primaryIsLight = primary.computeLuminance() > 0.45;
    final Color onPrimary = primaryIsLight ? const Color(0xFF18181B) : Colors.white;

    final Color ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF1C1917);
    final Color cardBorder = switch (choice) {
      AppThemeChoice.rose => roseBorder,
      AppThemeChoice.midnight => midnightBorder,
      AppThemeChoice.emerald => emeraldBorder,
      AppThemeChoice.paper => paperBorder,
      AppThemeChoice.light => const Color(0xFFD6D3D1),
      AppThemeChoice.dark => const Color(0xFF3F3F46),
    };

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'PlusJakartaSans',
      brightness: isDark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: ColorScheme(
        brightness: isDark ? Brightness.dark : Brightness.light,
        primary: primary,
        onPrimary: onPrimary,
        secondary: isDark ? const Color(0xFFD4D4D8) : const Color(0xFF44403C),
        onSecondary: isDark ? const Color(0xFF18181B) : Colors.white,
        error: const Color(0xFFB91C1C),
        onError: Colors.white,
        surface: surface,
        onSurface: ink,
      ),
      cardTheme: CardTheme(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: cardBorder, width: 1.0),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: isDark ? const Color(0xFF27272A) : cardBorder.withValues(alpha: 0.65),
        linearMinHeight: 8,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: primary.withValues(alpha: isDark ? 0.24 : 0.13),
        elevation: 0,
      ),
    );
  }
}
