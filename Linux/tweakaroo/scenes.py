"""The animated desktops. The same scenes and maths as Windows/src/Desktop.cs and Scenes2.cs, drawn with cairo.

Each scene's draw() paints the whole W x H area for time t (seconds, already multiplied by the speed)."""
import math
import random

import cairo

from .colour import BLACK, WHITE, hue, mix, rgb8
from .gfx import ellipse, fill_rect, line, linear, radial, rgba

TAU = math.pi * 2
STYLES = [
    ("Off", "Off"), ("Aurora", "Aurora"), ("WarpStars", "Warp stars"), ("GlyphFall", "Glyph fall"), ("SynthGrid", "Synth grid"),
    ("FlatColour", "Flat colour"), ("DotGrid", "Dot grid"), ("Phosphor", "Phosphor terminal"), ("Wireframe3D", "3D wireframe"),
    ("HexHive", "Hex hive"), ("Radar", "Tactical radar"), ("ConfettiRain", "Confetti rain"), ("BubbleFloat", "Bubble float"),
    ("RainbowWaves", "Rainbow waves"), ("Starburst", "Starburst"), ("LavaLamp", "Lava lamp"),
]


class Scene:
    animated = True
    warm_for = 0        # seconds a still picture needs to run first, so it is not an empty start

    def __init__(self, a, b, particles=0.8):
        self.a, self.b, self.particles = a, b, particles
        self.rnd = random.Random(7)
        self.last = 0.0

    def step(self, t):
        dt = min(0.1, max(0.0, t - self.last))
        self.last = t
        return dt

    def draw(self, cr, W, H, t):
        raise NotImplementedError


class Plain(Scene):
    """A quiet two-colour picture, for themes that have no desktop scene of their own."""
    animated = False

    def draw(self, cr, W, H, t):
        cr.set_source(linear(0, 0, W, H, [(0, mix(self.a, BLACK, 0.72), 1), (1, mix(self.b, BLACK, 0.8), 1)]))
        cr.rectangle(0, 0, W, H)
        cr.fill()
        for x, y, c in ((0.2, 0.15, self.a), (0.85, 0.9, self.b)):
            r = max(W, H) * 0.6
            cr.set_source(radial(x * W, y * H, r, [(0, c, 0.35), (1, c, 0)]))
            cr.rectangle(0, 0, W, H)
            cr.fill()


class Flat(Scene):
    animated = False

    def draw(self, cr, W, H, t):
        fill_rect(cr, 0, 0, W, H, mix(self.a, BLACK, 0.15))


class Dots(Scene):
    animated = False

    def draw(self, cr, W, H, t):
        fill_rect(cr, 0, 0, W, H, rgb8(16, 18, 22))
        rgba(cr, self.a, 0.35)
        y = 14
        while y < H:
            x = 14
            while x < W:
                cr.new_sub_path()
                cr.arc(x, y, 1.6, 0, TAU)
                x += 28
            y += 28
        cr.fill()


class Aurora(Scene):
    def draw(self, cr, W, H, t):
        cr.set_source(linear(0, 0, 0, H, [(0, rgb8(4, 6, 18), 1), (1, rgb8(10, 6, 26), 1)]))
        cr.rectangle(0, 0, W, H)
        cr.fill()
        for band in range(4):
            c = mix(self.a, self.b, band / 3)
            base = H * (0.25 + band * 0.1)
            cr.move_to(0, H)
            top, x = H, 0
            while x <= W + 20:
                y = base + math.sin(x / W * 5 + t * 0.35 + band) * H * 0.06 + math.sin(x / W * 11 - t * 0.5 + band * 2) * H * 0.025
                top = min(top, y)
                cr.line_to(x, y)
                x += 20
            cr.line_to(W, H)
            cr.close_path()
            cr.set_source(linear(0, top, 0, top + (H - top) * 0.45, [(0, c, 0.38), (1, c, 0)]))
            cr.fill()


