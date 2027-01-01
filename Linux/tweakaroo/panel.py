"""The control panel."""
import uuid

import cairo
from gi.repository import Gdk, GLib, Gtk, Pango

from . import __version__, core, detect, effects, scenes, store, widgets

CSS = b"""
.tw-title { font-size: 20px; font-weight: bold; }
.tw-head { font-weight: bold; }
.tw-note { background: alpha(@theme_selected_bg_color, 0.14); border-radius: 8px; padding: 10px; }
"""
# The same words as the Mac and Windows versions.
AGE_STATEMENT = "Tweakaroo is made for adults. It is intended for people 18 and older and is not directed at children."
AGE_RULE = "You must be at least 18 years old to use the App. By using it, you confirm that you are."
PAGES = ["Home", "Themes", "Desktop", "Effects", "Widgets", "System"]
ZONES = ["Africa/Cairo", "Africa/Johannesburg", "Africa/Lagos", "America/Chicago", "America/Denver", "America/Los_Angeles", "America/Mexico_City",
         "America/New_York", "America/Sao_Paulo", "Asia/Dubai", "Asia/Hong_Kong", "Asia/Kolkata", "Asia/Seoul", "Asia/Shanghai", "Asia/Singapore",
         "Asia/Tokyo", "Australia/Sydney", "Europe/Berlin", "Europe/London", "Europe/Madrid", "Europe/Paris", "Pacific/Auckland", "UTC"]


def label(s, css=None, dim=False):
    w = Gtk.Label(label=s, xalign=0)
    w.set_line_wrap(True)
    w.set_line_wrap_mode(Pango.WrapMode.WORD_CHAR)
    w.set_max_width_chars(70)
    for c in ([css] if css else []) + (["dim-label"] if dim else []):
        w.get_style_context().add_class(c)
    return w


def button(s, work, css=None):
    b = Gtk.Button(label=s)
    b.connect("clicked", lambda *_: work())
    b.set_halign(Gtk.Align.START)
    if css:
        b.get_style_context().add_class(css)
    return b


def box(*children, vertical=True, gap=8):
    b = Gtk.Box(orientation=Gtk.Orientation.VERTICAL if vertical else Gtk.Orientation.HORIZONTAL, spacing=gap)
    for c in children:
        b.pack_start(c, False, False, 0)
    return b


