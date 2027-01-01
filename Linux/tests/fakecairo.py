"""A stand-in for cairo that draws into SVG, so drawing code can be tested (and looked at) on a
computer without cairo, such as a Mac. It raises on a NaN or an infinite number, as a real bug would hide."""
import math

FORMAT_ARGB32, FORMAT_RGB24 = 0, 1
LINE_CAP_BUTT, LINE_CAP_ROUND, LINE_CAP_SQUARE = 0, 1, 2
LINE_JOIN_MITER, LINE_JOIN_ROUND = 0, 1
FONT_SLANT_NORMAL, FONT_SLANT_ITALIC, FONT_WEIGHT_NORMAL, FONT_WEIGHT_BOLD = 0, 1, 0, 1
FILTER_BILINEAR = 4
OPERATOR_CLEAR, OPERATOR_SOURCE, OPERATOR_OVER = 0, 1, 2


def ok(*v):
    for x in v:
        if not math.isfinite(x):
            raise ValueError("not a number in a drawing call: %r" % (v,))


class _Gradient:
    def __init__(self, *geo):
        ok(*geo)
        self.geo, self.stops = geo, []

    def add_color_stop_rgba(self, *s):
        ok(*s)
        self.stops.append(s)


class LinearGradient(_Gradient):
    kind = "linear"


class RadialGradient(_Gradient):
    kind = "radial"


class ImageSurface:
    def __init__(self, fmt, w, h):
        self.w, self.h = w, h

    def flush(self):
        pass

    def set_filter(self, f):
        pass

    def set_device_scale(self, x, y):
        ok(x, y)

    def get_width(self):
        return self.w

    def get_height(self):
        return self.h


