/// Rubros que se calculan como porcentaje del ingreso del mes (ej. el diezmo).
library;

/// El diezmo es el 10 % de los ingresos.
const double tithePercent = 10;

String _normalize(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[áà]'), 'a')
    .replaceAll(RegExp('[éè]'), 'e')
    .replaceAll(RegExp('[íì]'), 'i')
    .replaceAll(RegExp('[óò]'), 'o')
    .replaceAll(RegExp('[úù]'), 'u')
    .trim();

/// Porcentaje que se aplica por defecto a un rubro según su nombre: "Diezmo" → 10 %.
/// Variantes como "Diezmo 2 (…)" no se tocan: eran montos puntuales.
double? defaultPercentFor(String name) => _normalize(name) == 'diezmo' ? tithePercent : null;

/// Valor en pesos de [percent] % de [income], redondeado al peso.
int amountFromPercent(int income, double percent) => (income * percent / 100).round();

/// "10 %" o "12,5 %".
String formatPercent(double percent) =>
    '${percent == percent.roundToDouble() ? percent.toInt() : percent.toString().replaceAll('.', ',')} %';
