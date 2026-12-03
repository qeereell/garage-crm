import 'package:flutter/material.dart';

/// Брейкпоинты в духе Android `sw600dp` / `w820dp` для Flutter-UI.
abstract final class Responsive {
  /// ~sw600dp — типичный планшет в portrait.
  static const double tabletBreakpoint = 600;

  /// ~w820dp — широкий планшет / landscape.
  static const double wideBreakpoint = 820;

  /// Максимальная ширина контента на больших экранах (читаемость).
  static const double contentMaxWidth = 960;

  static bool isTablet(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide >= tabletBreakpoint;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wideBreakpoint;

  /// Горизонтальные отступы: шире на телефоне, умереннее на планшете.
  static double pagePadding(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= wideBreakpoint) return 32;
    if (width >= tabletBreakpoint) return 24;
    return 16;
  }

  /// Число колонок для списков карточек на широких экранах.
  static int listColumns(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1100) return 3;
    if (width >= wideBreakpoint) return 2;
    return 1;
  }

  /// Центрирует контент и ограничивает ширину на планшетах.
  static Widget constrainContent({
    required BuildContext context,
    required Widget child,
  }) {
    if (!isTablet(context)) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: contentMaxWidth),
        child: child,
      ),
    );
  }
}
