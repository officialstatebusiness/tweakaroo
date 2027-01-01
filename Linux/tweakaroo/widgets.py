"""Widgets: small cards on the desktop, drawn in the theme's skin. Skins match Windows/src/Skins.cs."""
import calendar
import datetime as dt
import math
import random

from .colour import BLACK, WHITE, mix, rgb8
from .gfx import ellipse, fill_rect, line, linear, rgba, round_rect, text, text_width, wrap
from .store import LINES
from .sysinfo import size

KINDS = {
    "Clock": "Clock", "Dial": "Dial clock", "Date": "Date", "Month": "Month", "WorldClock": "World clock", "Stopwatch": "Stopwatch",
    "Focus": "Focus timer", "Cpu": "Processor", "Memory": "Memory", "Disk": "Disk", "Battery": "Battery", "Network": "Network",
    "Uptime": "Uptime", "ThisPC": "This PC", "Notes": "Notes", "Todo": "To-do", "Countdown": "Countdown", "Quote": "Daily line",
    "Dice": "Dice and coin", "Moon": "Moon phase",
}
SIZES = {"Small": (170, 170), "Wide": (360, 170), "Tall": (170, 360), "Large": (360, 360)}
NEW = {"Kind": "Clock", "Id": "", "Size": "Small", "X": 40.0, "Y": 60.0, "Text": "", "Title": "", "Zone": "Europe/London",
       "Target": "", "Minutes": 25.0, "List": []}
DEFAULT_SIZE = {"Clock": "Wide", "Month": "Large", "WorldClock": "Wide", "Notes": "Wide", "Todo": "Large", "Quote": "Wide", "ThisPC": "Wide",
                "Countdown": "Wide", "Network": "Wide"}
FAST = {"Dial", "Stopwatch"}        # redrawn several times a second


class Skin:
    def __init__(self, name, a, b):
        sans, mono = "Sans", "Monospace"
        self.name, self.font, self.glow, self.upper, self.radius, self.accent = name, sans, 0, False, 16, a
        self.back2 = None
        if name == "Neon":
            self.back, self.back2, self.alpha = rgb8(10, 6, 24), rgb8(24, 6, 34), 0.90
            self.edge, self.edge_a, self.edge_w, self.text, self.dim, self.dim_a = a, 1, 1.5, WHITE, mix(b, WHITE, 0.5), 1
            self.radius, self.glow = 14, 1
        elif name == "Phosphor":
            self.back, self.alpha, self.edge, self.edge_a, self.edge_w = rgb8(2, 8, 4), 0.94, a, 0.8, 1
            self.text, self.dim, self.dim_a, self.radius, self.font, self.glow, self.upper = a, a, 0.6, 4, mono, 1, True
        elif name == "Y2K":
            self.back, self.back2, self.alpha = rgb8(210, 222, 236), rgb8(120, 140, 170), 0.92
            self.edge, self.edge_a, self.edge_w, self.text, self.dim, self.dim_a = WHITE, 1, 2, rgb8(10, 20, 40), rgb8(40, 58, 88), 1
            self.radius, self.accent = 12, mix(a, BLACK, 0.45)
        elif name == "Hive":
            self.back, self.back2, self.alpha = rgb8(6, 28, 26), rgb8(4, 14, 18), 0.92
            self.edge, self.edge_a, self.edge_w, self.text, self.dim, self.dim_a = a, 0.7, 2, mix(a, WHITE, 0.5), a, 0.75
            self.radius, self.glow = 22, 1
        elif name == "Tactical":
            self.back, self.alpha, self.edge, self.edge_a, self.edge_w = rgb8(22, 24, 16), 0.92, a, 0.55, 1
            self.text, self.dim, self.dim_a, self.radius, self.font, self.upper = a, mix(b, WHITE, 0.35), 1, 0, mono, True
        elif name == "RetroPC":
            self.back, self.alpha, self.edge, self.edge_a, self.edge_w = rgb8(192, 192, 192), 1, rgb8(64, 64, 64), 1, 2
            self.text, self.dim, self.dim_a, self.radius, self.accent = BLACK, rgb8(70, 70, 70), 1, 0, rgb8(0, 0, 128)
        elif name == "Paper":
            self.back, self.alpha, self.edge, self.edge_a, self.edge_w = rgb8(250, 246, 236), 0.96, rgb8(200, 190, 170), 1, 1
            self.text, self.dim, self.dim_a, self.radius, self.font = rgb8(40, 34, 28), rgb8(104, 94, 80), 1, 6, "Serif"
            self.accent = mix(a, BLACK, 0.45)
        else:
            self.back, self.alpha, self.edge, self.edge_a, self.edge_w = rgb8(24, 26, 32), 0.80, WHITE, 0.35, 1
            self.text, self.dim, self.dim_a = WHITE, WHITE, 0.67

    def card(self, cr, w, h):
        m = self.edge_w / 2
        if self.glow:
            rgba(cr, self.edge, 0.18)
            cr.set_line_width(7)
            round_rect(cr, 4, 4, w - 8, h - 8, self.radius)
            cr.stroke()
        round_rect(cr, m, m, w - 2 * m, h - 2 * m, self.radius)
        cr.set_source(linear(0, 0, 0, h, [(0, self.back, self.alpha), (1, self.back2 or self.back, self.alpha)]))
        cr.fill_preserve()
        rgba(cr, self.edge, self.edge_a)
        cr.set_line_width(self.edge_w)
        cr.stroke()
        if self.name == "RetroPC":
            fill_rect(cr, 2, 2, w - 4, 2, WHITE)
            fill_rect(cr, 2, 2, 2, h - 4, WHITE)
            fill_rect(cr, 2, h - 4, w - 4, 2, rgb8(128, 128, 128))
            fill_rect(cr, w - 4, 2, 2, h - 4, rgb8(128, 128, 128))
        elif self.name == "Tactical":
            rgba(cr, self.accent)
            cr.set_line_width(2)
            for x, y, dx, dy in ((4, 4, 1, 1), (w - 4, 4, -1, 1), (4, h - 4, 1, -1), (w - 4, h - 4, -1, -1)):
                cr.move_to(x + 12 * dx, y)
                cr.line_to(x, y)
                cr.line_to(x, y + 12 * dy)
            cr.stroke()


