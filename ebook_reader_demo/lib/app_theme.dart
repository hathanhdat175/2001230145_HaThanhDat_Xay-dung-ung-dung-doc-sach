import 'package:flutter/material.dart';

/// Bảng màu dùng chung cho toàn ứng dụng.
class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF174D48);
  static const Color primaryDark = Color(0xFF103532);
  static const Color primarySoft = Color(0xFFDDECE5);
  static const Color accent = Color(0xFFE7B978);
  static const Color ink = Color(0xFF162F2D);
  static const Color muted = Color(0xFF556864);
  static const Color background = Color(0xFFFAF7F0);
  static const Color card = Color(0xFFFFFFFF);
  static const Color line = Color(0xFFE7E3DA);
  static const Color success = Color(0xFF2E7D4F);
  static const Color warning = Color(0xFFB9770E);
  static const Color danger = Color(0xFFB8452F);
}

/// Theme Material 3 của ứng dụng.
ThemeData buildAppTheme() {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppColors.primary,
    secondary: AppColors.accent,
    surface: AppColors.card,
    error: AppColors.danger,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: AppColors.card,
      indicatorColor: AppColors.primarySoft,
      height: 68,
      elevation: 0,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.card,
      selectedColor: AppColors.primarySoft,
      side: const BorderSide(color: AppColors.line),
      showCheckmark: false,
      shape: const StadiumBorder(),
      labelStyle: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w600),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// Kiểu ô nhập liệu dùng chung (bo góc, nền trắng).
InputDecoration fieldDecoration(
  String label, {
  IconData? icon,
  String? hint,
  Widget? suffix,
}) {
  OutlineInputBorder border(Color color, double width) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon),
    suffixIcon: suffix,
    filled: true,
    fillColor: AppColors.card,
    border: border(AppColors.line, 1),
    enabledBorder: border(AppColors.line, 1),
    focusedBorder: border(AppColors.primary, 1.6),
    errorBorder: border(AppColors.danger, 1),
    focusedErrorBorder: border(AppColors.danger, 1.6),
  );
}