class Stars(Scene):
    warm_for = 4

    def __init__(self, *a):
        super().__init__(*a)
        r = self.rnd
        self.stars = [[r.random() * 2 - 1, r.random() * 2 - 1, r.random() * 0.98 + 0.02] for _ in range(int(380 * self.particles))]

    def draw(self, cr, W, H, t):
        fill_rect(cr, 0, 0, W, H, rgb8(2, 3, 10))
        dt = self.step(t)
        cx, cy, f = W / 2, H / 2, max(W, H) * 0.15
        for s in self.stars:
            z0 = s[2]
            s[2] -= dt * 0.35
            if s[2] <= 0.02:
                s[:] = [self.rnd.random() * 2 - 1, self.rnd.random() * 2 - 1, 1]
                continue
            k = 1 - s[2]
            rgba(cr, mix(self.a, WHITE, k * 0.6), min(1, k * 1.4))
            cr.set_line_width(0.6 + k * 2.2)
            x1, y1 = cx + s[0] / s[2] * f, cy + s[1] / s[2] * f
            x0, y0 = cx + s[0] / z0 * f, cy + s[1] / z0 * f
            if abs(x1 - x0) + abs(y1 - y0) < 1:     # a still star would vanish: give it a dot
                x0 = x1 - 1
            line(cr, x0, y0, x1, y1)
            cr.stroke()


