#!/usr/bin/env python3
"""Starts the real app on a virtual screen and checks that it works. For Linux, in CI or by hand:

    xvfb-run -s "-screen 0 1280x800x24" dbus-run-session python3 Linux/tests/display_check.py x11 PICTURES
    dbus-run-session python3 Linux/tests/display_check.py wayland PICTURES

It uses a throwaway home folder and settings file, so it never touches your own."""
import json
import os
import signal
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
LINUX = os.path.dirname(HERE)
APP = os.path.join(LINUX, "bin", "tweakaroo")
BG, MINE = "org.gnome.desktop.background", "file:///my/own/picture.jpg"
WIDGETS = ["Clock", "Dial", "Month", "Quote", "Todo", "ThisPC", "Notes", "Focus"]

ROOT = """import sys, gi
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk
w = Gdk.get_default_root_window()
Gdk.pixbuf_get_from_window(w, 0, 0, w.get_width(), w.get_height()).savev(sys.argv[1], "png", [], [])
"""
UNDER = """
import gi, sys
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, Gtk
w = Gtk.Window(title="Underneath")
w.set_default_size(260, 160)
w.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)
w.connect("button-press-event", lambda *_: open(sys.argv[1], "w").write("clicked") and None)
w.show_all()
Gtk.main()
"""


