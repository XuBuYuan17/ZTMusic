import 'package:flutter/material.dart';

import 'tokens.dart';

ThemeData buildZtTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? ZtColors.dark : ZtColors.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: c.accent,
    brightness: brightness,
  ).copyWith(
    primary: c.accent,
    onPrimary: Colors.white,
    surface: c.surface,
    onSurface: c.text,
    secondary: c.textSecondary,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    extensions: [c],
    scaffoldBackgroundColor: c.bg,
    dividerColor: c.divider,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textSelectionTheme: TextSelectionThemeData(cursorColor: c.accent),
  );
}
