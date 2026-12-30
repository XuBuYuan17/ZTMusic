import 'package:flutter/material.dart';

ThemeData buildZtTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF7C6CF0),
    brightness: Brightness.dark,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFF0B0F1E),
  );
}
