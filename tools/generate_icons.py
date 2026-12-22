#!/usr/bin/env python3
"""Generate placeholder liquid-glass gradient icons (stdlib only).

Binary PNGs are not stored in git; CI runs this before building.
"""
import os, struct, zlib

def png(path, size):
    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            t = (x + y) / max(1, 2 * size)
            r = int(40 + 60 * t); g = int(120 + 80 * (1 - t)); b = int(255 - 40 * t)
            # soft highlight bubble top-left
            d = ((x - size*0.32)**2 + (y - size*0.28)**2) ** 0.5 / size
            if d < 0.35:
                k = (0.35 - d) / 0.35 * 90
                r = min(255, r + int(k)); g = min(255, g + int(k)); b = 255
            row += bytes([r, g, b])
        rows.append(bytes(row))
    raw = b"".join(rows)
    def chunk(typ, data):
        c = struct.pack(">I", len(data)) + typ + data
        return c + struct.pack(">I", zlib.crc32(typ + data) & 0xffffffff)
    data = (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b""))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)

SIZES = {"icon-1024.png":1024,"icon-20@2x.png":40,"icon-20@3x.png":60,
         "icon-29@2x.png":58,"icon-29@3x.png":87,"icon-40@2x.png":80,
         "icon-40@3x.png":120,"icon-60@2x.png":120,"icon-60@3x.png":180}
for d in ["YangApp/Assets.xcassets/AppIcon.appiconset",
          "YangApp/Assets.xcassets/AppIconKeyboard.appiconset"]:
    for name, size in SIZES.items():
        png(os.path.join(d, name), size)
for d in ["YangApp/Assets.xcassets/YangLogo.imageset",
          "YangWidget/Assets.xcassets/YangLogo.imageset"]:
    png(os.path.join(d, "yang-logo-512.png"), 512)
print("icons generated")
