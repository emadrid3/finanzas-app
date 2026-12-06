#!/usr/bin/env python3
"""Convierte Finanzas.xlsx en la semilla histórica de la app (assets/seed/historico.json).

Sólo usa la librería estándar de Python. Uso:

    python3 tool/import_excel.py ../Finanzas.xlsx assets/seed/historico.json

Cada pestaña mensual del Excel tiene los mismos bloques, aunque las filas cambian
de un mes a otro, así que se localizan por etiqueta y no por dirección de celda:

    A/B  Ingresos Fijos       (hasta la fila "Total")
    G/H  Gastos Fijos         (hasta la fila "Total")
    M/N  Otros Gastos         (suscripciones, hasta "Total")
    G/H  Gastos Fijos Ahorros (bajo el encabezado de ese nombre, hasta "Total")
    D/E  Resumen              (Ingresos, Gastos Fijos, Otros Gastos, Ahorros, Restante Mes)

Los totales calculados se comparan con los del resumen del Excel; si no cuadran el
script falla, de modo que la semilla siempre refleja exactamente la hoja.
"""
from __future__ import annotations

import json
import re
import sys
import unicodedata
import xml.etree.ElementTree as ET
import zipfile
from datetime import date

NS = {
    "m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main",
    "r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships",
}
MONTHS = {
    "ene": 1, "feb": 2, "mar": 3, "abr": 4, "abi": 4, "may": 5, "jun": 6,
    "jul": 7, "ago": 8, "sep": 9, "oct": 10, "nov": 11, "dic": 12,
}
MONTH_NAMES = [
    "", "Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio", "Julio",
    "Agosto", "Septiembre", "Octubre", "Noviembre", "Diciembre",
]
# Rubros que en la app se manejan como "bolsa" (tope + consumos con fecha).
ENVELOPE_PATTERNS = [r"^gasolina", r"^parqueadero"]
INSTALLMENT_RE = re.compile(r"\(?\s*(\d{1,2})\s*/\s*(\d{1,2})\s*\)?")
CHECK_MARKS = {"✔️": True, "✔": True, "x": False, "X": False}
TEMPLATE_SHEETS = {"gastos minimo mes"}


def strip_accents(s: str) -> str:
    return "".join(c for c in unicodedata.normalize("NFD", s) if unicodedata.category(c) != "Mn")


def col_row(ref: str) -> tuple[str, int]:
    m = re.match(r"([A-Z]+)(\d+)", ref)
    return m.group(1), int(m.group(2))


def read_workbook(path: str):
    z = zipfile.ZipFile(path)
    shared: list[str] = []
    if "xl/sharedStrings.xml" in z.namelist():
        root = ET.fromstring(z.read("xl/sharedStrings.xml"))
        for si in root.findall("m:si", NS):
            shared.append("".join(t.text or "" for t in si.iter(f"{{{NS['m']}}}t")))
    wb = ET.fromstring(z.read("xl/workbook.xml"))
    rels = ET.fromstring(z.read("xl/_rels/workbook.xml.rels"))
    targets = {r.get("Id"): r.get("Target") for r in rels}
    for sheet in wb.find("m:sheets", NS):
        target = targets[sheet.get(f"{{{NS['r']}}}id")].lstrip("/")
        if not target.startswith("xl/"):
            target = "xl/" + target
        root = ET.fromstring(z.read(target))
        cells: dict[tuple[str, int], str] = {}
        formulas: dict[tuple[str, int], str] = {}
        for c in root.iter(f"{{{NS['m']}}}c"):
            f = c.find("m:f", NS)
            if f is not None and f.text:
                formulas[col_row(c.get("r"))] = f.text
            v = c.find("m:v", NS)
            if v is None or v.text is None:
                continue
            value = shared[int(v.text)] if c.get("t") == "s" else v.text
            cells[col_row(c.get("r"))] = value.strip() if isinstance(value, str) else value
        yield sheet.get("name"), cells, formulas


