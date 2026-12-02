#!/usr/bin/env python3
"""
Zero-dependency custom icon generator for MachineParty Game Mods (Arcade Foundry theme).
Generates crisp antialiased RGBA PNGs (32x32, 128x128, 256x256, 512x512) and multi-size icon.ico
with a distinctive dark obsidian badge, electric cyan mechanical gear, and glowing amber core.
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONS_DIR = os.path.join(ROOT, "apps", "desktop", "src-tauri", "icons")


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def blend(dst, src):
    sa = src[3] / 255.0
    da = dst[3] / 255.0
    out_a = sa + da * (1.0 - sa)
    if out_a <= 1e-6:
        return (0, 0, 0, 0)
    r = (src[0] * sa + dst[0] * da * (1.0 - sa)) / out_a
    g = (src[1] * sa + dst[1] * da * (1.0 - sa)) / out_a
    b = (src[2] * sa + dst[2] * da * (1.0 - sa)) / out_a
    return (int(r + 0.5), int(g + 0.5), int(b + 0.5), int(out_a * 255 + 0.5))


def sdf_rounded_box(px, py, bx, by, r):
    qx = abs(px) - bx + r
    qy = abs(py) - by + r
    return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r


def render_icon(size):
    raw = bytearray(size * size * 4)
    aa = 2.0 / size
    for y in range(size):
        ny = ((y + 0.5) / size) * 2.0 - 1.0
        for x in range(size):
            nx = ((x + 0.5) / size) * 2.0 - 1.0
            px, py = nx, ny

            # 1. Rounded obsidian badge background with subtle diagonal gradient
            d_box = sdf_rounded_box(px, py, 0.92, 0.92, 0.24)
            box_a = clamp(0.5 - d_box / aa)
            if box_a <= 0.0:
                continue

            grad = clamp((nx + ny + 2.0) * 0.25)
            bg_r = int(13 + 12 * grad)
            bg_g = int(19 + 18 * grad)
            bg_b = int(31 + 24 * grad)
            col = (bg_r, bg_g, bg_b, int(box_a * 255))

            # 2. Outer neon cyan frame border
            border_band = abs(d_box + 0.055) - 0.025
            border_a = clamp(0.5 - border_band / aa) * box_a
            if border_a > 0:
                col = blend(col, (0, 229, 255, int(border_a * 175)))

            # 3. Mechanical 8-tooth gear in electric cyan (#00E5FF)
            r = math.hypot(px, py)
            ang = math.atan2(py, px)
            tooth = 0.085 * math.cos(8.0 * ang)
            gear_outer = r - (0.58 + clamp(tooth * 2.2, -0.075, 0.075))
            gear_inner = 0.34 - r
            d_gear = max(gear_outer, gear_inner)
            gear_a = clamp(0.5 - d_gear / aa)
            if gear_a > 0:
                # Cyan metallic sheen
                sheen = clamp(0.75 + 0.25 * (-ny))
                col = blend(col, (int(0 * sheen), int(229 * sheen), int(255 * sheen), int(gear_a * 255)))

            # 4. Glowing industrial amber core ring (#FFAB00)
            d_ring = abs(r - 0.24) - 0.055
            ring_a = clamp(0.5 - d_ring / aa)
            if ring_a > 0:
                col = blend(col, (255, 171, 0, int(ring_a * 255)))

            # 5. Center bright cyan power dot
            d_dot = r - 0.095
            dot_a = clamp(0.5 - d_dot / aa)
            if dot_a > 0:
                col = blend(col, (128, 245, 255, int(dot_a * 255)))

            idx = (y * size + x) * 4
            raw[idx : idx + 4] = bytes(col)
    return bytes(raw)


def encode_png(size, rgba):
    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    stride = size * 4
    scanlines = bytearray()
    for y in range(size):
        scanlines.append(0)
        scanlines.extend(rgba[y * stride : (y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(scanlines), 9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def encode_ico(png_entries):
    # Modern Windows Vista+ ICO supports embedded PNG streams directly.
    header = struct.pack("<HHH", 0, 1, len(png_entries))
    offset = 6 + 16 * len(png_entries)
    dir_entries = bytearray()
    payload = bytearray()
    for size, png_bytes in png_entries:
        dim = 0 if size >= 256 else size
        dir_entries.extend(struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(png_bytes), offset))
        payload.extend(png_bytes)
        offset += len(png_bytes)
    return header + bytes(dir_entries) + bytes(payload)


def main():
    os.makedirs(ICONS_DIR, exist_ok=True)
    sizes = [16, 32, 48, 64, 128, 256]
    pngs = {s: encode_png(s, render_icon(s)) for s in sizes}

    with open(os.path.join(ICONS_DIR, "32x32.png"), "wb") as f:
        f.write(pngs[32])
    with open(os.path.join(ICONS_DIR, "64x64.png"), "wb") as f:
        f.write(pngs[64])
    with open(os.path.join(ICONS_DIR, "128x128.png"), "wb") as f:
        f.write(pngs[128])
    with open(os.path.join(ICONS_DIR, "128x128@2x.png"), "wb") as f:
        f.write(pngs[256])
    with open(os.path.join(ICONS_DIR, "icon.png"), "wb") as f:
        f.write(pngs[256])
    with open(os.path.join(ICONS_DIR, "icon.ico"), "wb") as f:
        f.write(encode_ico([(s, pngs[s]) for s in [16, 32, 48, 64, 128, 256]]))

    print(f"Generated custom Arcade Foundry icons in {ICONS_DIR}")


if __name__ == "__main__":
    main()
