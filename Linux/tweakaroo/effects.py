"""What is drawn over every window: edge light, screen filters, pointer trails and click effects.
The same maths as Windows/src/Overlay.cs."""
import math
import random

import cairo

from .colour import BLACK, WHITE, hue, mix
from .gfx import ellipse, fill_rect, line, linear, rgba

TAU = math.pi * 2
EDGES = [("Off", "Off"), ("ThemeSpin", "Theme spin"), ("Rainbow", "Rainbow"), ("Breathe", "Breathe"), ("Chase", "Chase")]
TRAILS = [(s, s) for s in ("Off", "Comet", "Sparkle", "Rainbow", "Ember", "Bubbles")]
CLICKS = [(s, s) for s in ("Off", "Ripple", "Shockwave", "Burst", "Confetti")]


# ---------- edge light ----------

def edge_depth(edge, W, H):
    """How far in from the screen's edge the light reaches, so only that strip is redrawn."""
    w = max(1, edge["Width"])
    if not edge["Mirror"]:
        return w * 2 + 2        # the soft glow line is up to 3 widths wide, centred on w / 2
    return min(W, H) / 2


def draw_edge(cr, fx, W, H, now):
    e = fx["Edge"]
    if e["Style"] == "Off":
        return
    w = max(1, e["Width"])
    step = w * (1 + e["MirrorGap"])
    rings = int(min(64, min(W, H) / 2 / max(2, step))) if e["Mirror"] else 1
    alpha = 1.0
    for i in range(rings):
        inset = i * step + w / 2
        rect = (inset, inset, W - inset * 2, H - inset * 2)
        if rect[2] < w or rect[3] < w:
            break
        _ring(cr, fx, rect, w, now * e["Speed"], i * e["MirrorTwist"], alpha, i == 0)
        alpha *= 1 - e["MirrorFade"] * 0.5
        if alpha < 0.03:
            break


def point_at(rect, d):
    """The point a distance d clockwise around the rectangle from its top-left corner."""
    x, y, w, h = rect
    d %= 2 * (w + h)
    if d < w:
        return x + d, y
    d -= w
    if d < h:
        return x + w, y + d
    d -= h
    if d < w:
        return x + w - d, y + h
    return x, y + h - (d - w)


def _ring(cr, fx, rect, w, t, phase, alpha, glow):
    A, B, style = tuple(fx["ColorA"]), tuple(fx["ColorB"]), fx["Edge"]["Style"]
    x, y, rw, rh = rect
    cr.set_line_join(cairo.LINE_JOIN_MITER)
    cr.set_line_cap(cairo.LINE_CAP_BUTT)
    if style == "ThemeSpin":
        ang = math.radians((t * 60 + phase * 90) % 360)
        cx, cy = x + rw / 2, y + rh / 2
        dx, dy = math.cos(ang) * rw / 2, math.sin(ang) * rh / 2
        for k, width in ((0.3, w * 2.5), (1, w)):
            if k < 1 and not glow:
                continue
            cr.set_source(linear(cx - dx, cy - dy, cx + dx, cy + dy, [(0, A, alpha * k), (0.5, B, alpha * k), (1, A, alpha * k)]))
            cr.set_line_width(width)
            cr.rectangle(*rect)
            cr.stroke()
    elif style == "Rainbow":
        cr.set_source(linear(x, y, x + rw, y + rh, [(k / 6, hue(k / 6 + t * 0.2 + phase * 0.15), alpha) for k in range(7)]))
        cr.set_line_width(w)
        cr.rectangle(*rect)
        cr.stroke()
    elif style == "Breathe":
        k = (math.sin(t * 1.6 - phase * 1.5) + 1) / 2
        c, a = mix(A, B, k), alpha * (0.35 + 0.65 * k)
        for part, width in ((a / 3, w * 3), (a, w)):
            if width > w and not glow:
                continue
            rgba(cr, c, part)
            cr.set_line_width(width)
            cr.rectangle(*rect)
            cr.stroke()
    elif style == "Chase":
        rgba(cr, B, 0.35 * alpha)
        cr.set_line_width(w)
        cr.rectangle(*rect)
        cr.stroke()
        per, lights, segs = 2 * (rw + rh), 4, 10
        length = per / lights * 0.35
        for n in range(lights):
            head = (t * 260 + n * per / lights + phase * per / lights) % per
            for s in range(segs):
                rgba(cr, WHITE if s == 0 else A, (1 - s / segs) * alpha)
                p0, p1 = point_at(rect, head - length * s / segs), point_at(rect, head - length * (s + 1) / segs)
                cr.move_to(*p0)
                if p0[0] != p1[0] and p0[1] != p1[1]:      # the piece turns a corner: go through it, not across
                    cr.line_to(*_corner(rect, p0, p1))
                cr.line_to(*p1)
                cr.stroke()


