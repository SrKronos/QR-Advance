import 'package:flutter/material.dart';

const kBg = Color(0xFF070A0E);
const kSurface = Color(0xFF121922);
const kLine = Color(0xFF22303F);
const kAccent = Color(0xFF2DE1C2);
const kMuted = Color(0xFF7D8FA3);
const kText = Color(0xFFE6EDF5);

String fmtBytes(int n) {
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
  return '${(n / (1024 * 1024)).toStringAsFixed(2)} MB';
}

final theme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  scaffoldBackgroundColor: kBg,
  colorScheme: const ColorScheme.dark(
    primary: kAccent,
    surface: kSurface,
    onSurface: kText,
  ),
  textTheme: const TextTheme(
    titleLarge: TextStyle(fontWeight: FontWeight.w600),
    bodyMedium: TextStyle(height: 1.45),
  ),
);