def parse_period(name: str) -> tuple[int, int] | None:
    norm = strip_accents(name).lower()
    year_m = re.search(r"(20\d{2})", norm)
    month = None
    for word in re.findall(r"[a-z]+", norm):
        if word[:3] in MONTHS and word != "mes":
            month = MONTHS[word[:3]]
            break
    if month is None:
        return None
    # "Mes Abirl" no trae año: es la primera hoja, antes de "Mes Mayo 2022".
    year = int(year_m.group(1)) if year_m else 2022
    return year, month


def to_int(value: str | None) -> int:
    if value in (None, ""):
        return 0
    try:
        return int(round(float(value)))
    except ValueError:
        return 0


def is_number(value: str | None) -> bool:
    try:
        float(value)  # type: ignore[arg-type]
        return True
    except (TypeError, ValueError):
        return False


def split_installment(name: str) -> tuple[str, int | None, int | None]:
    m = INSTALLMENT_RE.search(name)
    if not m:
        return name.strip(), None, None
    current, total = int(m.group(1)), int(m.group(2))
    if not (0 < current <= total):
        return name.strip(), None, None
    clean = (name[: m.start()] + name[m.end():]).strip(" -")
    return re.sub(r"\s{2,}", " ", clean), current, total


def sum_range(formulas, value_col, total_row):
    """Filas que suma realmente la fórmula del Total, p. ej. SUM(H3:J15) → (3, 15)."""
    f = formulas.get((value_col, total_row), "")
    m = re.match(r"SUM\([A-Z]+(\d+):[A-Z]+(\d+)\)", f.replace("$", ""))
    return (int(m.group(1)), int(m.group(2))) if m else None


def read_block(cells, name_col, value_col, start_row, kind, mark_cols=(), formulas=None, used=None):
    """Lee filas desde start_row hasta la fila cuyo nombre es 'Total'.

    Si la fórmula del Total no cubre alguna fila (pasa en Julio 2023), ese rubro se
    importa con countsInTotal=False para respetar el total que mostraba el Excel.
    """
    used = used if used is not None else set()
    items, rows, row = [], [], start_row
    last_row = max((r for (_, r) in cells), default=0)
    while row <= last_row:
        label = cells.get((name_col, row))
        if label is not None and label.lower() == "total":
            used.update({(name_col, row), (value_col, row)})
            rng = sum_range(formulas or {}, value_col, row)
            for it, r in zip(items, rows):
                it["countsInTotal"] = rng is None or rng[0] <= r <= rng[1]
            return items, row
        if label and not is_number(label):
            name, inst_cur, inst_tot = split_installment(label)
            item_kind = kind
            if kind == "fixed" and any(re.search(p, strip_accents(name).lower()) for p in ENVELOPE_PATTERNS):
                item_kind = "envelope"
            paid = None
            for mc in mark_cols:
                mark = cells.get((mc, row))
                if mark in CHECK_MARKS:
                    paid = CHECK_MARKS[mark]
            items.append({
                "name": name,
                "kind": item_kind,
                "amount": to_int(cells.get((value_col, row))),
                "installmentCurrent": inst_cur,
                "installmentTotal": inst_tot,
                "isPaid": paid,
            })
            rows.append(row)
            used.update({(name_col, row), (value_col, row), *((mc, row) for mc in mark_cols)})
        row += 1
    raise ValueError(f"No se encontró 'Total' para el bloque {name_col}{start_row}")


def find_label(cells, col, text, min_row=1):
    for (c, r), v in sorted(cells.items(), key=lambda kv: kv[0][1]):
        if c == col and r >= min_row and isinstance(v, str) and v.lower() == text.lower():
            return r
    return None