# ---------- time maths ----------

def moon_age(when):
    """0 = new, 0.5 = full. Counted from a known new moon; within about half a day."""
    first = dt.datetime(2000, 1, 6, 18, 14, tzinfo=dt.timezone.utc)
    return ((when - first).total_seconds() / 86400 / 29.530588853) % 1


def moon_name(p):
    for limit, name in ((0.03, "New moon"), (0.22, "Waxing crescent"), (0.28, "First quarter"), (0.47, "Waxing gibbous"), (0.53, "Full moon"),
                        (0.72, "Waning gibbous"), (0.78, "Last quarter"), (0.97, "Waning crescent")):
        if p < limit:
            return name
    return "New moon"


def span(seconds, tenths=False):
    s = max(0, seconds)
    n = int(s)
    out = "%d:%02d:%02d" % (n // 3600, n // 60 % 60, n % 60) if n >= 3600 else "%02d:%02d" % (n // 60, n % 60)
    return out + ".%d" % (int(s * 10) % 10) if tenths and n < 3600 else out


def zone_time(name, now):
    try:
        import zoneinfo
        return now.astimezone(zoneinfo.ZoneInfo(name))
    except Exception:       # an unknown place, or no time zone data on this computer
        return None


def target_time(s):
    for f in ("%Y-%m-%d %H:%M", "%Y-%m-%d"):
        try:
            return dt.datetime.strptime(s.strip(), f)
        except ValueError:
            pass
    return None


# ---------- drawing ----------

class Widget:
    """One card. draw() also notes where its buttons are; click() acts on them.

    now is an aware local datetime, mono a steady clock in seconds (so a clock change never upsets a timer)."""

    def __init__(self, item, readings, clock24=True, rnd=None):
        self.item, self.r, self.clock24, self.rnd = item, readings, clock24, rnd or random
        self.buttons = []
        self.running, self.total, self.rang = None, 0.0, False
        self.face, self.said = 1, ""

    @property
    def size(self):
        return SIZES[self.item["Size"]]

    def elapsed(self, mono):
        return self.total + (mono - self.running if self.running is not None else 0)

    def finished(self, mono):
        """True once, when the focus timer has just run out."""
        if self.item["Kind"] == "Focus" and self.running is not None and self.elapsed(mono) >= self.item["Minutes"] * 60:
            self.total, self.running, self.rang = self.item["Minutes"] * 60, None, True
            return True
        return False

    def t(self, s):
        return s.upper() if self.skin.upper else s

    def put(self, x, y, s, px, bold=False, align=0.5, dim=False, accent=False, maxw=None):
        sk = self.skin
        c, a = (sk.accent, 1) if accent else (sk.dim, sk.dim_a) if dim else (sk.text, 1)
        rgba(self.cr, c, a)
        text(self.cr, x, y, self.t(s), px, sk.font, bold, align, maxw)

    def fit(self, x, y, s, px, maxw, **k):
        """As large as px, smaller when needed to fit maxw."""
        w = text_width(self.cr, self.t(s), px, self.skin.font, k.get("bold", False))
        self.put(x, y, s, px * min(1, maxw / w) if w else px, **k)

    def button(self, x, y, w, label, action):
        cr, sk = self.cr, self.skin
        round_rect(cr, x, y, w, 26, min(8, sk.radius))
        rgba(cr, sk.accent, 0.22)
        cr.fill_preserve()
        rgba(cr, sk.accent)
        cr.set_line_width(1)
        cr.stroke()
        self.put(x + w / 2, y + 17.5, label, 12, maxw=w - 6)
        self.buttons.append((x, y, w, 26, action))

    def bar(self, x, y, w, k):
        round_rect(self.cr, x, y, w, 8, 4)
        rgba(self.cr, self.skin.text, 0.16)
        self.cr.fill()
        round_rect(self.cr, x, y, max(8, w * min(1, max(0, k))), 8, 4)
        rgba(self.cr, self.skin.accent)
        self.cr.fill()

    def graph(self, x, y, w, h, values, top):
        if len(values) < 2 or top <= 0:
            return
        cr = self.cr
        for i, v in enumerate(values):
            cr.line_to(x + w * (i + 60 - len(values)) / 59, y + h - h * min(1, v / top))
        rgba(cr, self.skin.accent)
        cr.set_line_width(1.6)
        cr.stroke()

    def draw(self, cr, fx, now, mono):
        w, h = self.size
        self.cr, self.skin, self.buttons = cr, Skin(fx["Skin"], tuple(fx["ColorA"]), tuple(fx["ColorB"])), []
        cr.save()
        self.skin.card(cr, w, h)
        round_rect(cr, 2, 2, w - 4, h - 4, self.skin.radius)
        cr.clip()
        getattr(self, "_" + self.item["Kind"].lower())(w, h, now, mono)
        cr.restore()

    def click(self, x, y, mono):
        """Returns "save" when something worth saving changed, True when handled, else False."""
        for bx, by, bw, bh, action in self.buttons:
            if bx <= x <= bx + bw and by <= y <= by + bh:
                if action == "run":
                    if self.running is not None:
                        self.total, self.running = self.elapsed(mono), None
                    else:
                        if self.rang:
                            self.total, self.rang = 0.0, False
                        self.running = mono
                elif action == "reset":
                    self.total, self.running, self.rang = 0.0, None, False
                elif action == "roll":
                    self.face = self.rnd.randrange(6) + 1
                    self.said = "Rolled %d" % self.face
                elif action == "flip":
                    self.said = self.rnd.choice(("Heads", "Tails"))
                    self.face = self.said
                elif isinstance(action, int) and action < len(self.item["List"]):
                    self.item["List"][action][1] = not self.item["List"][action][1]
                    return "save"
                return True
        return False

    def hm(self, t):
        return t.strftime("%H:%M") if self.clock24 else t.strftime("%I:%M %p").lstrip("0")

    def _clock(self, w, h, now, mono):
        self.fit(w / 2, h / 2 + 12, self.hm(now), 84 if w > 200 else 46, w - 30, bold=True)
        self.put(w / 2, h / 2 + 42, now.strftime("%A %d %B") if w > 200 else now.strftime("%a %d %b"), 14, dim=True, maxw=w - 20)

    def _dial(self, w, h, now, mono):
        cr, sk, cx, cy, R = self.cr, self.skin, w / 2, h / 2, min(w, h) / 2 - 16
        rgba(cr, sk.text, 0.5)
        cr.set_line_width(2)
        for i in range(12):
            a = i * math.pi / 6
            k = 0.82 if i % 3 == 0 else 0.9
            line(cr, cx + math.sin(a) * R * k, cy - math.cos(a) * R * k, cx + math.sin(a) * R, cy - math.cos(a) * R)
        cr.stroke()
        s = now.second + now.microsecond / 1e6
        m = now.minute + s / 60
        cr.set_line_cap(1)
        for turn, k, width, c in ((((now.hour % 12) + m / 60) / 12, 0.52, 5, sk.text), (m / 60, 0.76, 3.5, sk.text), (s / 60, 0.84, 1.5, sk.accent)):
            a = turn * 2 * math.pi
            rgba(cr, c)
            cr.set_line_width(width)
            line(cr, cx, cy, cx + math.sin(a) * R * k, cy - math.cos(a) * R * k)
            cr.stroke()
        cr.set_line_cap(0)
        rgba(cr, sk.accent)
        ellipse(cr, cx, cy, 4, 4)
        cr.fill()

    def _date(self, w, h, now, mono):
        self.put(w / 2, h / 2 - 32, now.strftime("%A"), 16, accent=True, maxw=w - 20)
        self.put(w / 2, h / 2 + 28, str(now.day), 64, bold=True)
        self.put(w / 2, h / 2 + 54, now.strftime("%B %Y"), 14, dim=True, maxw=w - 20)

    def _month(self, w, h, now, mono):
        self.put(w / 2, 32, now.strftime("%B %Y"), 16 if w > 200 else 13, bold=True, maxw=w - 16)
        first = calendar.firstweekday()
        weeks = calendar.Calendar(first).monthdayscalendar(now.year, now.month)
        cw, top = (w - 24) / 7, 58
        rh = min(44, (h - top - 12) / (len(weeks) + 0.3))
        px = min(15, rh * 0.5, cw * 0.55)
        for i in range(7):
            self.put(12 + cw * (i + 0.5), top, calendar.day_abbr[(first + i) % 7][:1 if cw < 30 else 3], px * 0.85, dim=True)
        for r, week in enumerate(weeks):
            for i, d in enumerate(week):
                if not d:
                    continue
                x, y = 12 + cw * (i + 0.5), top + rh * (r + 1)
                if d == now.day:
                    rgba(self.cr, self.skin.accent, 0.35)
                    ellipse(self.cr, x, y - px * 0.36, min(cw, rh) * 0.46, min(cw, rh) * 0.46)
                    self.cr.fill()
                self.put(x, y, str(d), px, bold=d == now.day)

    def _worldclock(self, w, h, now, mono):
        name = self.item["Zone"]
        t = zone_time(name, now)
        self.put(w / 2, h / 2 - 34, name.split("/")[-1].replace("_", " "), 15, accent=True, maxw=w - 20)
        if t is None:
            self.put(w / 2, h / 2 + 8, "Unknown place", 14, maxw=w - 20)
            return
        self.fit(w / 2, h / 2 + 22, self.hm(t), 54, w - 30, bold=True)
        mins = int((t.utcoffset() - now.utcoffset()).total_seconds() / 60)
        gap = "same time as here" if not mins else "%s%d h%s" % ("+" if mins > 0 else "-", abs(mins) // 60, " %d min" % (abs(mins) % 60) if mins % 60 else "")
        self.put(w / 2, h / 2 + 48, t.strftime("%a") + ", " + gap, 12, dim=True, maxw=w - 16)

    def _buttons2(self, w, h, a, b):
        bw = min(110, (w - 34) / 2)
        self.button(w / 2 - bw - 4, h - 42, bw, *a)
        self.button(w / 2 + 4, h - 42, bw, *b)

    def _stopwatch(self, w, h, now, mono):
        self.put(w / 2, h / 2 - 34, "Stopwatch", 12, dim=True)
        self.fit(w / 2, h / 2 + 10, span(self.elapsed(mono), True), 48, w - 24, bold=True)
        self._buttons2(w, h, ("Stop" if self.running is not None else "Start", "run"), ("Reset", "reset"))

    def _focus(self, w, h, now, mono):
        total = self.item["Minutes"] * 60
        left = math.ceil(total - self.elapsed(mono))
        self.put(w / 2, h / 2 - 34, "Time for a break" if self.rang else "Focus", 12, dim=not self.rang, accent=self.rang, maxw=w - 16)
        self.fit(w / 2, h / 2 + 6, span(left), 48, w - 24, bold=True)
        self.bar(18, h / 2 + 18, w - 36, self.elapsed(mono) / total if total else 1)
        self._buttons2(w, h, ("Pause" if self.running is not None else "Start", "run"), ("Reset", "reset"))

    def _meter(self, w, h, title, k, main, small, history=None, top=1):
        self.put(18, 32, title, 13, align=0, dim=True, maxw=w - 36)
        if k is None:
            self.put(w / 2, h / 2 + 8, main, 14, maxw=w - 20)
            return
        self.fit(18, h / 2 + 12, main, 38, w - 36, bold=True, align=0)
        if small:
            self.put(18, h / 2 + 34, small, 12, align=0, dim=True, maxw=w - 36)
        if history is not None and len(history) > 1:
            self.graph(18, h - 44, w - 36, 28, history, top)
        else:
            self.bar(18, h - 30, w - 36, k)

    def _cpu(self, w, h, now, mono):
        v = self.r.v.get("cpu")
        self._meter(w, h, "Processor", v, "Measuring" if v is None else "%.0f%%" % (v * 100), "", self.r.history["Cpu"])

    def _memory(self, w, h, now, mono):
        v = self.r.v.get("mem")
        self._meter(w, h, "Memory", v and v[0] / v[1], "%.0f%%" % (v[0] / v[1] * 100) if v else "No reading", v and "%s of %s" % (size(v[0]), size(v[1])))

    def _disk(self, w, h, now, mono):
        v = self.r.v.get("disk")
        self._meter(w, h, "Disk", v and v[0] / max(1, v[1]), size(v[1] - v[0]) if v else "No reading", v and "free of %s" % size(v[1]))

    def _battery(self, w, h, now, mono):
        v = self.r.v.get("battery")
        self._meter(w, h, "Battery", v and v[0] / 100, "%d%%" % v[0] if v else "No battery", v and ("plugged in" if v[1] else "on battery"))

    def _network(self, w, h, now, mono):
        v, hist = self.r.v.get("net"), self.r.history["Net"]
        self._meter(w, h, "Network", v and 0, size(v[0]) + "/s" if v else "Measuring", v and "down, %s/s up" % size(v[1]), hist, max([1024] + hist))

    def _uptime(self, w, h, now, mono):
        v = self.r.v.get("uptime")
        self.put(w / 2, h / 2 - 30, "On for", 13, dim=True)
        if v is None:
            self.put(w / 2, h / 2 + 10, "No reading", 14)
            return
        d, hh, m = int(v // 86400), int(v // 3600 % 24), int(v // 60 % 60)
        self.fit(w / 2, h / 2 + 14, "%dd %dh" % (d, hh) if d else "%dh %dm" % (hh, m), 40, w - 24, bold=True)

    def _thispc(self, w, h, now, mono):
        self.put(18, 34, "This PC", 15, align=0, accent=True)
        for i, s in enumerate(self.r.v.get("pc", ["Reading"])):
            self.put(18, 62 + i * 24, s, 13, align=0, dim=i > 0, maxw=w - 36)

    def _lines(self, w, h, s, px, top=0):
        sk = self.skin
        rows = wrap(self.cr, self.t(s), px, w - 36, sk.font, lines=max(1, int((h - top - 28) / (px * 1.4))))
        return rows, px * 1.4

    def _notes(self, w, h, now, mono):
        s = self.item["Text"]
        rows, lh = self._lines(w, h, s or "Write this note in the Tweakaroo panel, under Widgets.", 15)
        for i, r in enumerate(rows):
            self.put(18, 34 + i * lh, r, 15, align=0, dim=not s)

    def _todo(self, w, h, now, mono):
        rows = self.item["List"]
        self.put(18, 34, self.item["Title"] or "To-do", 15, align=0, accent=True, maxw=w - 36)
        if not rows:
            self.put(18, 64, "Add lines in the panel", 13, align=0, dim=True, maxw=w - 30)
        room = int((h - 56) / 26)
        for i, (s, done) in enumerate(rows[:room]):
            y, cr = 50 + i * 26, self.cr
            rgba(cr, self.skin.accent)
            cr.set_line_width(1.5)
            round_rect(cr, 18, y, 14, 14, 3)
            cr.stroke()
            if done:
                cr.set_line_width(2.2)
                cr.move_to(21, y + 7)
                cr.line_to(24.5, y + 10.5)
                cr.line_to(29.5, y + 3.5)
                cr.stroke()
            if i == room - 1 and len(rows) > room:
                s = "and %d more" % (len(rows) - i)
                self.put(40, y + 12, s, 14, align=0, dim=True)
                continue
            self.put(40, y + 12, s, 14, align=0, dim=done, maxw=w - 56)
            self.buttons.append((10, y - 6, w - 20, 26, i))

    def _countdown(self, w, h, now, mono):
        t = target_time(self.item["Target"])
        self.put(w / 2, h / 2 - 42, self.item["Title"] or "Countdown", 14, accent=True, maxw=w - 20)
        if t is None:
            self.put(w / 2, h / 2 + 6, "Set a date in the panel", 13, maxw=w - 16)
            return
        left = (t - now.replace(tzinfo=None)).total_seconds()
        if left <= 0:
            self.fit(w / 2, h / 2 + 14, "It's here", 36, w - 24, bold=True)
            return
        self.fit(w / 2, h / 2 + 18, str(int(left // 86400)), 60, w - 24, bold=True)
        self.put(w / 2, h / 2 + 44, "days  %dh %02dm" % (left // 3600 % 24, left // 60 % 60), 13, dim=True, maxw=w - 16)

    def _quote(self, w, h, now, mono):
        px = 18 if w > 200 else 14
        rows, lh = self._lines(w, h, "“" + LINES[now.timetuple().tm_yday % len(LINES)] + "”", px)
        for i, r in enumerate(rows):
            self.put(w / 2, h / 2 - (len(rows) - 1) * lh / 2 + i * lh + px * 0.35, r, px)

    def _dice(self, w, h, now, mono):
        cr, sk, s = self.cr, self.skin, 62
        x, y = w / 2 - s / 2, h / 2 - 62
        cr.set_line_width(2.5)
        rgba(cr, sk.accent)
        if isinstance(self.face, int):
            round_rect(cr, x, y, s, s, 11)
            cr.stroke()
            pips = {1: [(1, 1)], 2: [(0, 0), (2, 2)], 3: [(0, 0), (1, 1), (2, 2)], 4: [(0, 0), (2, 0), (0, 2), (2, 2)],
                    5: [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2)], 6: [(0, 0), (2, 0), (0, 1), (2, 1), (0, 2), (2, 2)]}[self.face]
            for px, py in pips:
                ellipse(cr, x + s * (0.25 + px * 0.25), y + s * (0.25 + py * 0.25), 5, 5)
            cr.fill()
        else:
            ellipse(cr, w / 2, y + s / 2, s / 2, s / 2)
            cr.stroke()
            self.put(w / 2, y + s / 2 + 10, self.face[0], 28, bold=True, accent=True)
        self.put(w / 2, h / 2 + 22, self.said, 12, dim=True)
        self._buttons2(w, h, ("Roll", "roll"), ("Flip", "flip"))

    def _moon(self, w, h, now, mono):
        p = moon_age(now.astimezone(dt.timezone.utc))
        cr, cx, cy, R = self.cr, w / 2, h / 2 - 14, min(w, h) * 0.27
        rgba(cr, rgb8(54, 58, 74))
        ellipse(cr, cx, cy, R, R)
        cr.fill()
        # The lit part: half a circle on one side, and an ellipse edge that moves across as the month goes.
        k, side = math.cos(2 * math.pi * p), 1 if p < 0.5 else -1
        for i in range(25):
            a = -math.pi / 2 + math.pi * i / 24
            cr.line_to(cx + side * R * math.cos(a), cy + R * math.sin(a))
        for i in range(25):
            a = math.pi / 2 - math.pi * i / 24
            cr.line_to(cx + side * R * k * math.cos(a), cy + R * math.sin(a))
        cr.close_path()
        rgba(cr, rgb8(244, 240, 220))
        cr.fill()
        self.put(w / 2, h - 34, moon_name(p), 14, maxw=w - 16)
        self.put(w / 2, h - 16, "%.0f%% lit" % ((1 - k) * 50), 11, dim=True)