class Glyphs(Scene):
    """Glyph Fall: columns of Tweakaroo's own runes, made here from straight strokes on a small grid."""
    warm_for = 8
    STROKES = [
        ((0, 0), (0, 3)), ((2, 0), (2, 3)), ((1, 0), (1, 3)), ((0, 3), (2, 3)), ((0, 1.5), (2, 1.5)), ((0, 0), (2, 0)),
        ((0, 3), (2, 1.5)), ((0, 1.5), (2, 0)), ((2, 3), (0, 1.5)), ((1, 3), (2, 2)), ((0, 1), (1, 0)), ((0.6, 2.2), (1.4, 2.2)),
    ]
    LEVELS, TAIL, CW, CH = 6, 16, 16, 22
    _runes = None

    @classmethod
    def runes(cls):
        if cls._runes:
            return cls._runes
        seed = 0x7EA4A801
        out, seen = [], set()

        def nxt(n):
            nonlocal seed
            seed = (seed * 6364136223846793005 + 1442695040888963407) & (2 ** 64 - 1)
            return (seed >> 33) % n
        while len(out) < 48:
            picked = tuple(sorted({nxt(len(cls.STROKES)) for _ in range(2 + nxt(3))}))
            if len(picked) >= 2 and picked not in seen:
                seen.add(picked)
                out.append(picked)
        cls._runes = out
        return out

    def __init__(self, *a):
        super().__init__(*a)
        self.size = None

    def draw(self, cr, W, H, t):
        r, runes, L = self.rnd, self.runes(), self.LEVELS
        fill_rect(cr, 0, 0, W, H, rgb8(1, 4, 10))
        nc, nr = int(W / self.CW) + 1, int(H / self.CH) + 1
        if self.size != (nc, nr):
            self.size = (nc, nr)
            self.cols = [[r.randrange(len(runes)) for _ in range(nr)] for _ in range(nc)]
            self.heads = [r.random() * nr * 2 - nr for _ in range(nc)]
            self.speeds = [6 + r.random() * 10 for _ in range(nc)]
        dt = self.step(t)
        levels = [[] for _ in range(L)]
        for c in range(nc):
            self.heads[c] += self.speeds[c] * dt
            if self.heads[c] - self.TAIL > nr:
                self.heads[c] = -r.randrange(nr)
                self.speeds[c] = 6 + r.random() * 10
            if r.random() < 0.02:
                self.cols[c][r.randrange(nr)] = r.randrange(len(runes))
            head = math.floor(self.heads[c])
            for k in range(self.TAIL):
                row = head - k
                if 0 <= row < nr:
                    levels[L - 1 if k == 0 else max(0, L - 2 - k * (L - 1) // self.TAIL)].append((c, row))
        sx, sy = (self.CW - 6) / 3.2, (self.CH - 4) / 4.2
        cr.set_line_width(1.5)
        cr.set_line_cap(cairo.LINE_CAP_SQUARE)
        for lv, cells in enumerate(levels):     # one stroke per brightness: thousands of lines stay cheap
            k = (lv + 1) / L
            if lv == L - 1:
                rgba(cr, rgb8(235, 250, 255))
            else:
                rgba(cr, mix(self.a, self.b, 1 - k), 0.25 + 0.75 * k)
            for c, row in cells:
                ox, oy = c * self.CW + 3 + 0.6 * sx, row * self.CH + 2 + 0.6 * sy
                for i in runes[self.cols[c][row]]:
                    (x0, y0), (x1, y1) = self.STROKES[i]
                    line(cr, ox + x0 * sx, oy + y0 * sy, ox + x1 * sx, oy + y1 * sy)
            cr.stroke()
        cr.set_line_cap(cairo.LINE_CAP_BUTT)


class Synth(Scene):
    def draw(self, cr, W, H, t):
        hy = H * 0.55
        cr.set_source(linear(0, 0, 0, hy, [(0, rgb8(10, 4, 30), 1), (1, mix(self.b, BLACK, 0.55), 1)]))
        cr.rectangle(0, 0, W, hy)
        cr.fill()
        fill_rect(cr, 0, hy, W, H - hy, rgb8(8, 2, 18))
        r = H * 0.18
        cy = hy - r * 0.35
        cr.save()
        cr.rectangle(0, 0, W, hy)
        cr.clip()
        cr.set_source(linear(0, cy - r, 0, cy + r, [(0, self.a, 1), (1, self.b, 1)]))
        ellipse(cr, W / 2, cy, r, r)
        cr.fill()
        # The stripes are cut to the sun's own shape, so they never show as bars beside it.
        ellipse(cr, W / 2, cy, r, r)
        cr.clip()
        for i in range(6):
            fill_rect(cr, W / 2 - r, cy + i * r * 0.16, r * 2, 2 + i * 1.4, rgb8(20, 4, 34))
        cr.restore()
        rgba(cr, self.a, 0.8)
        cr.set_line_width(1.4)
        scroll = (t * 0.6) % 1
        for i in range(18):
            z = (i + 1 - scroll) / 18
            line(cr, 0, hy + (H - hy) * z * z, W, hy + (H - hy) * z * z)
        for i in range(-20, 21):
            line(cr, W / 2 + i * W * 0.015, hy, W / 2 + i * W * 0.12, H)
        cr.stroke()
        rgba(cr, self.a)
        cr.set_line_width(2.5)
        line(cr, 0, hy, W, hy)
        cr.stroke()


class Phosphor(Scene):
    warm_for = 20
    WORDS = "VAULT RELAY SECTOR ARRAY NODE GRID CORE LINK CACHE PUMP FILTER DRIVE SIGNAL ARCHIVE".split()

    def __init__(self, *a):
        super().__init__(*a)
        self.lines, self.next = [], 0

    def make_line(self):
        r = self.rnd

        def w():
            return r.choice(self.WORDS)
        n = r.randrange(7)
        if n == 0:
            return "> %s.%s STATUS ........ OK" % (w(), w())
        if n == 1:
            return "  0x%04X  %s" % (r.randrange(0xFFFF), "#" * (4 + r.randrange(24)))
        if n == 2:
            return "  CHECKSUM %d.%d   SECTOR %d/512" % (r.randrange(9999), r.randrange(99), r.randrange(512))
        if n == 3:
            return "> MOUNT /%s/%d  [ READY ]" % (w().lower(), r.randrange(64))
        if n == 4:
            return ""
        if n == 5:
            return "  ENTRY %d: %s %s %s" % (r.randrange(100, 999), w(), w(), w())
        return "> %s TEMP %dC  LOAD %d%%" % (w(), r.randrange(20, 90), r.randrange(100))

    def draw(self, cr, W, H, t):
        cr.set_source(radial(W / 2, H / 2, max(W, H) * 0.6, [(0, mix(self.a, BLACK, 0.88), 1), (1, rgb8(0, 3, 1), 1)]))
        cr.rectangle(0, 0, W, H)
        cr.fill()
        lh = 22
        if t > self.next or not self.lines:
            self.next = t + 0.18 + self.rnd.random() * 0.5
            self.lines.append(self.make_line())
            del self.lines[:-max(1, int(H / lh) - 2)]
        flicker = 0.92 + 0.08 * math.sin(t * 47) * math.sin(t * 13)
        rgba(cr, self.a, 0.85 * flicker)
        cr.select_font_face("Monospace", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_NORMAL)
        cr.set_font_size(16)
        for i, s in enumerate(self.lines):
            cr.move_to(40, 45 + i * lh)
            cr.show_text(s)
        cr.new_path()
        if int(t * 2) % 2 == 0:
            fill_rect(cr, 40, 32 + len(self.lines) * lh, 10, 17, self.a, flicker)


def _icosahedron():
    p = (1 + math.sqrt(5)) / 2
    v = [(-1, p, 0), (1, p, 0), (-1, -p, 0), (1, -p, 0), (0, -1, p), (0, 1, p), (0, -1, -p), (0, 1, -p),
         (p, 0, -1), (p, 0, 1), (-p, 0, -1), (-p, 0, 1)]
    e = [(i, j) for i in range(12) for j in range(i + 1, 12)
         if abs(math.sqrt(sum((m - n) ** 2 for m, n in zip(v[i], v[j]))) - 2) < 0.01]
    return v, e


class Wire(Scene):
    VERTS, EDGES = _icosahedron()

    def draw(self, cr, W, H, t):
        cr.set_source(linear(0, 0, 0, H, [(0, rgb8(4, 10, 24), 1), (1, rgb8(14, 26, 50), 1)]))
        cr.rectangle(0, 0, W, H)
        cr.fill()
        hy = H * 0.62
        rgba(cr, self.a, 0.35)
        cr.set_line_width(1)
        scroll = (t * 0.4) % 1
        for i in range(14):
            z = (i + 1 - scroll) / 14
            line(cr, 0, hy + (H - hy) * z * z, W, hy + (H - hy) * z * z)
        for i in range(-16, 17):
            line(cr, W / 2 + i * W * 0.02, hy, W / 2 + i * W * 0.14, H)
        cr.stroke()
        ay, ax, s = t * 0.5, t * 0.31, min(W, H) * 0.17
        pts = []
        for vx, vy, vz in self.VERTS:
            x, z = vx * math.cos(ay) - vz * math.sin(ay), vx * math.sin(ay) + vz * math.cos(ay)
            y2, z2 = vy * math.cos(ax) - z * math.sin(ax), vy * math.sin(ax) + z * math.cos(ax)
            k = 4 / (5 + z2)
            pts.append((W / 2 + x * s * k, H * 0.4 + y2 * s * k, z2))
        cr.set_line_width(2)
        for i, j in self.EDGES:
            depth = (pts[i][2] + pts[j][2]) / 2
            rgba(cr, mix(self.a, self.b, (depth + 2) / 4), 0.5 + 0.5 * (2 - depth) / 4)
            line(cr, pts[i][0], pts[i][1], pts[j][0], pts[j][1])
            cr.stroke()


class Hexes(Scene):
    R = 26

    def __init__(self, *a):
        super().__init__(*a)
        self.size = None

    @staticmethod
    def hexagon(cr, x, y, r, unit=[(math.cos(math.pi / 3 * i + math.pi / 6), math.sin(math.pi / 3 * i + math.pi / 6)) for i in range(6)]):
        cr.move_to(x + r * unit[0][0], y + r * unit[0][1])
        for ux, uy in unit[1:]:
            cr.line_to(x + r * ux, y + r * uy)
        cr.close_path()

    def draw(self, cr, W, H, t):
        R = self.R
        if self.size != (W, H):
            self.size, self.centres = (W, H), []
            hw, row = math.sqrt(3) * R, 0
            while row * R * 1.5 < H + R:
                col = 0
                while col * hw < W + hw:
                    self.centres.append((col * hw + (row % 2) * hw / 2, row * R * 1.5))
                    col += 1
                row += 1
        cr.set_source(radial(W / 2, H / 2, max(W, H) * 0.6, [(0, mix(self.b, BLACK, 0.75), 1), (1, rgb8(2, 8, 8), 1)]))
        cr.rectangle(0, 0, W, H)
        cr.fill()
        x1, y1 = W * (0.5 + 0.3 * math.sin(t * 0.13)), H * (0.5 + 0.3 * math.cos(t * 0.11))
        x2, y2 = W * (0.5 + 0.35 * math.cos(t * 0.07)), H * (0.5 + 0.25 * math.sin(t * 0.17))
        lit, bright = [], []
        for x, y in self.centres:
            self.hexagon(cr, x, y, R - 2)
            v = max(math.sin(math.hypot(x - x1, y - y1) / 60 - t * 1.4), math.sin(math.hypot(x - x2, y - y2) / 75 - t * 1.1))
            if v > 0.93:
                bright.append((x, y))
            elif v > 0.75:
                lit.append((x, y))
        rgba(cr, self.a, 0.16)
        cr.set_line_width(1.2)
        cr.stroke()
        for cells, fill, edge, w in ((lit, 0.10, 0.35, 1.2), (bright, 0.25, 0.8, 1.6)):
            for x, y in cells:
                self.hexagon(cr, x, y, R - 4)
            rgba(cr, self.a, fill)
            cr.fill_preserve()
            rgba(cr, self.a, edge)
            cr.set_line_width(w)
            cr.stroke()


class Radar(Scene):
    warm_for = 6

    def __init__(self, *a):
        super().__init__(*a)
        self.blips = [self.new_blip() for _ in range(9)]

    def new_blip(self):
        return [self.rnd.random() * TAU, 0.15 + self.rnd.random() * 0.8, -10]

    def draw(self, cr, W, H, t):
        fill_rect(cr, 0, 0, W, H, rgb8(10, 12, 7))
        rgba(cr, mix(self.b, self.a, 0.3), 0.25)
        cr.set_line_width(1)
        for x in range(0, int(W) + 1, 60):
            line(cr, x, 0, x, H)
        for y in range(0, int(H) + 1, 60):
            line(cr, 0, y, W, y)
        cr.stroke()
        cx, cy, R = W / 2, H / 2, min(W, H) * 0.42
        rgba(cr, self.a, 0.45)
        cr.set_line_width(1.5)
        for i in range(1, 5):
            ellipse(cr, cx, cy, R * i / 4, R * i / 4)
        line(cr, cx - R, cy, cx + R, cy)
        line(cr, cx, cy - R, cx, cy + R)
        cr.stroke()
        sweep = (t * 1.1) % TAU
        cr.set_line_width(3)
        for k in range(24):
            a = sweep - k * 0.03
            rgba(cr, self.a, 0.55 * (1 - k / 24))
            line(cr, cx, cy, cx + math.cos(a) * R, cy + math.sin(a) * R)
            cr.stroke()
        for i, b in enumerate(self.blips):
            if (sweep - b[0]) % TAU < 0.08:
                b[2] = t
            age = t - b[2]
            if age < 3:
                rgba(cr, self.a, 1 - age / 3)
                ellipse(cr, cx + math.cos(b[0]) * R * b[1], cy + math.sin(b[0]) * R * b[1], 5, 5)
                cr.fill()
            elif age < 3.1 and self.rnd.random() < 0.05:
                self.blips[i] = self.new_blip()


class Confetti(Scene):
    def __init__(self, *a):
        super().__init__(*a)
        self.bits = None

    def draw(self, cr, W, H, t):
        cr.set_source(linear(0, 0, 0, H, [(0, mix(self.a, WHITE, 0.85), 1), (1, mix(self.b, WHITE, 0.8), 1)]))
        cr.rectangle(0, 0, W, H)
        cr.fill()
        r = self.rnd
        if self.bits is None:
            self.bits = [[r.random() * W, r.random() * H, 40 + r.random() * 70, 6 + r.random() * 9, r.random(), r.random() * 6.3, (r.random() - 0.5) * 4]
                         for _ in range(int(220 * self.particles))]
        dt = self.step(t)
        for b in self.bits:
            b[1] += b[2] * dt
            b[5] += b[6] * dt
            b[0] += math.sin(t * 1.3 + b[4] * 10) * 18 * dt
            if b[1] > H + 20:
                b[1], b[0] = -20, r.random() * W
            flip = abs(math.cos(b[5] * 1.7))        # tumbling: the piece narrows as it turns
            cr.save()
            cr.translate(b[0], b[1])
            cr.rotate(b[5])
            fill_rect(cr, -b[3] / 2, -b[3] * 0.3 * flip, b[3], max(1, b[3] * 0.6 * flip), hue(b[4], 0.75, 1))
            cr.restore()


class Bubbles(Scene):
    def __init__(self, *a):
        super().__init__(*a)
        self.items = None

    def draw(self, cr, W, H, t):
        cr.set_source(linear(0, 0, 0, H, [(0, mix(self.a, BLACK, 0.35), 1), (1, mix(self.b, BLACK, 0.6), 1)]))
        cr.rectangle(0, 0, W, H)
        cr.fill()
        r = self.rnd
        if self.items is None:
            self.items = [[r.random() * W, r.random() * H, 8 + r.random() * 40, 20 + r.random() * 50, r.random() * 6]
                          for _ in range(int(70 * self.particles))]
        dt = self.step(t)
        for b in self.items:
            b[1] -= b[3] * dt
            if b[1] < -b[2] * 2:
                b[1], b[0] = H + b[2] * 2, r.random() * W
            x, y, R = b[0] + math.sin(t * 0.8 + b[4]) * 14, b[1], b[2]
            c = mix(self.a, self.b, (math.sin(b[4]) + 1) / 2)
            cr.set_source(radial(x, y, R, [(0, WHITE, 0.04), (1, c, 0.35)], x - R * 0.3, y - R * 0.4))
            ellipse(cr, x, y, R, R)
            cr.fill_preserve()
            rgba(cr, WHITE, 0.59)
            cr.set_line_width(1.5)
            cr.stroke()
            rgba(cr, WHITE, 0.67)
            ellipse(cr, x - R * 0.35, y - R * 0.4, R * 0.16, R * 0.1)
            cr.fill()


class Waves(Scene):
    def draw(self, cr, W, H, t):
        fill_rect(cr, 0, 0, W, H, rgb8(12, 10, 28))
        n = 7
        for i in range(n):
            base, amp = H * (0.25 + i * 0.1), H * (0.05 + 0.01 * i)
            rgba(cr, mix(hue(i / n + t * 0.03), mix(self.a, self.b, i / n), 0.25), 0.55)
            cr.move_to(0, H)
            x = 0
            while x <= W + 24:
                cr.line_to(x, base + math.sin(x / W * 6.3 * 1.5 + t * (0.6 + i * 0.07) + i) * amp)
                x += 24
            cr.line_to(W, H)
            cr.close_path()
            cr.fill()


class Starburst(Scene):
    def draw(self, cr, W, H, t):
        cx, cy, R = W / 2, H / 2, math.hypot(W, H)
        fill_rect(cr, 0, 0, W, H, mix(self.a, WHITE, 0.2))
        rgba(cr, self.b, 0.85)
        for i in range(0, 24, 2):
            a0, a1 = t * 0.15 + i * TAU / 24, t * 0.15 + (i + 1) * TAU / 24
            cr.move_to(cx, cy)
            cr.line_to(cx + math.cos(a0) * R, cy + math.sin(a0) * R)
            cr.line_to(cx + math.cos(a1) * R, cy + math.sin(a1) * R)
            cr.close_path()
        cr.fill()
        r = min(W, H) * 0.12 * (1 + 0.08 * math.sin(t * 2.4))
        cr.set_source(radial(cx, cy, r * 2.2, [(0, rgb8(255, 255, 240), 1), (1, self.a, 0)]))
        ellipse(cr, cx, cy, r * 2.2, r * 2.2)
        cr.fill()
        rgba(cr, rgb8(255, 255, 245))
        ellipse(cr, cx, cy, r, r)
        cr.fill()


class Lava(Scene):
    def __init__(self, *a):
        super().__init__(*a)
        r = self.rnd
        self.blobs = [(0.15 + r.random() * 0.7, r.random() * 6.3, 0.08 + r.random() * 0.08, 0.05 + r.random() * 0.08) for _ in range(9)]

    def draw(self, cr, W, H, t):
        cr.set_source(linear(0, 0, 0, H, [(0, mix(self.b, BLACK, 0.7), 1), (1, mix(self.a, BLACK, 0.55), 1)]))
        cr.rectangle(0, 0, W, H)
        cr.fill()
        for bx, ph, size, speed in self.blobs:      # overlapping glows read as blobs melting into each other
            y = (math.sin(t * speed + ph) * 0.5 + 0.5) * H
            x = bx * W + math.sin(t * 0.21 + ph * 2) * W * 0.05
            r = size * min(W, H) * (1 + 0.15 * math.sin(t * 0.7 + ph))
            c = mix(self.a, self.b, (math.sin(ph * 3) + 1) / 2)
            cr.save()
            cr.translate(x, y)
            cr.scale(r * 1.4, r * 1.6)
            cr.set_source(radial(0, 0, 1, [(0, mix(c, (1, 1, 0.8), 0.35), 0.95), (0.55, c, 0.85), (1, c, 0)]))
            cr.arc(0, 0, 1, 0, TAU)
            cr.fill()
            cr.restore()


_CLASSES = {
    "Aurora": Aurora, "WarpStars": Stars, "GlyphFall": Glyphs, "SynthGrid": Synth, "FlatColour": Flat, "DotGrid": Dots,
    "Phosphor": Phosphor, "Wireframe3D": Wire, "HexHive": Hexes, "Radar": Radar, "ConfettiRain": Confetti, "BubbleFloat": Bubbles,
    "RainbowWaves": Waves, "Starburst": Starburst, "LavaLamp": Lava,
}


def make(style, a, b, particles=0.8):
    cls = _CLASSES.get(style)
    return cls(a, b, particles) if cls else None


class _Nothing:
    """Takes drawing calls and ignores them, to run a scene forward without painting."""

    def __getattr__(self, name):
        return lambda *a, **k: None


def still(cr, style, a, b, W, H):
    """Paints one good-looking still frame: used for the matching wallpaper and the panel's previews."""
    sc = make(style, a, b, 1.0) or Plain(a, b)
    t, nothing = 3.0, _Nothing()
    while t < 3.0 + sc.warm_for:
        sc.draw(nothing, W, H, t)
        t += 0.1
    sc.draw(cr, W, H, t)


def wallpaper_png(path, style, a, b, W, H):
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, int(W), int(H))
    still(cairo.Context(surface), style, a, b, W, H)
    surface.flush()
    surface.write_to_png(path)
