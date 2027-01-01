"""Runs the panel and desktop-window code against a pretend GTK, so slips in it are found on any computer.
Whether it looks and works right is checked on a real (virtual) screen by display_check.py."""
import os
import shutil
import sys
import tempfile
import types
import unittest
from unittest import mock

from tests import test_drawing  # noqa: F401  (puts the pretend cairo in place when there is no real one)
from tests.fakedesktop import Files

cairo = sys.modules["cairo"]


class Thing:
    """Any GTK object: every method exists, remembers its signal handlers and gives back something harmless."""
    made = []

    def __init__(self, *a, **k):
        self.handlers, self.child, self.active, self.ids = {}, None, False, []
        Thing.made.append(self)

    def connect(self, name, f, *a):
        self.handlers[name] = f

    def get_child(self):
        return None

    def set_active(self, v):
        self.active = v

    def get_active(self):
        return self.active

    def append(self, id_, name=None):       # the rows of a drop-down list
        self.ids.append(id_)

    def get_active_id(self):
        return self.active if self.active in self.ids else self.ids[0]

    set_active_id = set_active

    def get_scale_factor(self):
        return 1

    def __getattr__(self, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return ANY


ANY = mock.MagicMock()      # one for all: making them is slow


class Names(types.ModuleType):
    def __getattr__(self, name):
        if name.startswith("__"):
            raise AttributeError(name)
        made = type(name, (Thing,), {}) if name[0].isupper() and name not in self.plain else mock.MagicMock()
        setattr(self, name, made)
        return made


def fake_gi():
    gi, repo = types.ModuleType("gi"), types.ModuleType("gi.repository")
    gi.repository, gi.require_version, gi.require_foreign = repo, mock.MagicMock(), mock.MagicMock()
    for n, plain in (("Gtk", "Align Orientation PolicyType StyleContext STYLE_PROVIDER_PRIORITY_APPLICATION WrapMode ShadowType SelectionMode MessageType "
                      "ButtonsType ResponseType PositionType Scale WindowType"),
                     ("Gdk", "Display Screen EventMask ModifierType WindowTypeHint"), ("GLib", "PRIORITY_DEFAULT"), ("Pango", "WrapMode")):
        m = Names(n)
        m.plain = plain.split()
        setattr(repo, n, m)
    repo.Gtk.Scale.new_with_range = lambda *a: Thing()
    return {"gi": gi, "gi.repository": repo}


class Windows(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)
        for p in (mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": self.dir, "XDG_DATA_HOME": self.dir, "HOME": self.dir}), mock.patch.dict(sys.modules, fake_gi())):
            p.start()
            self.addCleanup(p.stop)
        for m in ("host", "panel"):
            sys.modules.pop("tweakaroo." + m, None)
        from tweakaroo import backends, core, detect, host, panel, store
        self.store, self.panel_module = store, panel
        Thing.made = []
        self.core = core.Core(backends.Desktop("gnome", {"gsettings": Files(self.dir + "/d.json")}), paint=lambda path, *a: open(path, "w").close())
        self.core.prefs.update(AgeOK=True, Widgets=store.clean_widgets([{"Kind": k, "Id": k} for k in ("Clock", "Notes", "Todo", "Countdown", "WorldClock", "Focus")]))
        self.reasons = detect.capabilities({"XDG_CURRENT_DESKTOP": "GNOME"}, "x11", True, True, True, True, True)
        area = types.SimpleNamespace(x=0, y=0, width=800, height=600)
        mon = types.SimpleNamespace(get_geometry=lambda: area, get_scale_factor=lambda: 1)
        host.Gdk.Display.get_default.return_value = mock.MagicMock(get_n_monitors=lambda: 1, get_monitor=lambda i: mon)
        host.Gdk.get_default_root_window.return_value.get_device_position.side_effect = [(None, 5 * i, 9 * i, 1) for i in range(1, 99)]
        host.Gdk.ModifierType.BUTTON1_MASK = 1
        self.timers = []
        host.GLib.timeout_add.side_effect = lambda ms, f, *a: self.timers.append((f, a)) or len(self.timers)
        self.host = host.Host(self.core, "x11", None, self.caps, mock.MagicMock(), mock.MagicMock())
        self.app = mock.MagicMock(core=self.core, host=self.host, caps=self.caps, env={}, mode="x11")
        self.app.changed = self.host.sync

    def caps(self, k):
        return self.reasons[k]

    def test_desktop_windows(self):
        self.core.fx.update(self.store.clean_fx({"Wall": {"Style": "Aurora"}, "Edge": {"Style": "Chase"}, "Trail": {"Style": "Comet"}, "Click": {"Style": "Burst"}}))
        h = self.host
        h.sync()
        self.assertEqual((len(h.backdrops), len(h.overlays), len(h.cards)), (1, 1, 6))
        for f, a in list(self.timers) * 3:
            f(*a)
        self.assertTrue(h.particles.items)
        for w in h.backdrops + h.overlays + list(h.cards.values()):
            w.handlers["draw"](w, cairo.Context(cairo.ImageSurface(cairo.FORMAT_ARGB32, 800, 600)))
        c, e = h.cards["Clock"], lambda x, y: types.SimpleNamespace(button=1, x=x, y=y, x_root=x, y_root=y)
        start = c.pos
        c.down(c, e(10, 10)), c.motion(c, e(60, 90)), c.up(c, e(60, 90))
        self.assertEqual((c.w.item["X"], c.w.item["Y"]), (start[0] + 50, start[1] + 80))
        c.down(c, e(0, 0)), c.motion(c, e(5000, 5000)), c.up(c, e(5000, 5000))
        self.assertLessEqual(c.pos[0] + c.box[0], 800)
        self.reasons["edge"] = self.reasons["filters"] = self.reasons["trails"] = "no compositing"
        h.sync()
        self.assertEqual(h.overlays, [])
        self.core.restore_everything()
        h.sync()
        self.assertEqual((h.backdrops, h.cards), ([], {}))

    def test_clicks_go_through_once_the_window_is_on_the_screen(self):
        """Openbox 3.6.1 misses an empty input area that was set before the window was shown."""
        self.core.fx.update(self.store.clean_fx({"Wall": {"Style": "Aurora"}, "Edge": {"Style": "Chase"}}))
        self.host.sync()
        for w in self.host.backdrops + self.host.overlays:
            for moment in ("realize", "map-event"):
                w.input_shape_combine_region = mock.MagicMock()
                with mock.patch.object(cairo, "Region", create=True) as empty:
                    w.handlers[moment](w)
                w.input_shape_combine_region.assert_called_once_with(empty.return_value)
                empty.assert_called_once_with()
        for w in self.host.cards.values():
            w.input_shape_combine_region = mock.MagicMock()
            w.handlers["map-event"](w)
            w.input_shape_combine_region.assert_not_called()

    def test_nothing_before_the_age_question(self):
        self.core.prefs["AgeOK"] = False
        self.core.fx["Wall"]["Style"] = "Aurora"
        self.host.sync()
        self.assertEqual((self.host.backdrops, self.host.overlays, self.host.cards), ([], [], {}))
        self.panel_module.Panel(self.app).accept_age()
        self.assertTrue(self.core.prefs["AgeOK"] and self.host.backdrops)

    def test_every_control(self):
        """Builds every page, then uses every control on it once."""
        self.app.changed = mock.MagicMock()     # redrawing the desktop after each click is tested above
        for blocked in (False, True):
            if blocked:
                self.reasons = {k: "not here" for k in self.reasons}
            self.host.paused = blocked
            p = self.panel_module.Panel(self.app)
            used = 0
            for w in list(Thing.made):
                for name, f in list(w.handlers.items()):
                    if name in ("clicked", "toggled", "changed", "color-set"):
                        w.get_value = lambda: 1.0
                        w.get_text = lambda *a: "text"
                        w.get_rgba = lambda: types.SimpleNamespace(red=1.0, green=0.5, blue=0.0)
                        f(w)
                        used += 1
            self.assertGreater(used, 80)
            p.fill()
        self.core.store.save()
        self.assertFalse(self.core.store.error)


if __name__ == "__main__":
    unittest.main()
