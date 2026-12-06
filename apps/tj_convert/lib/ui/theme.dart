import 'package:flutter/material.dart';

const kBg = Color(0xFF0A0E13);
const kSurface = Color(0xFF131A23);
const kSurfaceAlt = Color(0xFF1B2430);
const kLine = Color(0xFF243040);
const kAccent = Color(0xFF2DE1C2);
const kAccentDim = Color(0xFF1A8F7C);
const kText = Color(0xFFE6EDF5);
const kMuted = Color(0xFF7D8FA3);

String fmtBytes(int n) {
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
  if (n < 1024 * 1024 * 1024) return '${(n / (1024 * 1024)).toStringAsFixed(2)} MB';
  return '${(n / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String fmtDur(double seconds) {
  if (seconds < 1) return '<1 s';
  if (seconds < 60) return '${seconds.toStringAsFixed(0)} s';
  final m = seconds ~/ 60;
  final s = (seconds % 60).round();
  if (m < 60) return '$m min ${s.toString().padLeft(2, '0')} s';
  return '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} min';
}

final theme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  scaffoldBackgroundColor: kBg,
  colorScheme: const ColorScheme.dark(
    primary: kAccent,
    secondary: kAccent,
    surface: kSurface,
    onSurface: kText,
  ),
  fontFamily: 'Segoe UI',
  textTheme: const TextTheme(
    displaySmall: TextStyle(fontWeight: FontWeight.w600, letterSpacing: -0.5),
    titleLarge: TextStyle(fontWeight: FontWeight.w600),
    bodyMedium: TextStyle(height: 1.45),
  ),
);
