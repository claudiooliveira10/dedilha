#!/usr/bin/env python3
"""Gera Shared/AppIcon.icon (formato Icon Composer, comum a iPad e Mac).

Desenho original: três teclas e, no lugar da quarta, a ponta de um dedo a tocar.
Uso: python3 Scripts/gerar-icone.py
"""
import json
from pathlib import Path

ICON = Path(__file__).resolve().parent.parent / "Shared" / "AppIcon.icon"
CANVAS = 1024
KEY, GAP, RADIUS = 300, 64, 84
START = (CANVAS - 2 * KEY - GAP) // 2
NEXT = START + KEY + GAP
TOUCH = NEXT + KEY // 2


def svg(shapes: str) -> str:
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{CANVAS}" height="{CANVAS}" '
            f'viewBox="0 0 {CANVAS} {CANVAS}">{shapes}</svg>\n')


def key(x: int, y: int) -> str:
    return f'<rect x="{x}" y="{y}" width="{KEY}" height="{KEY}" rx="{RADIUS}" fill="#FFF6E6"/>'


def srgb(hex_color: str) -> str:
    r, g, b = (int(hex_color[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return f"srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"


def gradient(top: str, bottom: str) -> dict:
    return {"linear-gradient": [srgb(top), srgb(bottom)],
            "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}


def group(name: str, image: str, translucency: float) -> dict:
    return {
        "name": name,
        "layers": [{"name": name, "image-name": image, "glass": True}],
        "shadow": {"kind": "neutral", "opacity": 0.5},
        "specular": True,
        "translucency": {"enabled": True, "value": translucency},
    }


LAYERS = {
    "teclas.svg": svg(key(START, START) + key(NEXT, START) + key(START, NEXT)),
    "onda.svg": svg(f'<circle cx="{TOUCH}" cy="{TOUCH}" r="146" fill="none" stroke="#FFB35C" stroke-width="28"/>'),
    "toque.svg": svg(f'<circle cx="{TOUCH}" cy="{TOUCH}" r="96" fill="#FF7A3D"/>'),
}

DOCUMENT = {
    "fill-specializations": [
        {"value": gradient("1C7C86", "0B3F52")},
        {"appearance": "dark", "value": gradient("123F49", "071E29")},
    ],
    # O primeiro grupo é o da frente.
    "groups": [
        group("toque", "toque.svg", 0.2),
        group("onda", "onda.svg", 0.4),
        group("teclas", "teclas.svg", 0.25),
    ],
    "supported-platforms": {"squares": ["iOS", "macOS"]},
}

assets = ICON / "Assets"
assets.mkdir(parents=True, exist_ok=True)
for name, content in LAYERS.items():
    (assets / name).write_text(content)
(ICON / "icon.json").write_text(json.dumps(DOCUMENT, indent=2) + "\n")
print(ICON)
