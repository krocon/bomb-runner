#!/usr/bin/env python3
"""
Procedural 16-bit retro pixel-art & chiptune audio generator for Bomb Runner (1992 Dyna Blaster Edition).
Generates all 8 original Dyna Blaster worlds, 11 manual power-ups, 6 classic enemy types,
4 world bosses, 4 bomber characters, bombs, explosions, and chiptune audio.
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
# 1. ALL 8 ORIGINAL 1992 DYNA BLASTER WORLDS
#    11 tiles x 32x32 = 352 x 32
# ---------------------------------------------------------------------------
THEMES = {
    # World 1: The Wall (Exact 1992 screen 0007: Vivid emerald grass, bright white-grey pillars, warm red-brown bricks)
    "wall": {
        "style": "brick",
        "floor": (26, 168, 22),
        "floor_alt": (18, 146, 16),
        "floor_speck": (52, 194, 42),
        "shadow": (10, 92, 12),
        "wall_base": (184, 190, 196),
        "wall_hi": (240, 244, 248),
        "wall_lo": (96, 102, 112),
        "brick_base": (182, 92, 34),
        "brick_hi": (228, 134, 58),
        "brick_lo": (118, 48, 16),
        "mortar": (62, 26, 12),
    },
    # World 2: Rock Mountains (Exact 1992 screen 0030: Lavender-grey cobblestone, craggy silver rocks, bright green round bushes!)
    "mountains": {
        "style": "bush",
        "floor": (146, 144, 174),
        "floor_alt": (124, 122, 152),
        "floor_speck": (168, 166, 194),
        "shadow": (78, 76, 104),
        "wall_base": (152, 154, 162),
        "wall_hi": (218, 222, 230),
        "wall_lo": (76, 78, 88),
        "brick_base": (44, 176, 36),
        "brick_hi": (106, 222, 62),
        "brick_lo": (22, 108, 18),
        "mortar": (14, 62, 14),
    },
    # World 3: River (Exact 1992 screen 0050: Vibrant blue rippling water, smooth grey river stones, brown driftwood logs!)
    "river": {
        "style": "logs",
        "floor": (24, 96, 206),
        "floor_alt": (16, 74, 176),
        "floor_speck": (62, 142, 238),
        "shadow": (10, 48, 126),
        "wall_base": (172, 176, 184),
        "wall_hi": (232, 236, 242),
        "wall_lo": (84, 88, 98),
        "brick_base": (136, 94, 42),
        "brick_hi": (184, 134, 64),
        "brick_lo": (82, 52, 20),
        "mortar": (36, 22, 10),
    },
    # World 4: Forest (Exact 1992 screen 0100: Warm golden-brown dirt floor, mossy boulders, fluffy round green bushes!)
    "forest": {
        "style": "bush",
        "floor": (176, 126, 44),
        "floor_alt": (154, 106, 34),
        "floor_speck": (198, 148, 60),
        "shadow": (102, 68, 20),
        "wall_base": (158, 160, 168),
        "wall_hi": (216, 220, 226),
        "wall_lo": (82, 84, 94),
        "brick_base": (52, 184, 38),
        "brick_hi": (118, 228, 66),
        "brick_lo": (26, 114, 20),
        "mortar": (16, 66, 16),
    },
    # World 5: Cave / Rocky Peaks (Exact 1992 screen 0125: Mottled ochre cave floor, snow-capped rock pillars, mossy stone cubes!)
    "lava": {
        "style": "snowrock",
        "floor": (132, 102, 42),
        "floor_alt": (104, 72, 34),
        "floor_speck": (160, 130, 52),
        "shadow": (68, 46, 22),
        "wall_base": (146, 150, 156),
        "wall_hi": (244, 248, 254),
        "wall_lo": (76, 78, 86),
        "brick_base": (108, 134, 114),
        "brick_hi": (164, 192, 168),
        "brick_lo": (62, 82, 68),
        "mortar": (34, 48, 40),
    },
    # World 6: Inside Castle Part I (Exact 1992 screen 0150: Purple-grey marble floor, chiseled silver pillars, tan bricks!)
    "castle1": {
        "style": "brick",
        "floor": (132, 96, 136),
        "floor_alt": (112, 76, 118),
        "floor_speck": (152, 126, 154),
        "shadow": (68, 46, 74),
        "wall_base": (162, 164, 174),
        "wall_hi": (228, 232, 240),
        "wall_lo": (78, 80, 92),
        "brick_base": (168, 132, 76),
        "brick_hi": (212, 174, 108),
        "brick_lo": (110, 82, 42),
        "mortar": (64, 46, 24),
    },
    # World 7: Inside Castle Part II (Exact 1992 screen 0185/0195: Grey dungeon brick floor, pyramid steel pillars, electric BLUE bricks!)
    "castle2": {
        "style": "brick",
        "floor": (122, 110, 114),
        "floor_alt": (104, 92, 98),
        "floor_speck": (140, 128, 132),
        "shadow": (64, 56, 62),
        "wall_base": (160, 164, 172),
        "wall_hi": (232, 236, 242),
        "wall_lo": (68, 70, 80),
        "brick_base": (30, 112, 224),
        "brick_hi": (76, 166, 255),
        "brick_lo": (16, 62, 154),
        "mortar": (12, 34, 96),
    },
    # World 8: Final Chamber (Black Bomberman's Mechanical Cyber-Fortress)
    "final": {
        "style": "crate",
        "floor": (56, 66, 78),
        "floor_alt": (46, 56, 68),
        "floor_speck": (78, 92, 108),
        "shadow": (28, 34, 44),
        "wall_base": (112, 128, 148),
        "wall_hi": (182, 202, 224),
        "wall_lo": (48, 58, 76),
        "brick_base": (146, 122, 72),
        "brick_hi": (208, 182, 106),
        "brick_lo": (88, 72, 42),
        "mortar": (38, 38, 48),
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
            elif rng.random() < 0.045:
                c = t["floor_speck"]
            px(tile, x, y, c)
    for i in range(32):
        px(tile, i, 31, t["floor_alt"])
        px(tile, 31, i, t["floor_alt"])
    if with_shadow:
        for y in range(7):
            alpha_mix = 1.0 - (y / 7.0) * 0.45
            for x in range(32):
                cur = tile[y, x]
                sh = t["shadow"]
                tile[y, x] = (
                    int(cur[0] * (1 - alpha_mix) + sh[0] * alpha_mix),
                    int(cur[1] * (1 - alpha_mix) + sh[1] * alpha_mix),
                    int(cur[2] * (1 - alpha_mix) + sh[2] * alpha_mix),
                    255,
                )
    return tile


def draw_hard_wall(t: dict, is_pillar: bool) -> np.ndarray:
    tile = make_canvas(32, 32)
    base, hi, lo = t["wall_base"], t["wall_hi"], t["wall_lo"]
    dark = shade(lo, 0.55)
    rect(tile, 0, 0, 32, 32, dark)
    rect(tile, 1, 1, 30, 30, base)

    for i in range(4):
        c_top = hi if i < 2 else shade(hi, 0.88)
        c_bot = lo if i < 2 else shade(lo, 1.15)
        rect(tile, 1 + i, 1 + i, 30 - 2 * i, 1, c_top)
        rect(tile, 1 + i, 1 + i, 1, 30 - 2 * i, c_top)
        rect(tile, 1 + i, 30 - i, 30 - 2 * i, 1, c_bot)
        rect(tile, 30 - i, 1 + i, 1, 30 - 2 * i, c_bot)

    if is_pillar:
        if t["style"] in ("bush", "logs"):
            # Rounded natural grey boulder / river stone pillar (exact 1992 screens 0030, 0050, 0100!)
            tile = draw_floor_tile(t, False)
            ellipse(tile, 16, 18, 13.5, 11.5, dark)
            ellipse(tile, 16, 16, 12.8, 11.5, lo)
            ellipse(tile, 15.5, 14.5, 11.5, 10.2, base)
            ellipse(tile, 12.5, 11.0, 5.2, 3.6, hi)
            ellipse(tile, 20.5, 12.5, 3.0, 2.2, hi)
        elif t["style"] == "snowrock":
            # Snow-capped grey rock pillar (exact 1992 screen 0125!)
            tile = draw_floor_tile(t, False)
            ellipse(tile, 16, 18, 13.5, 11.8, dark)
            ellipse(tile, 16, 17, 12.6, 11.0, lo)
            ellipse(tile, 16, 16, 11.8, 10.0, base)
            # Crisp snow cap draped over the top!
            ellipse(tile, 16, 10, 11.5, 6.2, hi)
            for sx in (8, 13, 18, 23):
                ellipse(tile, sx, 14, 3.2, 3.2, hi)
        else:
            rect(tile, 6, 6, 20, 20, shade(base, 1.06))
            rect(tile, 6, 6, 20, 1, hi)
            rect(tile, 6, 6, 1, 20, hi)
            rect(tile, 6, 25, 20, 1, lo)
            rect(tile, 25, 6, 1, 20, lo)
            for rx, ry in ((8, 8), (22, 8), (8, 22), (22, 22)):
                rect(tile, rx, ry, 2, 2, lo)
                px(tile, rx, ry, hi)
    else:
        rect(tile, 2, 15, 28, 2, lo)
        rect(tile, 2, 17, 28, 1, hi)
        rect(tile, 15, 2, 2, 13, lo)
        rect(tile, 8, 17, 2, 13, lo)
        rect(tile, 22, 17, 2, 13, lo)
    return tile


def draw_soft_brick(t: dict, crumble_stage: int = 0) -> np.ndarray:
    tile = make_canvas(32, 32)
    b, hi, lo, m = t["brick_base"], t["brick_hi"], t["brick_lo"], t["mortar"]
    style = t.get("style", "brick")

    if crumble_stage == 0:
        if style == "bush":
            # Iconic 1992 bright round leafy green bush (screens 0030 & 0100!)
            tile = draw_floor_tile(t, False)
            ellipse(tile, 16, 18, 13.5, 12.0, m)
            ellipse(tile, 16, 16, 12.8, 11.8, lo)
            ellipse(tile, 15.5, 15.0, 11.4, 10.4, b)
            for cx, cy in ((11, 10), (16, 9), (21, 11), (12, 16), (19, 16)):
                ellipse(tile, cx, cy, 3.0, 2.4, hi)
        elif style == "logs":
            # World 3 River tangled driftwood / log bundle (screen 0050!)
            tile = draw_floor_tile(t, False)
            rect(tile, 3, 4, 26, 24, m)
            for ly in (5, 11, 17, 23):
                rect(tile, 4, ly, 24, 5, lo)
                rect(tile, 5, ly + 1, 22, 3, b)
                rect(tile, 6, ly + 1, 18, 1, hi)
            # Cross-sticks
            for i in range(4, 26):
                px(tile, i, i, m)
                px(tile, i + 1, i, hi)
                px(tile, 28 - i, i, lo)
        elif style in ("rock", "snowrock"):
            # Cracked mossy stone cube (exact 1992 screen 0125!)
            rect(tile, 0, 0, 32, 32, m)
            for rx, ry, rw, rh in ((2, 2, 14, 13), (17, 2, 13, 13), (2, 16, 11, 14), (14, 16, 16, 14)):
                rect(tile, rx, ry, rw, rh, lo)
                rect(tile, rx + 1, ry + 1, rw - 2, rh - 2, b)
                rect(tile, rx + 1, ry + 1, rw - 3, 2, hi)
                rect(tile, rx + 1, ry + 1, 2, rh - 3, hi)
        elif style == "crate":
            # Cyber/Mechanical Fortress Crates (World 8 Final Chamber!)
            rect(tile, 0, 0, 32, 32, m)
            rect(tile, 2, 2, 28, 28, b)
            rect(tile, 2, 2, 28, 2, hi)
            rect(tile, 2, 2, 2, 28, hi)
            rect(tile, 2, 28, 28, 2, lo)
            rect(tile, 28, 2, 2, 28, lo)
            rect(tile, 6, 6, 20, 20, lo)
            rect(tile, 8, 8, 16, 16, b)
            for i in range(16):
                px(tile, 8 + i, 8 + i, hi)
                px(tile, 23 - i, 8 + i, lo)
        else:
            rect(tile, 0, 0, 32, 32, m)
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
                    px(tile, (x0 + x1) // 2, y + 3, shade(b, 0.9))
            for i in range(32):
                px(tile, i, 0, shade(m, 0.6))
                px(tile, 0, i, shade(m, 0.6))
                px(tile, i, 31, shade(lo, 0.5))
                px(tile, 31, i, shade(lo, 0.5))
    elif crumble_stage == 1:
        tile = draw_soft_brick(t, 0)
        crack = (255, 236, 160, 255)
        for i in range(6, 26):
            px(tile, i, i, crack)
            px(tile, i, 31 - i, crack)
            px(tile, i + 1, i, (255, 160, 60, 255))
        rect(tile, 12, 12, 8, 8, (255, 245, 200, 220))
    elif crumble_stage == 2:
        chunks = [(3, 4, 9, 6), (18, 3, 10, 7), (5, 19, 8, 7), (19, 20, 9, 6), (12, 12, 7, 6)]
        for cx, cy, cw, ch in chunks:
            rect(tile, cx, cy, cw, ch, b)
            rect(tile, cx, cy, cw, 1, hi)
            rect(tile, cx, cy + ch - 1, cw, 1, lo)
    else:
        for cx, cy in ((6, 8), (22, 7), (10, 22), (24, 21), (15, 14), (17, 17)):
            rect(tile, cx, cy, 4, 3, lo)
            px(tile, cx, cy, hi)
    return tile


def draw_sudden_death_block() -> np.ndarray:
    tile = make_canvas(32, 32)
    rect(tile, 0, 0, 32, 32, (24, 26, 34))
    rect(tile, 1, 1, 30, 30, (84, 92, 108))
    for i in range(3):
        rect(tile, 1 + i, 1 + i, 30 - 2 * i, 1, (160, 172, 192))
        rect(tile, 1 + i, 1 + i, 1, 30 - 2 * i, (160, 172, 192))
        rect(tile, 1 + i, 30 - i, 30 - 2 * i, 1, (40, 44, 56))
        rect(tile, 30 - i, 1 + i, 1, 30 - 2 * i, (40, 44, 56))
    rect(tile, 6, 6, 20, 20, (52, 56, 68))
    for y in range(7, 25):
        for x in range(7, 25):
            px(tile, x, y, (230, 180, 36) if ((x + y) // 4) % 2 == 0 else (42, 42, 48))
    rect(tile, 10, 10, 12, 12, (98, 106, 124))
    rect(tile, 10, 10, 12, 1, (172, 184, 204))
    rect(tile, 10, 21, 12, 1, (44, 48, 60))
    return tile


def draw_exit_door(is_open: bool) -> np.ndarray:
    tile = make_canvas(32, 32)
    rect(tile, 2, 2, 28, 28, (46, 46, 62))
    rect(tile, 3, 3, 26, 26, (72, 174, 246) if is_open else (130, 134, 148))
    rect(tile, 4, 4, 24, 24, (148, 224, 255) if is_open else (172, 178, 192))
    rect(tile, 6, 6, 20, 22, (24, 34, 62))
    if is_open:
        # Authentic flashing blue door from 1992 Dyna Blaster manual!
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
        rect(tile, 7, 7, 18, 20, (54, 78, 118))
        for bx in (10, 15, 20):
            rect(tile, bx, 7, 2, 20, (32, 42, 68))
        rect(tile, 7, 15, 18, 2, (32, 42, 68))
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
# ---------------------------------------------------------------------------
BOMBER_PALETTES = [
    {
        "helmet": (244, 246, 252), "helmet_sh": (188, 198, 218),
        "tunic": (46, 108, 224), "tunic_sh": (28, 66, 160),
        "accent": (240, 76, 156), "accent_sh": (176, 40, 108),
        "face": (252, 216, 182), "eye": (24, 24, 38),
    },
    {
        "helmet": (66, 70, 86), "helmet_sh": (38, 40, 52),
        "tunic": (50, 54, 68), "tunic_sh": (28, 30, 40),
        "accent": (242, 196, 44), "accent_sh": (182, 134, 22),
        "face": (248, 206, 170), "eye": (248, 212, 48),
    },
    {
        "helmet": (232, 62, 62), "helmet_sh": (164, 34, 38),
        "tunic": (208, 46, 46), "tunic_sh": (138, 24, 28),
        "accent": (250, 192, 62), "accent_sh": (190, 128, 30),
        "face": (252, 216, 182), "eye": (24, 20, 32),
    },
    {
        "helmet": (58, 178, 242), "helmet_sh": (32, 118, 184),
        "tunic": (38, 140, 216), "tunic_sh": (22, 86, 150),
        "accent": (252, 246, 112), "accent_sh": (196, 182, 48),
        "face": (252, 216, 182), "eye": (24, 24, 38),
    },
]


def draw_bomber_frame(pal: dict, direction: int, step: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    bob = -1 if step in (1, 3) else 0
    leg_l = -2 if step == 1 else (2 if step == 3 else 0)
    leg_r = 2 if step == 1 else (-2 if step == 3 else 0)
    ellipse(sp, 16, 29, 8, 2.6, (16, 22, 16, 110))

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

    ellipse(sp, 16, 21 + bob, 6.2, 5.2, pal["tunic_sh"])
    ellipse(sp, 16, 20.4 + bob, 5.5, 4.4, pal["tunic"])
    rect(sp, 11, 22 + bob, 10, 2, (36, 36, 48))
    if direction != 1:
        rect(sp, 14, 22 + bob, 4, 2, (246, 208, 66))

    if direction in (0, 1):
        ellipse(sp, 9, 20 + bob - (leg_l // 2), 2.8, 2.8, pal["accent_sh"])
        ellipse(sp, 9, 19.5 + bob - (leg_l // 2), 2.2, 2.2, pal["accent"])
        ellipse(sp, 23, 20 + bob - (leg_r // 2), 2.8, 2.8, pal["accent_sh"])
        ellipse(sp, 23, 19.5 + bob - (leg_r // 2), 2.2, 2.2, pal["accent"])
    else:
        ellipse(sp, 16 + leg_l, 20.5 + bob, 2.8, 2.8, pal["accent_sh"])
        ellipse(sp, 16 + leg_l, 20.0 + bob, 2.2, 2.2, pal["accent"])

    bob_x = 16 + (-1 if direction == 2 else (1 if direction == 3 else 0))
    rect(sp, bob_x - 1, 4 + bob, 2, 4, pal["helmet_sh"])
    ellipse(sp, bob_x, 3.8 + bob, 2.7, 2.5, pal["accent_sh"])
    ellipse(sp, bob_x - 0.5, 3.2 + bob, 1.9, 1.8, pal["accent"])

    ellipse(sp, 16, 12.5 + bob, 8.2, 6.6, pal["helmet_sh"])
    ellipse(sp, 16, 11.8 + bob, 7.6, 5.8, pal["helmet"])
    ellipse(sp, 13.2, 8.8 + bob, 2.4, 1.3, (255, 255, 255, 190))

    if direction == 0:
        ellipse(sp, 16, 13.2 + bob, 5.8, 3.6, pal["face"])
        rect(sp, 13, 11 + bob, 2, 4, pal["eye"])
        rect(sp, 17, 11 + bob, 2, 4, pal["eye"])
        px(sp, 13, 11 + bob, (255, 255, 255))
        px(sp, 17, 11 + bob, (255, 255, 255))
    elif direction == 1:
        rect(sp, 11, 14 + bob, 10, 2, pal["helmet_sh"])
    elif direction == 2:
        ellipse(sp, 12.2, 13.0 + bob, 3.8, 3.5, pal["face"])
        rect(sp, 10, 11 + bob, 2, 4, pal["eye"])
        px(sp, 10, 11 + bob, (255, 255, 255))
    elif direction == 3:
        ellipse(sp, 19.8, 13.0 + bob, 3.8, 3.5, pal["face"])
        rect(sp, 20, 11 + bob, 2, 4, pal["eye"])
        px(sp, 20, 11 + bob, (255, 255, 255))

    return outline(sp)


def draw_bomber_death(pal: dict, frame: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    if frame == 0:
        sp = draw_bomber_frame(pal, 0, 0)
        rect(sp, 12, 10, 3, 5, (255, 255, 255))
        rect(sp, 17, 10, 3, 5, (255, 255, 255))
        px(sp, 13, 12, pal["eye"])
        px(sp, 18, 12, pal["eye"])
        return sp
    elif frame == 1:
        ellipse(sp, 16, 16, 10.5, 9.5, pal["helmet_sh"])
        ellipse(sp, 16, 15, 9.5, 8.5, pal["helmet"])
        ellipse(sp, 16, 16, 6.0, 4.0, pal["face"])
        for i in range(3):
            px(sp, 12 + i, 14 + i, pal["eye"])
            px(sp, 14 - i, 14 + i, pal["eye"])
            px(sp, 17 + i, 14 + i, pal["eye"])
            px(sp, 19 - i, 14 + i, pal["eye"])
        return outline(sp)
    elif frame == 2:
        for ang in range(0, 360, 45):
            x = int(16 + math.cos(math.radians(ang)) * 8.5)
            y = int(16 + math.sin(math.radians(ang)) * 8.5)
            ellipse(sp, x, y, 3.2, 3.2, pal["accent"])
        ellipse(sp, 16, 16, 5.5, 5.5, (255, 240, 140))
        return outline(sp)
    else:
        for x, y in ((7, 7), (25, 8), (8, 24), (24, 24), (16, 4), (16, 27)):
            rect(sp, x - 1, y, 3, 1, (255, 248, 170))
            rect(sp, x, y - 1, 1, 3, (255, 248, 170))
        return sp


def draw_bomber_victory(pal: dict, frame: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    jump = -1 if frame == 1 else 0
    ellipse(sp, 16, 29, 7 if frame == 1 else 8.5, 2.4, (16, 22, 16, 100))
    ellipse(sp, 12, 26 + jump, 3.2, 2.6, pal["accent"])
    ellipse(sp, 20, 26 + jump, 3.2, 2.6, pal["accent"])
    ellipse(sp, 16, 20.5 + jump, 6.0, 5.0, pal["tunic"])
    rect(sp, 11, 22 + jump, 10, 2, (36, 36, 48))
    rect(sp, 14, 22 + jump, 4, 2, (246, 208, 66))
    ellipse(sp, 8, 14 + jump, 2.7, 2.7, pal["accent"])
    ellipse(sp, 24, 14 + jump, 2.7, 2.7, pal["accent"])
    rect(sp, 15, 4 + jump, 2, 4, pal["helmet_sh"])
    ellipse(sp, 16, 3.8 + jump, 2.6, 2.4, pal["accent"])
    ellipse(sp, 16, 12.2 + jump, 8.0, 6.4, pal["helmet_sh"])
    ellipse(sp, 16, 11.6 + jump, 7.4, 5.6, pal["helmet"])
    ellipse(sp, 16, 13.0 + jump, 5.6, 3.5, pal["face"])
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
# 3. 6 CLASSIC DYNA BLASTER ENEMIES
#    0=Ballom, 1=Onil, 2=Minvo, 3=Doria (wall-passer!), 4=Pass, 5=Pontan (fast wall-passer!)
#    6 cols x 6 rows of 32x32 = 192 x 192
# ---------------------------------------------------------------------------
def draw_enemy(kind: int, frame: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    is_death = frame >= 4
    bob = (-1 if frame % 2 == 1 else 1) if not is_death else 0
    colors = [
        ((242, 120, 42), (255, 186, 102), (182, 68, 22)),   # 0: Ballom (orange balloon)
        ((48, 182, 212), (126, 232, 252), (24, 114, 156)),  # 1: Onil (teal onion)
        ((232, 76, 112), (255, 148, 178), (156, 36, 66)),   # 2: Minvo (pink/red spiky hopper)
        ((72, 136, 232), (146, 198, 255), (34, 78, 162)),   # 3: Doria (blue ghost/slime wall-passer)
        ((182, 54, 168), (242, 128, 232), (108, 24, 102)),  # 4: Pass (purple hunter)
        ((248, 206, 46), (255, 246, 146), (192, 132, 18)),  # 5: Pontan (golden spinning star)
    ]
    col, hi, lo = colors[kind]

    if is_death:
        if frame == 4:
            ellipse(sp, 16, 16, 10.5, 10.0, hi)
            rect(sp, 11, 13, 3, 3, (20, 20, 30))
            rect(sp, 18, 13, 3, 3, (20, 20, 30))
        else:
            for ang in range(0, 360, 60):
                x = int(16 + math.cos(math.radians(ang)) * 9)
                y = int(16 + math.sin(math.radians(ang)) * 9)
                ellipse(sp, x, y, 2.6, 2.6, col)
        return outline(sp)

    ellipse(sp, 16, 28, 7.5, 2.2, (16, 22, 16, 100))

    if kind == 0:  # Ballom
        rx = 9.5 + (0.6 if frame % 2 == 0 else -0.6)
        ry = 9.5 + (-0.6 if frame % 2 == 0 else 0.6)
        ellipse(sp, 16, 15 + bob, rx, ry, lo)
        ellipse(sp, 16, 14.2 + bob, rx - 0.8, ry - 0.8, col)
        ellipse(sp, 12.5, 10.5 + bob, 2.8, 2.0, hi)
        rect(sp, 11, 13 + bob, 3, 5, (255, 255, 255))
        rect(sp, 18, 13 + bob, 3, 5, (255, 255, 255))
        pdx = 1 if frame in (1, 2) else 0
        rect(sp, 11 + pdx, 15 + bob, 2, 2, (20, 20, 30))
        rect(sp, 18 + pdx, 15 + bob, 2, 2, (20, 20, 30))
        rect(sp, 13, 20 + bob, 6, 2, (108, 30, 14))
    elif kind == 1:  # Onil
        ellipse(sp, 16, 6 + bob, 2.4, 3.6, hi)
        ellipse(sp, 16, 17 + bob, 9.5, 8.2, lo)
        ellipse(sp, 16, 16.2 + bob, 8.8, 7.4, col)
        ellipse(sp, 12.5, 13 + bob, 2.5, 1.8, hi)
        rect(sp, 10, 15 + bob, 4, 4, (255, 255, 255))
        rect(sp, 18, 15 + bob, 4, 4, (255, 255, 255))
        rect(sp, 12, 16 + bob, 2, 2, (18, 22, 34))
        rect(sp, 18, 16 + bob, 2, 2, (18, 22, 34))
        f_off = 1 if frame % 2 == 0 else -1
        rect(sp, 10, 24 + f_off, 4, 3, lo)
        rect(sp, 18, 24 - f_off, 4, 3, lo)
    elif kind == 2:  # Minvo (spiky speedy pink monster)
        ellipse(sp, 16, 16 + bob, 9.2, 8.8, lo)
        ellipse(sp, 16, 15.2 + bob, 8.2, 7.8, col)
        # Crown spikes
        for sx in (9, 15, 21):
            rect(sp, sx, 5 + bob, 3, 4, hi)
        rect(sp, 10, 14 + bob, 4, 4, (255, 255, 255))
        rect(sp, 18, 14 + bob, 4, 4, (255, 255, 255))
        rect(sp, 11, 15 + bob, 2, 2, (20, 20, 30))
        rect(sp, 19, 15 + bob, 2, 2, (20, 20, 30))
        rect(sp, 12, 20 + bob, 8, 2, (255, 255, 255))
    elif kind == 3:  # Doria (translucent-looking blue wall-phasing slime/ghost)
        ellipse(sp, 16, 14 + bob, 9.2, 8.5, lo)
        ellipse(sp, 16, 13.5 + bob, 8.2, 7.6, col)
        # Wavy ghost tail
        for gx in (8, 13, 18, 22):
            gy = 21 + (1 if (gx + frame) % 2 == 0 else -1)
            ellipse(sp, gx, gy, 3.0, 3.2, col)
        ellipse(sp, 12, 10 + bob, 2.6, 1.8, hi)
        rect(sp, 11, 13 + bob, 3, 4, (255, 255, 255))
        rect(sp, 18, 13 + bob, 3, 4, (255, 255, 255))
        rect(sp, 12, 14 + bob, 2, 2, (20, 30, 70))
        rect(sp, 19, 14 + bob, 2, 2, (20, 30, 70))
    elif kind == 4:  # Pass (purple tiger predator)
        rect(sp, 8, 6 + bob, 4, 6, lo)
        rect(sp, 20, 6 + bob, 4, 6, lo)
        ellipse(sp, 16, 16 + bob, 9.4, 8.6, lo)
        ellipse(sp, 16, 15.2 + bob, 8.6, 7.8, col)
        ellipse(sp, 13, 11.5 + bob, 2.4, 1.6, hi)
        rect(sp, 10, 14 + bob, 4, 3, (255, 236, 76))
        rect(sp, 18, 14 + bob, 4, 3, (255, 236, 76))
        rect(sp, 12, 15 + bob, 1, 2, (220, 30, 30))
        rect(sp, 19, 15 + bob, 1, 2, (220, 30, 30))
        rect(sp, 11, 20 + bob, 10, 3, (46, 14, 38))
        rect(sp, 12, 20 + bob, 2, 2, (255, 255, 255))
        rect(sp, 18, 20 + bob, 2, 2, (255, 255, 255))
    else:  # Pontan (classic golden spinning wall-passer!)
        ellipse(sp, 16, 15 + bob, 9.6, 9.6, lo)
        ellipse(sp, 16, 14.5 + bob, 8.6, 8.6, col)
        ellipse(sp, 16, 14.5 + bob, 5.5, 5.5, hi)
        ang0 = frame * 22
        for k in range(4):
            a = math.radians(ang0 + k * 90)
            px(sp, int(16 + math.cos(a) * 10), int(15 + bob + math.sin(a) * 10), (255, 255, 255))
        rect(sp, 11, 13 + bob, 3, 4, (24, 20, 30))
        rect(sp, 18, 13 + bob, 3, 4, (24, 20, 30))
        px(sp, 12, 13 + bob, (255, 255, 255))
        px(sp, 19, 13 + bob, (255, 255, 255))

    return outline(sp)


def generate_enemies() -> None:
    sheet = make_canvas(32 * 6, 32 * 6)
    for k in range(6):
        for f in range(6):
            sheet[k * 32 : (k + 1) * 32, f * 32 : (f + 1) * 32] = draw_enemy(k, f)
    save_png(os.path.join(SPRITE_DIR, "enemies.png"), sheet)


# ---------------------------------------------------------------------------
# 4. 4 ICONIC 1992 DYNA BLASTER BOSSES (48x48 x 4 frames = 192 x 192)
#    Row 0: Arion (Blue Serpent/Dragon)
#    Row 1: Bubbles (Blue Armored Crab)
#    Row 2: Warp Man (Blue Teleporting Cyclops)
#    Row 3: Black Bomberman Boss (Caped Rival!)
# ---------------------------------------------------------------------------
def draw_boss(kind: int, frame: int) -> np.ndarray:
    sp = make_canvas(48, 48)
    bob = -2 if frame % 2 == 1 else 0
    is_hurt = frame == 3

    ellipse(sp, 24, 43, 15, 4.0, (12, 16, 12, 120))

    if kind == 0:  # Arion (Serpent Dragon)
        c, hi, lo = ((255, 120, 120), (255, 200, 200), (160, 40, 40)) if is_hurt else ((48, 128, 224), (132, 208, 255), (24, 68, 146))
        # Coiled body segments
        sway = 3 if frame % 2 == 0 else -3
        ellipse(sp, 24 - sway, 33 + bob, 14, 9, lo)
        ellipse(sp, 24 - sway, 32 + bob, 12.5, 7.8, c)
        ellipse(sp, 24 + sway, 24 + bob, 13, 9.5, lo)
        ellipse(sp, 24 + sway, 23 + bob, 11.5, 8.2, c)
        # Fierce dragon head + horns
        rect(sp, 11, 7 + bob, 5, 8, (242, 214, 72))
        rect(sp, 32, 7 + bob, 5, 8, (242, 214, 72))
        ellipse(sp, 24, 16 + bob, 13.5, 10.5, lo)
        ellipse(sp, 24, 15 + bob, 12.2, 9.2, c)
        ellipse(sp, 19, 11 + bob, 4.0, 2.2, hi)
        # Glowing golden eyes & fangs
        rect(sp, 15, 13 + bob, 5, 4, (255, 240, 72))
        rect(sp, 28, 13 + bob, 5, 4, (255, 240, 72))
        rect(sp, 17, 14 + bob, 2, 3, (210, 30, 30))
        rect(sp, 29, 14 + bob, 2, 3, (210, 30, 30))
        rect(sp, 16, 20 + bob, 16, 4, (54, 18, 30))
        rect(sp, 18, 20 + bob, 3, 3, (255, 255, 255))
        rect(sp, 27, 20 + bob, 3, 3, (255, 255, 255))
    elif kind == 1:  # Bubbles (Armored Blue Crab Boss)
        c, hi, lo = ((255, 120, 120), (255, 200, 200), (160, 40, 40)) if is_hurt else ((42, 152, 216), (126, 224, 255), (22, 86, 142))
        # Claws snapping
        claw_y = 14 + (-2 if frame % 2 == 0 else 2)
        ellipse(sp, 8, claw_y, 6.5, 5.5, (238, 86, 136))
        ellipse(sp, 40, claw_y, 6.5, 5.5, (238, 86, 136))
        # Wide crab shell
        ellipse(sp, 24, 24 + bob, 16, 13, lo)
        ellipse(sp, 24, 23 + bob, 14.5, 11.5, c)
        ellipse(sp, 20, 17 + bob, 5.5, 3.0, hi)
        # Eyes on stalks
        rect(sp, 16, 15 + bob, 5, 6, (255, 255, 255))
        rect(sp, 27, 15 + bob, 5, 6, (255, 255, 255))
        rect(sp, 18, 17 + bob, 2, 3, (20, 20, 32))
        rect(sp, 28, 17 + bob, 2, 3, (20, 20, 32))
        # Legs
        for lx in (11, 17, 29, 35):
            rect(sp, lx, 34 + (bob if lx % 2 == 0 else -bob), 4, 6, lo)
    elif kind == 2:  # Warp Man (Teleporting Cyclops Boss)
        c, hi, lo = ((255, 120, 120), (255, 200, 200), (160, 40, 40)) if is_hurt else ((72, 94, 224), (156, 178, 255), (36, 48, 142))
        # Cape/robe
        ellipse(sp, 24, 29 + bob, 15, 13, lo)
        ellipse(sp, 24, 27 + bob, 13.5, 11.5, c)
        # Giant cyclops head
        ellipse(sp, 24, 17 + bob, 13, 11, lo)
        ellipse(sp, 24, 16 + bob, 11.8, 9.8, c)
        # Huge glowing single eye
        ellipse(sp, 24, 16 + bob, 6.5, 5.8, (255, 255, 255))
        ellipse(sp, 24, 16 + bob, 3.5, 3.5, (238, 52, 92))
        px(sp, 22, 14 + bob, (255, 255, 255))
        # Floating energy orbs
        ang = frame * 45
        for side in (-1, 1):
            ox = int(24 + side * 17)
            oy = int(22 + math.sin(math.radians(ang)) * 4)
            ellipse(sp, ox, oy, 3.8, 3.8, (242, 108, 246))
    else:  # Black Bomberman Final Boss (Caped Rival King!)
        c, hi, lo = ((255, 120, 120), (255, 200, 200), (160, 40, 40)) if is_hurt else ((54, 58, 76), (112, 118, 144), (24, 26, 36))
        # Flowing crimson villain cape
        ellipse(sp, 24, 31 + bob, 16, 12, (166, 28, 42))
        ellipse(sp, 24, 30 + bob, 14, 10, (214, 46, 56))
        # Body + golden armor belt
        ellipse(sp, 24, 31 + bob, 9.5, 8.0, lo)
        ellipse(sp, 24, 30 + bob, 8.5, 7.0, c)
        rect(sp, 16, 32 + bob, 16, 3, (248, 204, 48))
        # Golden crown/bobble
        rect(sp, 22, 5 + bob, 4, 5, hi)
        ellipse(sp, 24, 5 + bob, 4.2, 3.8, (250, 204, 42))
        # Giant Black Bomberman Helmet
        ellipse(sp, 24, 18 + bob, 12.5, 10.2, lo)
        ellipse(sp, 24, 17 + bob, 11.4, 9.2, c)
        ellipse(sp, 19, 13 + bob, 3.6, 1.8, hi)
        # Visor with glowing crimson-gold eyes
        ellipse(sp, 24, 19 + bob, 8.8, 5.2, (244, 202, 166))
        rect(sp, 18, 16 + bob, 4, 5, (238, 46, 46))
        rect(sp, 26, 16 + bob, 4, 5, (238, 46, 46))
        rect(sp, 19, 17 + bob, 2, 2, (255, 236, 76))
        rect(sp, 27, 17 + bob, 2, 2, (255, 236, 76))
        # Boots
        ellipse(sp, 18, 40, 5.0, 3.5, (246, 196, 42))
        ellipse(sp, 30, 40, 5.0, 3.5, (246, 196, 42))

    return outline(sp)


def generate_bosses() -> None:
    sheet = make_canvas(48 * 4, 48 * 4)
    for k in range(4):
        for f in range(4):
            sheet[k * 48 : (k + 1) * 48, f * 48 : (f + 1) * 48] = draw_boss(k, f)
    save_png(os.path.join(SPRITE_DIR, "bosses.png"), sheet)


# ---------------------------------------------------------------------------
# 5. BOMB & EXPLOSION
# ---------------------------------------------------------------------------
def generate_bomb() -> None:
    sheet = make_canvas(32 * 4, 32)
    radii = [9.2, 10.2, 10.8, 9.8]
    for f in range(4):
        sp = make_canvas(32, 32)
        r = radii[f]
        ellipse(sp, 16, 28, r * 0.85, 2.8, (12, 18, 12, 120))
        ellipse(sp, 16, 18, r, r * 0.96, (26, 30, 42))
        ellipse(sp, 15.5, 17.2, r * 0.86, r * 0.82, (52, 60, 82))
        if f == 2:
            ellipse(sp, 16, 18, r * 0.55, r * 0.55, (186, 52, 42, 140))
        ellipse(sp, 12.2, 13.5, 2.8, 2.0, (176, 194, 224))
        px(sp, 11, 13, (255, 255, 255))
        rect(sp, 14, 7, 4, 3, (112, 118, 134))
        rect(sp, 15, 7, 2, 2, (186, 192, 206))
        px(sp, 17, 6, (206, 172, 114))
        px(sp, 18, 5, (206, 172, 114))
        px(sp, 19, 4, (206, 172, 114))
        sx = 20 + (f % 2)
        sy = 4 - (f // 2)
        ellipse(sp, sx, sy, 3.0 if f % 2 == 0 else 2.2, 3.0 if f % 2 == 0 else 2.2, (255, 120, 24))
        ellipse(sp, sx, sy, 1.8, 1.8, (255, 232, 86))
        px(sp, sx, sy, (255, 255, 255))
        for dx, dy in ((-3, -1), (3, 1), (1, -3)):
            if (f + dx) % 2 == 0:
                px(sp, sx + dx, sy + dy, (255, 220, 96))
        sheet[:, f * 32 : (f + 1) * 32] = outline(sp)
    save_png(os.path.join(SPRITE_DIR, "bomb.png"), sheet)


def generate_explosion() -> None:
    sheet = make_canvas(32 * 7, 32 * 4)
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
            if piece == 0:
                rect(sp, 0, 16 - half_o, 32, half_o * 2, c_out)
                rect(sp, 16 - half_o, 0, half_o * 2, 32, c_out)
                ellipse(sp, 16, 16, half_o + 2, half_o + 2, c_out)
                rect(sp, 0, 16 - half_m, 32, half_m * 2, c_mid)
                rect(sp, 16 - half_m, 0, half_m * 2, 32, c_mid)
                ellipse(sp, 16, 16, half_m + 2, half_m + 2, c_mid)
                rect(sp, 0, 16 - half_c, 32, half_c * 2, c_core)
                rect(sp, 16 - half_c, 0, half_c * 2, 32, c_core)
                ellipse(sp, 16, 16, half_c + 2, half_c + 2, c_core)
            elif piece == 1:
                rect(sp, 0, 16 - half_o, 32, half_o * 2, c_out)
                rect(sp, 0, 16 - half_m, 32, half_m * 2, c_mid)
                rect(sp, 0, 16 - half_c, 32, half_c * 2, c_core)
            elif piece == 2:
                rect(sp, 16 - half_o, 0, half_o * 2, 32, c_out)
                rect(sp, 16 - half_m, 0, half_m * 2, 32, c_mid)
                rect(sp, 16 - half_c, 0, half_c * 2, 32, c_core)
            elif piece == 3:
                rect(sp, 16 - half_o, 12, half_o * 2, 20, c_out)
                ellipse(sp, 16, 12, half_o, 10 * w, c_out)
                rect(sp, 16 - half_m, 14, half_m * 2, 18, c_mid)
                ellipse(sp, 16, 14, half_m, 8 * w, c_mid)
                rect(sp, 16 - half_c, 16, half_c * 2, 16, c_core)
                ellipse(sp, 16, 16, half_c, 6 * w, c_core)
            elif piece == 4:
                rect(sp, 16 - half_o, 0, half_o * 2, 20, c_out)
                ellipse(sp, 16, 20, half_o, 10 * w, c_out)
                rect(sp, 16 - half_m, 0, half_m * 2, 18, c_mid)
                ellipse(sp, 16, 18, half_m, 8 * w, c_mid)
                rect(sp, 16 - half_c, 0, half_c * 2, 16, c_core)
                ellipse(sp, 16, 16, half_c, 6 * w, c_core)
            elif piece == 5:
                rect(sp, 12, 16 - half_o, 20, half_o * 2, c_out)
                ellipse(sp, 12, 16, 10 * w, half_o, c_out)
                rect(sp, 14, 16 - half_m, 18, half_m * 2, c_mid)
                ellipse(sp, 14, 16, 8 * w, half_m, c_mid)
                rect(sp, 16, 16 - half_c, 16, half_c * 2, c_core)
                ellipse(sp, 16, 16, 6 * w, half_c, c_core)
            elif piece == 6:
                rect(sp, 0, 16 - half_o, 20, half_o * 2, c_out)
                ellipse(sp, 20, 16, 10 * w, half_o, c_out)
                rect(sp, 0, 16 - half_m, 18, half_m * 2, c_mid)
                ellipse(sp, 18, 16, 8 * w, half_m, c_mid)
                rect(sp, 0, 16 - half_c, 16, half_c * 2, c_core)
                ellipse(sp, 16, 16, 6 * w, half_c, c_core)
            sheet[f * 32 : (f + 1) * 32, piece * 32 : (piece + 1) * 32] = sp

    save_png(os.path.join(SPRITE_DIR, "explosion.png"), sheet)


# ---------------------------------------------------------------------------
# 6. ALL 11 ORIGINAL 1992 DYNA BLASTER MANUAL POWER-UPS (11 x 2 = 352 x 64)
#    0=BombUp, 1=FireUp, 2=FullFire, 3=Speed(RollerSkates), 4=Kick,
#    5=Vest/Jacket(Fire Immunity), 6=Skull, 7=RemoteControl, 8=BombPass,
#    9=WallPass, 10=ExtraLife(1-UP)
# ---------------------------------------------------------------------------
def draw_powerup(kind: int, shimmer: int) -> np.ndarray:
    sp = make_canvas(32, 32)
    bgs = [
        ((44, 118, 224), (104, 182, 255)),  # 0: Bomb Up
        ((216, 76, 44), (255, 148, 86)),    # 1: Fire Up
        ((224, 164, 28), (255, 232, 102)),  # 2: Full Fire
        ((34, 178, 188), (112, 240, 246)),  # 3: Roller Skates (Speed)
        ((52, 168, 72), (126, 236, 134)),   # 4: Bomb Kick
        ((96, 136, 214), (186, 212, 255)),  # 5: Fire Vest / Jacket
        ((106, 44, 132), (176, 92, 212)),   # 6: Skull
        ((196, 64, 118), (255, 142, 186)),  # 7: Remote Control (Detonator)
        ((58, 106, 182), (138, 192, 255)),  # 8: Bomb Pass
        ((164, 102, 56), (226, 166, 114)),  # 9: Wall Pass
        ((56, 182, 126), (144, 248, 192)),  # 10: Extra Life (1-UP)
    ]
    bg, hi = bgs[kind]
    if shimmer == 1:
        bg = shade(bg, 1.15)
        hi = (255, 255, 240)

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
        rect(sp, 20, 9, 5, 2, (255, 255, 255))
        rect(sp, 22, 7, 2, 6, (255, 255, 255))
    elif kind == 1:  # Fire Up
        ellipse(sp, 16, 19, 6.5, 6.0, (255, 216, 48))
        ellipse(sp, 16, 14, 4.5, 6.5, (255, 156, 32))
        ellipse(sp, 16, 19, 3.8, 4.2, (255, 255, 224))
        ellipse(sp, 16, 10, 2.2, 3.0, (255, 236, 96))
    elif kind == 2:  # Full Fire
        ellipse(sp, 16, 18, 7.5, 7.0, (255, 76, 24))
        ellipse(sp, 16, 16, 5.6, 7.2, (255, 220, 46))
        ellipse(sp, 16, 18, 3.6, 4.5, (255, 255, 255))
        for sx, sy in ((9, 9), (23, 9), (16, 7)):
            px(sp, sx, sy, (255, 255, 255))
    elif kind == 3:  # Roller Skate
        rect(sp, 10, 9, 7, 10, (245, 248, 255))
        rect(sp, 10, 15, 13, 5, (245, 248, 255))
        rect(sp, 11, 16, 11, 2, (236, 70, 70))
        for wx in (11.5, 16.5, 21.5):
            ellipse(sp, wx, 22.5, 2.2, 2.2, (255, 224, 52))
    elif kind == 4:  # Bomb Kick
        rect(sp, 8, 10, 5, 9, (236, 146, 54))
        rect(sp, 8, 16, 9, 4, (236, 146, 54))
        rect(sp, 8, 19, 9, 2, (96, 52, 24))
        ellipse(sp, 21, 15, 4.2, 4.2, (32, 36, 50))
        px(sp, 20, 13, (210, 226, 255))
        rect(sp, 17, 21, 6, 1, (255, 255, 255))
        rect(sp, 19, 23, 4, 1, (255, 255, 255))
    elif kind == 5:  # Fire Vest / Jacket (1992 Manual: Jacke!)
        rect(sp, 9, 10, 14, 13, (236, 242, 255))
        rect(sp, 11, 11, 10, 11, (66, 144, 242))
        rect(sp, 14, 10, 4, 3, bg)  # collar cutout
        rect(sp, 15, 13, 2, 9, (255, 232, 72))  # golden zipper
        rect(sp, 8, 12, 3, 6, (236, 242, 255))
        rect(sp, 21, 12, 3, 6, (236, 242, 255))
    elif kind == 6:  # Skull
        ellipse(sp, 16, 14, 6.8, 6.2, (242, 238, 248))
        rect(sp, 12, 19, 8, 4, (242, 238, 248))
        rect(sp, 11, 13, 4, 4, (26, 14, 34))
        rect(sp, 17, 13, 4, 4, (26, 14, 34))
        px(sp, 12, 14, (240, 56, 76))
        px(sp, 18, 14, (240, 56, 76))
        rect(sp, 15, 17, 2, 2, (26, 14, 34))
        for tx in (13, 16, 19):
            px(sp, tx, 21, (26, 14, 34))
    elif kind == 7:  # Remote Control (Fernbedienung!)
        rect(sp, 11, 10, 10, 14, (44, 48, 62))
        rect(sp, 12, 11, 8, 12, (74, 82, 104))
        # Antenna + signal waves
        rect(sp, 15, 7, 2, 4, (220, 228, 242))
        px(sp, 13, 7, (255, 242, 92))
        px(sp, 18, 7, (255, 242, 92))
        # Big red detonate button!
        ellipse(sp, 16, 16, 3.0, 3.0, (242, 52, 52))
        px(sp, 15, 15, (255, 192, 192))
        rect(sp, 13, 20, 6, 2, (240, 208, 66))
    elif kind == 8:  # Bomb Pass (Bombe mit Markierung!)
        ellipse(sp, 16, 17, 6.5, 6.2, (28, 32, 46))
        ellipse(sp, 15.5, 16.5, 5.2, 5.0, (56, 66, 92))
        # Bright pass-through chevron arrows over bomb!
        rect(sp, 9, 16, 14, 2, (112, 250, 255))
        px(sp, 21, 14, (112, 250, 255))
        px(sp, 22, 15, (112, 250, 255))
        px(sp, 22, 18, (112, 250, 255))
        px(sp, 21, 19, (112, 250, 255))
    elif kind == 9:  # Wall Pass (Wand mit Markierung!)
        rect(sp, 9, 9, 14, 14, (110, 66, 44))
        rect(sp, 10, 10, 6, 5, (198, 132, 86))
        rect(sp, 17, 10, 5, 5, (198, 132, 86))
        rect(sp, 10, 17, 4, 5, (198, 132, 86))
        rect(sp, 15, 17, 7, 5, (198, 132, 86))
        # Ghostly cyan pass arrow across the bricks!
        rect(sp, 8, 15, 16, 2, (124, 255, 228))
        px(sp, 22, 13, (124, 255, 228))
        px(sp, 23, 14, (124, 255, 228))
        px(sp, 23, 17, (124, 255, 228))
        px(sp, 22, 18, (124, 255, 228))
    elif kind == 10:  # Extra Life (1-UP Bomber Head!)
        ellipse(sp, 16, 16, 6.8, 5.8, (244, 246, 252))
        ellipse(sp, 16, 9, 2.2, 2.0, (240, 76, 156))
        ellipse(sp, 16, 17, 4.8, 3.0, (252, 216, 182))
        rect(sp, 13, 15, 2, 3, (24, 24, 38))
        rect(sp, 17, 15, 2, 3, (24, 24, 38))
        # Tiny +1 badge
        rect(sp, 20, 19, 5, 2, (255, 244, 96))
        rect(sp, 22, 17, 2, 6, (255, 244, 96))

    return sp


def generate_powerups() -> None:
    sheet = make_canvas(32 * 11, 32 * 2)
    for k in range(11):
        for sh in range(2):
            sheet[sh * 32 : (sh + 1) * 32, k * 32 : (k + 1) * 32] = draw_powerup(k, sh)
    save_png(os.path.join(SPRITE_DIR, "powerups.png"), sheet)


def generate_icon_and_hud() -> None:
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
# 7. RETRO CHIPTUNE AUDIO & SFX (keep all + add boss_hit & remote_click!)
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
    step_sec = 60.0 / bpm / 4.0
    n_steps = max(sum(s for _, s in melody), sum(s for _, s in bass), sum(s for _, s in arp))
    n_samples = int(n_steps * step_sec * SR)
    buf = np.zeros(n_samples, dtype=np.float32)

    def add_voice(seq, wave_fn, vol, decay_rate=2.2):
        cursor = 0
        for midi, steps in seq:
            i0 = int(cursor * step_sec * SR)
            i1 = min(n_samples, int((cursor + steps) * step_sec * SR))
            if midi is not None and i1 > i0:
                t = np.arange(i1 - i0, dtype=np.float32) / SR
                env = np.exp(-decay_rate * t) * np.minimum(1.0, t / 0.008)
                buf[i0:i1] += (wave_fn(t, note_freq(midi)) * env * vol).astype(np.float32)
            cursor += steps

    add_voice(melody, lambda t, f: pulse_wave(t, f, 0.25), 0.24, 2.0)
    add_voice(arp, lambda t, f: pulse_wave(t, f, 0.50), 0.11, 5.5)
    add_voice(bass, lambda t, f: tri_wave(t, f), 0.28, 1.4)

    if drums:
        rng = np.random.default_rng(7)
        for s in range(n_steps):
            i0 = int(s * step_sec * SR)
            if s % 4 == 0:
                n = min(n_samples - i0, int(0.08 * SR))
                t = np.arange(n, dtype=np.float32) / SR
                f = 135.0 * np.exp(-26.0 * t) + 42.0
                buf[i0 : i0 + n] += (np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-22.0 * t) * 0.25).astype(np.float32)
            elif s % 4 == 2:
                n = min(n_samples - i0, int(0.07 * SR))
                t = np.arange(n, dtype=np.float32) / SR
                buf[i0 : i0 + n] += rng.uniform(-1.0, 1.0, n).astype(np.float32) * np.exp(-32.0 * t) * 0.14
            else:
                n = min(n_samples - i0, int(0.025 * SR))
                t = np.arange(n, dtype=np.float32) / SR
                buf[i0 : i0 + n] += rng.uniform(-1.0, 1.0, n).astype(np.float32) * np.exp(-85.0 * t) * 0.06

    peak = np.max(np.abs(buf)) + 1e-6
    return (buf / peak) * 0.72


def generate_audio() -> None:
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
        (48, 4), (55, 4), (48, 4), (55, 4), (53, 4), (57, 4), (55, 4), (50, 4),
        (48, 4), (52, 4), (55, 4), (52, 4), (50, 4), (55, 4), (43, 4), (47, 4),
        (45, 4), (52, 4), (48, 4), (55, 4), (55, 4), (59, 4), (50, 4), (55, 4),
        (48, 4), (53, 4), (55, 4), (55, 4), (48, 8), (55, 4), (43, 4),
    ]
    title_arp = [(n + 12, 2) for n, _ in title_bass for _ in range(2)]
    save_wav("bgm_title.wav", render_track(128, title_mel, title_bass, title_arp, True))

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

    rng = np.random.default_rng(123)

    t = np.arange(int(0.11 * SR)) / SR
    f = 240.0 * np.exp(-18.0 * t) + 75.0
    save_wav("sfx_bomb_place.wav", np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-20.0 * t) * 0.85)

    t = np.arange(int(0.55 * SR)) / SR
    raw_noise = rng.uniform(-1.0, 1.0, len(t))
    crushed = np.repeat(raw_noise[::4], 4)[: len(t)]
    sub = np.sin(2 * np.pi * (95.0 * np.exp(-5.0 * t) + 28.0) * t)
    s = (crushed * 0.7 + sub * 0.55) * np.exp(-5.5 * t) * np.minimum(1.0, t / 0.005)
    save_wav("sfx_explosion.wav", s / (np.max(np.abs(s)) + 1e-6) * 0.9)

    seg = int(0.045 * SR)
    save_wav("sfx_powerup.wav", np.concatenate([pulse_wave(np.arange(seg) / SR, note_freq(m), 0.25) * np.exp(-7.0 * (np.arange(seg) / SR)) * 0.65 for m in [60, 64, 67, 72, 76, 79]]))

    t = np.arange(int(0.45 * SR)) / SR
    f = 420.0 * np.exp(-2.4 * t) + 28.0 * np.sin(2 * np.pi * 16.0 * t)
    save_wav("sfx_skull.wav", pulse_wave(t, f, 0.5) * np.exp(-3.0 * t) * 0.65)

    t = np.arange(int(0.10 * SR)) / SR
    f = 340.0 * np.exp(-24.0 * t) + 120.0
    save_wav("sfx_kick.wav", (pulse_wave(t, f, 0.5) * 0.5 + np.sin(2 * np.pi * f * t) * 0.5) * np.exp(-26.0 * t))

    t = np.arange(int(0.60 * SR)) / SR
    f = 680.0 * np.exp(-3.6 * t) + 60.0 + 35.0 * np.sin(2 * np.pi * 24.0 * t)
    save_wav("sfx_death.wav", pulse_wave(t, f, 0.25) * np.exp(-2.8 * t) * 0.72)

    save_wav("sfx_hurry.wav", np.concatenate([pulse_wave(np.arange(int(0.11 * SR)) / SR, note_freq(m), 0.25) * np.exp(-4.0 * (np.arange(int(0.11 * SR)) / SR)) * 0.7 for m in (79, 86, 79, 86, 91)]))

    win_notes = [(72, 0.10), (76, 0.10), (79, 0.10), (84, 0.24), (79, 0.10), (84, 0.42)]
    save_wav("sfx_win.wav", np.concatenate([(pulse_wave(np.arange(int(d * SR)) / SR, note_freq(m), 0.25) * 0.5 + tri_wave(np.arange(int(d * SR)) / SR, note_freq(m - 12)) * 0.35) * np.exp(-2.2 * (np.arange(int(d * SR)) / SR)) for m, d in win_notes]))

    draw_notes = [(72, 0.14), (71, 0.14), (69, 0.14), (67, 0.38)]
    save_wav("sfx_draw.wav", np.concatenate([pulse_wave(np.arange(int(d * SR)) / SR, note_freq(m), 0.5) * np.exp(-3.0 * (np.arange(int(d * SR)) / SR)) * 0.6 for m, d in draw_notes]))

    t = np.arange(int(0.045 * SR)) / SR
    save_wav("sfx_menu_move.wav", pulse_wave(t, 660.0, 0.25) * np.exp(-45.0 * t) * 0.55)
    p1 = pulse_wave(np.arange(int(0.055 * SR)) / SR, 587.3, 0.25) * 0.55
    p2 = pulse_wave(np.arange(int(0.095 * SR)) / SR, 880.0, 0.25) * np.exp(-15.0 * (np.arange(int(0.095 * SR)) / SR)) * 0.6
    save_wav("sfx_menu_confirm.wav", np.concatenate([p1, p2]))

    t = np.arange(int(0.11 * SR)) / SR
    save_wav("sfx_countdown.wav", pulse_wave(t, 523.25, 0.25) * np.exp(-14.0 * t) * 0.65)
    t = np.arange(int(0.24 * SR)) / SR
    save_wav("sfx_go.wav", pulse_wave(t, 1046.5, 0.25) * np.exp(-6.5 * t) * 0.72)

    t = np.arange(int(0.14 * SR)) / SR
    noise = rng.uniform(-1.0, 1.0, len(t))
    thud = np.sin(2 * np.pi * (120.0 * np.exp(-22.0 * t) + 38.0) * t)
    save_wav("sfx_block_drop.wav", (thud * 0.8 + noise * 0.25) * np.exp(-18.0 * t))


if __name__ == "__main__":
    print("Generating 1992 Dyna Blaster 8-world tilesets, 11 power-ups, 6 enemies, 4 bosses...")
    generate_tilesets()
    generate_bombers()
    generate_enemies()
    generate_bosses()
    generate_bomb()
    generate_explosion()
    generate_powerups()
    generate_icon_and_hud()
    generate_audio()
    print("Done!")
