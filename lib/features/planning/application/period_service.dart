import '../../../core/utils/year_month.dart';
import '../../budget/domain/budget_repository.dart';
import '../../budget/domain/entities.dart';
import '../domain/month_draft.dart';
import '../domain/month_planner.dart';
import '../domain/planning_repository.dart';

/// Casos de uso del ciclo mensual: iniciar mes, cerrar mes, planear meses futuros y
/// convertir un mes o la plantilla en reglas recurrentes.
class PeriodService {
  PeriodService(this._budget, this._planning, [this._planner = const MonthPlanner()]);

  final BudgetRepository _budget;
  final PlanningRepository _planning;
  final MonthPlanner _planner;

  Future<Period?> openPeriod() async {
    final periods = await _budget.getPeriods();
    for (final p in periods) {
      if (p.status == PeriodStatus.open) return p;
    }
    return null;
  }

  /// Último mes real (abierto o cerrado) anterior a [ym].
  Future<Period?> _previousReal(YearMonth ym) async {
    final periods = await _budget.getPeriods();
    Period? best;
    for (final p in periods) {
      final real = p.status == PeriodStatus.open || p.status == PeriodStatus.closed;
      if (real && p.ym < ym && (best == null || p.ym > best.ym)) best = p;
    }
    return best;
  }

  /// Mes sugerido para iniciar: el siguiente al último mes real, o el mes actual.
  Future<YearMonth> suggestedNextMonth() async {
    final open = await openPeriod();
    if (open != null) return open.ym.next;
    final last = await _previousReal(const YearMonth(9999, 12));
    final now = YearMonth.now();
    if (last == null) return now;
    return last.ym.next > now ? last.ym.next : now;
  }

  /// Borrador para [ym]. Si el mes ya está planeado se parte de él (refrescando las
  /// reglas); si no, se clona el mes anterior y se aplican las reglas.
  Future<MonthDraft> draftFor(YearMonth ym, {bool cloneFromPrevious = true}) async {
    final rules = await _planning.getRules();
    final existing = await _budget.findPeriod(ym);
    if (existing != null && existing.status == PeriodStatus.planned) {
      final detail = await _budget.getPeriodDetail(existing.id);
      return _planner.refreshPlanned(planned: detail!, rules: rules);
    }
    final prev = await _previousReal(ym);
    final prevDetail = prev == null ? null : await _budget.getPeriodDetail(prev.id);
    return _planner.draftNextMonth(
      ym: ym,
      rules: rules,
      previous: prevDetail,
      cloneFromPrevious: cloneFromPrevious,
    );
  }

  /// Abre el mes del borrador. Falla si ya hay otro mes en curso.
  Future<int> startMonth(MonthDraft draft) async {
    final open = await openPeriod();
    if (open != null && open.ym != draft.ym) {
      throw StateError('Ya hay un mes en curso (${open.label}). Ciérralo primero.');
    }
    final existing = await _budget.findPeriod(draft.ym);
    if (existing != null && existing.status == PeriodStatus.closed) {
      throw StateError('${draft.ym.label} ya está cerrado.');
    }
    return _budget.upsertPeriodFromDraft(draft, PeriodStatus.open);
  }

  /// Cierra el mes en curso (lo archiva en el historial) y abre el siguiente.
  Future<int> closeAndStartNext(int openPeriodId, MonthDraft nextDraft) async {
    await _budget.setStatus(openPeriodId, PeriodStatus.closed);
    return startMonth(nextDraft);
  }

  Future<void> closeOnly(int periodId) => _budget.setStatus(periodId, PeriodStatus.closed);

  Future<void> reopen(int periodId) => activate(periodId);

  /// Pone [periodId] en curso (sirve para reabrir un mes cerrado o abrir uno planeado).
  /// Conserva todo lo registrado: rubros, pagos marcados y consumos.
  ///
  /// Solo puede haber un mes en curso: si ya hay otro, [currentOpenBecomes] dice qué
  /// hacer con él (cerrarlo o devolverlo a planeado); si es nulo, falla.
  Future<void> activate(int periodId, {PeriodStatus? currentOpenBecomes}) async {
    assert(currentOpenBecomes == null ||
        currentOpenBecomes == PeriodStatus.closed ||
        currentOpenBecomes == PeriodStatus.planned);
    final target = (await _budget.getPeriodDetail(periodId))?.period;
    if (target == null) throw StateError('El mes no existe.');
    if (target.status == PeriodStatus.template) throw StateError('La plantilla no se puede abrir.');
    if (target.status == PeriodStatus.open) return;
    final open = await openPeriod();
    if (open != null) {
      if (currentOpenBecomes == null) {
        throw StateError('Ya hay un mes en curso (${open.label}). Ciérralo antes de abrir otro.');
      }
      await _budget.setStatus(open.id, currentOpenBecomes);
    }
    await _budget.setStatus(periodId, PeriodStatus.open);
  }

  /// Devuelve un mes en curso a "planeado" (sin borrar nada) para abrirlo más adelante.
  Future<void> postpone(int periodId) async {
    final p = (await _budget.getPeriodDetail(periodId))?.period;
    if (p == null || p.status != PeriodStatus.open) return;
    await _budget.setStatus(periodId, PeriodStatus.planned);
  }

  /// Genera (o actualiza) los meses planeados [from] … [from]+[months]-1 con las reglas.
  /// Los meses abiertos o cerrados no se tocan. Devuelve cuántos meses se crearon o
  /// actualizaron.
  Future<int> planAhead({required YearMonth from, required int months}) async {
    final rules = await _planning.getRules();
    var count = 0;
    for (var i = 0; i < months; i++) {
      final ym = from.plus(i);
      final existing = await _budget.findPeriod(ym);
      final MonthDraft draft;
      if (existing == null) {
        draft = MonthDraft(ym: ym, lines: _planner.linesFromRules(rules, ym));
      } else if (existing.status == PeriodStatus.planned) {
        final detail = await _budget.getPeriodDetail(existing.id);
        draft = _planner.refreshPlanned(planned: detail!, rules: rules);
      } else {
        continue;
      }
      await _budget.upsertPeriodFromDraft(draft, PeriodStatus.planned);
      count++;
    }
    return count;
  }

  /// Crea reglas recurrentes con todas las líneas de un mes o de la plantilla.
  Future<int> createRulesFrom(int periodId, {required YearMonth start, int? durationMonths}) async {
    final detail = await _budget.getPeriodDetail(periodId);
    if (detail == null) return 0;
    final rules = _planner.rulesFromPeriod(detail, start: start, durationMonths: durationMonths);
    await _planning.saveRules(rules);
    return rules.length;
  }
}
