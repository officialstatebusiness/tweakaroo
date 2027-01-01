"""The windows on the desktop: the animated backdrop, the overlay and the widgets, on X11 and Wayland."""
import math
import time
import datetime as dt

import cairo
from gi.repository import Gdk, GLib, Gtk

from . import effects, scenes, sysinfo, widgets
from .store import QUALITY


def clear(cr):
    cr.set_operator(cairo.OPERATOR_SOURCE)
    cr.set_source_rgba(0, 0, 0, 0)
    cr.paint()
    cr.set_operator(cairo.OPERATOR_OVER)


class Surface(Gtk.Window):
    """A borderless window without focus. kind is backdrop, overlay or widget."""

    def __init__(self, host, kind, x, y, w, h, monitor=None):
        super().__init__(type=Gtk.WindowType.TOPLEVEL, title="Tweakaroo " + kind)
        self.host, self.kind, self.pos, self.box = host, kind, (int(x), int(y)), (int(w), int(h))
        self.set_app_paintable(True)
        self.set_decorated(False)
        self.set_resizable(False)
        self.set_accept_focus(False)
        self.set_focus_on_map(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        visual = self.get_screen().get_rgba_visual()
        if visual and host.composited():
            self.set_visual(visual)
        self.set_size_request(*self.box)
        self.set_default_size(*self.box)
        if host.layer:
            self._layer(monitor)
        else:
            self.set_type_hint({"backdrop": Gdk.WindowTypeHint.DESKTOP, "overlay": Gdk.WindowTypeHint.DOCK, "widget": Gdk.WindowTypeHint.UTILITY}[kind])
            self.stick()
            if kind == "overlay":
                self.set_keep_above(True)
            else:
                self.set_keep_below(True)
            self.move(*self.pos)
            # Some window managers place a new window themselves: put it where it belongs once it is there.
            self.connect("map-event", lambda *_: self.move(*self.pos))
        if kind != "widget":
            # An empty input area: every click goes straight to whatever is underneath.
            # Said twice, because Openbox 3.6.1 only notices it on a window that is already on the screen.
            for moment in ("realize", "map-event"):
                self.connect(moment, self.let_clicks_through)

    def let_clicks_through(self, *_):
        self.input_shape_combine_region(cairo.Region())

    def _layer(self, monitor):
        L = self.host.layer
        L.init_for_window(self)
        L.set_namespace(self, "tweakaroo-" + self.kind)
        L.set_layer(self, {"backdrop": L.Layer.BACKGROUND, "overlay": L.Layer.OVERLAY, "widget": L.Layer.BOTTOM}[self.kind])
        L.set_exclusive_zone(self, -1)
        if monitor:
            L.set_monitor(self, monitor)
        edges = [L.Edge.LEFT, L.Edge.TOP] + ([] if self.kind == "widget" else [L.Edge.RIGHT, L.Edge.BOTTOM])
        for e in edges:
            L.set_anchor(self, e, True)
        if self.kind == "widget":
            self.place(*self.pos)

    def place(self, x, y):
        self.pos = (int(x), int(y))
        if self.host.layer:
            L, g = self.host.layer, self.host.monitor_at(x, y)[1]
            L.set_margin(self, L.Edge.LEFT, self.pos[0] - g.x)
            L.set_margin(self, L.Edge.TOP, self.pos[1] - g.y)
        else:
            self.move(*self.pos)


class Backdrop(Surface):
    def __init__(self, host, monitor, g):
        super().__init__(host, "backdrop", g.x, g.y, g.width, g.height, monitor)
        fx = host.fx
        q = QUALITY[fx["Perf"]["Quality"]]
        self.scene = scenes.make(fx["Wall"]["Style"], tuple(fx["ColorA"]), tuple(fx["ColorB"]), q["particles"])
        real = g.height * self.get_scale_factor()
        self.k = min(real, q["lines"]) / g.height if self.scene.animated else real / g.height
        self.buffer = cairo.ImageSurface(cairo.FORMAT_RGB24, max(1, math.ceil(g.width * self.k)), max(1, math.ceil(g.height * self.k)))
        self.render(3.0)
        self.connect("draw", self.paint)

    def render(self, t):
        cr = cairo.Context(self.buffer)
        cr.scale(self.k, self.k)
        self.scene.draw(cr, self.box[0], self.box[1], t)
        self.buffer.flush()

    def paint(self, _w, cr):
        see = self.host.composited()
        if see:
            clear(cr)
        cr.scale(1 / self.k, 1 / self.k)
        cr.set_source_surface(self.buffer, 0, 0)
        cr.get_source().set_filter(cairo.FILTER_BILINEAR)
        cr.paint_with_alpha(self.host.fx["Wall"]["Opacity"] if see else 1)
        return True


class Overlay(Surface):
    def __init__(self, host, monitor, g):
        super().__init__(host, "overlay", g.x, g.y, g.width, g.height, monitor)
        self.connect("draw", self.paint)

    def paint(self, _w, cr):
        clear(cr)
        fx, (w, h) = self.host.fx, self.box
        effects.draw_filters(cr, fx, w, h)
        effects.draw_edge(cr, fx, w, h, self.host.clock())
        if self.host.particles.items:
            self.host.particles.draw(cr, *self.pos)
        return True

    def dirty_edge(self):
        w, h = self.box
        d = math.ceil(effects.edge_depth(self.host.fx["Edge"], w, h))
        if d * 2 >= min(w, h):
            self.queue_draw()
            return
        for area in ((0, 0, w, d), (0, h - d, w, d), (0, d, d, h - 2 * d), (w - d, d, d, h - 2 * d)):
            self.queue_draw_area(*area)


class Card(Surface):
    def __init__(self, host, item):
        self.w = widgets.Widget(item, host.readings, host.prefs["Clock24"])
        w, h = self.w.size
        x, y = host.on_screen(item["X"], item["Y"], w, h)
        super().__init__(host, "widget", x, y, w, h, host.monitor_at(x, y)[0] if host.layer else None)
        self.key, self.press, self.moved = host.card_key(item), None, False
        self.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK | Gdk.EventMask.POINTER_MOTION_MASK)
        self.connect("draw", self.paint)
        self.connect("button-press-event", self.down)
        self.connect("motion-notify-event", self.motion)
        self.connect("button-release-event", self.up)

    def paint(self, _w, cr):
        if self.host.composited():
            clear(cr)
        self.w.draw(cr, self.host.fx, dt.datetime.now().astimezone(), time.monotonic())
        return True

    def down(self, _w, e):
        if e.button == 1:
            self.press, self.moved = (e.x, e.y, e.x_root, e.y_root, self.pos), False
        return True

    def motion(self, _w, e):
        if not self.press:
            return False
        px, py, rx, ry, start = self.press
        # On Wayland only the position inside the card is known; it moves along with the card.
        dx, dy = (self.pos[0] - start[0] + e.x - px, self.pos[1] - start[1] + e.y - py) if self.host.layer else (e.x_root - rx, e.y_root - ry)
        if self.moved or abs(dx) + abs(dy) > 6:
            self.moved = True
            self.place(*self.host.on_screen(start[0] + dx, start[1] + dy, *self.box, same=self if self.host.layer else None))
        return True

    def up(self, _w, e):
        if self.press and e.button == 1:
            if self.moved:
                self.w.item["X"], self.w.item["Y"] = float(self.pos[0]), float(self.pos[1])
                self.host.save()
            elif self.w.click(e.x, e.y, time.monotonic()):
                self.host.save()
                self.queue_draw()
            self.press = None
        return True


