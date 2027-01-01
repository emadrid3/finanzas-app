import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../budget/domain/period_summary.dart';

/// En qué va la plata del mes: pagado, por pagar, en quincenas (si hay) y libre.
class MonthBar extends StatelessWidget {
  const MonthBar({super.key, required this.summary});

  final PeriodSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = summary;
    final parts = [
      (label: 'Pagado', value: s.paidTotal, color: scheme.primary),
      (label: 'Por pagar', value: s.pendingToPay, color: AppTheme.amber),
      if (s.allocatedToFortnights > 0)
        (label: 'En quincenas', value: s.allocatedToFortnights, color: const Color(0xFF7C9BE0)),
      (label: s.unallocated < 0 ? 'Te faltan' : 'Libre', value: s.unallocated.abs(), color: AppTheme.free),
    ];
    // Lo que falta no es una parte del ingreso: se dice en el texto, no en la barra.
    final visible = [
      for (final p in parts)
        if (p.value > 0 && p.label != 'Te faltan') p,
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 44,
            child: visible.isEmpty
                ? ColoredBox(color: scheme.surfaceContainerHighest)
                : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final (i, p) in visible.indexed) ...[
                      if (i > 0) const SizedBox(width: 3),
                      Expanded(
                        flex: p.value,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: p.color, borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                    ],
                  ]),
          ),
        ),
      ),
      const SizedBox(height: 12),
      // Tres en fila; con quincenas son cuatro y van de a dos.
      for (var i = 0; i < parts.length; i += parts.length == 4 ? 2 : 3)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final p in parts.skip(i).take(parts.length == 4 ? 2 : 3))
              Expanded(child: _Legend(label: p.label, value: p.value, color: p.color, error: p.label == 'Te faltan')),
          ]),
        ),
    ]);
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.label, required this.value, required this.color, required this.error});

  final String label;
  final int value;
  final Color color;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: error ? scheme.error : color, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant))),
          ]),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              formatMoney(value),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: error ? scheme.error : scheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
