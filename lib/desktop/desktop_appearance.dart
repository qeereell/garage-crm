import 'package:flutter/material.dart';

enum DesktopPalette {
  green('Зелёная', Color(0xff145344)),
  blue('Синяя', Color(0xff2456ac)),
  purple('Фиолетовая', Color(0xff7443a5)),
  amber('Янтарная', Color(0xff985518)),
  graphite('Графитовая', Color(0xff495363));

  const DesktopPalette(this.label, this.seed);

  final String label;
  final Color seed;

  ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: this == graphite
          ? DynamicSchemeVariant.neutral
          : DynamicSchemeVariant.tonalSpot,
      contrastLevel: 0.25,
    );
    final scheme = dark ? colors : colors.copyWith(surface: Colors.white);
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(5));

    return ThemeData(
      colorScheme: scheme,
      fontFamily: 'Segoe UI',
      scaffoldBackgroundColor: dark
          ? Color.alphaBlend(
              Colors.black.withValues(alpha: 0.16),
              scheme.surface,
            )
          : Color.alphaBlend(
              scheme.primary.withValues(alpha: 0.04),
              scheme.surface,
            ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? scheme.surfaceContainerLow : scheme.surface,
        border: border,
        enabledBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
      ),
    );
  }
}
