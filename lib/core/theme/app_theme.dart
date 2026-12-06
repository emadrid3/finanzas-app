import 'package:flutter/material.dart';

/// Colores de datos (gráficas, estados) seleccionados por modo, no invertidos.
///
/// Serie 1/2 = paleta categórica validada (azul, naranja). Positivo/negativo usa el
/// par divergente azul ↔ rojo. Los estados siempre van acompañados de ícono + texto.
@immutable
class FinanceColors extends ThemeExtension<FinanceColors> {
  const FinanceColors({
    required this.series1,
    required this.series2,
    required this.positive,
    required this.negative,
    required this.good,
    required this.warning,
    required this.critical,
    required this.gridLine,
  });

  static const light = FinanceColors(
    series1: Color(0xFF257DE0),
    series2: Color(0xFFF47230),
    positive: Color(0xFF257DE0),
    negative: Color(0xFFEC4647),
    good: Color(0xFF0AAC23),
    warning: Color(0xFFFBB315),
    critical: Color(0xFFDC3C3D),
    gridLine: Color(0x1F000000),
  );

  static const dark = FinanceColors(
    series1: Color(0xFF338CED),
    series2: Color(0xFFE76624),
    positive: Color(0xFF338CED),
    negative: Color(0xFFEB6263),
    good: Color(0xFF0AAC23),
    warning: Color(0xFFFBB315),
    critical: Color(0xFFDC3C3D),
    gridLine: Color(0x24FFFFFF),
  );

  final Color series1;
  final Color series2;
  final Color positive;
  final Color negative;
  final Color good;
  final Color warning;
  final Color critical;
  final Color gridLine;

  /// Color de estado para una bolsa según su consumo.
  Color forProgress(double progress) => progress > 1
      ? critical
      : progress >= 0.85
          ? warning
          : good;

  @override
  FinanceColors copyWith() => this;

  @override
  FinanceColors lerp(ThemeExtension<FinanceColors>? other, double t) => t < 0.5 ? this : (other as FinanceColors? ?? this);
}

extension FinanceColorsX on BuildContext {
  FinanceColors get financeColors => Theme.of(this).extension<FinanceColors>()!;
}

class AppTheme {
  static const _seed = Color(0xFF1F6F5C);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? const Color(0xFF121413) : const Color(0xFFF6F7F6),
      extensions: [isDark ? FinanceColors.dark : FinanceColors.light],
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: isDark ? const Color(0xFF1B1E1D) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        scrolledUnderElevation: 0,
        backgroundColor: isDark ? const Color(0xFF121413) : const Color(0xFFF6F7F6),
      ),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
      progressIndicatorTheme: const ProgressIndicatorThemeData(linearMinHeight: 8),
    );
  }
}