def _corner(rect, p0, p1):
    x, y, w, h = rect
    return min(((x, y), (x + w, y), (x + w, y + h), (x, y + h)),
               key=lambda c: math.hypot(c[0] - p0[0], c[1] - p0[1]) + math.hypot(c[0] - p1[0], c[1] - p1[1]))


# ---------- filters ----------

def filters_on(fx):
    f = fx["Filter"]
    return bool(f["Tint"] or f["Scanlines"] or f["Vignette"])


def draw_filters(cr, fx, W, H):
    f = fx["Filter"]
    if f["Tint"]:
        fill_rect(cr, 0, 0, W, H, tuple(fx["ColorA"]), f["TintStrength"])
    if f["Scanlines"]:
        rgba(cr, BLACK, 46 / 255)
        for y in range(0, int(H), 3):
            cr.rectangle(0, y, W, 1)
        cr.fill()
    if f["Vignette"]:
        cr.save()
        cr.translate(W / 2, H / 2)
        cr.scale(W * 0.75, H * 0.75)
        g = cairo.RadialGradient(0, 0, 0, 0, 0, 1)
        g.add_color_stop_rgba(0.45, 0, 0, 0, 0)
        g.add_color_stop_rgba(1, 0, 0, 0, f["VignetteStrength"])
        cr.set_source(g)
        cr.rectangle(-1, -1, 2, 2)
        cr.fill()
        cr.restore()


# ---------- pointer trails and clicks ----------

class Particle:
    __slots__ = ("x", "y", "vx", "vy", "age", "life", "size", "kind", "colour", "spin", "angle")

    def __init__(self, x, y, kind, size, life, colour, vx=0, vy=0, spin=0):
        self.x, self.y, self.kind, self.size, self.life, self.colour = x, y, kind, size, life, colour
        self.vx, self.vy, self.spin, self.age, self.angle = vx, vy, spin, 0.0, 0.0


