#!/usr/bin/env python3
"""Reproducible KORA icons, no external image libraries."""
import math, struct, zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Feather" / "Resources"

def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)

def icon(path, n, bg=(23, 28, 36), accent=(255, 174, 70), transparent=False):
    # Geometric K: vertical spine, two rising/falling arms, signature dot.
    rows = bytearray()
    for y in range(n):
        rows.append(0)
        v = (y + 0.5) / n
        for x in range(n):
            u = (x + 0.5) / n
            spine = .25 <= u <= .365 and .24 <= v <= .76
            upper = .35 <= u <= .73 and abs(v - (.57 - .84 * (u - .35))) <= .061
            lower = .35 <= u <= .70 and abs(v - (.47 + .87 * (u - .35))) <= .061
            dot = (u - .77)**2 + (v - .75)**2 <= .042**2
            mark = spine or upper or lower or dot
            if mark:
                color = accent
                alpha = 255
            elif transparent:
                color = (0,0,0)
                alpha = 0
            else:
                shine = int(12 * (1-v))
                color = tuple(min(255,c+shine) for c in bg)
                alpha = 255
            rows.extend((*color, alpha) if transparent else color)
    path.parent.mkdir(parents=True, exist_ok=True)
    hdr = struct.pack(">IIBBBBB", n,n,8,6 if transparent else 2,0,0,0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR",hdr) + chunk(b"IDAT",zlib.compress(rows,9)) + chunk(b"IEND",b""))

assets = ROOT / "Assets.xcassets"
primary = assets / "AppIcon.appiconset"
icon(primary / "feather.png", 1024)
icon(primary / "feather_dark.png", 1024, (9,12,17), (255,185,84))
icon(primary / "feather_tint.png", 1024, (20,20,20), (235,235,235))
icon(ROOT / "AppIcon.icon" / "Assets" / "feather.png", 1024, transparent=True)
icon(assets / "Glyph.imageset" / "feather.png", 256, transparent=True)
icon(assets / "Repositories.imageset" / "nekofiles_folder.png", 256)
icon(assets / "Cert.imageset" / "Cert.png", 256, (28,35,40), (255,195,115))
icon(assets / "App_Unknown.imageset" / "unknown2.png", 256, (36,41,48), (173,180,190))
icon(ROOT / "feather_extension.png", 256)
palette = {"Donor":(250,210,95), "V0":(170,190,210), "V1":(96,200,154),
           "V1Mac":(245,145,161), "V2Mac":(108,199,238), "Wing":(182,153,245)}
for name, color in palette.items():
    folder = ROOT / "Icons" / ("Wing" if name=="Wing" else "Main")
    for scale in (2,3):
        icon(folder / f"{name}@{scale}x.png", 60*scale, accent=color)
print("KORA icon assets generated")
