#!/usr/bin/env python3
"""Genera todos los íconos de la app (Web, iOS y Android) a partir de un solo dibujo.

El ícono es una F armada con las barras de Inicio: pagado, por pagar y libre. Para
cambiarlo, edita LETRA o FONDO y vuelve a correr el script.

Uso (requiere `rsvg-convert`; en Mac: brew install librsvg):
  python3 tool/iconos.py
"""
import json
import subprocess
import tempfile
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
FONDO = '#1D2433'
LETRA = '''  <rect x="128" y="112" width="76" height="288" rx="22" fill="#FFFFFF"/>
  <rect x="228" y="112" width="160" height="76" rx="22" fill="#F2A33A"/>
  <rect x="228" y="218" width="112" height="76" rx="22" fill="#35B58C"/>'''


def svg(radio: int = 0, escala: float = 1) -> str:
    """Dibujo de 512×512. `radio`: esquinas; `escala`: tamaño de la letra."""
    letra = LETRA if escala == 1 else (
        f'  <g transform="translate(256 256) scale({escala}) translate(-256 -256)">\n{LETRA}\n  </g>')
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">\n'
            f'  <rect width="512" height="512" rx="{radio}" fill="{FONDO}"/>\n{letra}\n</svg>\n')


REDONDO = svg(radio=116)  # donde nadie recorta el ícono: pestaña, notificaciones, app
LLENO = svg()  # iOS recorta las esquinas y no admite transparencia
RECORTABLE = svg(escala=0.78)  # Android puede recortar en círculo: la letra va más adentro


def png(dibujo: str, destino: str, lado: int) -> None:
    with tempfile.NamedTemporaryFile('w', suffix='.svg') as f:
        f.write(dibujo)
        f.flush()
        subprocess.run(['rsvg-convert', '-w', str(lado), '-h', str(lado), f.name,
                        '-o', str(RAIZ / destino)], check=True)


def main() -> None:
    for destino, dibujo in {
        'assets/brand/logo.svg': REDONDO,
        'assets/brand/logo_full.svg': LLENO,
        'assets/brand/logo_maskable.svg': RECORTABLE,
        'web/favicon.svg': REDONDO,
    }.items():
        (RAIZ / destino).write_text(dibujo, encoding='utf-8')

    png(REDONDO, 'assets/brand/logo.png', 256)
    png(REDONDO, 'web/favicon.png', 48)
    png(LLENO, 'web/icons/apple-touch-icon.png', 180)
    for lado in (192, 512):
        png(REDONDO, f'web/icons/Icon-{lado}.png', lado)
        png(RECORTABLE, f'web/icons/Icon-maskable-{lado}.png', lado)

    for densidad, lado in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        png(REDONDO, f'android/app/src/main/res/mipmap-{densidad}/ic_launcher.png', lado)

    ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for i in json.loads((RAIZ / ios / 'Contents.json').read_text())['images']:
        if 'filename' in i:
            lado = round(float(i['size'].split('x')[0]) * int(i['scale'][0]))
            png(LLENO, f"{ios}/{i['filename']}", lado)


if __name__ == '__main__':
    main()
