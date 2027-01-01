import 'package:flutter/material.dart';

/// Color de una bolsa: [fill] es el nivel (lo que queda) y [background] lo ya gastado.
@immutable
class EnvelopeColor {
  const EnvelopeColor(this.background, this.fill);
  final Color background;
  final Color fill;

  /// Colores en el orden en que se muestran las bolsas; se repiten si hay más de seis.
  /// El texto va encima con `onSurface`: todos los pares dan contraste de sobra (AA).
  static const _light = [
    EnvelopeColor(Color(0xFFE6F6F0), Color(0xFFA5E0CB)),
    EnvelopeColor(Color(0xFFE8F0FD), Color(0xFFB3CEF9)),
    EnvelopeColor(Color(0xFFFFF1DB), Color(0xFFF9C777)),
    EnvelopeColor(Color(0xFFF1ECFC), Color(0xFFCFBFF5)),
    EnvelopeColor(Color(0xFFFDEBEF), Color(0xFFF6B9C7)),
    EnvelopeColor(Color(0xFFEFF4DC), Color(0xFFCFDD8E)),
  ];
  static const _dark = [
    EnvelopeColor(Color(0xFF17312A), Color(0xFF27604D)),
    EnvelopeColor(Color(0xFF1B2A45), Color(0xFF2E4F88)),
    EnvelopeColor(Color(0xFF38290F), Color(0xFF75510F)),
    EnvelopeColor(Color(0xFF2A2342), Color(0xFF51427F)),
    EnvelopeColor(Color(0xFF3B1F28), Color(0xFF7A3A4D)),
    EnvelopeColor(Color(0xFF2A3014), Color(0xFF566322)),
  ];

  static EnvelopeColor of(BuildContext context, int index) {
    final colors = Theme.of(context).brightness == Brightness.dark ? _dark : _light;
    return colors[index % colors.length];
  }
}
