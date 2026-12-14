#!/usr/bin/env python3
"""Generate seamless tileable ocean textures (foam_lace.png, water_normal.png) for Dawn Patrol.
Deterministic seed so assets are 100% reproducible.
"""
import math
import os
import random
from PIL import Image

OUT_DIR = "/home/antigravity/surf_mvp_godot4/assets/textures/water"
SIZE = 512


def smoothstep(e0: float, e1: float, x: float) -> float:
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def make_periodic_value_grid(n: int, seed: int):
    rng = random.Random(seed)
    return [[rng.random() for _ in range(n)] for _ in range(n)]


def sample_periodic_noise(grid, u: float, v: float) -> float:
    n = len(grid)
    x = (u % 1.0) * n
    y = (v % 1.0) * n
    x0 = int(math.floor(x)) % n
    y0 = int(math.floor(y)) % n
    x1 = (x0 + 1) % n
    y1 = (y0 + 1) % n
    fx = x - math.floor(x)
    fy = y - math.floor(y)
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    a = grid[y0][x0]
    b = grid[y0][x1]
    c = grid[y1][x0]
    d = grid[y1][x1]
    return (a * (1.0 - ux) + b * ux) * (1.0 - uy) + (c * (1.0 - ux) + d * ux) * uy


def generate_foam_lace():
    # R: webbed Voronoi foam lace, G: wispy fBm seafoam, B: micro-bubble sparkle
    cells = 10
    rng = random.Random(20261214)
    pts = [
        [(cx + rng.uniform(0.12, 0.88), cy + rng.uniform(0.12, 0.88)) for cx in range(cells)]
        for cy in range(cells)
    ]
    g1 = make_periodic_value_grid(8, 101)
    g2 = make_periodic_value_grid(16, 202)
    g3 = make_periodic_value_grid(32, 303)
    g4 = make_periodic_value_grid(64, 404)

    img = Image.new("RGB", (SIZE, SIZE))
    px = img.load()

    for y in range(SIZE):
        v = y / SIZE
        py_c = v * cells
        cy0 = int(math.floor(py_c))
        for x in range(SIZE):
            u = x / SIZE
            px_c = u * cells
            cx0 = int(math.floor(px_c))

            # Subtle domain warp for organic stretched foam filaments
            warp_u = (sample_periodic_noise(g1, u, v) - 0.5) * 0.08
            warp_v = (sample_periodic_noise(g2, u + 0.37, v + 0.19) - 0.5) * 0.08
            wx = ((u + warp_u) % 1.0) * cells
            wy = ((v + warp_v) % 1.0) * cells
            wcx = int(math.floor(wx))
            wcy = int(math.floor(wy))

            md1 = 99.0
            md2 = 99.0
            for dy in (-1, 0, 1):
                ny = (wcy + dy) % cells
                off_y = (wcy + dy) - ny
                for dx in (-1, 0, 1):
                    nx = (wcx + dx) % cells
                    off_x = (wcx + dx) - nx
                    fx, fy = pts[ny][nx]
                    rx = (fx + off_x) - wx
                    ry = (fy + off_y) - wy
                    d = rx * rx + ry * ry
                    if d < md1:
                        md2 = md1
                        md1 = d
                    elif d < md2:
                        md2 = d

            edge = math.sqrt(md2) - math.sqrt(md1)
            lace = 1.0 - smoothstep(0.015, 0.21, edge)

            fbm = (
                sample_periodic_noise(g1, u, v) * 0.48
                + sample_periodic_noise(g2, u, v) * 0.30
                + sample_periodic_noise(g3, u, v) * 0.15
                + sample_periodic_noise(g4, u, v) * 0.07
            )
            bubbles = smoothstep(0.54, 0.86, sample_periodic_noise(g4, u * 1.0, v * 1.0) * 0.65 + lace * 0.45)

            px[x, y] = (
                int(max(0, min(255, round(lace * 255)))),
                int(max(0, min(255, round(fbm * 255)))),
                int(max(0, min(255, round(bubbles * 255)))),
            )

    out_path = os.path.join(OUT_DIR, "foam_lace.png")
    img.save(out_path, optimize=True)
    print(f"Wrote {out_path} ({os.path.getsize(out_path)//1024} KB)")


def generate_water_normal():
    # Seamless multi-harmonic ocean micro-ripple heightfield -> tangent-space normal map
    g1 = make_periodic_value_grid(12, 505)
    g2 = make_periodic_value_grid(24, 606)
    g3 = make_periodic_value_grid(48, 707)

    heights = [[0.0] * SIZE for _ in range(SIZE)]
    for y in range(SIZE):
        v = y / SIZE
        for x in range(SIZE):
            u = x / SIZE
            # Combine directional wind-ripple harmonics + multi-octave periodic noise
            w_dir = (
                math.sin((u * 4.0 + v * 2.0) * math.tau) * 0.22
                + math.sin((u * 7.0 - v * 5.0) * math.tau) * 0.14
                + math.cos((u * 3.0 + v * 9.0) * math.tau) * 0.10
            )
            n = (
                sample_periodic_noise(g1, u, v) * 0.45
                + sample_periodic_noise(g2, u, v) * 0.35
                + sample_periodic_noise(g3, u, v) * 0.20
            )
            heights[y][x] = w_dir * 0.45 + n * 0.95

    img = Image.new("RGB", (SIZE, SIZE))
    px = img.load()
    strength = 4.2
    for y in range(SIZE):
        ym = (y - 1) % SIZE
        yp = (y + 1) % SIZE
        for x in range(SIZE):
            xm = (x - 1) % SIZE
            xp = (x + 1) % SIZE
            dx = (heights[y][xp] - heights[y][xm]) * strength
            dy = (heights[yp][x] - heights[ym][x]) * strength
            nx = -dx
            ny = -dy
            nz = 1.0
            inv = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz)
            px[x, y] = (
                int(max(0, min(255, round((nx * inv * 0.5 + 0.5) * 255)))),
                int(max(0, min(255, round((ny * inv * 0.5 + 0.5) * 255)))),
                int(max(0, min(255, round((nz * inv * 0.5 + 0.5) * 255)))),
            )

    out_path = os.path.join(OUT_DIR, "water_normal.png")
    img.save(out_path, optimize=True)
    print(f"Wrote {out_path} ({os.path.getsize(out_path)//1024} KB)")


if __name__ == "__main__":
    os.makedirs(OUT_DIR, exist_ok=True)
    generate_foam_lace()
    generate_water_normal()
