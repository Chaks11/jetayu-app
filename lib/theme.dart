import 'package:flutter/material.dart';

/// The one color the whole palette is generated from: the blue of the
/// jetayu go falcon icon. Change this to rebrand every screen at once.
const Color jetayuSeed = Color(0xFF1A6FDB);

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: jetayuSeed,
    brightness: brightness,
    // Keep buttons and highlights close to the brand blue instead of a
    // muted, greyish one.
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
  );

  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    appBarTheme: AppBarTheme(
      // Plain top bar so the logo stands out.
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
  );
}