class Check:
    def __init__(self, kind, pictures):
        self.kind, self.pictures, self.procs, self.logs = kind, os.path.abspath(pictures), [], []
        os.makedirs(self.pictures, exist_ok=True)
        self.home = tempfile.mkdtemp(prefix="tweakaroo-check-")
        for d in ("run", "config", "data", "cache"):
            os.mkdir(os.path.join(self.home, d), 0o700)
        env = {k: v for k, v in os.environ.items() if not k.startswith(("WAYLAND_", "XDG_", "GTK_", "GDK_", "TWEAKAROO_"))}
        env.update(HOME=self.home, XDG_CONFIG_HOME=self.home + "/config", XDG_DATA_HOME=self.home + "/data", XDG_CACHE_HOME=self.home + "/cache",
                   XDG_RUNTIME_DIR=self.home + "/run", GSETTINGS_BACKEND="keyfile", NO_AT_BRIDGE="1",
                   XDG_CURRENT_DESKTOP="GNOME" if kind == "x11" else "sway")
        self.env = env

    # ---------- small tools ----------

    def start(self, *args, **extra):
        log = open(os.path.join(self.home, "log-%d.txt" % len(self.logs)), "w+")
        p = subprocess.Popen(list(args), env=dict(self.env, **extra), stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)
        self.procs.append(p)
        self.logs.append((args, log))
        return p

    def out(self, *args, **extra):
        p = subprocess.run(list(args), env=dict(self.env, **extra), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           universal_newlines=True, timeout=30)
        return p.returncode, p.stdout.strip(), p.stderr.strip()

    def ok(self, good, what):
        print(("ok    " if good else "FAIL  ") + what, flush=True)
        if not good:
            raise AssertionError(what)

    def until(self, test, what, seconds=20):
        end = time.time() + seconds
        while time.time() < end:
            if test():
                break
            time.sleep(0.2)
        self.ok(test(), what)

    def windows(self, name):
        return self.out("xdotool", "search", "--onlyvisible", "--name", "^%s$" % name)[1].split()

    def shot(self, name):
        path = os.path.join(self.pictures, name + ".png")
        code, _, err = self.out(*(["import", "-window", "root", path] if self.kind == "x11" else ["grim", path]))
        self.ok(code == 0, "picture %s %s" % (name, err))
        return path

    def setting(self):
        return self.out("gsettings", "get", BG, "picture-uri")[1].strip("'")

    def save(self, fx, prefs):
        sys.path.insert(0, LINUX)
        from tweakaroo import store
        s = store.Store(self.home + "/config/tweakaroo")
        s.fx, s.prefs = store.clean_fx(fx), store.merged(store.DEFAULT_PREFS, prefs)
        s.prefs["Widgets"] = store.clean_widgets(prefs.get("Widgets", []))
        s.save()

    def look(self):
        cards, x = [], 30
        for i, kind in enumerate(WIDGETS):
            if i == 4:
                x = 30
            cards.append({"Kind": kind, "Id": "w%d" % i, "Size": "Small", "X": x, "Y": 50 if i < 4 else 560,
                          "Text": "Water the plants", "List": [["Tea", True], ["Walk", False]]})
            x += 190
        self.save({"Wall": {"Style": "SynthGrid"}, "Edge": {"Style": "Rainbow", "Width": 10}, "Trail": {"Style": "Sparkle"}, "Click": {"Style": "Burst"}},
                  {"AgeOK": True, "Widgets": cards})

    # ---------- pictures ----------

    @staticmethod
    def pixels(path, x, y, w, h):
        from gi.repository import GdkPixbuf
        p = GdkPixbuf.Pixbuf.new_from_file(path).new_subpixbuf(x, y, w, h)
        raw, row, n = p.get_pixels(), p.get_rowstride(), p.get_n_channels()
        return [tuple(raw[j * row + i * n:j * row + i * n + 3]) for j in range(0, h, 2) for i in range(0, w, 2)]

    def colours(self, path, *area):
        return len(set(self.pixels(path, *area)))

    def changed(self, a, b, *area):
        pa, pb = self.pixels(a, *area), self.pixels(b, *area)
        return sum(max(abs(m - n) for m, n in zip(p, q)) > 12 for p, q in zip(pa, pb)) / len(pa)

    def drawn(self, empty):
        """The three kinds of window are really on the screen, and moving."""
        one = self.shot("effects-and-widgets")
        time.sleep(1.5)
        two = self.shot("effects-and-widgets-later")
        self.ok(self.changed(empty, one, 200, 300, 800, 200) > 0.5, "the animated desktop covers the screen")
        self.ok(self.changed(one, two, 0, 250, 1280, 300) > 0.002, "the animated desktop moves")
        self.ok(self.changed(one, two, 300, 0, 600, 6) > 0.3, "the edge light is drawn and moves")
        for i in range(4):
            self.ok(self.changed(empty, one, 50 + i * 190, 70, 120, 120) > 0.3 and self.colours(one, 50 + i * 190, 70, 120, 120) > 8,
                    "the %s widget is drawn" % WIDGETS[i])

    def page_drawn(self, page):
        """A settings page is really on the screen. If it is late, says what three ways of looking saw, so a fault in the
        app can be told from one in the picture tool or in the test screen's compositor."""
        name, area, start = "panel-" + page.lower(), (200, 60, 600, 400), time.time()
        late = False
        while True:
            seen = self.colours(self.shot(name), *area)
            if seen > 20 or time.time() - start > 10:
                break
            if not late:
                late = True
                own, root = self.pictures + "/own.png", self.pictures + "/root.png"
                self.out("import", "-window", self.windows("Tweakaroo")[0], own)
                self.out("/usr/bin/python3", "-c", ROOT, root)
                os.replace(self.pictures + "/" + name + ".png", self.pictures + "/" + name + "-late.png")
                for what, path in (("the window by itself", own), ("the whole screen, read by GTK", root)):
                    if os.path.exists(path):
                        print("      late: %s has %d colours, the picture tool saw %d" % (what, self.colours(path, *area), seen), flush=True)
                        os.replace(path, self.pictures + "/" + name + "-late-" + os.path.basename(path))
            time.sleep(0.5)
        self.ok(seen > 20, "the %s page is drawn (%d colours, %.1f seconds)" % (page, seen, time.time() - start))

    # ---------- the checks ----------

    def x11(self):
        self.start("openbox")
        self.start("picom", "--config", "/dev/null", "--backend", "xrender")
        self.out("gsettings", "set", BG, "picture-uri", MINE)
        self.ok(self.setting() == MINE, "a pretend wallpaper setting is in place")
        time.sleep(2)
        empty = self.shot("empty")

        app = self.start(APP)
        self.until(lambda: self.windows("Tweakaroo"), "the panel opens")
        time.sleep(1.5)
        self.ok(self.colours(self.shot("age-question"), 200, 100, 880, 600) > 8, "the age question is drawn")
        self.ok(not self.windows("Tweakaroo .*") and self.setting() == MINE, "nothing starts before the age question is answered")
        self.out(APP, "--quit")
        self.until(lambda: app.poll() == 0, "the app quits cleanly")

        self.save({}, {"AgeOK": True})
        app = self.start(APP, "--theme", "arcade", "--page", "Themes")
        self.until(lambda: self.windows("Tweakaroo"), "the panel opens again")
        self.until(lambda: self.setting() != MINE, "the theme changes the wallpaper setting")
        path = self.setting()[len("file://"):]
        self.ok(open(path, "rb").read(4) == b"\x89PNG", "the wallpaper picture exists")
        time.sleep(2)
        self.ok(self.colours(self.shot("panel-themes"), 300, 200, 700, 400) > 200, "the themes page is drawn")
        for page in ("Home", "Desktop", "Effects", "Widgets", "System"):
            self.out(APP, "--page", page)
            time.sleep(1)
            self.page_drawn(page)
        app.send_signal(signal.SIGKILL)
        app.wait()
        self.ok(self.setting() != MINE, "after the app is killed, its wallpaper is still set")
        code, out, err = self.out(APP, "--restore", DISPLAY="")
        self.ok(code == 0 and self.setting() == MINE, "restore after a crash, without a screen: %s %s" % (out, err))

        self.look()
        app = self.start(APP, "--background")
        self.until(lambda: len(self.windows("Tweakaroo widget")) == len(WIDGETS), "%d widgets open" % len(WIDGETS))
        self.ok(self.windows("Tweakaroo backdrop"), "the animated desktop opens")
        time.sleep(1.5)
        self.drawn(empty)

        note = self.home + "/clicked"
        self.start("/usr/bin/python3", "-c", UNDER, note)
        self.until(lambda: self.windows("Underneath"), "another window opens")
        win = self.windows("Underneath")[0]
        self.out("xdotool", "windowmove", "--sync", win, "500", "320")
        time.sleep(0.5)
        self.out("xdotool", "mousemove", "400", "300", "mousemove", "620", "420", "click", "1")
        self.shot("click-and-trail")
        self.until(lambda: os.path.exists(note), "a click goes through the overlay to the window underneath", 5)

        before = self.saved("w0")
        for step in (["mousemove", "110", "130", "mousedown", "1"], ["mousemove", "140", "170"], ["mousemove", "190", "250"], ["mouseup", "1"]):
            self.out("xdotool", *step)
            time.sleep(0.2)
        self.until(lambda: self.saved("w0") != before, "a widget can be dragged, and its place is saved: %s" % (before,), 5)

        self.out(APP, "--theme", "arcade", "--background")
        self.until(lambda: self.setting() != MINE, "a second start hands its theme to the running app")
        code, out, _ = self.out(APP, "--restore")
        self.ok(code == 0 and self.setting() == MINE, "restore through the running app: " + out)
        self.until(lambda: not self.windows("Tweakaroo .*"), "restore takes every effect and widget away")
        self.until(lambda: app.poll() == 0, "with nothing left to show, the app ends by itself")
        self.ok(self.changed(empty, self.shot("restored"), 0, 0, 1280, 250) < 0.05, "the screen is as it was")

    def saved(self, wid):
        with open(self.home + "/config/tweakaroo/prefs.json") as f:
            return [(w["X"], w["Y"]) for w in json.load(f)["Widgets"] if w["Id"] == wid][0]

    def wayland(self):
        conf = self.home + "/sway.conf"
        with open(conf, "w") as f:
            f.write("output HEADLESS-1 resolution 1280x800\nxwayland disable\n")
        self.start("sway", "-c", conf, WLR_BACKENDS="headless", WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1")
        found = []

        def socket():
            found[:] = [f for f in os.listdir(self.home + "/run") if f.startswith("wayland-") and not f.endswith(".lock")]
            return found
        self.until(socket, "a Wayland desktop starts")
        self.env.update(WAYLAND_DISPLAY=found[0], XDG_SESSION_TYPE="wayland")
        self.env.pop("DISPLAY", None)
        time.sleep(1)
        empty = self.shot("wayland-empty")
        self.look()
        app = self.start(APP, "--background")
        time.sleep(4)
        self.ok(app.poll() is None, "the app runs on Wayland")
        one = self.shot("wayland-effects-and-widgets")
        self.ok(self.changed(empty, one, 200, 300, 800, 200) > 0.5, "the animated desktop is drawn on Wayland")
        self.ok(self.changed(empty, one, 50, 70, 120, 120) > 0.3, "a widget is drawn on Wayland")
        code, out, _ = self.out(APP, "--check")
        print(out)
        self.ok(code == 0 and "pointer" in out, "pointer effects are honestly marked unavailable")
        self.out(APP, "--page", "System")
        time.sleep(2)
        self.shot("wayland-panel")
        self.ok(self.out(APP, "--restore")[0] == 0, "restore on Wayland")
        self.out(APP, "--quit")
        self.until(lambda: app.poll() == 0, "the app quits cleanly")

    def run(self):
        good = False
        try:
            getattr(self, self.kind)()
            for args, log in self.logs:
                if args[0] == APP:
                    log.seek(0)
                    self.ok("Traceback" not in log.read(), "no errors in the log of %s" % " ".join(args[1:] or ["start"]))
            good = True
        except AssertionError:
            try:
                self.shot(self.kind + "-failure")
            except (AssertionError, OSError, subprocess.SubprocessError):
                pass
        finally:
            for p in reversed(self.procs):
                if p.poll() is None:
                    p.kill()
            if not good:
                for args, log in self.logs:
                    log.seek(0)
                    print("--- %s\n%s" % (" ".join(args)[:80], log.read()[-4000:]))
        print("All good." if good else "Something failed.")
        return 0 if good else 1


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("x11", "wayland") or not sys.platform.startswith("linux"):
        sys.exit(__doc__)
    sys.exit(Check(sys.argv[1], sys.argv[2]).run())