class Host:
    """Keeps the windows in step with the settings. sync() may be called at any time."""

    def __init__(self, core, mode, layer, caps, save, alert):
        self.core, self.mode, self.layer, self.caps, self.save, self.alert = core, mode, layer, caps, save, alert
        self.display = Gdk.Display.get_default()
        self.particles, self.readings = effects.Particles(), sysinfo.Readings()
        self.backdrops, self.overlays, self.cards = [], [], {}
        self.wall_key = self.over_key = None
        self.paused, self.saving = False, False
        self.pointer, self.pressed, self.last = None, False, time.monotonic()
        self.timers, self.again = {}, None
        screen = Gdk.Screen.get_default()
        screen.connect("monitors-changed", lambda *_: self.rebuild())
        screen.connect("size-changed", lambda *_: self.rebuild())
        screen.connect("composited-changed", lambda *_: self.rebuild())
        self.timers["power"] = GLib.timeout_add_seconds(30, self.power)
        self.power()

    @property
    def fx(self):
        return self.core.fx

    @property
    def prefs(self):
        return self.core.prefs

    def clock(self):
        return time.monotonic() % 100000

    def composited(self):
        return bool(self.layer) or Gdk.Screen.get_default().is_composited()

    def monitors(self):
        m = [self.display.get_monitor(i) for i in range(self.display.get_n_monitors())]
        return [(x, x.get_geometry()) for x in m if x and x.get_geometry().width > 0]

    def monitor_at(self, x, y):
        every = self.monitors()
        for m, g in every:
            if g.x <= x < g.x + g.width and g.y <= y < g.y + g.height:
                return m, g
        return every[0] if every else (None, Gdk.Rectangle())

    def on_screen(self, x, y, w, h, same=None):
        """Keeps a card fully on a screen that is there, also after one was unplugged."""
        g = self.monitor_at(*(same.pos if same else (x + w / 2, y + h / 2)))[1]
        return max(g.x, min(x, g.x + g.width - w)), max(g.y, min(y, g.y + g.height - h))

    def picture_size(self):
        """Wallpaper size: the largest screen, in real pixels."""
        sizes = [(g.width * m.get_scale_factor(), g.height * m.get_scale_factor()) for m, g in self.monitors()] or [(1920, 1080)]
        return max(sizes, key=lambda s: s[0] * s[1])

    def power(self):
        b = sysinfo.battery()
        self.saving = bool(b and not b[1])
        return True

    def period(self):
        hz = QUALITY[self.fx["Perf"]["Quality"]]["hz"]
        return 1000 / (min(hz, 15) if self.saving and self.fx["Perf"]["BatterySaver"] else hz)

    # ---------- keeping windows in step ----------

    def rebuild(self):
        """Screens or compositing changed: make everything again, once things have calmed down."""
        if self.again:
            GLib.source_remove(self.again)

        def go():
            self.again = None
            self.clear()
            self.sync()
            return False
        self.again = GLib.timeout_add(500, go)

    def clear(self):
        for w in self.backdrops + self.overlays + list(self.cards.values()):
            w.destroy()
        self.backdrops, self.overlays, self.cards, self.wall_key, self.over_key = [], [], {}, None, None

    def sync(self):
        fx = self.fx
        on = fx["Master"] and not self.paused and self.prefs["AgeOK"]
        # backdrop
        style = fx["Wall"]["Style"] if on and self.caps("backdrop") is None else "Off"
        key = None if style == "Off" else (style, tuple(fx["ColorA"]), tuple(fx["ColorB"]), fx["Perf"]["Quality"])
        if key != self.wall_key:
            old, self.wall_key = self.backdrops, key
            self.backdrops = [Backdrop(self, m, g) for m, g in self.monitors()] if key else []
            for w in self.backdrops:
                w.show()
            for w in old:
                w.destroy()
        for w in self.backdrops:
            w.queue_draw()
        # overlay
        edge = on and self.caps("edge") is None and fx["Edge"]["Style"] != "Off"
        filters = on and self.caps("filters") is None and effects.filters_on(fx)
        pointer = on and self.caps("trails") is None and (fx["Trail"]["Style"] != "Off" or fx["Click"]["Style"] != "Off")
        want = bool(edge or filters or pointer)
        if want != bool(self.overlays):
            for w in self.overlays:
                w.destroy()
            self.overlays = [Overlay(self, m, g) for m, g in self.monitors()] if want else []
            for w in self.overlays:
                w.show()
        for w in self.overlays:
            w.queue_draw()
        # widgets
        items = [] if self.prefs["WidgetsHidden"] or self.paused or not self.prefs["AgeOK"] or self.caps("widgets") is not None else self.prefs["Widgets"]
        keep = {i["Id"]: i for i in items}
        for wid in list(self.cards):
            c = self.cards[wid]
            if wid not in keep or c.key != self.card_key(keep[wid]):
                self.cards.pop(wid).destroy()
        for wid, item in keep.items():
            if wid not in self.cards:
                self.cards[wid] = Card(self, item)
                self.cards[wid].show()
            self.cards[wid].w.item, self.cards[wid].w.clock24 = item, self.prefs["Clock24"]
            self.cards[wid].queue_draw()
        self.run("wall", bool(self.backdrops) and self.backdrops[0].scene.animated, self.tick_wall)
        self.run("over", edge or pointer, self.tick_over)
        self.run("cards", bool(self.cards), self.tick_cards)

    @staticmethod
    def card_key(item):
        return item["Kind"], item["Size"]

    # ---------- animation ----------

    def run(self, name, on, tick):
        if on and name not in self.timers:
            self.timers[name] = GLib.timeout_add(1, self._go, name, tick)
        elif not on and name in self.timers:
            GLib.source_remove(self.timers.pop(name))

    def _go(self, name, tick):
        began = time.monotonic()
        wait = tick()
        cost = (time.monotonic() - began) * 1000
        # Never use more than about half of one processor core: a slow computer gets fewer frames, not a busy desktop.
        self.timers[name] = GLib.timeout_add(int(max(4, wait - cost, cost)), self._go, name, tick)
        return False

    def tick_wall(self):
        t = self.clock() * self.fx["Wall"]["Speed"]
        for w in self.backdrops:
            w.render(t)
            w.queue_draw()
        return self.period()

    def tick_over(self):
        now = time.monotonic()
        step, self.last = min(0.1, now - self.last), now
        fx = self.fx
        before = [list(self.particles.boxes(*w.pos)) for w in self.overlays]
        if self.caps("trails") is None and (fx["Trail"]["Style"] != "Off" or fx["Click"]["Style"] != "Off"):
            self.follow(now)
        self.particles.step(step)
        for w, old in zip(self.overlays, before):
            if fx["Edge"]["Style"] != "Off":
                w.dirty_edge()
            for b in old + list(self.particles.boxes(*w.pos)):
                w.queue_draw_area(*b)
        busy = self.particles.items or fx["Edge"]["Style"] != "Off"
        return self.period() if busy else 16

    def follow(self, now):
        """X11 only: where the pointer is, and whether its main button has just gone down."""
        device = self.display.get_default_seat().get_pointer()
        _win, x, y, mask = Gdk.get_default_root_window().get_device_position(device)
        fx, was = self.fx, self.pointer
        if was and (x, y) != was and fx["Trail"]["Style"] != "Off":
            n = min(12, max(1, int(math.hypot(x - was[0], y - was[1]) / 7)))
            for i in range(1, n + 1):
                self.particles.trail(fx, was[0] + (x - was[0]) * i / n, was[1] + (y - was[1]) * i / n, now)
        down = bool(mask & Gdk.ModifierType.BUTTON1_MASK)
        if down and not self.pressed and fx["Click"]["Style"] != "Off":
            self.particles.click(fx, x, y, QUALITY[fx["Perf"]["Quality"]]["particles"])
        self.pointer, self.pressed = (x, y), down

    def tick_cards(self):
        mono = time.monotonic()
        kinds = {c.w.item["Kind"] for c in self.cards.values()}
        full = mono - getattr(self, "sampled", 0) >= 0.95
        if full:
            self.sampled = mono
            self.readings.sample(kinds)
        for c in self.cards.values():
            if c.w.finished(mono):
                self.alert("Focus time is over", "Time for a break.")
            if full or c.w.item["Kind"] == "Dial" or (c.w.item["Kind"] == "Stopwatch" and c.w.running is not None):
                c.queue_draw()
        return 100 if kinds & widgets.FAST else 1000
