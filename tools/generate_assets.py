#!/usr/bin/env python3
"""
Procedural 16-bit retro pixel-art & chiptune audio generator for Bomb Runner (Dynablaster).
Zero external dependencies beyond Python stdlib + numpy.
"""

import math
import os
import struct
import wave
import zlib
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPRITE_DIR = os.path.join(ROOT, "assets", "sprites")
AUDIO_DIR = os.path.join(ROOT, "assets", "audio")
os.makedirs(SPRITE_DIR, exist_ok=True)
os.makedirs(AUDIO_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Pure-Python PNG writer (RGBA uint8 numpy array -> PNG)
# ---------------------------------------------------------------------------
def save_png(path: str, img: np.ndarray) -> None:
    h, w, c = img.shape
    assert c == 4 and img.dtype == np.uint8

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", crc)

    raw = b"".join(b"\x00" + img[y].tobytes() for y in range(h))
    ihdr = struct.pack("!IIBBBBB", w, h, 8, 6, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )
    with open(path, "wb") as f:
        f.write(png)


def make_canvas(w: int, h: int) -> np.ndarray:
    return np.zeros((h, w, 4), dtype=np.uint8)


def px(img: np.ndarray, x: int, y: int, col) -> None:
    h, w, _ = img.shape
    if 0 <= x < w and 0 <= y < h:
        if len(col) == 3:
            col = (col[0], col[1], col[2], 255)
        if col[3] == 255:
            img[y, x] = col
        elif col[3] > 0:
            a = col[3] / 255.0
            dst = img[y, x].astype(np.float32)
            src = np.array(col, dtype=np.float32)
            out_a = a + (dst[3] / 255.0) * (1.0 - a)
            if out_a > 0:
                rgb = (src[:3] * a + dst[:3] * (dst[3] / 255.0) * (1.0 - a)) / out_a
                img[y, x] = (int(rgb[0]), int(rgb[1]), int(rgb[2]), int(out_a * 255))


def rect(img: np.ndarray, x: int, y: int, w: int, h: int, col) -> None:
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            px(img, xx, yy, col)


def ellipse(img: np.ndarray, cx: float, cy: float, rx: float, ry: float, col) -> None:
    x0, x1 = int(cx - rx - 1), int(cx + rx + 1)
    y0, y1 = int(cy - ry - 1), int(cy + ry + 1)
    for yy in range(y0, y1 + 1):
        for xx in range(x0, x1 + 1):
            dx = (xx + 0.5 - cx) / rx
            dy = (yy + 0.5 - cy) / ry
            if dx * dx + dy * dy <= 1.0:
                px(img, xx, yy, col)


def outline(sprite: np.ndarray, outline_col=(20, 18, 28, 255)) -> np.ndarray:
    out = sprite.copy()
    h, w, _ = sprite.shape
    alpha = sprite[:, :, 3]
    for y in range(h):
        for x in range(w):
            if alpha[y, x] == 0:
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and alpha[ny, nx] > 180:
                        out[y, x] = outline_col
                        break
    return out


def shade(col, factor: float):
    return (
        max(0, min(255, int(col[0] * factor))),
        max(0, min(255, int(col[1] * factor))),
        max(0, min(255, int(col[2] * factor))),
        255,
    )


# ---------------------------------------------------------------------------
# 1. TILESETS (3 themes: classic, castle, magma)
#    11 tiles x 32x32 = 352 x 32
# ---------------------------------------------------------------------------
THEMES = {
    "classic": {
        "floor": (44, 134, 44),
        "floor_alt": (36, 120, 38),
        "floor_speck": (62, 152, 54),
        "shadow": (22, 76, 28),
        "wall_base": (132, 138, 148),
        "wall_hi": (196, 204, 214),
        "wall_lo": (72, 78, 90),
        "brick_base": (166, 108, 76),
        "brick_hi": (204, 146, 108),
        "brick_lo": (110, 66, 46),
        "mortar": (64, 44, 38),
    },
    "castle": {
        "floor": (78, 86, 104),
        "floor_alt": (68, 76, 94),
        "floor_speck": (96, 104, 122),
        "shadow": (42, 48, 62),
        "wall_base": (116, 124, 146),
        "wall_hi": (176, 188, 212),
        "wall_lo": (58, 64, 84),
        "brick_base": (146, 132, 102),
        "brick_hi": (188, 174, 142),
        "brick_lo": (96, 86, 66),
        "mortar": (50, 46, 42),
    },
    "magma": {
        "floor": (72, 52, 58),
        "floor_alt": (60, 42, 48),
        "floor_speck": (94, 62, 60),
        "shadow": (38, 24, 30),
        "wall_base": (108, 90, 96),
        "wall_hi": (162, 138, 138),
        "wall_lo": (56, 44, 52),
        "brick_base": (152, 68, 52),
        "brick_hi": (214, 110, 62),
        "brick_lo": (96, 36, 32),
        "mortar": (235, 118, 38),
    },
}


def draw_floor_tile(t: dict, with_shadow: bool) -> np.ndarray:
    tile = make_canvas(32, 32)
    rng = np.random.default_rng(42)
    for y in range(32):
        for x in range(32):
            c = t["floor"]
            if ((x // 2) + (y // 2)) % 2 == 0 and (x % 4 == 0 and y % 4 == 0):
                c = t["floor_alt"]
            elif rng.random() < 0.04:
                c = t["floor_speck"]
            px(tile, x, y, c)
    # Subtle retro tile grid border
    for i in range(32):
        px(tile, i, 31, t["floor_alt"])
        px(tile, 31, i, t["floor_alt"])
    if with_shadow:
        # Authentic Dynablaster drop shadow cast from wall/brick above
        for y in range(7):
            alpha_mix = 1.0 - (y / 7.0) * 0.45
            for x in range(32):
                cur = tile[y, x]
                sh = t["shadow"]
                c = (
                    int(cur[0] * (1 - alpha_mix) + sh[0] * alpha_mix),
                    int(cur[1] * (1 - alpha_mix) + sh[1] * alpha_mix),
                    int(cur[2] * (1 - alpha_mix) + sh[2] * alpha_mix),
                    255,
                )
                tile[y, x] = c
    return tile


def draw_hard_wall(t: dict, is_pillar: bool) -> np.ndarray:
    tile = make_canvas(32, 32)
    base, hi, lo = t["wall_base"], t["wall_hi"], t["wall_lo"]
    dark = shade(lo, 0.55)
    rect(tile, 0, 0, 32, 32, dark)
    rect(tile, 1, 1, 30, 30, base)

    # Thick 3D bevel (classic 16-bit Amiga Dynablaster look)
    for i in range(4):
        c_top = hi if i < 2 else shade(hi, 0.88)
        c_bot = lo if i < 2 else shade(lo, 1.15)
        rect(tile, 1 + i, 1 + i, 30 - 2 * i, 1, c_top)
        rect(tile, 1 + i, 1 + i, 1, 30 - 2 * i, c_top)
        rect(tile, 1 + i, 30 - i, 30 - 2 * i, 1, c_bot)
        rect(tile, 30 - i, 1 + i, 1, 30 - 2 * i, c_bot)

    if is_pillar:
        # Raised center metallic/stone plate with 4 corner rivets
        rect(tile, 6, 6, 20, 20, shade(base, 1.06))
        rect(tile, 6, 6, 20, 1, hi)
        rect(tile, 6, 6, 1, 20, hi)
        rect(tile, 6, 25, 20, 1, lo)
        rect(tile, 25, 6, 1, 20, lo)
        for rx, ry in ((8, 8), (22, 8), (8, 22), (22, 22)):
            rect(tile, rx, ry, 2, 2, lo)
            px(tile, rx, ry, hi)
    else:
        # Outer border stone seams
        rect(tile, 2, 15, 28, 2, lo)
        rect(tile, 2, 17, 28, 1, hi)
        rect(tile, 15, 2, 2, 13, lo)
        rect(tile, 8, 17, 2, 13, lo)
        rect(tile, 22, 17, 2, 13, lo)
    return tile


def draw_soft_brick(t: dict, crumble_stage: int = 0) -> np.ndarray:
    tile = make_canvas(32, 32)
    b, hi, lo, m = t["brick_base"], t["brick_hi"], t["brick_lo"], t["mortar"]

    if crumble_stage == 0:
        rect(tile, 0, 0, 32, 32, m)
        # 4 rows of staggered bricks
        row_h = 8
        for r in range(4):
            y = r * row_h
            offset = 0 if r % 2 == 0 else 8
            for bx in range(-8, 32, 16):
                x0 = max(1, bx + offset + 1)
                x1 = min(31, bx + offset + 15)
                if x1 <= x0:
                    continue
                rect(tile, x0, y + 1, x1 - x0, row_h - 2, b)
                rect(tile, x0, y + 1, x1 - x0, 1, hi)
                rect(tile, x0, y + 1, 1, row_h - 2, hi)
                rect(tile, x0, y + row_h - 2, x1 - x0, 1, lo)
                rect(tile, x1 - 1, y + 1, 1, row_h - 2, lo)
                # subtle texture speckles
                px(tile, (x0 + x1) // 2, y + 3, shade(b, 0.9))
        # Outer dark crisp outline
        for i in range(32):
            px(tile, i, 0, shade(m, 0.6))
            px(tile, 0, i, shade(m, 0.6))
            px(tile, i, 31, shade(lo, 0.5))
            px(tile, 31, i, shade(lo, 0.5))
    elif crumble_stage == 1:
        # Flashing cracked brick
        tile = draw_soft_brick(t, 0)
        # bright cracks
        crack = (255, 236, 160, 255)
        for i in range(6, 26):
            px(tile, i, i, crack)
            px(tile, i, 31 - i, crack)
            px(tile, i + 1, i, (255, 160, 60, 255))
        rect(tile, 12, 12, 8, 8, (255, 245, 200, 220))
    elif crumble_stage == 2:
        # Flying brick chunks
        chunks = [(3, 4, 9, 6), (18, 3, 10, 7), (5, 19, 8, 7), (19, 20, 9, 6), (12, 12, 7, 6)]
        for cx, cy, cw, ch in chunks:
            rect(tile, cx, cy, cw, ch, b)
            rect(tile, cx, cy, cw, 1, hi)
            rect(tile, cx, cy + ch - 1, cw, 1, lo)
    else:
        # Small dust & pebbles
        for cx, cy in ((6, 8), (22, 7), (10, 22), (24, 21), (15, 14), (17, 17)):
            rect(tile, cx, cy, 4, 3, lo)
            px(tile, cx, cy, hi)
    return tile


def draw_sudden_death_block() -> np.ndarray:
    tile = make_canvas(32, 32)
    rect(tile, 0, 0, 32, 32, (24, 26, 34))
    rect(tile, 1, 1, 30, 30, (84, 92, 108))
    # Heavy metallic bevel
    for i in range(3):
        rect(tile, 1 + i, 1 + i, 30 - 2 * i, 1, (160, 172, 192))
        rect(tile, 1 + i, 1 + i, 1, 30 - 2 * i, (160, 172, 192))
        rect(tile, 1 + i, 30 - i, 30 - 2 * i, 1, (40, 44, 56))
        rect(tile, 30 - i, 1 + i, 1, 30 - 2 * i, (40, 44, 56))
    # Danger hazard X / diagonal stripes in center
    rect(tile, 6, 6, 20, 20, (52, 56, 68))
    for y in range(7, 25):
        for x in range(7, 25):
            if ((x + y) // 4) % 2 == 0:
                px(tile, x, y, (230, 180, 36))
            else:
                px(tile, x, y, (42, 42, 48))
    # Inner steel cap
    rect(tile, 10, 10, 12, 12, (98, 106, 124))
    rect(tile, 10, 10, 12, 1, (172, 184, 204))
    rect(tile, 10, 21, 12, 1, (44, 48, 60))
    return tile


def draw_exit_door(is_open: bool) -> np.ndarray:
    tile = make_canvas(32, 32)
    # Stone frame
    rect(tile, 2, 2, 28, 28, (50, 48, 62))
    rect(tile, 3, 3, 26, 26, (186, 152, 74) if is_open else (130, 134, 148))
    rect(tile, 4, 4, 24, 24, (232, 202, 106) if is_open else (172, 178, 192))
    rect(tile, 6, 6, 20, 22, (32, 34, 46))
    if is_open:
        # Glowing cyan/white swirling vortex
        for y in range(7, 27):
            for x in range(7, 25):
                d = math.hypot(x - 16, y - 17)
                if d < 3.5:
                    px(tile, x, y, (255, 255, 255))
                elif d < 6.5:
                    px(tile, x, y, (110, 245, 255))
                elif d < 9.5:
                    px(tile, x, y, (42, 175, 245))
                else:
                    px(tile, x, y, (24, 96, 196))
    else:
        # Closed iron bars
        rect(tile, 7, 7, 18, 20, (74, 82, 98))
        for bx in (10, 15, 20):
            rect(tile, bx, 7, 2, 20, (42, 46, 58))
        rect(tile, 7, 15, 18, 2, (42, 46, 58))
        # Red lock indicator
        rect(tile, 14, 14, 4, 4, (220, 56, 56))
    return tile


def generate_tilesets() -> None:
    sd_block = draw_sudden_death_block()
    door_closed = draw_exit_door(False)
    door_open = draw_exit_door(True)

    for name, theme in THEMES.items():
        sheet = make_canvas(32 * 11, 32)
        tiles = [
            draw_floor_tile(theme, False),
            draw_floor_tile(theme, True),
            draw_hard_wall(theme, False),
            draw_hard_wall(theme, True),
            draw_soft_brick(theme, 0),
            draw_soft_brick(theme, 1),
            draw_soft_brick(theme, 2),
            draw_soft_brick(theme, 3),
            sd_block,
            door_closed,
            door_open,
        ]
        for idx, tile in enumerate(tiles):
            sheet[:, idx * 32 : (idx + 1) * 32] = tile
        save_png(os.path.join(SPRITE_DIR, f"tiles_{name}.png"), sheet)


# ---------------------------------------------------------------------------
# 2. BOMBER CHARACTERS (4 players)
#    4 cols x 6 rows of 32x32 = 128 x 192
#    Rows: 0=Down, 1=Up, 2=Left, 3=Right, 4=Death(4f), 5=Victory(2f)
# ---------------------------------------------------------------------------
BOMBER_PALETTES = [
    # P1: Classic White Bomberman
    {
        "helmet": (244, 246, 252),
        "helmet_sh": (188, 198, 218),
        "tunic": (46, 108, 224),
        "tunic_sh": (28, 66, 160),
        "accent": (240, 76, 156),  # pink bobble, mittens, boots
        "accent_sh": (176, 40, 108),
        "face": (252, 216, 182),
        "eye": (24, 24, 38),
    },
    # P2: Classic Black Bomberman
    {
        "helmet": (66, 70, 86),
        "helmet_sh": (38, 40, 52),
        "tunic": (50, 54, 68),
        "tunic_sh": (28, 30, 40),
        "accent": (242, 196, 44),  # golden bobble/mittens/boots
        "accent_sh": (182, 134, 22),
        "face": (248, 206, 170),
        "eye": (248, 212, 48),
    },
    # P3: Classic Red Bomberman
    {
        "helmet": (232, 62, 62),
        "helmet_sh": (164, 34, 38),
        "tunic": (208, 46, 46),
        "tunic_sh": (138, 24, 28),
        "accent": (250, 192, 62),
        "accent_sh": (190, 128, 30),
        "face": (252, 216, 182),
        "eye": (24, 20, 32),
    },
    # P4: Classic Blue/Teal Bomberman
    {
        "helmet": (58, 178, 242),
        "helmet_sh": (32, 118, 184),
        "tunic": (38, 140, 216),
        "tunic_sh": (22, 86, 150),
        "accent": (252, 246, 112),
        "accent_sh": (196, 182, 48),
        "face": (252, 216, 182),
        "eye": (24, 24, 38),
    },
]


def draw_bomber_frame(pal: dict, direction: int, step: int) -> np.ndarray:
    """direction: 0=Down, 1=Up, 2=Left, 3=Right; step: 0=idle, 1=leftfoot, 2=idle, 3=rightfoot"""
    sp = make_canvas(32, 32)
    bob = -1 if step in (1, 3) else 0
    leg_l = -2 if step == 1 else (2 if step == 3 else 0)
    leg_r = 2 if step == 1 else (-2 if step == 3 else 0)

    # Ground shadow
    ellipse(sp, 16, 29, 8, 2.6, (16, 22, 16, 110))

    # Feet / Boots
    if direction in (0, 1):
        ellipse(sp, 12, 26 + (leg_l // 2), 3.6, 2.8, pal["accent_sh"])
        ellipse(sp, 12, 25.5 + (leg_l // 2), 3.0, 2.2, pal["accent"])
        ellipse(sp, 20, 26 + (leg_r // 2), 3.6, 2.8, pal["accent_sh"])
        ellipse(sp, 20, 25.5 + (leg_r // 2), 3.0, 2.2, pal["accent"])
    else:
        ellipse(sp, 15 + leg_l, 26, 3.8, 2.6, pal["accent_sh"])
        ellipse(sp, 15 + leg_l, 25.4, 3.2, 2.0, pal["accent"])
        ellipse(sp, 17 + leg_r, 26, 3.8, 2.6, pal["accent_sh"])
        ellipse(sp, 17 + leg_r, 25.4, 3.2, 2.0, pal["accent"])

    # Body / Tunic
    ellipse(sp, 16, 21 + bob, 6.2, 5.2, pal["tunic_sh"])
    ellipse(sp, 16, 20.4 + bob, 5.5, 4.4, pal["tunic"])
    # Belt + gold buckle
    rect(sp, 11, 22 + bob, 10, 2, (36, 36, 48))
    if direction != 1:
        rect(sp, 14, 22 + bob, 4, 2, (246, 208, 66))

    # Arms / Mittens
    if direction in (0, 1):
        ax_l = 9
        ax_r = 23
        ellipse(sp, ax_l, 20 + bob - (leg_l // 2), 2.8, 2.8, pal["accent_sh"])
        ellipse(sp, ax_l, 19.5 + bob - (leg_l // 2), 2.2, 2.2, pal["accent"])
        ellipse(sp, ax_r, 20 + bob - (leg_r // 2), 2.8, 2.8, pal["accent_sh"])
        ellipse(sp, ax_r, 19.5 + bob - (leg_r // 2), 2.2, 2.2, pal["accent"])
    else:
        swing = leg_l
        ellipse(sp, 16 + swing, 20.5 + bob, 2.8, 2.8, pal["accent_sh"])
        ellipse(sp, 16 + swing, 20.0 + bob, 2.2, 2.2, pal["accent"])

    # Antenna stem & bobble
    bob_x = 16 + (-1 if direction == 2 else (1 if direction == 3 else 0))
    rect(sp, bob_x - 1, 4 + bob, 2, 4, pal["helmet_sh"])
    ellipse(sp, bob_x, 3.8 + bob, 2.7, 2.5, pal["accent_sh"])
    ellipse(sp, bob_x - 0.5, 3.2 + bob, 1.9, 1.8, pal["accent"])

    # Helmet (classic big round chibi Bomberman head)
    ellipse(sp, 16, 12.5 + bob, 8.2, 6.6, pal["helmet_sh"])
    ellipse(sp, 16, 11.8 + bob, 7.6, 5.8, pal["helmet"])
    # Glossy highlight on helmet
    ellipse(sp, 13.2, 8.8 + bob, 2.4, 1.3, (255, 255, 255, 190))

    # Face visor & eyes
    if direction == 0:  # Down
        ellipse(sp, 16, 13.2 + bob, 5.8, 3.6, pal["face"])
        rect(sp, 13, 11 + bob, 2, 4, pal["eye"])
        rect(sp, 17, 11 + bob, 2, 4, pal["eye"])
        px(sp, 13, 11 + bob, (255, 255, 255))
        px(sp, 17, 11 + bob, (255, 255, 255))
    elif direction == 1:  # Up (back of helmet)
        # Subtle shading band
        rect(sp, 11, 14 + bob, 10, 2, pal["helmet_sh"])
    elif direction == 2:  # Left
        ellipse(sp, 12.2, 13.0 + bob, 3.8, 3.5, pal["face"])
        rect(sp, 10, 11 + bob, 2, 4, pal["eye"])
        px(sp, 10, 11 + bob, (255, 255, 255))
    elif direction == 3:  # Right
        ellipse(sp, 19.8, 13.0 + bob, 3.8, 3.5, pal["face"])
        rect(sp, 20, 11 + bob, 2, 4, pal["eye"])
        px(sp, 20, 11 + bob, (255, 255, 255))

    return outline(sp)


def draw_bomber_death(pal: dict, frame: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    if frame == 0:
        # Shocked wide-eyed pose
        sp = draw_bomber_frame(pal, 0, 0)
        rect(sp, 12, 10, 3, 5, (255, 255, 255))
        rect(sp, 17, 10, 3, 5, (255, 255, 255))
        px(sp, 13, 12, pal["eye"])
        px(sp, 18, 12, pal["eye"])
        return sp
    elif frame == 1:
        # Inflated spinning silhouette
        ellipse(sp, 16, 16, 10.5, 9.5, pal["helmet_sh"])
        ellipse(sp, 16, 15, 9.5, 8.5, pal["helmet"])
        ellipse(sp, 16, 16, 6.0, 4.0, pal["face"])
        # X eyes
        for i in range(3):
            px(sp, 12 + i, 14 + i, pal["eye"])
            px(sp, 14 - i, 14 + i, pal["eye"])
            px(sp, 17 + i, 14 + i, pal["eye"])
            px(sp, 19 - i, 14 + i, pal["eye"])
        return outline(sp)
    elif frame == 2:
        # Popping burst!
        for ang in range(0, 360, 45):
            r = 8.5
            x = int(16 + math.cos(math.radians(ang)) * r)
            y = int(16 + math.sin(math.radians(ang)) * r)
            ellipse(sp, x, y, 3.2, 3.2, pal["accent"])
        ellipse(sp, 16, 16, 5.5, 5.5, (255, 240, 140))
        return outline(sp)
    else:
        # Tiny fading sparkles
        for x, y in ((7, 7), (25, 8), (8, 24), (24, 24), (16, 4), (16, 27)):
            rect(sp, x - 1, y, 3, 1, (255, 248, 170))
            rect(sp, x, y - 1, 1, 3, (255, 248, 170))
        return sp


def draw_bomber_victory(pal: dict, frame: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    jump = -1 if frame == 1 else 0
    ellipse(sp, 16, 29, 7 if frame == 1 else 8.5, 2.4, (16, 22, 16, 100))
    # Legs
    ellipse(sp, 12, 26 + jump, 3.2, 2.6, pal["accent"])
    ellipse(sp, 20, 26 + jump, 3.2, 2.6, pal["accent"])
    # Body
    ellipse(sp, 16, 20.5 + jump, 6.0, 5.0, pal["tunic"])
    rect(sp, 11, 22 + jump, 10, 2, (36, 36, 48))
    rect(sp, 14, 22 + jump, 4, 2, (246, 208, 66))
    # Arms raised high in celebration!
    ellipse(sp, 8, 14 + jump, 2.7, 2.7, pal["accent"])
    ellipse(sp, 24, 14 + jump, 2.7, 2.7, pal["accent"])
    # Helmet & happy eyes (^ ^)
    rect(sp, 15, 4 + jump, 2, 4, pal["helmet_sh"])
    ellipse(sp, 16, 3.8 + jump, 2.6, 2.4, pal["accent"])
    ellipse(sp, 16, 12.2 + jump, 8.0, 6.4, pal["helmet_sh"])
    ellipse(sp, 16, 11.6 + jump, 7.4, 5.6, pal["helmet"])
    ellipse(sp, 16, 13.0 + jump, 5.6, 3.5, pal["face"])
    # Happy ^ ^ eyes
    for ex in (12, 17):
        px(sp, ex, 13 + jump, pal["eye"])
        px(sp, ex + 1, 12 + jump, pal["eye"])
        px(sp, ex + 2, 13 + jump, pal["eye"])
    return outline(sp)


def generate_bombers() -> None:
    for idx, pal in enumerate(BOMBER_PALETTES):
        sheet = make_canvas(32 * 4, 32 * 6)
        for d in range(4):
            for s in range(4):
                sheet[d * 32 : (d + 1) * 32, s * 32 : (s + 1) * 32] = draw_bomber_frame(pal, d, s)
        for f in range(4):
            sheet[4 * 32 : 5 * 32, f * 32 : (f + 1) * 32] = draw_bomber_death(pal, f)
        for f in range(2):
            sheet[5 * 32 : 6 * 32, f * 32 : (f + 1) * 32] = draw_bomber_victory(pal, f)
        save_png(os.path.join(SPRITE_DIR, f"bomber_{idx}.png"), sheet)


# ---------------------------------------------------------------------------
# 3. ARCADE ENEMIES (Valcom, O'Neal, Pass)
#    6 cols x 3 rows of 32x32 = 192 x 96
# ---------------------------------------------------------------------------
def draw_enemy(kind: int, frame: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    is_death = frame >= 4
    bob = (-1 if frame % 2 == 1 else 1) if not is_death else 0
    if kind == 0:  # Valcom (classic orange balloon!)
        col, hi, lo = (242, 120, 42), (255, 186, 102), (182, 68, 22)
        if not is_death:
            ellipse(sp, 16, 28, 7, 2.2, (16, 22, 16, 100))
            rx = 9.5 + (0.6 if frame % 2 == 0 else -0.6)
            ry = 9.5 + (-0.6 if frame % 2 == 0 else 0.6)
            ellipse(sp, 16, 15 + bob, rx, ry, lo)
            ellipse(sp, 16, 14.2 + bob, rx - 0.8, ry - 0.8, col)
            ellipse(sp, 12.5, 10.5 + bob, 2.8, 2.0, hi)
            # Cute big white eyes + mouth
            rect(sp, 11, 13 + bob, 3, 5, (255, 255, 255))
            rect(sp, 18, 13 + bob, 3, 5, (255, 255, 255))
            pupil_dx = 1 if frame in (1, 2) else 0
            rect(sp, 11 + pupil_dx, 15 + bob, 2, 2, (20, 20, 30))
            rect(sp, 18 + pupil_dx, 15 + bob, 2, 2, (20, 20, 30))
            rect(sp, 13, 20 + bob, 6, 2, (108, 30, 14))
        elif frame == 4:
            ellipse(sp, 16, 16, 10.5, 10.5, (255, 210, 100))
            rect(sp, 11, 13, 3, 3, (20, 20, 30))
            rect(sp, 18, 13, 3, 3, (20, 20, 30))
        else:
            for ang in range(0, 360, 60):
                x = int(16 + math.cos(math.radians(ang)) * 9)
                y = int(16 + math.sin(math.radians(ang)) * 9)
                ellipse(sp, x, y, 2.6, 2.6, col)
    elif kind == 1:  # O'Neal (teal/blue onion chaser)
        col, hi, lo = (48, 182, 212), (126, 232, 252), (24, 114, 156)
        if not is_death:
            ellipse(sp, 16, 28, 8, 2.4, (16, 22, 16, 100))
            # Onion tuft on top
            ellipse(sp, 16, 6 + bob, 2.4, 3.6, hi)
            ellipse(sp, 16, 17 + bob, 9.5, 8.2, lo)
            ellipse(sp, 16, 16.2 + bob, 8.8, 7.4, col)
            ellipse(sp, 12.5, 13 + bob, 2.5, 1.8, hi)
            # Angry brows & eyes
            rect(sp, 10, 15 + bob, 4, 4, (255, 255, 255))
            rect(sp, 18, 15 + bob, 4, 4, (255, 255, 255))
            rect(sp, 12, 16 + bob, 2, 2, (18, 22, 34))
            rect(sp, 18, 16 + bob, 2, 2, (18, 22, 34))
            rect(sp, 10, 14 + bob, 4, 1, (20, 28, 42))
            rect(sp, 18, 14 + bob, 4, 1, (20, 28, 42))
            # Waddling stubby feet
            f_off = 1 if frame % 2 == 0 else -1
            rect(sp, 10, 24 + f_off, 4, 3, lo)
            rect(sp, 18, 24 - f_off, 4, 3, lo)
        elif frame == 4:
            ellipse(sp, 16, 16, 10.5, 9.0, hi)
        else:
            for ang in range(0, 360, 60):
                x = int(16 + math.cos(math.radians(ang)) * 9)
                y = int(16 + math.sin(math.radians(ang)) * 9)
                ellipse(sp, x, y, 2.6, 2.6, col)
    else:  # Pass (fast crimson/purple stalker)
        col, hi, lo = (182, 54, 168), (242, 128, 232), (108, 24, 102)
        if not is_death:
            ellipse(sp, 16, 28, 7.5, 2.2, (16, 22, 16, 100))
            # Spiky ears/horns
            rect(sp, 8, 6 + bob, 4, 6, lo)
            rect(sp, 20, 6 + bob, 4, 6, lo)
            ellipse(sp, 16, 16 + bob, 9.4, 8.6, lo)
            ellipse(sp, 16, 15.2 + bob, 8.6, 7.8, col)
            ellipse(sp, 13, 11.5 + bob, 2.4, 1.6, hi)
            # Glowing yellow predator eyes + fangs
            rect(sp, 10, 14 + bob, 4, 3, (255, 236, 76))
            rect(sp, 18, 14 + bob, 4, 3, (255, 236, 76))
            rect(sp, 12, 15 + bob, 1, 2, (220, 30, 30))
            rect(sp, 19, 15 + bob, 1, 2, (220, 30, 30))
            rect(sp, 11, 20 + bob, 10, 3, (46, 14, 38))
            rect(sp, 12, 20 + bob, 2, 2, (255, 255, 255))
            rect(sp, 18, 20 + bob, 2, 2, (255, 255, 255))
        elif frame == 4:
            ellipse(sp, 16, 16, 10.8, 9.5, (255, 190, 245))
        else:
            for ang in range(0, 360, 60):
                x = int(16 + math.cos(math.radians(ang)) * 9)
                y = int(16 + math.sin(math.radians(ang)) * 9)
                ellipse(sp, x, y, 2.6, 2.6, col)

    return outline(sp)


def generate_enemies() -> None:
    sheet = make_canvas(32 * 6, 32 * 3)
    for k in range(3):
        for f in range(6):
            sheet[k * 32 : (k + 1) * 32, f * 32 : (f + 1) * 32] = draw_enemy(k, f)
    save_png(os.path.join(SPRITE_DIR, "enemies.png"), sheet)


# ---------------------------------------------------------------------------
# 4. BOMB (4 pulsing frames x 32x32 = 128 x 32)
# ---------------------------------------------------------------------------
def generate_bomb() -> None:
    sheet = make_canvas(32 * 4, 32)
    radii = [9.2, 10.2, 10.8, 9.8]
    for f in range(4):
        sp = make_canvas(32, 32)
        r = radii[f]
        ellipse(sp, 16, 28, r * 0.85, 2.8, (12, 18, 12, 120))
        # Cast-iron body
        ellipse(sp, 16, 18, r, r * 0.96, (26, 30, 42))
        ellipse(sp, 15.5, 17.2, r * 0.86, r * 0.82, (52, 60, 82))
        # Red warning glow on peak frame
        if f == 2:
            ellipse(sp, 16, 18, r * 0.55, r * 0.55, (186, 52, 42, 140))
        # Metallic specular shine
        ellipse(sp, 12.2, 13.5, 2.8, 2.0, (176, 194, 224))
        px(sp, 11, 13, (255, 255, 255))
        # Collar & curved fuse
        rect(sp, 14, 7, 4, 3, (112, 118, 134))
        rect(sp, 15, 7, 2, 2, (186, 192, 206))
        # Fuse cord
        px(sp, 17, 6, (206, 172, 114))
        px(sp, 18, 5, (206, 172, 114))
        px(sp, 19, 4, (206, 172, 114))
        # Animated sizzling spark!
        sx = 20 + (f % 2)
        sy = 4 - (f // 2)
        ellipse(sp, sx, sy, 3.0 if f % 2 == 0 else 2.2, 3.0 if f % 2 == 0 else 2.2, (255, 120, 24))
        ellipse(sp, sx, sy, 1.8, 1.8, (255, 232, 86))
        px(sp, sx, sy, (255, 255, 255))
        # Tiny flying spark pixels
        for dx, dy in ((-3, -1), (3, 1), (1, -3)):
            if (f + dx) % 2 == 0:
                px(sp, sx + dx, sy + dy, (255, 220, 96))

        sheet[:, f * 32 : (f + 1) * 32] = outline(sp)
    save_png(os.path.join(SPRITE_DIR, "bomb.png"), sheet)


# ---------------------------------------------------------------------------
# 5. EXPLOSION (7 pieces x 4 frames of 32x32 = 224 x 128)
#    Cols: 0=Center, 1=Horiz, 2=Vert, 3=Up, 4=Down, 5=Left, 6=Right
# ---------------------------------------------------------------------------
def generate_explosion() -> None:
    sheet = make_canvas(32 * 7, 32 * 4)
    # Width scale per animation frame (expand -> peak -> hold -> fade)
    widths = [0.72, 1.0, 0.85, 0.48]
    outer_cols = [(232, 68, 22), (244, 88, 20), (214, 52, 18), (168, 38, 16)]
    mid_cols = [(255, 168, 36), (255, 194, 48), (248, 134, 28), (222, 92, 24)]
    core_cols = [(255, 252, 210), (255, 255, 240), (255, 236, 128), (255, 188, 64)]

    for f in range(4):
        w = widths[f]
        c_out, c_mid, c_core = outer_cols[f], mid_cols[f], core_cols[f]
        half_o = max(3, int(13 * w))
        half_m = max(2, int(9 * w))
        half_c = max(1, int(5 * w))

        for piece in range(7):
            sp = make_canvas(32, 32)
            if piece == 0:  # Center cross + burst
                rect(sp, 0, 16 - half_o, 32, half_o * 2, c_out)
                rect(sp, 16 - half_o, 0, half_o * 2, 32, c_out)
                ellipse(sp, 16, 16, half_o + 2, half_o + 2, c_out)
                rect(sp, 0, 16 - half_m, 32, half_m * 2, c_mid)
                rect(sp, 16 - half_m, 0, half_m * 2, 32, c_mid)
                ellipse(sp, 16, 16, half_m + 2, half_m + 2, c_mid)
                rect(sp, 0, 16 - half_c, 32, half_c * 2, c_core)
                rect(sp, 16 - half_c, 0, half_c * 2, 32, c_core)
                ellipse(sp, 16, 16, half_c + 2, half_c + 2, c_core)
            elif piece == 1:  # Horizontal beam
                rect(sp, 0, 16 - half_o, 32, half_o * 2, c_out)
                rect(sp, 0, 16 - half_m, 32, half_m * 2, c_mid)
                rect(sp, 0, 16 - half_c, 32, half_c * 2, c_core)
            elif piece == 2:  # Vertical beam
                rect(sp, 16 - half_o, 0, half_o * 2, 32, c_out)
                rect(sp, 16 - half_m, 0, half_m * 2, 32, c_mid)
                rect(sp, 16 - half_c, 0, half_c * 2, 32, c_core)
            elif piece == 3:  # Tip Up
                rect(sp, 16 - half_o, 12, half_o * 2, 20, c_out)
                ellipse(sp, 16, 12, half_o, 10 * w, c_out)
                rect(sp, 16 - half_m, 14, half_m * 2, 18, c_mid)
                ellipse(sp, 16, 14, half_m, 8 * w, c_mid)
                rect(sp, 16 - half_c, 16, half_c * 2, 16, c_core)
                ellipse(sp, 16, 16, half_c, 6 * w, c_core)
            elif piece == 4:  # Tip Down
                rect(sp, 16 - half_o, 0, half_o * 2, 20, c_out)
                ellipse(sp, 16, 20, half_o, 10 * w, c_out)
                rect(sp, 16 - half_m, 0, half_m * 2, 18, c_mid)
                ellipse(sp, 16, 18, half_m, 8 * w, c_mid)
                rect(sp, 16 - half_c, 0, half_c * 2, 16, c_core)
                ellipse(sp, 16, 16, half_c, 6 * w, c_core)
            elif piece == 5:  # Tip Left
                rect(sp, 12, 16 - half_o, 20, half_o * 2, c_out)
                ellipse(sp, 12, 16, 10 * w, half_o, c_out)
                rect(sp, 14, 16 - half_m, 18, half_m * 2, c_mid)
                ellipse(sp, 14, 16, 8 * w, half_m, c_mid)
                rect(sp, 16, 16 - half_c, 16, half_c * 2, c_core)
                ellipse(sp, 16, 16, 6 * w, half_c, c_core)
            elif piece == 6:  # Tip Right
                rect(sp, 0, 16 - half_o, 20, half_o * 2, c_out)
                ellipse(sp, 20, 16, 10 * w, half_o, c_out)
                rect(sp, 0, 16 - half_m, 18, half_m * 2, c_mid)
                ellipse(sp, 18, 16, 8 * w, half_m, c_mid)
                rect(sp, 0, 16 - half_c, 16, half_c * 2, c_core)
                ellipse(sp, 16, 16, 6 * w, half_c, c_core)

            sheet[f * 32 : (f + 1) * 32, piece * 32 : (piece + 1) * 32] = sp

    save_png(os.path.join(SPRITE_DIR, "explosion.png"), sheet)


# ---------------------------------------------------------------------------
# 6. POWER-UPS (7 types x 2 shimmer frames = 224 x 64)
#    0=BombUp, 1=FireUp, 2=FullFire, 3=SpeedUp, 4=Kick, 5=Shield, 6=Skull
# ---------------------------------------------------------------------------
def draw_powerup(kind: int, shimmer: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    bgs = [
        ((44, 118, 224), (104, 182, 255)),  # Bomb Up - blue
        ((216, 76, 44), (255, 148, 86)),    # Fire Up - red-orange
        ((224, 164, 28), (255, 232, 102)),  # Full Fire - gold
        ((34, 178, 188), (112, 240, 246)),  # Speed Up - cyan
        ((52, 168, 72), (126, 236, 134)),   # Bomb Kick - green
        ((96, 136, 214), (186, 212, 255)),  # Shield - steel blue
        ((106, 44, 132), (176, 92, 212)),   # Skull - cursed violet
    ]
    bg, hi = bgs[kind]
    if shimmer == 1:
        bg = shade(bg, 1.15)
        hi = (255, 255, 240)

    # Classic beveled retro square item tile
    rect(sp, 3, 3, 26, 26, (22, 20, 30))
    rect(sp, 4, 4, 24, 24, hi)
    rect(sp, 6, 6, 20, 20, bg)
    rect(sp, 4, 26, 24, 2, shade(bg, 0.55))
    rect(sp, 26, 4, 2, 24, shade(bg, 0.55))

    if kind == 0:  # Bomb Up
        ellipse(sp, 15, 18, 6.2, 6.0, (24, 28, 38))
        ellipse(sp, 14.5, 17, 5.0, 4.8, (54, 62, 84))
        px(sp, 12, 15, (220, 235, 255))
        rect(sp, 14, 10, 3, 2, (160, 168, 186))
        rect(sp, 16, 8, 2, 2, (255, 204, 52))
        # Bright + sign
        rect(sp, 20, 9, 5, 2, (255, 255, 255))
        rect(sp, 21.5 if False else 22, 7, 2, 6, (255, 255, 255))
    elif kind == 1:  # Fire Up
        ellipse(sp, 16, 19, 6.5, 6.0, (255, 216, 48))
        ellipse(sp, 16, 14, 4.5, 6.5, (255, 156, 32))
        ellipse(sp, 16, 19, 3.8, 4.2, (255, 255, 224))
        ellipse(sp, 16, 10, 2.2, 3.0, (255, 236, 96))
    elif kind == 2:  # Full Fire (Golden Super Flame)
        ellipse(sp, 16, 18, 7.5, 7.0, (255, 76, 24))
        ellipse(sp, 16, 16, 5.6, 7.2, (255, 220, 46))
        ellipse(sp, 16, 18, 3.6, 4.5, (255, 255, 255))
        # Star sparkles
        px(sp, 9, 9, (255, 255, 255))
        px(sp, 23, 9, (255, 255, 255))
        px(sp, 16, 7, (255, 255, 255))
    elif kind == 3:  # Speed Up (Roller Skate!)
        rect(sp, 10, 9, 7, 10, (245, 248, 255))
        rect(sp, 10, 15, 13, 5, (245, 248, 255))
        rect(sp, 11, 16, 11, 2, (236, 70, 70))
        # Wheels
        ellipse(sp, 11.5, 22.5, 2.2, 2.2, (255, 224, 52))
        ellipse(sp, 16.5, 22.5, 2.2, 2.2, (255, 224, 52))
        ellipse(sp, 21.5, 22.5, 2.2, 2.2, (255, 224, 52))
    elif kind == 4:  # Bomb Kick (Boot kicking mini bomb)
        rect(sp, 8, 10, 5, 9, (236, 146, 54))
        rect(sp, 8, 16, 9, 4, (236, 146, 54))
        rect(sp, 8, 19, 9, 2, (96, 52, 24))
        # Mini bomb flying right
        ellipse(sp, 21, 15, 4.2, 4.2, (32, 36, 50))
        px(sp, 20, 13, (210, 226, 255))
        # Speed lines
        rect(sp, 17, 21, 6, 1, (255, 255, 255))
        rect(sp, 19, 23, 4, 1, (255, 255, 255))
    elif kind == 5:  # Shield / Armor Vest
        ellipse(sp, 16, 16, 7.2, 8.0, (218, 234, 255))
        ellipse(sp, 16, 16, 5.4, 6.2, (74, 152, 246))
        rect(sp, 15, 11, 2, 10, (255, 255, 255))
        rect(sp, 12, 14, 8, 2, (255, 255, 255))
    elif kind == 6:  # Classic Skull!
        ellipse(sp, 16, 14, 6.8, 6.2, (242, 238, 248))
        rect(sp, 12, 19, 8, 4, (242, 238, 248))
        # Eye sockets & nose
        rect(sp, 11, 13, 4, 4, (26, 14, 34))
        rect(sp, 17, 13, 4, 4, (26, 14, 34))
        px(sp, 12, 14, (240, 56, 76))
        px(sp, 18, 14, (240, 56, 76))
        rect(sp, 15, 17, 2, 2, (26, 14, 34))
        # Teeth
        px(sp, 13, 21, (26, 14, 34))
        px(sp, 16, 21, (26, 14, 34))
        px(sp, 19, 21, (26, 14, 34))

    return sp


def generate_powerups() -> None:
    sheet = make_canvas(32 * 7, 32 * 2)
    for k in range(7):
        for sh in range(2):
            sheet[sh * 32 : (sh + 1) * 32, k * 32 : (k + 1) * 32] = draw_powerup(k, sh)
    save_png(os.path.join(SPRITE_DIR, "powerups.png"), sheet)


# ---------------------------------------------------------------------------
# 7. ICON & TROPHY
# ---------------------------------------------------------------------------
def generate_icon_and_hud() -> None:
    # 64x64 Icon: Glossy bomb with spark + retro framing
    ico = make_canvas(64, 64)
    rect(ico, 0, 0, 64, 64, (28, 36, 62))
    rect(ico, 2, 2, 60, 60, (44, 134, 44))
    rect(ico, 4, 4, 56, 56, (34, 108, 38))
    ellipse(ico, 32, 37, 20, 19, (22, 26, 38))
    ellipse(ico, 30, 35, 16, 15, (52, 62, 86))
    ellipse(ico, 23, 27, 5.5, 4.0, (186, 206, 238))
    rect(ico, 28, 14, 8, 6, (124, 132, 152))
    ellipse(ico, 42, 11, 7, 7, (255, 118, 22))
    ellipse(ico, 42, 11, 4.5, 4.5, (255, 228, 72))
    ellipse(ico, 42, 11, 2.2, 2.2, (255, 255, 255))
    save_png(os.path.join(SPRITE_DIR, "icon.png"), ico)

    # 16x16 Golden Trophy icon
    tr = make_canvas(16, 16)
    rect(tr, 4, 2, 8, 6, (246, 204, 48))
    rect(tr, 5, 3, 6, 4, (255, 234, 112))
    rect(tr, 2, 3, 2, 3, (214, 162, 26))
    rect(tr, 12, 3, 2, 3, (214, 162, 26))
    rect(tr, 6, 8, 4, 3, (214, 162, 26))
    rect(tr, 4, 11, 8, 3, (176, 122, 22))
    rect(tr, 5, 11, 6, 1, (255, 234, 112))
    save_png(os.path.join(SPRITE_DIR, "trophy.png"), outline(tr))


# ---------------------------------------------------------------------------
# 8. RETRO CHIPTUNE AUDIO & SFX (16-bit PCM WAV, 22050 Hz)
# ---------------------------------------------------------------------------
SR = 22050


def save_wav(name: str, samples: np.ndarray) -> None:
    path = os.path.join(AUDIO_DIR, name)
    clipped = np.clip(samples, -1.0, 1.0)
    pcm = (clipped * 32767.0).astype(np.int16)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())


def note_freq(midi: int) -> float:
    return 440.0 * (2.0 ** ((midi - 69) / 12.0))


def pulse_wave(t: np.ndarray, freq: float, duty: float = 0.25) -> np.ndarray:
    phase = (t * freq) % 1.0
    return np.where(phase < duty, 1.0, -1.0)


def tri_wave(t: np.ndarray, freq: float) -> np.ndarray:
    phase = (t * freq) % 1.0
    return 4.0 * np.abs(phase - 0.5) - 1.0


def render_track(bpm: float, melody: list, bass: list, arp: list, drums: bool = True) -> np.ndarray:
    """Each list has (midi_or_None, steps_in_16ths)."""
    step_sec = 60.0 / bpm / 4.0

    def total_steps(seq):
        return sum(s for _, s in seq)

    n_steps = max(total_steps(melody), total_steps(bass), total_steps(arp))
    n_samples = int(n_steps * step_sec * SR)
    buf = np.zeros(n_samples, dtype=np.float32)

    def add_voice(seq, wave_fn, vol, decay_rate=2.2):
        cursor = 0
        for midi, steps in seq:
            dur = steps * step_sec
            i0 = int(cursor * step_sec * SR)
            i1 = min(n_samples, int((cursor + steps) * step_sec * SR))
            if midi is not None and i1 > i0:
                t = np.arange(i1 - i0, dtype=np.float32) / SR
                env = np.exp(-decay_rate * t) * np.minimum(1.0, t / 0.008)
                # tiny vibrato on held notes
                f = note_freq(midi)
                w = wave_fn(t, f)
                buf[i0:i1] += (w * env * vol).astype(np.float32)
            cursor += steps

    add_voice(melody, lambda t, f: pulse_wave(t, f, 0.25), 0.24, 2.0)
    add_voice(arp, lambda t, f: pulse_wave(t, f, 0.50), 0.11, 5.5)
    add_voice(bass, lambda t, f: tri_wave(t, f), 0.28, 1.4)

    if drums:
        rng = np.random.default_rng(7)
        for s in range(n_steps):
            i0 = int(s * step_sec * SR)
            if s % 4 == 0:  # Kick
                n = min(n_samples - i0, int(0.08 * SR))
                t = np.arange(n, dtype=np.float32) / SR
                f = 135.0 * np.exp(-26.0 * t) + 42.0
                kick = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-22.0 * t)
                buf[i0 : i0 + n] += (kick * 0.25).astype(np.float32)
            elif s % 4 == 2:  # Retro noise snare
                n = min(n_samples - i0, int(0.07 * SR))
                t = np.arange(n, dtype=np.float32) / SR
                noise = rng.uniform(-1.0, 1.0, n).astype(np.float32)
                buf[i0 : i0 + n] += noise * np.exp(-32.0 * t) * 0.14
            else:  # Hi-hat tick
                n = min(n_samples - i0, int(0.025 * SR))
                t = np.arange(n, dtype=np.float32) / SR
                noise = rng.uniform(-1.0, 1.0, n).astype(np.float32)
                buf[i0 : i0 + n] += noise * np.exp(-85.0 * t) * 0.06

    # Gentle normalization
    peak = np.max(np.abs(buf)) + 1e-6
    return (buf / peak) * 0.72


def generate_audio() -> None:
    # --- Title BGM (Heroic 16-bit Dynablaster-inspired melody in C major, 128 BPM) ---
    title_mel = [
        (72, 2), (76, 2), (79, 2), (84, 4), (83, 2), (79, 2), (76, 2),
        (77, 2), (81, 2), (84, 2), (81, 4), (79, 2), (76, 2), (74, 2),
        (72, 2), (74, 2), (76, 2), (79, 4), (81, 2), (79, 2), (76, 2),
        (74, 4), (71, 2), (74, 2), (79, 6), (None, 2),
        (84, 2), (83, 2), (81, 2), (79, 4), (76, 2), (79, 2), (81, 2),
        (83, 2), (84, 2), (86, 2), (83, 4), (79, 2), (76, 2), (74, 2),
        (72, 2), (76, 2), (79, 2), (84, 4), (86, 2), (84, 2), (83, 2),
        (84, 8), (None, 8),
    ]
    title_bass = [
        (48, 4), (55, 4), (48, 4), (55, 4),
        (53, 4), (57, 4), (55, 4), (50, 4),
        (48, 4), (52, 4), (55, 4), (52, 4),
        (50, 4), (55, 4), (43, 4), (47, 4),
        (45, 4), (52, 4), (48, 4), (55, 4),
        (55, 4), (59, 4), (50, 4), (55, 4),
        (48, 4), (53, 4), (55, 4), (55, 4),
        (48, 8), (55, 4), (43, 4),
    ]
    title_arp = [(n + 12, 2) for n, _ in title_bass for _ in range(2)]
    save_wav("bgm_title.wav", render_track(128, title_mel, title_bass, title_arp, True))

    # --- Battle BGM (Bouncy classic Bomberman arena groove, 140 BPM) ---
    battle_mel = [
        (76, 2), (79, 2), (84, 2), (79, 2), (81, 2), (79, 2), (76, 2), (74, 2),
        (72, 2), (76, 2), (79, 2), (76, 2), (74, 4), (79, 4),
        (76, 2), (79, 2), (84, 2), (86, 2), (88, 2), (86, 2), (84, 2), (81, 2),
        (79, 4), (83, 4), (84, 6), (None, 2),
        (81, 2), (84, 2), (88, 2), (84, 2), (83, 2), (79, 2), (83, 2), (79, 2),
        (77, 2), (81, 2), (84, 2), (81, 2), (79, 4), (76, 4),
        (74, 2), (77, 2), (81, 2), (79, 2), (76, 2), (79, 2), (84, 2), (83, 2),
        (84, 4), (79, 4), (72, 6), (None, 2),
    ]
    battle_bass = [
        (48, 2), (60, 2), (55, 2), (60, 2), (53, 2), (60, 2), (55, 2), (60, 2),
        (48, 2), (52, 2), (55, 2), (52, 2), (50, 2), (55, 2), (43, 2), (55, 2),
        (48, 2), (60, 2), (55, 2), (60, 2), (57, 2), (64, 2), (53, 2), (60, 2),
        (55, 2), (59, 2), (55, 2), (47, 2), (48, 2), (55, 2), (48, 2), (43, 2),
        (45, 2), (57, 2), (52, 2), (57, 2), (47, 2), (55, 2), (50, 2), (55, 2),
        (53, 2), (60, 2), (57, 2), (60, 2), (48, 2), (55, 2), (52, 2), (55, 2),
        (50, 2), (57, 2), (55, 2), (59, 2), (48, 2), (55, 2), (55, 2), (59, 2),
        (48, 2), (55, 2), (43, 2), (55, 2), (48, 4), (43, 4),
    ]
    battle_arp = [(n + 24 if i % 2 == 0 else n + 19, 2) for i, (n, _) in enumerate(battle_bass)]
    save_wav("bgm_battle.wav", render_track(140, battle_mel, battle_bass, battle_arp, True))

    # --- Hurry Up BGM (Frantic 176 BPM minor tension!) ---
    hurry_mel = [
        (76, 2), (79, 2), (83, 2), (84, 2), (83, 2), (79, 2), (78, 2), (75, 2),
        (76, 2), (79, 2), (83, 2), (88, 2), (87, 4), (83, 4),
        (84, 2), (83, 2), (81, 2), (79, 2), (81, 2), (79, 2), (78, 2), (76, 2),
        (75, 2), (78, 2), (83, 2), (87, 2), (88, 6), (None, 2),
    ]
    hurry_bass = [
        (52, 2), (59, 2), (52, 2), (59, 2), (51, 2), (59, 2), (51, 2), (59, 2),
        (52, 2), (59, 2), (55, 2), (59, 2), (51, 2), (57, 2), (54, 2), (57, 2),
        (48, 2), (55, 2), (52, 2), (55, 2), (50, 2), (57, 2), (54, 2), (57, 2),
        (47, 2), (54, 2), (51, 2), (54, 2), (52, 2), (59, 2), (47, 2), (51, 2),
    ]
    hurry_arp = [(n + 19, 2) for n, _ in hurry_bass]
    save_wav("bgm_hurry.wav", render_track(176, hurry_mel, hurry_bass, hurry_arp, True))

    # --- SFX ---
    rng = np.random.default_rng(123)

    # 1. Bomb place: punchy downward thump
    t = np.arange(int(0.11 * SR)) / SR
    f = 240.0 * np.exp(-18.0 * t) + 75.0
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-20.0 * t) * 0.85
    save_wav("sfx_bomb_place.wav", s)

    # 2. Explosion: crunchy retro bit-crushed noise + deep boom
    t = np.arange(int(0.55 * SR)) / SR
    raw_noise = rng.uniform(-1.0, 1.0, len(t))
    # Sample-and-hold crush for authentic 16-bit crunch
    crushed = np.repeat(raw_noise[::4], 4)[: len(t)]
    sub = np.sin(2 * np.pi * (95.0 * np.exp(-5.0 * t) + 28.0) * t)
    env = np.exp(-5.5 * t) * np.minimum(1.0, t / 0.005)
    s = (crushed * 0.7 + sub * 0.55) * env
    save_wav("sfx_explosion.wav", s / (np.max(np.abs(s)) + 1e-6) * 0.9)

    # 3. Power-up pickup: sparkling rising arpeggio
    notes = [60, 64, 67, 72, 76, 79]
    seg = int(0.045 * SR)
    parts = []
    for m in notes:
        tt = np.arange(seg) / SR
        parts.append(pulse_wave(tt, note_freq(m), 0.25) * np.exp(-7.0 * tt) * 0.65)
    save_wav("sfx_powerup.wav", np.concatenate(parts))

    # 4. Skull curse: eerie descending warble
    t = np.arange(int(0.45 * SR)) / SR
    f = 420.0 * np.exp(-2.4 * t) + 28.0 * np.sin(2 * np.pi * 16.0 * t)
    s = pulse_wave(t, f, 0.5) * np.exp(-3.0 * t) * 0.65
    save_wav("sfx_skull.wav", s)

    # 5. Bomb kick: snappy upward-downward thwack
    t = np.arange(int(0.10 * SR)) / SR
    f = 340.0 * np.exp(-24.0 * t) + 120.0
    s = (pulse_wave(t, f, 0.5) * 0.5 + np.sin(2 * np.pi * f * t) * 0.5) * np.exp(-26.0 * t)
    save_wav("sfx_kick.wav", s)

    # 6. Player death: classic arcade downward pitch slide + pop
    t = np.arange(int(0.60 * SR)) / SR
    f = 680.0 * np.exp(-3.6 * t) + 60.0 + 35.0 * np.sin(2 * np.pi * 24.0 * t)
    s = pulse_wave(t, f, 0.25) * np.exp(-2.8 * t) * 0.72
    save_wav("sfx_death.wav", s)

    # 7. Hurry Up siren fanfare
    parts = []
    for m in (79, 86, 79, 86, 91):
        tt = np.arange(int(0.11 * SR)) / SR
        parts.append(pulse_wave(tt, note_freq(m), 0.25) * np.exp(-4.0 * tt) * 0.7)
    save_wav("sfx_hurry.wav", np.concatenate(parts))

    # 8. Victory fanfare
    win_notes = [(72, 0.10), (76, 0.10), (79, 0.10), (84, 0.24), (79, 0.10), (84, 0.42)]
    parts = []
    for m, d in win_notes:
        tt = np.arange(int(d * SR)) / SR
        w = pulse_wave(tt, note_freq(m), 0.25) * 0.5 + tri_wave(tt, note_freq(m - 12)) * 0.35
        parts.append(w * np.exp(-2.2 * tt))
    save_wav("sfx_win.wav", np.concatenate(parts))

    # 9. Draw / Lose jingle
    draw_notes = [(72, 0.14), (71, 0.14), (69, 0.14), (67, 0.38)]
    parts = []
    for m, d in draw_notes:
        tt = np.arange(int(d * SR)) / SR
        parts.append(pulse_wave(tt, note_freq(m), 0.5) * np.exp(-3.0 * tt) * 0.6)
    save_wav("sfx_draw.wav", np.concatenate(parts))

    # 10. Menu move & confirm
    t = np.arange(int(0.045 * SR)) / SR
    save_wav("sfx_menu_move.wav", pulse_wave(t, 660.0, 0.25) * np.exp(-45.0 * t) * 0.55)
    p1 = pulse_wave(np.arange(int(0.055 * SR)) / SR, 587.3, 0.25) * 0.55
    p2 = pulse_wave(np.arange(int(0.095 * SR)) / SR, 880.0, 0.25) * np.exp(-15.0 * (np.arange(int(0.095 * SR)) / SR)) * 0.6
    save_wav("sfx_menu_confirm.wav", np.concatenate([p1, p2]))

    # 11. Countdown beep & GO
    t = np.arange(int(0.11 * SR)) / SR
    save_wav("sfx_countdown.wav", pulse_wave(t, 523.25, 0.25) * np.exp(-14.0 * t) * 0.65)
    t = np.arange(int(0.24 * SR)) / SR
    save_wav("sfx_go.wav", pulse_wave(t, 1046.5, 0.25) * np.exp(-6.5 * t) * 0.72)

    # 12. Sudden Death heavy steel block drop
    t = np.arange(int(0.14 * SR)) / SR
    noise = rng.uniform(-1.0, 1.0, len(t))
    thud = np.sin(2 * np.pi * (120.0 * np.exp(-22.0 * t) + 38.0) * t)
    s = (thud * 0.8 + noise * 0.25) * np.exp(-18.0 * t)
    save_wav("sfx_block_drop.wav", s)


if __name__ == "__main__":
    print("Generating Bomb Runner pixel art sprites...")
    generate_tilesets()
    generate_bombers()
    generate_enemies()
    generate_bomb()
    generate_explosion()
    generate_powerups()
    generate_icon_and_hud()
    print("Generating Bomb Runner chiptune music & SFX...")
    generate_audio()
    print("Done! Assets written to assets/sprites and assets/audio.")
