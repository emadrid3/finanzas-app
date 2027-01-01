/// Mezcla de tres vías de los datos de la app, para que dos dispositivos puedan cambiar
/// cosas a la vez sin que uno pise al otro.
///
/// Es lógica pura (sin base de datos ni red). Trabaja sobre las tablas exportadas por
/// `BackupService`: nombre de la tabla → filas en JSON.
library;

import '../../features/budget/domain/income_percentage.dart';

typedef Row = Map<String, dynamic>;
typedef Tables = Map<String, List<Row>>;

/// Columna que apunta a otra tabla. Si es [required], la fila no puede existir sin ella.
class _Ref {
  const _Ref(this.column, this.table, {this.required = false});
  final String column;
  final String table;
  final bool required;
}

/// Lo que la mezcla necesita saber de cada tabla.
class _Spec {
  const _Spec(this.name, {this.refs = const [], this.key = const [], this.amount, this.id = 'id'});
  final String name;
  final List<_Ref> refs;

  /// Columnas que identifican una fila para una persona (ej. mes + tipo + nombre). Vacío
  /// si dos filas iguales son legítimas, como dos consumos del mismo valor el mismo día.
  final List<String> key;

  /// Columna del valor: dos filas nuevas solo se consideran la misma si también coincide.
  final String? amount;
  final String id;
}

const _account = _Ref('accountId', 'accounts');
const _rule = _Ref('ruleId', 'recurring_rules');
const _period = _Ref('periodId', 'periods', required: true);

/// En orden de dependencia: cada tabla va después de las que referencia.
const _specs = [
  _Spec('accounts', refs: [_Ref('parentId', 'accounts')], key: ['type', 'parentId', 'name']),
  _Spec('recurring_rules', refs: [_account], key: ['target', 'startYear', 'startMonth', 'name'], amount: 'amount'),
  _Spec('periods', key: ['year', 'month']),
  _Spec('incomes', refs: [_period, _account, _rule], key: ['periodId', 'name'], amount: 'amount'),
  _Spec('budget_items', refs: [_period, _account, _rule], key: ['periodId', 'kind', 'name'], amount: 'plannedAmount'),
  _Spec('movements', refs: [_Ref('itemId', 'budget_items', required: true), _account]),
  _Spec('fortnight_splits', refs: [_period, _account]),
  _Spec('settings', id: 'key'),
];

/// Mezcla [local] y [remote] partiendo de [base], la última versión que ambos compartieron.
///
/// * Lo que cambió un solo lado se conserva, campo por campo.
/// * Si los dos cambiaron el mismo campo, gana [local].
/// * Si un lado borró una fila y el otro la cambió (o le registró algo), la fila se
///   conserva: es preferible borrar de nuevo que perder un dato sin darse cuenta.
Tables mergeTables({required Tables base, required Tables local, required Tables remote}) {
  final r = _realign(remote, base);
  final l = _realign(local, base, against: r);
  final merged = {
    for (final s in _specs) s.name: _mergeRows(s, _byId(s, base), _byId(s, l), _byId(s, r)),
  };
  _repairReferences(merged, [l, r, base]);
  _restoreRules(merged);
  return {
    for (final s in _specs)
      s.name: s.id == 'id'
          ? (merged[s.name]!.values.toList()..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int)))
          : merged[s.name]!.values.toList(),
  };
}

Map<Object, Row> _byId(_Spec s, Tables t) => {for (final r in t[s.name] ?? const <Row>[]) r[s.id] as Object: r};

bool _same(Row a, Row b) => a.length == b.length && a.entries.every((e) => b.containsKey(e.key) && b[e.key] == e.value);

// ------------------------------------------------------------------ identidad de las filas

/// Ajusta los ids de las filas nuevas de [side] para que un mismo id signifique la misma
/// fila en todas las versiones. Los ids son autoincrementales: sin esto, dos gastos
/// distintos creados a la vez en dos dispositivos se verían como uno solo.
///
/// Una fila que no está en [base]:
/// 1. si reemplaza a otra que este lado borró (al abrir un mes planeado, sus rubros se
///    borran y se crean de nuevo), toma el id de la anterior;
/// 2. si [against] también la creó (ambos generaron la misma cuota), toma ese id;
/// 3. si su id ya lo usa otra fila de [against], recibe uno nuevo.
Tables _realign(Tables side, Tables base, {Tables against = const {}}) {
  final ids = <String, Map<int, int>>{};
  final out = <String, List<Row>>{};
  for (final s in _specs) {
    final rows = side[s.name] ?? const <Row>[];
    if (s.id != 'id') {
      out[s.name] = rows;
      continue;
    }
    final inBase = _byId(s, base);
    final inOther = _byId(s, against);
    final mine = _byId(s, side);
    final map = ids[s.name] = <int, int>{};
    final replaced = _Pool(inBase.values.where((r) => !mine.containsKey(r['id'])), (r) => _key(s, r));
    final twins = _Pool(
      inOther.values.where((r) => !inBase.containsKey(r['id'])),
      (r) => _key(s, r, withAmount: true),
    );
    var next = [...inBase.keys, ...inOther.keys, ...mine.keys].fold(0, (m, id) => (id as int) > m ? id : m) + 1;
    for (final row in rows) {
      final id = row['id'] as int;
      if (inBase.containsKey(id)) {
        map[id] = id;
        continue;
      }
      final mapped = _mapRefs(s, row, ids);
      map[id] = replaced.take(_key(s, mapped)) ??
          twins.take(_key(s, mapped, withAmount: true)) ??
          (inOther.containsKey(id) ? next++ : id);
    }
    // Con el mapa completo, para los bolsillos que apuntan a una cuenta posterior.
    out[s.name] = [
      for (final row in rows) {..._mapRefs(s, row, ids), 'id': map[row['id']]},
    ];
  }
  return out;
}

