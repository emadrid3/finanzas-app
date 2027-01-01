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
  static const fontFamily = 'Bricolage Grotesque';

  /// Tinta: textos, botones principales y lo ya pagado.
  static const ink = Color(0xFF1D2433);

  /// Ámbar: lo que falta por pagar y la acción de registrar un gasto.
  static const amber = Color(0xFFF2A33A);

  /// Verde: el dinero libre.
  static const free = Color(0xFF35B58C);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final background = isDark ? const Color(0xFF12161F) : Colors.white;
    final onBackground = isDark ? const Color(0xFFEDF0F6) : ink;
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF3F5F9E), brightness: brightness).copyWith(
      primary: isDark ? const Color(0xFFDCE3F2) : ink,
      onPrimary: isDark ? ink : Colors.white,
      primaryContainer: isDark ? const Color(0xFF2A3244) : const Color(0xFFE9ECF2),
      onPrimaryContainer: onBackground,
      secondary: amber,
      onSecondary: ink,
      secondaryContainer: isDark ? const Color(0xFF2A3244) : const Color(0xFFE9ECF2),
      onSecondaryContainer: onBackground,
      surface: background,
      onSurface: onBackground,
      onSurfaceVariant: isDark ? const Color(0xFFAEB7C8) : const Color(0xFF586174),
      inverseSurface: isDark ? const Color(0xFF2A3244) : ink,
      onInverseSurface: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      // El espaciado entre letras de Material está pensado para Roboto.
      typography: Typography.material2021(
        colorScheme: scheme,
        englishLike: Typography.englishLike2021.apply(letterSpacingFactor: 0),
      ),
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      extensions: [isDark ? FinanceColors.dark : FinanceColors.light],
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: isDark ? const Color(0xFF1B2130) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        scrolledUnderElevation: 0,
        backgroundColor: background,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 24,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: onBackground,
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
      progressIndicatorTheme: const ProgressIndicatorThemeData(linearMinHeight: 8),
    );
  }
}