class Particles:
    """Everything that follows the pointer. Coordinates are those of the whole desktop."""
    LIMIT = 900

    def __init__(self, seed=None):
        self.items, self.rnd = [], random.Random(seed)

    def trail(self, fx, x, y, now):
        r, t = self.rnd.random, fx["Trail"]
        s, life, style = t["Size"], t["Life"], t["Style"]
        A, B = tuple(fx["ColorA"]), tuple(fx["ColorB"])
        if style == "Comet":
            p = Particle(x, y, "dot", 7 * s, life, mix(A, B, r() * 0.3))
        elif style == "Rainbow":
            p = Particle(x, y, "dot", 7 * s, life, hue(now * 0.4 + r() * 0.05))
        elif style == "Sparkle":
            p = Particle(x + (r() - 0.5) * 14 * s, y + (r() - 0.5) * 14 * s, "sparkle", (3 + r() * 5) * s, life, mix(A, B, r()), (r() - 0.5) * 40, (r() - 0.5) * 40)
        elif style == "Ember":
            p = Particle(x, y, "ember", (2 + r() * 4) * s, life * 1.6, mix(A, B, r()), (r() - 0.5) * 50, -60 - r() * 90)
        elif style == "Bubbles":
            if r() > 0.35:
                return
            p = Particle(x, y, "bubble", (4 + r() * 8) * s, life * 2, mix(A, B, r()), (r() - 0.5) * 30, -40 - r() * 40)
        else:
            return
        self.add(p)

    def click(self, fx, x, y, amount=0.8):
        r, style, s = self.rnd.random, fx["Click"]["Style"], fx["Click"]["Size"]
        A, B = tuple(fx["ColorA"]), tuple(fx["ColorB"])
        if style == "Ripple":
            self.add(Particle(x, y, "ripple", 46 * s, 0.6, A))
        elif style == "Shockwave":
            self.add(Particle(x, y, "shock", 80 * s, 0.5, A))
            self.add(Particle(x, y, "shock", 120 * s, 0.7, B))
        elif style == "Burst":
            n = int(16 * amount) + 4
            for i in range(n):
                a, v = i * TAU / n, (180 + r() * 160) * s
                self.add(Particle(x, y, "streak", 3 * s, 0.45, mix(A, B, r()), math.cos(a) * v, math.sin(a) * v))
        elif style == "Confetti":
            for _ in range(int(26 * amount) + 6):
                a, v = -math.pi / 2 + (r() - 0.5) * 2.2, (250 + r() * 300) * s
                self.add(Particle(x, y, "confetti", (4 + r() * 4) * s, 1.2, hue(r(), 0.8), math.cos(a) * v, math.sin(a) * v, (r() - 0.5) * 20))

    def add(self, p):
        if len(self.items) < self.LIMIT:
            self.items.append(p)

    def step(self, dt):
        for p in self.items:
            p.age += dt
            p.x += p.vx * dt
            p.y += p.vy * dt
            p.angle += p.spin * dt
            if p.kind == "confetti":
                p.vy += 900 * dt
        self.items = [p for p in self.items if p.age < p.life]

    @staticmethod
    def reach(p):
        """Half the size of the square a particle can paint in."""
        return p.size * 2 + 16 + (math.hypot(p.vx, p.vy) * 0.04 if p.kind == "streak" else 0)

    def boxes(self, ox, oy):
        """(x, y, w, h) areas to redraw, in a window whose top-left corner is at ox, oy."""
        for p in self.items:
            r = self.reach(p)
            yield int(p.x - ox - r), int(p.y - oy - r), int(r * 2) + 2, int(r * 2) + 2

    def draw(self, cr, ox, oy):
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        for p in self.items:
            x, y, t = p.x - ox, p.y - oy, min(1, p.age / p.life)
            fade = 1 - t
            out = 1 - (1 - t) ** 3
            k = p.kind
            if k == "dot":
                rgba(cr, p.colour, 0.86 * fade)
                ellipse(cr, x, y, p.size * fade, p.size * fade)
                cr.fill()
            elif k == "sparkle":
                r = p.size * (0.5 + fade * 0.5)
                rgba(cr, p.colour, fade * (0.6 + 0.4 * math.sin(p.age * 30)))
                cr.set_line_width(1.6)
                line(cr, x - r, y, x + r, y)
                line(cr, x, y - r, x, y + r)
                cr.stroke()
            elif k == "ember":
                rgba(cr, p.colour, fade)
                ellipse(cr, x, y, p.size, p.size)
                cr.fill()
            elif k in ("bubble", "ripple", "shock"):
                size = p.size * (1 + t) if k == "bubble" else p.size * out
                rgba(cr, p.colour, {"bubble": 0.78, "ripple": 0.9, "shock": 0.78}[k] * fade)
                cr.set_line_width({"bubble": 1.4, "ripple": 3 * fade + 1, "shock": 9 * fade + 1}[k])
                ellipse(cr, x, y, size, size)
                cr.stroke()
                if k == "shock" and t < 0.15:
                    rgba(cr, WHITE, 0.63 * (1 - t / 0.15))
                    ellipse(cr, x, y, 14, 14)
                    cr.fill()
            elif k == "streak":
                rgba(cr, p.colour, fade)
                cr.set_line_width(p.size)
                line(cr, x, y, x - p.vx * 0.04, y - p.vy * 0.04)
                cr.stroke()
            elif k == "confetti":
                cr.save()
                cr.translate(x, y)
                cr.rotate(p.angle)
                fill_rect(cr, -p.size / 2, -p.size / 4, p.size, p.size / 2, p.colour, min(1, fade * 2))
                cr.restore()
        cr.set_line_cap(cairo.LINE_CAP_BUTT)
