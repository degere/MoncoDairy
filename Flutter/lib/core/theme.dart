import 'package:flutter/material.dart';

/// Paleta de la app, estilo campo: verde pasto, sol, tierra y cielo sobre un fondo crema.
class AppColors {
  static const green = Color(0xFF1F8A4C);
  static const greenDeep = Color(0xFF146B39);
  static const greenLight = Color(0xFF4FB26F);
  static const greenSoft = Color(0xFFDDF1E2);
  static const bg = Color(0xFFF7F4E9);
  static const card = Colors.white;
  static const red = Color(0xFFC62828);
  static const redSoft = Color(0xFFFDE8E8);
  static const orange = Color(0xFFF5A623);
  static const orangeDark = Color(0xFF8A5300);
  static const orangeSoft = Color(0xFFFFF1D6);
  static const blue = Color(0xFF1976D2);
  static const blueSoft = Color(0xFFDCEBFA);
  static const sun = Color(0xFFF6C445);
  static const sunSoft = Color(0xFFFFF0C2);
  static const soil = Color(0xFF8A5A33);
  static const soilSoft = Color(0xFFF1E3D3);
  static const sky = Color(0xFFD6EEF7);
  static const skyDeep = Color(0xFF3A9BC4);
  static const text = Color(0xFF1F2A1E);
  static const textMuted = Color(0xFF5B6657);
  static const border = Color(0xFFE8E2CF);
}

/// Alto mínimo táctil: 56 px (suficiente para usar con guantes).
const double kAltoTactil = 56;

/// Cifra principal de una tarjeta (temperatura, humedad): grande y legible a distancia.
const TextStyle kEstiloCifra = TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1.05, color: AppColors.text);

/// Degradado de marca (mismo verde de siempre, de claro a oscuro).
const kDegradadoMarca = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [AppColors.green, AppColors.green],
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
        elevation: 0,
        minimumSize: const Size.fromHeight(kAltoTactil),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: 0.2),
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
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.bg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      titleTextStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.green,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.greenDeep,
      contentTextStyle: const TextStyle(fontSize: 15, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    chipTheme: const ChipThemeData(
      labelStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.text),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    ),
  );
}
