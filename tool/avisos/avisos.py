#!/usr/bin/env python3
"""Avisos de pagos con la app cerrada (Web Push).

Corre en GitHub Actions dentro del repositorio PRIVADO de datos (ver avisos.yml):
lee datos.json (lo último guardado con "Guardar en GitHub"), calcula los pagos
pendientes del mes en curso que vencen en menos de 3 días o ya vencieron, y los envía
a cada dispositivo de suscripciones.json. Mismas reglas que la app
(lib/features/budget/domain/payment_alerts.dart).

Uso:
  python avisos.py                 # avisos del día
  python avisos.py --prueba        # notificación de prueba a todos los dispositivos
  python avisos.py --nuevas        # confirmación solo a dispositivos recién suscritos

Variables: VAPID_PRIVATE_KEY (PEM), opcional AVISOS_HOY=AAAA-MM-DD (pruebas).
"""
import argparse
import calendar
import datetime as dt
import json
import os
import sys
from zoneinfo import ZoneInfo

URGENT_DAYS = 3
ZONA = ZoneInfo('America/Bogota')
SUB = 'https://emadrid3.github.io'  # remitente VAPID: solo el dominio
MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
         'septiembre', 'octubre', 'noviembre', 'diciembre']


def money(n: int) -> str:
    return ('-' if n < 0 else '') + '$ ' + f'{abs(n):,}'.replace(',', '.')


def alerts(data: dict, today: dt.date) -> list[dict]:
    t = data['tables']
    period = next((p for p in t['periods'] if p['status'] == 'open'), None)
    if period is None:
        return []
    paid_by_item: dict[int, int] = {}
    for m in t.get('movements', []):
        paid_by_item[m['itemId']] = paid_by_item.get(m['itemId'], 0) + m['amount']
    last = calendar.monthrange(period['year'], period['month'])[1]
    out = []
    for i in t['budget_items']:
        if i['periodId'] != period['id'] or i['kind'] == 'envelope' or not i['countsInTotal']:
            continue
        if i.get('dueDay') is None or i['isPaid']:
            continue
        planned = i['plannedAmount']
        remaining = planned - max(0, min(paid_by_item.get(i['id'], 0), planned))
        if remaining <= 0:
            continue
        due = dt.date(period['year'], period['month'], max(1, min(i['dueDay'], last)))
        days = (due - today).days
        if days >= URGENT_DAYS:
            continue
        when = {0: 'vence hoy', 1: 'vence mañana', -1: 'venció ayer'}.get(
            days, f'venció hace {-days} días' if days < 0 else f'vence en {days} días')
        out.append({
            'date': due,
            'tag': f"pago-{period['id']}-{i['id']}-{today.isoformat()}",
            'title': f"{i['name']} {when}",
            'body': f"{'Por pagar' if remaining == planned else 'Faltan'} {money(remaining)} · "
                    f"{due.day} de {MESES[due.month - 1]}",
        })
    out.sort(key=lambda a: a['date'])
    return [{k: v for k, v in a.items() if k != 'date'} for a in out]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--datos', default='datos.json')
    ap.add_argument('--suscripciones', default='suscripciones.json')
    g = ap.add_mutually_exclusive_group()
    g.add_argument('--prueba', action='store_true')
    g.add_argument('--nuevas', action='store_true')
    ap.add_argument('--simular', action='store_true', help='mostrar sin enviar')
    args = ap.parse_args()

    today = dt.date.fromisoformat(os.environ['AVISOS_HOY']) if os.environ.get('AVISOS_HOY') \
        else dt.datetime.now(ZONA).date()
    try:
        subs_doc = json.load(open(args.suscripciones, encoding='utf-8'))
    except FileNotFoundError:
        subs_doc = {'suscripciones': []}
    subs = subs_doc.get('suscripciones', [])

    if args.prueba or args.nuevas:
        messages = [{'tag': f'prueba-{today.isoformat()}',
                     'title': 'Avisos con la app cerrada activados' if args.nuevas else 'Prueba de avisos',
                     'body': 'Así te llegará cada mañana el aviso de los pagos que vencen en menos de 3 días.'}]
        if args.nuevas:
            limit = dt.datetime.now(dt.timezone.utc) - dt.timedelta(minutes=30)
            subs = [s for s in subs if dt.datetime.fromisoformat(s.get('creada', '1970-01-01T00:00:00+00:00')) > limit]
    else:
        messages = alerts(json.load(open(args.datos, encoding='utf-8')), today)

    print(f'{today}: {len(messages)} aviso(s), {len(subs)} dispositivo(s)')
    if args.simular:
        for m in messages:
            print(f"  {m['title']} — {m['body']}")
        return 0
    if not messages or not subs:
        return 0

    from py_vapid import Vapid
    from pywebpush import WebPushException, webpush
    vapid = Vapid.from_pem(os.environ['VAPID_PRIVATE_KEY'].encode())
    gone = set()
    for s in subs:
        for m in messages[:6]:
            try:
                webpush(subscription_info={'endpoint': s['endpoint'], 'keys': s['keys']},
                        data=json.dumps(m, ensure_ascii=False), vapid_private_key=vapid,
                        vapid_claims={'sub': SUB}, ttl=12 * 3600)
            except WebPushException as e:
                code = e.response.status_code if e.response is not None else None
                print(f"  {s.get('dispositivo', '?')}: error {code}")
                if code in (404, 410):  # el dispositivo canceló la suscripción
                    gone.add(s['endpoint'])
                    break
        else:
            print(f"  {s.get('dispositivo', '?')}: enviado")
    if gone:
        subs_doc['suscripciones'] = [s for s in subs_doc['suscripciones'] if s['endpoint'] not in gone]
        with open(args.suscripciones, 'w', encoding='utf-8') as f:
            json.dump(subs_doc, f, ensure_ascii=False, indent=1)
    return 0


if __name__ == '__main__':
    sys.exit(main())
