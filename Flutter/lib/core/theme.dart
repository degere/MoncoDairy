import 'package:flutter/material.dart';

/// Paleta original de la app. Se agregan solo [greenDeep] (el mismo verde, más oscuro, para
/// degradados) y [orangeDark] (mismo naranja, más oscuro, para que el texto cumpla contraste).
class AppColors {
  static const green = Color(0xFF1B5E20);
  static const greenDeep = Color(0xFF0F3D14);
  static const greenLight = Color(0xFF66BB6A);
  static const greenSoft = Color(0xFFE3F1E4);
  static const bg = Color(0xFFF8F5EC);
  static const card = Colors.white;
  static const red = Color(0xFFC62828);
  static const redSoft = Color(0xFFFBD5D5);
  static const orange = Color(0xFFF5A623);
  static const orangeDark = Color(0xFF8A5300);
  static const orangeSoft = Color(0xFFFFF4D6);
  static const blue = Color(0xFF1976D2);
  static const blueSoft = Color(0xFFDCEBFA);
  static const text = Color(0xFF1F1F1F);
  static const textMuted = Color(0xFF555555);
  static const border = Color(0xFFE4DFD0);
}

/// Alto mínimo táctil: 56 px (suficiente para usar con guantes).
const double kAltoTactil = 56;

/// Degradado de marca (mismo verde de siempre, de claro a oscuro).
const kDegradadoMarca = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [AppColors.green, AppColors.greenDeep],
);

ThemeData buildTheme() {
  const textTheme = TextTheme(
    headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.green),
    titleLarge: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: AppColors.green),
    titleMedium: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.text),
    bodyLarge: TextStyle(fontSize: 17, color: AppColors.text),
    bodyMedium: TextStyle(fontSize: 16, color: AppColors.text),
    bodySmall: TextStyle(fontSize: 14, color: AppColors.textMuted),
    labelLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    labelMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
  );
  return ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.bg,
    textTheme: textTheme,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.green,
      primary: AppColors.green,
      surface: AppColors.bg,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: AppColors.text,
      toolbarHeight: 56,
      titleTextStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.text),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.green,
        foregroundColor: Colors.white,
        elevation: 3,
        shadowColor: AppColors.green.withValues(alpha: 0.4),
        minimumSize: const Size.fromHeight(kAltoTactil),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 0.8),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.green,
        minimumSize: const Size.fromHeight(kAltoTactil),
        side: const BorderSide(color: AppColors.green, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      labelStyle: TextStyle(fontSize: 16, color: AppColors.textMuted),
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    ),
    chipTheme: const ChipThemeData(
      labelStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    ),
  );
}