class Context:
    def __init__(self, surface):
        self.surface, self.out, self.defs = surface, [], []
        self.m, self.lw, self.cap, self.src, self.op, self.size, self.bold, self.family = (1, 0, 0, 1, 0, 0), 2, 0, ((0, 0, 0), 1), 2, 10, 0, "Sans"
        self.path, self.cur, self.clips, self.stack, self.calls = [], None, None, [], 0

    # state
    def save(self):
        self.stack.append((self.m, self.lw, self.cap, self.src, self.op, self.size, self.bold, self.family, self.clips))

    def restore(self):
        self.m, self.lw, self.cap, self.src, self.op, self.size, self.bold, self.family, self.clips = self.stack.pop()

    def _mul(self, a, b, c, d, e, f):
        ok(a, b, c, d, e, f)
        A, B, C, D, E, F = self.m
        self.m = (A * a + C * b, B * a + D * b, A * c + C * d, B * c + D * d, A * e + C * f + E, B * e + D * f + F)

    def translate(self, x, y):
        self._mul(1, 0, 0, 1, x, y)

    def scale(self, x, y):
        assert x and y, "cairo refuses a zero scale"
        self._mul(x, 0, 0, y, 0, 0)

    def rotate(self, a):
        self._mul(math.cos(a), math.sin(a), -math.sin(a), math.cos(a), 0, 0)

    def set_line_width(self, w):
        ok(w)
        self.lw = w

    def set_line_cap(self, c):
        self.cap = c

    def set_line_join(self, j):
        pass

    def set_operator(self, o):
        self.op = o

    def set_source_rgba(self, r, g, b, a=1):
        ok(r, g, b, a)
        self.src = ((r, g, b), a)

    def set_source_rgb(self, r, g, b):
        self.set_source_rgba(r, g, b)

    def set_source(self, g):
        self.src = (g, self.m)

    def set_source_surface(self, surface, x, y):
        ok(x, y)
        self.src = ((0, 0, 0), 1)

    def get_source(self):
        return ImageSurface(0, 1, 1)

    def paint_with_alpha(self, a):
        ok(a)
        self.paint()

    # path, kept in device coordinates as cairo does
    def _pt(self, x, y):
        ok(x, y)
        a, b, c, d, e, f = self.m
        return a * x + c * y + e, b * x + d * y + f

    def new_path(self):
        self.path, self.cur = [], None

    def new_sub_path(self):
        self.cur = None

    def move_to(self, x, y):
        self.cur = self._pt(x, y)
        self.path.append([self.cur])

    def line_to(self, x, y):
        if self.cur is None:
            return self.move_to(x, y)
        self.cur = self._pt(x, y)
        self.path[-1].append(self.cur)

    def close_path(self):
        if self.path:
            self.path[-1].append("Z")
            self.cur = None

    def rectangle(self, x, y, w, h):
        self.move_to(x, y)
        self.line_to(x + w, y)
        self.line_to(x + w, y + h)
        self.line_to(x, y + h)
        self.close_path()

    def arc(self, x, y, r, a0, a1):
        n = 24
        for i in range(n + 1):
            a = a0 + (a1 - a0) * i / n
            self.line_to(x + r * math.cos(a), y + r * math.sin(a))

    # painting
    def _paint_attr(self):
        s, m = self.src
        if isinstance(s, _Gradient):
            name = "g%d" % len(self.defs)
            stops = "".join('<stop offset="%.3f" stop-color="rgb(%d,%d,%d)" stop-opacity="%.3f"/>' % (o, r * 255, g * 255, b * 255, a) for o, r, g, b, a in s.stops)
            tr = 'gradientUnits="userSpaceOnUse" gradientTransform="matrix(%f %f %f %f %f %f)"' % m
            if s.kind == "linear":
                geo = 'x1="%f" y1="%f" x2="%f" y2="%f"' % s.geo
            else:
                geo = 'fx="%f" fy="%f" cx="%f" cy="%f" r="%f"' % (s.geo[0], s.geo[1], s.geo[3], s.geo[4], s.geo[5])
            self.defs.append('<%sGradient id="%s" %s %s>%s</%sGradient>' % (s.kind, name, tr, geo, stops, s.kind))
            return "url(#%s)" % name, 1
        return "rgb(%d,%d,%d)" % tuple(max(0, min(1, v)) * 255 for v in s), m

    def _d(self):
        return "".join("".join("Z" if p == "Z" else "%s%.2f %.2f" % ("M" if i == 0 else "L", p[0], p[1]) for i, p in enumerate(sub)) for sub in self.path)

    def _emit(self, text):
        self.calls += 1
        self.out.append('<g clip-path="url(#%s)">%s</g>' % (self.clips, text) if self.clips else text)

    def fill_preserve(self):
        c, a = self._paint_attr()
        self._emit('<path d="%s" fill="%s" fill-opacity="%.3f"/>' % (self._d(), c, a))

    def fill(self):
        self.fill_preserve()
        self.new_path()

    def stroke_preserve(self):
        c, a = self._paint_attr()
        k = math.sqrt(abs(self.m[0] * self.m[3] - self.m[1] * self.m[2]))
        self._emit('<path d="%s" fill="none" stroke="%s" stroke-opacity="%.3f" stroke-width="%.3f" stroke-linecap="%s"/>'
                   % (self._d(), c, a, self.lw * k, ("butt", "round", "square")[self.cap]))

    def stroke(self):
        self.stroke_preserve()
        self.new_path()

    def paint(self):
        c, a = self._paint_attr()
        self._emit('<rect width="%d" height="%d" fill="%s" fill-opacity="%.3f"/>' % (self.surface.w, self.surface.h, c, a))

    def clip(self):
        name = "c%d" % len(self.defs)
        inner = ' clip-path="url(#%s)"' % self.clips if self.clips else ""
        self.defs.append('<clipPath id="%s"%s><path d="%s"/></clipPath>' % (name, inner, self._d()))
        self.clips = name
        self.new_path()

    # text
    def select_font_face(self, family, slant=0, weight=0):
        self.family, self.bold = family, weight

    def set_font_size(self, s):
        ok(s)
        self.size = s

    def text_extents(self, s):
        w = len(s) * self.size * (0.6 if "Mono" in self.family else 0.55)
        return (0, -self.size * 0.7, w, self.size * 0.7, w, 0)

    def show_text(self, s):
        c, a = self._paint_attr()
        x, y = self.cur
        fam = {"Monospace": "Menlo", "Serif": "Georgia"}.get(self.family, "Helvetica")
        s = s.replace("&", "&amp;").replace("<", "&lt;")
        k = math.hypot(self.m[0], self.m[1])
        self._emit('<text x="%.2f" y="%.2f" font-family="%s" font-size="%.2f" font-weight="%s" fill="%s" fill-opacity="%.3f" xml:space="preserve">%s</text>'
                   % (x, y, fam, self.size * k, "bold" if self.bold else "normal", c, a, s))

    def svg(self):
        w, h = self.surface.w, self.surface.h
        return '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d"><defs>%s</defs>%s</svg>' % (w, h, w, h, "".join(self.defs), "".join(self.out))
