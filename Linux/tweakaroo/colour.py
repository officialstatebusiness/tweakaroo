"""Colours as (r, g, b) tuples of 0..1. Same maths as Windows/src/Model.cs."""
import math
import re

WHITE, BLACK = (1.0, 1.0, 1.0), (0.0, 0.0, 0.0)


def mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def hue(h, s=1.0, v=1.0):
    h = (h - math.floor(h)) * 6
    i = int(h)
    f = h - i
    p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
    return [(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)][min(i, 5)]


def to_hex(c):
    return "#" + "".join("%02X" % int(round(min(1, max(0, v)) * 255)) for v in c)


def from_hex(text):
    """Reads #RRGGBB (the # is optional). Returns None for anything else."""
    m = re.fullmatch(r"#?([0-9a-fA-F]{6})", (text or "").strip())
    return tuple(int(m.group(1)[i:i + 2], 16) / 255 for i in (0, 2, 4)) if m else None


def rgb8(r, g, b):
    return (r / 255, g / 255, b / 255)


# The accent colours GNOME 47 and later offers by name.
GNOME_ACCENTS = {
    "blue": "#3584E4", "teal": "#2190A4", "green": "#3A944A", "yellow": "#C88800", "orange": "#ED5B00",
    "red": "#E62D42", "pink": "#D56199", "purple": "#9141AC", "slate": "#6F8396",
}


def nearest_accent(c):
    """The named accent closest in hue, or slate for a colour that is nearly grey."""
    import colorsys
    h, s, _ = colorsys.rgb_to_hsv(*c)
    if s < 0.2:
        return "slate"

    def gap(name):
        d = abs(colorsys.rgb_to_hsv(*from_hex(GNOME_ACCENTS[name]))[0] - h)
        return min(d, 1 - d)
    return min((n for n in GNOME_ACCENTS if n != "slate"), key=gap)
