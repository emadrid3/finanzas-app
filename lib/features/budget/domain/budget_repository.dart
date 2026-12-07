import '../../../core/utils/year_month.dart';
import '../../planning/domain/month_draft.dart';
import 'entities.dart';

/// Acceso a periodos, ingresos, rubros, consumos y quincenas.
///
/// Las entidades con `id == 0` se insertan; las demás se actualizan.
abstract interface class BudgetRepository {
  Stream<List<Period>> watchPeriods();

  Stream<PeriodDetail?> watchPeriodDetail(int periodId);

  Future<PeriodDetail?> getPeriodDetail(int periodId);

  /// Todos los meses (sin plantillas) con su detalle, ordenados cronológicamente.
  Stream<List<PeriodDetail>> watchAllDetails();

  Future<Period?> findPeriod(YearMonth ym);

  Future<List<Period>> getPeriods();

  Future<void> saveIncome(Income income);
  Future<void> deleteIncome(int id);

  Future<void> saveItem(BudgetItem item);
  Future<void> deleteItem(int id);
  Future<void> setItemPaid(int id, bool paid);

  /// Compra en cuotas pagada por completo este mes: el rubro queda pagado por
  /// [totalPaid] y deja de pasar a los meses siguientes.
  Future<void> settleItem(int id, int totalPaid);

  /// Deshace [settleItem]: vuelve el valor de la cuota y a pendiente.
  Future<void> unsettleItem(int id);

  Future<void> saveMovement(Movement movement);
  Future<void> deleteMovement(int id);

  Future<void> saveSplit(FortnightSplit split);
  Future<void> deleteSplit(int id);

  Future<void> updateNotes(int periodId, String? notes);

  /// Crea el mes de [draft] con [status]. Si ya existe (p. ej. planeado), reemplaza sus
  /// ingresos y rubros por los del borrador conservando sus notas.
  Future<int> upsertPeriodFromDraft(MonthDraft draft, PeriodStatus status);

  Future<void> setStatus(int periodId, PeriodStatus status);

  Future<void> deletePeriod(int periodId);
}
