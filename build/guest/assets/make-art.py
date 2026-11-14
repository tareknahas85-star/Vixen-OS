#!/usr/bin/env python3
"""Vixen OS - draws the system artwork (wallpaper, login background, icons, GRUB
background) with nothing but the Python standard library. Run: make-art.py OUTDIR"""
import math, random, sys, zlib, struct, os

RUST, DARK, CREAM, CHAR = (0xC4, 0x57, 0x2A), (0x9E, 0x43, 0x20), (0xF3, 0xE9, 0xD8), (0x1E, 0x1E, 0x22)
FOX = ["r..........r", "rr........rr", "rdr......rdr", "rdrrrrrrrrdr", "rrrrrrrrrrrr", "rrkrrrrrrkrr",
       "crrrrrrrrrrc", "ccrrrrrrrrcc", ".cccrrrrccc.", "..cccrrccc..", "...cckkcc...", "....cccc...."]
COL = {'r': RUST, 'd': DARK, 'c': CREAM, 'k': CHAR}

class Img:
    def __init__(self, w, h, bg, alpha=False):
        self.w, self.h, self.alpha = w, h, alpha
        px = bg + ((0,) if alpha and len(bg) == 3 else ())
        self.px = bytearray(bytes(px) * (w * h))
        self.n = 4 if alpha else 3
    def rect(self, x, y, w, h, c):
        x0, y0, x1, y1 = max(0, x), max(0, y), min(self.w, x + w), min(self.h, y + h)
        if x1 <= x0 or y1 <= y0: return
        c = bytes(c + ((255,) if self.alpha and len(c) == 3 else ()))
        row = c * (x1 - x0)
        for yy in range(y0, y1):
            o = (yy * self.w + x0) * self.n
            self.px[o:o + len(row)] = row
    def grid(self, rows, x, y, cell):
        for j, r in enumerate(rows):
            for i, ch in enumerate(r):
                if ch in COL: self.rect(x + i * cell, y + j * cell, cell, cell, COL[ch])
    def png(self, path):
        raw = bytearray()
        stride = self.w * self.n
        for yy in range(self.h):
            raw.append(0); raw += self.px[yy * stride:(yy + 1) * stride]
        def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
        data = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', self.w, self.h, 8, 6 if self.alpha else 2, 0, 0, 0))
        data += chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')
        open(path, 'wb').write(data)

def hills(im, color, base, amp, seed, cell, freq):
    r = random.Random(seed); ph = [r.random() * 6 for _ in range(3)]
    for x in range(0, im.w, cell):
        y = base + amp * (math.sin(x * freq + ph[0]) + .5 * math.sin(x * freq * 2.3 + ph[1]) + .25 * math.sin(x * freq * 4.1 + ph[2]))
        y = int(y // cell * cell)
        im.rect(x, y, cell, im.h - y, color)

def stars(im, n, seed, ymax):
    r = random.Random(seed)
    for _ in range(n):
        im.rect(r.randrange(0, im.w, 4), r.randrange(0, ymax, 4), 4, 4, r.choice([CREAM, CREAM, DARK, RUST]))

def moon(im, x, y, c):
    for (dx, dy, w, h) in ((1, 0, 3, 1), (0, 1, 5, 3), (1, 4, 3, 1)): im.rect(x + dx * c, y + dy * c, w * c, h * c, CREAM)
    im.rect(x + 2 * c, y + 1 * c, c, c, CHAR); im.rect(x + 3 * c, y + 3 * c, c, c, CHAR)

# 5x7 pixel letters for the login background title
FONT = {'V': ["X...X", "X...X", "X...X", "X...X", ".X.X.", ".X.X.", "..X.."], 'I': ["XXXXX", "..X..", "..X..", "..X..", "..X..", "..X..", "XXXXX"],
        'X': ["X...X", ".X.X.", "..X..", "..X..", "..X..", ".X.X.", "X...X"], 'E': ["XXXXX", "X....", "X....", "XXXX.", "X....", "X....", "XXXXX"],
        'N': ["X...X", "XX..X", "X.X.X", "X..XX", "X...X", "X...X", "X...X"], 'O': [".XXX.", "X...X", "X...X", "X...X", "X...X", "X...X", ".XXX."],
        'S': [".XXXX", "X....", "X....", ".XXX.", "....X", "....X", "XXXX."], ' ': ["....."] * 7}
def text(im, s, x, y, c, col):
    for k, ch in enumerate(s):
        for j, row in enumerate(FONT[ch]):
            for i, v in enumerate(row):
                if v == 'X': im.rect(x + (k * 6 + i) * c, y + j * c, c, c, col)

def scene(w, h, fox_cell, seed=1):
    im = Img(w, h, CHAR)
    stars(im, 140, seed, int(h * .55))
    moon(im, int(w * .80), int(h * .11), 16)
    hills(im, (0x2a, 0x22, 0x26), int(h * .70), 56, 3, 16, 0.008)
    hills(im, (0x3b, 0x25, 0x20), int(h * .78), 48, 5, 16, 0.008)
    hills(im, (0x5a, 0x2e, 0x1f), int(h * .86), 36, 9, 16, 0.008)
    return im

def main(out):
    os.makedirs(out, exist_ok=True)
    # desktop wallpaper: night, moon, hills, fox on the ridge
    w = scene(1920, 1080, 20)
    w.grid(FOX, 1360, 1080 - 12 * 13 - 150, 13)
    w.png(f'{out}/wallpaper.png')
    # login background: same night, big fox + pixel title in the upper part (the greeter box sits lower)
    l = scene(1920, 1080, 20, seed=7)
    l.grid(FOX, 960 - 6 * 14, 60, 14)
    t = 12; tw = (8 * 6 - 1) * t
    text(l, 'VIXEN OS', 960 - tw // 2 - 0, 60 + 12 * 14 + 36, t, RUST)
    l.png(f'{out}/login.png')
    # GRUB menu background
    g = scene(1024, 768, 12, seed=11)
    g.grid(FOX, 1024 - 12 * 12 - 40, 768 - 12 * 12 - 90, 12)
    g.png(f'{out}/grub.png')
    # icons: fox on transparent
    for size in (16, 32, 48, 64, 128, 256):
        c = size // 12
        im = Img(size, size, (0, 0, 0, 0), alpha=True)
        im.grid(FOX, (size - 12 * c) // 2, (size - 12 * c) // 2, max(c, 1))
        im.png(f'{out}/vixen-icon-{size}.png')
    print('art written to', out)

if __name__ == '__main__':
    main(sys.argv[1])