class Panel(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Tweakaroo")
        self.app, self.core, self.filling, self.thumbs = app, app.core, False, {}
        self.set_default_size(880, 620)
        self.set_icon_name("local.tweakaroo.Tweakaroo")
        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.build()

    def build(self):
        old = self.get_child()
        if old:
            old.destroy()
        if not self.core.prefs["AgeOK"]:
            self.add(self.age_gate())
            self.show_all()
            return
        self.stack = Gtk.Stack()
        self.stack.set_hexpand(True)
        for name in PAGES:
            scroll = Gtk.ScrolledWindow()
            scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
            self.stack.add_titled(scroll, name, name)
        side = Gtk.StackSidebar()
        side.set_stack(self.stack)
        side.set_size_request(150, -1)
        self.status = label("", dim=True)
        self.status.set_margin_start(16)
        self.status.set_margin_bottom(8)
        self.status.set_margin_top(4)
        right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        right.pack_start(self.stack, True, True, 0)
        right.pack_start(self.status, False, False, 0)
        row = Gtk.Box()
        row.pack_start(side, False, False, 0)
        row.pack_start(Gtk.Separator(orientation=Gtk.Orientation.VERTICAL), False, False, 0)
        row.pack_start(right, True, True, 0)
        self.add(row)
        self.fill()
        self.show_all()

    def fill(self, *names):
        """Makes the named pages again from the settings (all of them when none is named)."""
        if not self.core.prefs["AgeOK"]:
            return
        self.filling = True
        for name in names or PAGES:
            scroll = self.stack.get_child_by_name(name)
            at = scroll.get_vadjustment().get_value()
            if scroll.get_child():
                scroll.get_child().destroy()
            page = box(gap=12)
            page.set_border_width(18)
            page.add(label(name, "tw-title"))
            getattr(self, "page_" + name.lower())(page)
            scroll.add(page)
            scroll.show_all()
            GLib.idle_add(lambda a=scroll.get_vadjustment(), v=at: a.set_value(v) and False)
        self.filling = False

    def say(self, s):
        self.status.set_text(s)

    def show_page(self, name):
        if self.core.prefs["AgeOK"] and name in PAGES:
            self.stack.set_visible_child_name(name)

    # ---------- age gate ----------

    def age_gate(self):
        page = box(gap=16)
        page.set_border_width(40)
        page.set_valign(Gtk.Align.CENTER)
        go = button("Continue", self.accept_age, "suggested-action")
        go.set_sensitive(False)
        tick = Gtk.CheckButton(label="I am 18 or older")
        tick.connect("toggled", lambda t: go.set_sensitive(t.get_active()))
        for w in (label("Welcome to Tweakaroo", "tw-title"), label(AGE_STATEMENT), label(AGE_RULE), tick,
                  box(go, button("Quit", self.app.quit_clean), vertical=False)):
            page.add(w)
        return page

    def accept_age(self):
        self.core.prefs["AgeOK"] = True
        self.app.changed()
        self.build()

    # ---------- building blocks ----------

    def part(self, page, title, *children, why=None):
        """A titled group. When the desktop cannot do it, it is greyed out and says why."""
        inner = box(*children)
        page.add(label(title, "tw-head"))
        if why:
            inner.set_sensitive(False)
            page.add(label("Not available here. " + why, dim=True))
        page.add(inner)
        return inner

    def switch(self, text, obj, key, after=None):
        w = Gtk.CheckButton(label=text)
        w.set_active(bool(obj[key]))

        def done(_):
            if not self.filling:
                obj[key] = w.get_active()
                self.app.changed()
                if after:
                    after()
        w.connect("toggled", done)
        return w

    def choice(self, text, options, now, pick):
        w = Gtk.ComboBoxText()
        for key, name in options:
            w.append(key, name)
        w.set_active_id(now)
        w.connect("changed", lambda c: None if self.filling or c.get_active_id() is None else pick(c.get_active_id()))
        name = label(text)
        name.set_size_request(120, -1)
        name.set_mnemonic_widget(w)
        return box(name, w, vertical=False)

    def set_style(self, group):
        def pick(v):
            self.core.fx[group]["Style"] = v
            self.app.changed()
        return pick

    def slider(self, text, obj, key, lo, hi, step=0.05):
        w = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, lo, hi, step)
        w.set_size_request(260, -1)
        w.set_value(obj[key])
        w.set_value_pos(Gtk.PositionType.RIGHT)

        def done(_):
            if not self.filling:
                obj[key] = w.get_value()
                self.app.changed()
        w.connect("value-changed", done)
        name = label(text)
        name.set_size_request(120, -1)
        name.set_mnemonic_widget(w)
        return box(name, w, vertical=False)

    def report(self, problems, good):
        self.say("  ".join(problems) if problems else good)

    def look(self, parts, good="Done.", still=False):
        """Changes (or puts back) the named desktop settings."""
        self.report(self.core.apply_look(parts, self.app.host.picture_size(), still), good)
        self.app.changed()
        self.fill("Home")

    # ---------- pages ----------

    def page_home(self, page):
        fx, app = self.core.fx, self.app
        if app.host.paused:
            note = box(label("Tweakaroo stopped unexpectedly just after it started last time, so effects and widgets are waiting. "
                             "Your own desktop settings are on record and can be put back.", None),
                       box(button("Turn them back on", app.resume), button("Restore everything", self.restore), vertical=False))
            note.get_style_context().add_class("tw-note")
            page.add(note)
        name = store.THEME.get(fx["Theme"], store.THEME["stock"])["name"]
        page.add(label("Theme: %s" % name))
        page.add(self.switch("Effects on", fx, "Master"))
        page.add(self.switch("Hide widgets", self.core.prefs, "WidgetsHidden"))
        page.add(label("Closing this window leaves your effects and widgets on. Open Tweakaroo again to change them.", dim=True))
        page.add(box(button("Browse themes", lambda: self.show_page("Themes")), button("Quit Tweakaroo", app.quit_clean), vertical=False))
        page.add(Gtk.Separator())
        page.add(label("Restore everything", "tw-head"))
        n = self.core.recorded()
        page.add(label("Turns off every effect, hides the widgets (your list is kept), stops starting at login, and puts back every desktop "
                       "setting Tweakaroo changed."))
        page.add(label("The record of your own settings is damaged, so Tweakaroo will not change any desktop setting." if n < 0 else
                       "No desktop settings are changed right now." if not n else
                       "%d of your own settings %s on record, ready to be put back. They stay on record if the computer or Tweakaroo stops."
                       % (n, "is" if n == 1 else "are"), dim=True))
        page.add(button("Restore everything", self.restore, "destructive-action"))

    def restore(self):
        d = Gtk.MessageDialog(transient_for=self, modal=True, message_type=Gtk.MessageType.QUESTION, buttons=Gtk.ButtonsType.NONE,
                              text="Put everything back to normal?")
        d.format_secondary_text("Effects go off, widgets are hidden, and your own desktop settings come back.")
        d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Restore everything", Gtk.ResponseType.OK)
        d.set_default_response(Gtk.ResponseType.OK)
        answer = d.run()
        d.destroy()
        if answer == Gtk.ResponseType.OK:
            self.say(self.app.restore_now())

    def thumb(self, style, a, b, w=200, h=112):
        """A small still picture of a scene, drawn once and kept."""
        key = (style, tuple(a), tuple(b))
        if key not in self.thumbs:
            s = cairo.ImageSurface(cairo.FORMAT_RGB24, w, h)
            cr = cairo.Context(s)
            cr.scale(w / 960, h / 540)
            scenes.still(cr, style, tuple(a), tuple(b), 960, 540)
            self.thumbs[key] = s
        area = Gtk.DrawingArea()
        area.set_size_request(w, h)

        def draw(_w, cr):
            cr.set_source_surface(self.thumbs[key], 0, 0)
            cr.paint()
            return True
        area.connect("draw", draw)
        return area

    def tiles(self, items, chosen, pick):
        """items: (id, name, blurb, style, a, b)"""
        flow = Gtk.FlowBox()
        flow.set_selection_mode(Gtk.SelectionMode.NONE)
        flow.set_max_children_per_line(4)
        flow.set_homogeneous(True)
        for id_, name, blurb, style, a, b in items:
            n = Gtk.Label(label=("✓ " if id_ == chosen else "") + name)
            tile = Gtk.Button()
            tile.add(box(self.thumb(style, a, b), n, gap=4))
            tile.set_tooltip_text(blurb)
            tile.get_accessible().set_name(name)
            tile.connect("clicked", lambda _b, i=id_: pick(i))
            flow.add(tile)
        return flow

    def page_themes(self, page):
        fx, prefs, why = self.core.fx, self.core.prefs, self.app.caps

        def pick(i):
            problems = self.core.use_theme(i, self.app.host.picture_size())
            self.app.changed()
            self.fill()
            self.report(problems, "%s is on." % store.THEME[i]["name"])
        wall = self.switch("Change my wallpaper to match the theme", prefs, "ThemeWallpaper", lambda: self.look(["wallpaper"]))
        accent = self.switch("Change my accent colour to match (the nearest of the desktop's own colours)", prefs, "ThemeAccent", lambda: self.look(["accent"]))
        for w, k in ((wall, "wallpaper"), (accent, "accent")):
            w.set_sensitive(why(k) is None)
            page.add(w)
            if why(k):
                page.add(label(why(k), dim=True))
        page.add(self.tiles([(t["id"], t["name"], t["blurb"], t["set"].get("Wall.Style", "Off"), t["a"], t["b"]) for t in store.THEMES], fx["Theme"], pick))

        def colour(key):
            w = Gtk.ColorButton()
            c = fx[key]
            w.set_rgba(Gdk.RGBA(c[0], c[1], c[2], 1))

            def done(_):
                v = w.get_rgba()
                fx[key] = [v.red, v.green, v.blue]
                self.look(self.core.follows() if fx["Theme"] != "stock" else [], "Colours changed.")
                self.fill("Desktop")
            w.connect("color-set", done)
            return w
        self.part(page, "Your own colours", box(label("First"), colour("ColorA"), label("Second"), colour("ColorB"), vertical=False))

    def page_desktop(self, page):
        fx, why = self.core.fx, self.app.caps

        def pick(i):
            self.set_style("Wall")(i)
            self.fill("Desktop")
        self.part(page, "Animated desktop",
                  label("Drawn in front of your wallpaper and behind your windows. Clicks pass through it. It can cover the icons on your desktop.", dim=True),
                  self.slider("Strength", fx["Wall"], "Opacity", 0.05, 1), self.slider("Speed", fx["Wall"], "Speed", 0.1, 3),
                  self.tiles([(k, n, n, k, fx["ColorA"], fx["ColorB"]) for k, n in scenes.STYLES], fx["Wall"]["Style"], pick), why=why("backdrop"))
        self.part(page, "Still wallpaper", button("Use this scene and these colours as my wallpaper", lambda: self.look(["wallpaper"], "Wallpaper changed.", True)),
                  why=why("wallpaper"))
        perf = fx["Perf"]

        def quality(v):
            perf["Quality"] = v
            self.app.changed()
        self.part(page, "Smoothness", self.choice("Quality", [(q, q) for q in store.QUALITY], perf["Quality"], quality),
                  self.switch("Fewer frames on battery", perf, "BatterySaver"))

    def page_effects(self, page):
        fx, why = self.core.fx, self.app.caps
        e, f = fx["Edge"], fx["Filter"]
        self.part(page, "Edge light", self.choice("Style", effects.EDGES, e["Style"], self.set_style("Edge")), self.slider("Width", e, "Width", 1, 30, 1),
                  self.slider("Speed", e, "Speed", 0.1, 4), self.switch("Infinity mirror", e, "Mirror"), self.slider("Mirror gap", e, "MirrorGap", 0, 4),
                  self.slider("Mirror fade", e, "MirrorFade", 0, 1), self.slider("Mirror twist", e, "MirrorTwist", 0, 2), why=why("edge"))
        self.part(page, "Screen filters", self.switch("Colour tint", f, "Tint"), self.slider("Tint strength", f, "TintStrength", 0, 0.6, 0.02),
                  self.switch("Scan lines", f, "Scanlines"), self.switch("Dark corners", f, "Vignette"),
                  self.slider("Corner strength", f, "VignetteStrength", 0, 0.95), why=why("filters"))
        self.part(page, "Pointer trail", self.choice("Style", effects.TRAILS, fx["Trail"]["Style"], self.set_style("Trail")),
                  self.slider("Size", fx["Trail"], "Size", 0.3, 3), self.slider("Length", fx["Trail"], "Life", 0.1, 2), why=why("trails"))
        self.part(page, "Click effect", self.choice("Style", effects.CLICKS, fx["Click"]["Style"], self.set_style("Click")),
                  self.slider("Size", fx["Click"], "Size", 0.3, 3), why=why("clicks"))

    def page_widgets(self, page):
        prefs, why = self.core.prefs, self.app.caps("widgets")

        def skin(v):
            self.core.fx["Skin"] = v
            self.app.changed()

        def add(kind):
            n = len(prefs["Widgets"])
            g = self.app.host.monitors()[0][1] if self.app.host.monitors() else Gdk.Rectangle()
            prefs["Widgets"].append(dict(widgets.NEW, Kind=kind, Id=uuid.uuid4().hex, Size=widgets.DEFAULT_SIZE.get(kind, "Small"), List=[],
                                         X=float(g.x + 40 + n % 4 * 190), Y=float(g.y + 60 + n // 4 % 4 * 190)))
            prefs["WidgetsHidden"] = False
            self.app.changed()
            self.fill("Widgets", "Home")
        adder = Gtk.ComboBoxText()
        for k, n in widgets.KINDS.items():
            adder.append(k, n)
        adder.set_active(0)
        self.part(page, "Add a widget", box(adder, button("Add", lambda: add(adder.get_active_id())), vertical=False),
                  label("Drag a widget on the desktop to move it. Widgets stay behind your windows.", dim=True),
                  self.choice("Look", store.SKINS, self.core.fx["Skin"], skin), self.switch("24-hour clock", prefs, "Clock24"),
                  self.switch("Hide widgets", prefs, "WidgetsHidden"), why=why)
        page.add(label("Your widgets", "tw-head"))
        if not prefs["Widgets"]:
            page.add(label("None yet.", dim=True))
        for item in prefs["Widgets"]:
            page.add(self.widget_row(item))

    def widget_row(self, item):
        def resize(v):
            item["Size"] = v
            self.app.changed()

        def remove():
            if item in self.core.prefs["Widgets"]:
                self.core.prefs["Widgets"].remove(item)
            self.app.changed()
            self.fill("Widgets")
        head = box(self.choice(widgets.KINDS[item["Kind"]], [(s, s) for s in widgets.SIZES], item["Size"], resize), button("Remove", remove), vertical=False)
        out = box(head)

        def entry(key, hint):
            e = Gtk.Entry()
            e.set_text(item[key])
            e.set_placeholder_text(hint)
            e.set_width_chars(34)

            def done(_):
                item[key] = e.get_text()
                self.app.changed()
            e.connect("changed", done)
            return e

        def lines(text, done):
            v = Gtk.TextView()
            v.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
            v.get_buffer().set_text(text)
            v.get_buffer().connect("changed", lambda b: (done(b.get_text(b.get_start_iter(), b.get_end_iter(), False)), self.app.changed()))
            s = Gtk.ScrolledWindow()
            s.set_shadow_type(Gtk.ShadowType.IN)
            s.set_size_request(-1, 90)
            s.add(v)
            return s
        kind = item["Kind"]
        if kind == "Notes":
            out.add(lines(item["Text"], lambda s: item.update(Text=s)))
        elif kind == "Todo":
            def rows(s):
                ticked = {r[0] for r in item["List"] if r[1]}
                item["List"] = [[r.strip(), r.strip() in ticked] for r in s.split("\n") if r.strip()]
            out.add(entry("Title", "Title"))
            out.add(label("One line each", dim=True))
            out.add(lines("\n".join(r[0] for r in item["List"]), rows))
        elif kind == "Countdown":
            out.add(entry("Title", "Name of the day"))
            out.add(entry("Target", "Date, like 2027-06-01 or 2027-06-01 18:30"))
        elif kind == "WorldClock":
            def zone(v):
                item["Zone"] = v
                self.app.changed()
            names = ZONES if item["Zone"] in ZONES else ZONES + [item["Zone"]]
            out.add(self.choice("Place", [(z, z.replace("_", " ")) for z in names], item["Zone"], zone))
        elif kind == "Focus":
            out.add(self.slider("Minutes", item, "Minutes", 1, 120, 1))
        return out

    def page_system(self, page):
        prefs, why, app = self.core.prefs, self.app.caps, self.app
        page.add(label("This desktop: " + core.describe(app.env, app.mode)))

        def dark(v):
            prefs["DarkStyle"] = v
            self.look(["dark"])
        self.part(page, "Dark or light apps", self.choice("App style", [(d, d) for d in core.DARK], prefs["DarkStyle"], dark), why=why("dark"))
        auto = Gtk.CheckButton(label="Start Tweakaroo when I log in")
        auto.set_active(self.core.autostart())

        def toggled(w):
            if self.filling:
                return
            try:
                self.core.set_autostart(w.get_active(), app.command)
            except OSError as e:
                self.say("That could not be changed: %s" % e.strerror)
        auto.connect("toggled", toggled)
        self.part(page, "Start", auto)
        page.add(label("What works here", "tw-head"))
        names = {"backdrop": "Animated desktop", "widgets": "Widgets", "edge": "Edge light", "filters": "Screen filters", "trails": "Pointer trails",
                 "clicks": "Click effects", "wallpaper": "Matching wallpaper", "accent": "Accent colour", "dark": "Dark or light apps"}
        for k, n in names.items():
            page.add(label("%s: %s" % (n, "works" if why(k) is None else "not available. " + why(k)), dim=why(k) is not None))
        page.add(label("In the Mac or Windows version, not on Linux", "tw-head"))
        for n, reason in detect.NOT_ON_LINUX:
            page.add(label("%s: %s" % (n, reason), dim=True))
        page.add(label("Tweakaroo %s for Linux. Free, MIT licence. It never asks for an administrator password and sends nothing anywhere." % __version__, dim=True))
