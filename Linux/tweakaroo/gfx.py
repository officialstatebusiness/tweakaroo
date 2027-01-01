"""Small drawing helpers over cairo. Text uses Pango when it is there (so every script shows),
and cairo's own simple text when it is not."""
import math

import cairo

try:
    import gi
    gi.require_version("Pango", "1.0")
    gi.require_version("PangoCairo", "1.0")
    from gi.repository import Pango, PangoCairo
except (ImportError, ValueError):
    Pango = PangoCairo = None


def rgba(cr, c, a=1.0):
    cr.set_source_rgba(c[0], c[1], c[2], a)


def fill_rect(cr, x, y, w, h, c=None, a=1.0):
    if c is not None:
        rgba(cr, c, a)
    cr.rectangle(x, y, w, h)
    cr.fill()


def linear(x0, y0, x1, y1, stops):
    g = cairo.LinearGradient(x0, y0, x1, y1)
    for at, c, a in stops:
        g.add_color_stop_rgba(at, c[0], c[1], c[2], a)
    return g


def radial(x, y, r, stops, fx=None, fy=None):
    g = cairo.RadialGradient(x if fx is None else fx, y if fy is None else fy, 0, x, y, r)
    for at, c, a in stops:
        g.add_color_stop_rgba(at, c[0], c[1], c[2], a)
    return g


def ellipse(cr, x, y, rx, ry):
    """Adds an ellipse to the path."""
    if rx <= 0 or ry <= 0:
        return
    cr.save()
    cr.translate(x, y)
    cr.scale(rx, ry)
    cr.new_sub_path()
    cr.arc(0, 0, 1, 0, 2 * math.pi)
    cr.restore()


def line(cr, x0, y0, x1, y1):
    cr.move_to(x0, y0)
    cr.line_to(x1, y1)


def round_rect(cr, x, y, w, h, r):
    r = min(r, w / 2, h / 2)
    if r <= 0:
        cr.rectangle(x, y, w, h)
        return
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 1.5 * math.pi)
    cr.close_path()


def _layout(cr, s, size, family, bold, maxw):
    lay = PangoCairo.create_layout(cr)
    d = Pango.FontDescription()
    d.set_family(family)
    d.set_absolute_size(size * Pango.SCALE)
    if bold:
        d.set_weight(Pango.Weight.BOLD)
    lay.set_font_description(d)
    lay.set_single_paragraph_mode(True)
    lay.set_text(s, -1)
    if maxw and lay.get_pixel_size()[0] > maxw:
        lay.set_width(int(maxw * Pango.SCALE))
        lay.set_ellipsize(Pango.EllipsizeMode.END)
    return lay


def _toy(cr, size, family, bold):
    cr.select_font_face(family, cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD if bold else cairo.FONT_WEIGHT_NORMAL)
    cr.set_font_size(size)


def text_width(cr, s, size, family="Sans", bold=False):
    if Pango:
        return _layout(cr, s, size, family, bold, None).get_pixel_size()[0]
    _toy(cr, size, family, bold)
    return cr.text_extents(s)[4]


def text(cr, x, y, s, size, family="Sans", bold=False, align=0.0, maxw=None):
    """Draws one line with its baseline at y. align 0 = starts at x, 0.5 = centred on x, 1 = ends at x."""
    if not s:
        return
    if Pango:
        lay = _layout(cr, s, size, family, bold, maxw)
        w = lay.get_pixel_size()[0]
        cr.move_to(x - w * align, y - lay.get_baseline() / Pango.SCALE)
        PangoCairo.show_layout(cr, lay)
        cr.new_path()
        return
    w = text_width(cr, s, size, family, bold)
    if maxw and w > maxw:
        while len(s) > 1 and text_width(cr, s + "…", size, family, bold) > maxw:
            s = s[:-1]
        s += "…"
        w = text_width(cr, s, size, family, bold)
    cr.move_to(x - w * align, y)
    cr.show_text(s)
    cr.new_path()


def wrap(cr, s, size, maxw, family="Sans", bold=False, lines=99):
    """Splits text into lines that fit maxw. The last line gets an ellipsis if text is left over."""
    out = []
    for para in s.split("\n"):
        cur = ""
        for word in para.split(" "):
            tried = (cur + " " + word) if cur else word
            if cur and text_width(cr, tried, size, family, bold) > maxw:
                out.append(cur)
                cur = word
            else:
                cur = tried
            # A single word wider than the box is broken, so nothing runs outside the card.
            while len(cur) > 1 and text_width(cr, cur, size, family, bold) > maxw:
                n = len(cur) - 1
                while n > 1 and text_width(cr, cur[:n], size, family, bold) > maxw:
                    n -= 1
                out.append(cur[:n])
                cur = cur[n:]
        out.append(cur)
        if len(out) > lines:
            break
    if len(out) > lines:
        out = out[:lines]
        out[-1] = out[-1].rstrip() + "…"
    return out
