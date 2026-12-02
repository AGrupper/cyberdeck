"""Draws .claude-plugin/icon.png: a 512 px square, a dark rounded tile with a green ">_" prompt.

Rerun with `python3 scripts/make-icon.py`. It needs only the standard library.
"""
import struct
import zlib
from pathlib import Path

N = 512
BG, TILE, GREEN = (0, 0, 0, 0), (24, 27, 38, 255), (80, 220, 120, 255)


def inside_rounded(x, y, pad, radius):
    lo, hi = pad + radius, N - 1 - pad - radius
    cx, cy = min(max(x, lo), hi), min(max(y, lo), hi)
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2 and pad <= x < N - pad and pad <= y < N - pad


def near_segment(x, y, a, b, width):
    (ax, ay), (bx, by) = a, b
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
    px, py = ax + t * dx, ay + t * dy
    return (x - px) ** 2 + (y - py) ** 2 <= (width / 2) ** 2


strokes = [((150, 180), (250, 256)), ((250, 256), (150, 332)), ((280, 340), (370, 340))]


def pixel(x, y):
    if not inside_rounded(x, y, 16, 96):
        return BG
    if any(near_segment(x, y, a, b, 44) for a, b in strokes):
        return GREEN
    return TILE


raw = b"".join(b"\x00" + b"".join(bytes(pixel(x, y)) for x in range(N)) for y in range(N))


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
out = Path(__file__).resolve().parent.parent / ".claude-plugin" / "icon.png"
out.write_bytes(png)
print(f"wrote {out} ({len(png)} bytes)")