Row _mapRefs(_Spec s, Row row, Map<String, Map<int, int>> ids) => {
      ...row,
      for (final ref in s.refs) ref.column: ids[ref.table]?[row[ref.column]] ?? row[ref.column],
    };

String? _key(_Spec s, Row r, {bool withAmount = false}) => s.key.isEmpty
    ? null
    : [
        for (final c in s.key) '${r[c]}'.trim().toLowerCase(),
        if (withAmount && s.amount != null) '${r[s.amount]}',
      ].join('|');

/// Ids disponibles por clave; cada uno se entrega una sola vez.
class _Pool {
  _Pool(Iterable<Row> rows, String? Function(Row) key) {
    for (final r in rows) {
      final k = key(r);
      if (k != null) (_ids[k] ??= []).add(r['id'] as int);
    }
  }
  final _ids = <String, List<int>>{};

  int? take(String? key) {
    final list = _ids[key];
    return list == null || list.isEmpty ? null : list.removeAt(0);
  }
}

// ------------------------------------------------------------------ mezcla

Map<Object, Row> _mergeRows(_Spec s, Map<Object, Row> base, Map<Object, Row> local, Map<Object, Row> remote) {
  final out = <Object, Row>{};
  for (final id in {...remote.keys, ...local.keys}) {
    final b = base[id];
    final l = local[id];
    final r = remote[id];
    if (l != null && r != null) {
      out[id] = _mergeFields(b, l, r);
    } else {
      // Solo la tiene un lado: es nueva, o el otro la borró.
      final only = (l ?? r)!;
      if (b == null || !_same(only, b)) out[id] = {...only};
    }
  }
  return out;
}

Row _mergeFields(Row? base, Row local, Row remote) => {
      for (final k in {...remote.keys, ...local.keys})
        k: base != null && local[k] == base[k] ? remote[k] : local[k],
    };

/// Ninguna fila puede apuntar a otra que ya no existe. Si alguien registró un consumo en
/// una bolsa que el otro lado borró, la bolsa vuelve; las referencias opcionales (cuenta,
/// regla) quedan vacías, igual que al borrarlas en la app.
void _repairReferences(Map<String, Map<Object, Row>> merged, List<Tables> sources) {
  // De hijos a padres: un consumo puede recuperar su bolsa, y la bolsa su mes.
  for (final s in _specs.reversed) {
    for (final ref in s.refs.where((r) => r.required)) {
      final parents = merged[ref.table]!;
      final parentSpec = _specs.firstWhere((p) => p.name == ref.table);
      merged[s.name]!.removeWhere((_, row) {
        final id = row[ref.column] as Object;
        if (parents.containsKey(id)) return false;
        for (final t in sources) {
          final found = _byId(parentSpec, t)[id];
          if (found != null) {
            parents[id] = {...found};
            return false;
          }
        }
        return true;
      });
    }
  }
  for (final s in _specs) {
    for (final ref in s.refs.where((r) => !r.required)) {
      for (final row in merged[s.name]!.values) {
        if (!merged[ref.table]!.containsKey(row[ref.column])) row[ref.column] = null;
      }
    }
  }
}

/// Reglas de la app que dependen de varias filas y la mezcla pudo romper.
void _restoreRules(Map<String, Map<Object, Row>> merged) {
  final periods = merged['periods']!;
  final items = merged['budget_items']!.values;

  // Solo puede haber un mes en curso: queda el más reciente.
  final open = periods.values.where((p) => p['status'] == 'open').toList()
    ..sort((a, b) => _monthIndex(a).compareTo(_monthIndex(b)));
  for (final p in open.take(open.isEmpty ? 0 : open.length - 1)) {
    p['status'] = 'closed';
  }

  // Los rubros en % (diezmo) siguen a los ingresos ya mezclados; los meses cerrados no.
  final income = <Object?, int>{};
  for (final i in merged['incomes']!.values) {
    if (i['countsInTotal'] == true) income[i['periodId']] = (income[i['periodId']] ?? 0) + (i['amount'] as int);
  }
  for (final i in items) {
    final percent = i['percentOfIncome'] as num?;
    if (percent == null || periods[i['periodId']]?['status'] == 'closed') continue;
    i['plannedAmount'] = amountFromPercent(income[i['periodId']] ?? 0, percent.toDouble());
  }

  // Dos abonos hechos en dispositivos distintos pueden completar el pago entre los dos.
  final paid = <Object?, int>{};
  for (final m in merged['movements']!.values) {
    paid[m['itemId']] = (paid[m['itemId']] ?? 0) + (m['amount'] as int);
  }
  for (final i in items) {
    final total = paid[i['id']];
    if (i['kind'] != 'envelope' && total != null && total >= (i['plannedAmount'] as int)) i['isPaid'] = true;
  }
}

int _monthIndex(Row p) => (p['year'] as int) * 12 + (p['month'] as int);