def parse_sheet(name: str, cells, formulas):
    used: set[tuple[str, int]] = {(c, 1) for c in "ABGHMN"}
    kw = {"formulas": formulas, "used": used}
    incomes, _ = read_block(cells, "A", "B", 3, "income", **kw)
    fixed, fixed_total_row = read_block(cells, "G", "H", 3, "fixed", mark_cols=("E", "F", "I"), **kw)
    others, _ = read_block(cells, "M", "N", 3, "subscription", **kw)
    savings: list[dict] = []
    sav_header = find_label(cells, "H", "Gastos Fijos Ahorros", fixed_total_row)
    if sav_header:
        used.update({("G", sav_header), ("H", sav_header)})
        savings, _ = read_block(cells, "G", "H", sav_header + 1, "savings", mark_cols=("K",), **kw)

    summary = {}
    concept_row = find_label(cells, "D", "Concepto", fixed_total_row)
    if concept_row:
        used.update({("D", concept_row), ("E", concept_row)})
    for label in ("Ingresos", "Gastos Fijos", "Otros Gastos", "Ahorros", "Restante Mes"):
        r = find_label(cells, "D", label, fixed_total_row)
        summary[label] = to_int(cells.get(("E", r))) if r else None
        if r:
            used.update({("D", r), ("E", r)})

    # Validación contra el resumen del Excel.
    def total(xs):
        return sum(x["amount"] for x in xs if x["countsInTotal"])

    checks = {
        "Ingresos": total(incomes),
        "Gastos Fijos": total(fixed),
        "Otros Gastos": total(others),
        "Ahorros": total(savings),
    }
    for label, value in checks.items():
        if summary[label] is not None and summary[label] != value:
            raise ValueError(f"[{name}] {label}: calculado {value} ≠ Excel {summary[label]}")

    # Todo lo que no pertenece a los bloques estándar se conserva como nota del mes,
    # fila por fila (anotaciones "Nequi", cuadro de deudas, pendientes de enero 2025...).
    def fmt(v: str) -> str:
        return f"$ {int(float(v)):,}".replace(",", ".") if is_number(v) else v

    def col_index(c: str) -> int:
        n = 0
        for ch in c:
            n = n * 26 + ord(ch) - 64
        return n

    notes_by_row: dict[int, list[tuple[int, str]]] = {}
    for (c, r), v in cells.items():
        if (c, r) in used or not v:
            continue
        notes_by_row.setdefault(r, []).append((col_index(c), fmt(v)))
    notes = "\n".join(
        " · ".join(v for _, v in sorted(vals))
        for r, vals in sorted(notes_by_row.items())
        # Filas sin información (un 0 sin rubro, un ✔️ suelto) se descartan.
        if not all(v in CHECK_MARKS or v == "$ 0" for _, v in vals)
    )

    return {
        "incomes": incomes,
        "items": fixed + others + savings,
        "excelSummary": summary,
        "notes": notes or None,
    }


def main(src: str, dst: str) -> None:
    today = date.today()
    periods, templates = [], []
    for name, cells, formulas in read_workbook(src):
        parsed = parse_sheet(name, cells, formulas)
        if strip_accents(name).strip().lower() in TEMPLATE_SHEETS:
            templates.append({"name": name.strip(), **parsed})
            continue
        ym = parse_period(name)
        if ym is None:
            print(f"  ! Pestaña ignorada (sin mes reconocible): {name}", file=sys.stderr)
            continue
        year, month = ym
        is_future = (year, month) > (today.year, today.month)
        periods.append({
            "year": year,
            "month": month,
            "label": f"{MONTH_NAMES[month]} {year}",
            "sheetName": name.strip(),
            "status": "planned" if is_future else "closed",
            **parsed,
        })
    periods.sort(key=lambda p: (p["year"], p["month"]))
    seen = set()
    for p in periods:
        key = (p["year"], p["month"])
        if key in seen:
            raise ValueError(f"Mes duplicado: {key}")
        seen.add(key)

    out = {
        "version": 1,
        "source": "Finanzas.xlsx",
        "accounts": [
            {"name": "Efectivo", "type": "cash"},
            {"name": "Nequi", "type": "wallet"},
            {"name": "Bancolombia", "type": "bank"},
            {"name": "Nu", "type": "bank"},
        ],
        "periods": periods,
        "templates": templates,
    }
    with open(dst, "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=1)
    print(f"✓ {len(periods)} meses y {len(templates)} plantilla(s) → {dst} (totales validados contra el Excel)")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
