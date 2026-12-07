/// Tema do app, com as cores da paleta do site do Insper (os tokens
/// `red`, `grayDarkest`, `darkBlue`, etc. do portal).
library;

import 'package:material_ui/material_ui.dart';

/// Vermelho do Insper.
const Color insperRed = Color(0xFFE50505);

const Color _ink = Color(0xFF161616);
const Color _inkSoft = Color(0xFF3A3A41);
const Color _gray = Color(0xFF6C7880);
const Color _border = Color(0xFFCCCCCC);
const Color _paper = Color(0xFFFAFAF9);
const Color _card = Color(0xFFFFFFFF);
const Color _night = Color(0xFF101E25);
const Color _nightCard = Color(0xFF28353B);

ThemeData insperTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: insperRed,
    onPrimary: Colors.white,
    secondary: dark ? const Color(0xFFAAB3B9) : _inkSoft,
    onSecondary: dark ? _night : Colors.white,
    tertiary: const Color(0xFF3ACC9F),
    onTertiary: _ink,
    error: const Color(0xFFBF2828),
    onError: Colors.white,
    surface: dark ? _night : _paper,
    onSurface: dark ? const Color(0xFFF2F2F2) : _ink,
    surfaceContainerHighest: dark ? _nightCard : const Color(0xFFF2F2F2),
    primaryContainer: dark ? const Color(0xFF5A1313) : const Color(0xFFFFE3E3),
    onPrimaryContainer: dark
        ? const Color(0xFFFFD6D6)
        : const Color(0xFF5A0000),
    tertiaryContainer: dark ? const Color(0xFF14463A) : const Color(0xFFD4F4EA),
    onTertiaryContainer: dark
        ? const Color(0xFFD4F4EA)
        : const Color(0xFF0B3A2E),
    outline: dark ? _gray : _border,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    fontFamily: 'Inter',
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? _night : _ink,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Color(0xFFAAB3B9),
      indicatorColor: insperRed,
    ),
    cardTheme: CardThemeData(
      color: dark ? _nightCard : _card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: dark ? _gray : _border, width: 0.5),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: insperRed,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
  );
}
