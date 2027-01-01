import 'package:finanzas_personales/core/sync/merge.dart';
import 'package:flutter_test/flutter_test.dart';

Row period(int id, int month, {String status = 'open'}) =>
    {'id': id, 'year': 2027, 'month': month, 'status': status, 'notes': null};

Row income(int id, int amount, {int periodId = 1, String name = 'Sueldo'}) => {
      'id': id,
      'periodId': periodId,
      'name': name,
      'amount': amount,
      'accountId': null,
      'countsInTotal': true,
      'ruleId': null,
    };

Row item(int id, String name, int amount,
        {int periodId = 1, String kind = 'fixed', bool isPaid = false, double? percent, int? accountId}) =>
    {
      'id': id,
      'periodId': periodId,
      'name': name,
      'kind': kind,
      'plannedAmount': amount,
      'accountId': accountId,
      'isPaid': isPaid,
      'percentOfIncome': percent,
      'ruleId': null,
    };

Row movement(int id, int itemId, int amount) =>
    {'id': id, 'itemId': itemId, 'date': 0, 'amount': amount, 'accountId': null, 'note': null};

Row account(int id, String name) => {'id': id, 'name': name, 'type': 'bank', 'parentId': null};

Tables data({
  List<Row>? periods,
  List<Row> accounts = const [],
  List<Row> incomes = const [],
  List<Row> items = const [],
  List<Row> movements = const [],
}) =>
    {
      'accounts': accounts,
      'recurring_rules': [],
      'periods': periods ?? [period(1, 1)],
      'incomes': incomes,
      'budget_items': items,
      'movements': movements,
      'fortnight_splits': [],
      'settings': [
        {'key': 'seed.version', 'value': '1'},
      ],
    };

