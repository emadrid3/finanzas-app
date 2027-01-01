import 'package:flutter/material.dart';

import '../../../core/theme/envelope_palette.dart';
import '../../../core/utils/money.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/period_summary.dart';

/// Bolsas del mes como recipientes de color: el nivel es lo que queda por gastar.
class EnvelopeGrid extends StatelessWidget {
  const EnvelopeGrid({super.key, required this.envelopes, required this.onTap, required this.onAdd});

  final List<EnvelopeStatus> envelopes;
  final ValueChanged<BudgetItem> onTap;
  final VoidCallback onAdd;

  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final columns = (c.maxWidth / 190).floor().clamp(2, 4);
        final size = Size(
          (c.maxWidth - _gap * (columns - 1)) / columns,
          // Crece con el tamaño de letra del sistema para que nada se corte.
          MediaQuery.textScalerOf(context).scale(164),
        );
        return Wrap(spacing: _gap, runSpacing: _gap, children: [
          for (final (i, e) in envelopes.indexed)
            SizedBox.fromSize(
              size: size,
              child: _EnvelopeCard(status: e, color: EnvelopeColor.of(context, i), onTap: () => onTap(e.item)),
            ),
          SizedBox.fromSize(size: size, child: _AddCard(onTap: onAdd)),
        ]);
      });
}

/// Texto corto del estado de una bolsa: "de $ 500.000", "Casi agotada", "Te pasaste"…
String envelopeNote(EnvelopeStatus e) {
  if (e.isOverspent) return 'Te pasaste';
  if (e.budget > 0 && e.remaining == 0) return 'Agotada';
  if (e.progress >= 0.85) return 'Casi agotada';
  return 'de ${formatMoney(e.budget)}';
}

class _EnvelopeCard extends StatelessWidget {
  const _EnvelopeCard({required this.status, required this.color, required this.onTap});

  final EnvelopeStatus status;
  final EnvelopeColor color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final over = status.isOverspent;
    final onColor = over ? scheme.onErrorContainer : scheme.onSurface;
    return Semantics(
      button: true,
      label: 'Registrar gasto en ${status.item.name}',
      child: Material(
        color: over ? scheme.errorContainer : color.background,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          if (!over) EnvelopeLevel(level: 1 - status.progress, color: color.fill),
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  status.item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w600, color: onColor),
                ),
                Text(envelopeNote(status), style: TextStyle(fontSize: 13, color: onColor)),
                const Spacer(),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatMoney(status.remaining),
                    style: TextStyle(
                      fontSize: 27,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: onColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Nivel de una bolsa: [level] va de 0 (vacía) a 1 (llena) y se mueve al cambiar.
class EnvelopeLevel extends StatelessWidget {
  const EnvelopeLevel({super.key, required this.level, required this.color});

  final double level;
  final Color color;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.bottomCenter,
        child: AnimatedFractionallySizedBox(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          alignment: Alignment.bottomCenter,
          widthFactor: 1,
          heightFactor: level.clamp(0, 1).toDouble(),
          child: ColoredBox(color: color),
        ),
      );
}

class _AddCard extends StatelessWidget {
  const _AddCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _DashedBorder(scheme.outline),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Center(
            child: Text(
              'Nueva bolsa',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}

/// Borde punteado redondeado (Flutter no trae uno).
class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final border = Path()
      ..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(1), const Radius.circular(21)));
    for (final m in border.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 11) {
        canvas.drawPath(m.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