void main() {
  final arriendo = item(1, 'Arriendo', 900);
  final gasolina = item(2, 'Gasolina', 300, kind: 'envelope');
  final base = data(items: [arriendo, gasolina]);

  test('cambios en campos distintos de la misma fila: quedan los dos', () {
    final m = mergeTables(
      base: base,
      local: data(items: [{...arriendo, 'isPaid': true}, gasolina]),
      remote: data(items: [{...arriendo, 'plannedAmount': 950}, gasolina]),
    );
    expect(m['budget_items']!.first, {...arriendo, 'isPaid': true, 'plannedAmount': 950});
  });

  test('el mismo campo cambiado en los dos: gana este dispositivo', () {
    final m = mergeTables(
      base: base,
      local: data(items: [{...arriendo, 'plannedAmount': 910}, gasolina]),
      remote: data(items: [{...arriendo, 'plannedAmount': 950}, gasolina]),
    );
    expect(m['budget_items']!.first['plannedAmount'], 910);
  });

  test('filas nuevas con el mismo id en cada lado: no se confunden, y sus consumos las siguen', () {
    final m = mergeTables(
      base: base,
      local: data(
        items: [arriendo, gasolina, item(3, 'Mercado', 500, kind: 'envelope')],
        movements: [movement(1, 3, 40), movement(2, 2, 10)],
      ),
      remote: data(
        items: [arriendo, gasolina, item(3, 'Ropa', 200, kind: 'envelope')],
        movements: [movement(1, 3, 70)],
      ),
    );
    final names = {for (final i in m['budget_items']!) i['id']: i['name']};
    expect(names.values, unorderedEquals(['Arriendo', 'Gasolina', 'Ropa', 'Mercado']));
    expect({for (final x in m['movements']!) '${names[x['itemId']]} ${x['amount']}'},
        {'Ropa 70', 'Mercado 40', 'Gasolina 10'});
    expect(m['movements']!.map((x) => x['id']).toSet(), hasLength(3));
  });

  test('dos consumos idénticos hechos en dispositivos distintos son dos consumos', () {
    final m = mergeTables(
      base: base,
      local: data(items: [arriendo, gasolina], movements: [movement(1, 2, 50)]),
      remote: data(items: [arriendo, gasolina], movements: [movement(1, 2, 50)]),
    );
    expect(m['movements'], hasLength(2));
  });

  test('los dos crearon el mismo mes y los mismos gastos: no se duplican', () {
    Tables conFebrero(int periodId, int itemId) => data(
          periods: [period(1, 1), period(periodId, 2, status: 'planned')],
          items: [arriendo, gasolina, item(itemId, 'Arriendo', 900, periodId: periodId)],
        );
    final m = mergeTables(base: base, local: conFebrero(7, 9), remote: conFebrero(2, 3));
    expect(m['periods'], hasLength(2));
    expect(m['budget_items'], hasLength(3));
    expect(m['budget_items']!.last['periodId'], m['periods']!.last['id']);
  });

  test('gastos nuevos con el mismo nombre y distinto valor: se conservan ambos', () {
    final m = mergeTables(
      base: base,
      local: data(items: [arriendo, gasolina, item(3, 'Farmacia', 20)]),
      remote: data(items: [arriendo, gasolina, item(3, 'Farmacia', 50)]),
    );
    expect(m['budget_items']!.where((i) => i['name'] == 'Farmacia').map((i) => i['plannedAmount']),
        unorderedEquals([20, 50]));
  });

  test('un lado abre el mes (recrea los gastos) y el otro marca un pago: el pago se conserva', () {
    final m = mergeTables(
      base: base,
      local: data(items: [item(10, 'Arriendo', 900), item(11, 'Gasolina', 300, kind: 'envelope')]),
      remote: data(items: [{...arriendo, 'isPaid': true}, gasolina]),
    );
    expect(m['budget_items'], [{...arriendo, 'isPaid': true}, gasolina]);
  });

  test('borrar: se respeta si el otro no la tocó; si la cambió, se conserva', () {
    final sinArriendo = data(items: [gasolina]);
    expect(mergeTables(base: base, local: sinArriendo, remote: base)['budget_items'], [gasolina]);
    expect(mergeTables(base: base, local: base, remote: sinArriendo)['budget_items'], [gasolina]);
    final cambiado = {...arriendo, 'plannedAmount': 950};
    final m = mergeTables(base: base, local: sinArriendo, remote: data(items: [cambiado, gasolina]));
    expect(m['budget_items'], [cambiado, gasolina]);
  });

  test('consumo en una bolsa que el otro borró: la bolsa vuelve con su consumo', () {
    final m = mergeTables(
      base: base,
      local: data(items: [arriendo, gasolina], movements: [movement(1, 2, 80)]),
      remote: data(items: [arriendo]),
    );
    expect(m['budget_items'], [arriendo, gasolina]);
    expect(m['movements'], hasLength(1));
  });

  test('cuenta borrada en un lado y usada en el otro: el gasto queda sin cuenta', () {
    final conCuenta = data(accounts: [account(1, 'Nequi')], items: [arriendo, gasolina]);
    final m = mergeTables(
      base: conCuenta,
      local: data(accounts: [account(1, 'Nequi')], items: [{...arriendo, 'accountId': 1}, gasolina]),
      remote: data(items: [arriendo, gasolina]),
    );
    expect(m['accounts'], isEmpty);
    expect(m['budget_items']!.first['accountId'], isNull);
  });

  test('el diezmo sigue a los ingresos mezclados', () {
    final diezmo = item(1, 'Diezmo', 100, percent: 10);
    final m = mergeTables(
      base: data(incomes: [income(1, 1000)], items: [diezmo]),
      local: data(incomes: [income(1, 1000), income(2, 500, name: 'Clases')], items: [{...diezmo, 'plannedAmount': 150}]),
      remote: data(incomes: [income(1, 1000), income(2, 300, name: 'Freelance')], items: [{...diezmo, 'plannedAmount': 130}]),
    );
    expect(m['incomes'], hasLength(3));
    expect(m['budget_items']!.single['plannedAmount'], 180);
  });

  test('dos abonos que entre ambos completan el pago: queda pagado', () {
    final m = mergeTables(
      base: base,
      local: data(items: [arriendo, gasolina], movements: [movement(1, 1, 500)]),
      remote: data(items: [arriendo, gasolina], movements: [movement(1, 1, 400)]),
    );
    expect(m['budget_items']!.first['isPaid'], isTrue);
  });

  test('nunca quedan dos meses en curso', () {
    final m = mergeTables(
      base: data(periods: [period(1, 1, status: 'closed'), period(2, 2, status: 'planned')]),
      local: data(periods: [period(1, 1), period(2, 2, status: 'planned')]),
      remote: data(periods: [period(1, 1, status: 'closed'), period(2, 2)]),
    );
    expect(m['periods']!.map((p) => p['status']), ['closed', 'open']);
  });
}
