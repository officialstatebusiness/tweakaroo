"""Themes, settings files, widgets, readings and every drawing, without a screen."""
import datetime as dt
import json
import os
import random
import shutil
import sys
import tempfile
import unittest
from unittest import mock

try:
    import cairo
except ImportError:
    from tests import fakecairo as cairo
    sys.modules["cairo"] = cairo

from tweakaroo import colour, effects, scenes, store, sysinfo, widgets  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import make_themes  # noqa: E402

WIN = os.path.join(HERE, "..", "..", "Windows", "src")


def pen():
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, 400, 300)
    return s, cairo.Context(s)


def read(path):
    with open(path, encoding="utf-8-sig") as f:
        return f.read()


class Themes(unittest.TestCase):
    def test_same_themes_and_lines_as_windows(self):
        self.assertEqual(json.loads(json.dumps(make_themes.parse(read(WIN + "/Model.cs")))), store.THEMES)
        self.assertEqual(list(make_themes.parse_lines(read(WIN + "/Words.cs"))), store.LINES)
        self.assertEqual(len(store.THEMES), 28)

    def test_themes_only_use_what_exists_here(self):
        styles = {"Wall": dict(scenes.STYLES), "Edge": dict(effects.EDGES), "Trail": dict(effects.TRAILS), "Click": dict(effects.CLICKS)}
        for t in store.THEMES:
            fx = store.apply_theme(store.DEFAULT_FX, t)
            self.assertEqual(store.clean_fx(fx), fx, t["id"])
            for part, known in styles.items():
                self.assertIn(fx[part]["Style"], known, t["id"])

    def test_colours(self):
        self.assertEqual(colour.from_hex(colour.to_hex((1, 0, 0.2))), (1, 0, 0.2))
        self.assertIsNone(colour.from_hex("nonsense"))
        self.assertEqual(colour.nearest_accent((1, 0.1, 0.1)), "red")
        for t in store.THEMES:
            self.assertIn(colour.nearest_accent(tuple(t["a"])), colour.GNOME_ACCENTS)


class Settings(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)

    def test_bad_values_cost_only_themselves(self):
        fx = store.clean_fx({"Theme": "nope", "ColorA": [9, "x"], "Edge": {"Style": "Rainbow", "Width": "wide"}, "Perf": {"Quality": "Ultra"}, "new": 1})
        self.assertEqual((fx["Edge"]["Style"], fx["Edge"]["Width"], fx["Perf"]["Quality"]), ("Rainbow", 5.0, "Medium"))
        self.assertEqual(fx["ColorA"], store.DEFAULT_FX["ColorA"])
        ws = store.clean_widgets([{"Kind": "Clock"}, 5, {"Kind": "FromTheFuture"}, {"Kind": "Notes", "Text": "hi", "Size": "Huge"}])
        self.assertEqual([w["Kind"] for w in ws], ["Clock", "Notes"])
        self.assertEqual(ws[1]["Text"], "hi")
        self.assertIn(ws[1]["Size"], widgets.SIZES)

    def test_save_and_open(self):
        s = store.Store(self.dir)
        s.fx["Edge"]["Style"] = "Chase"
        s.prefs["AgeOK"] = True
        s.save()
        self.assertFalse(s.error)
        t = store.Store(self.dir)
        self.assertEqual((t.fx["Edge"]["Style"], t.prefs["AgeOK"]), ("Chase", True))
        for f in os.listdir(self.dir):
            with open(os.path.join(self.dir, f), "w") as h:
                h.write("{damaged")
        self.assertFalse(store.Store(self.dir).prefs["AgeOK"])


class Drawing(unittest.TestCase):
    """Each drawing call refuses numbers that are not finite, so a maths slip fails here."""

    def test_scenes(self):
        for style, _ in scenes.STYLES:
            if style == "Off":
                continue
            sc = scenes.make(style, (0, 0.9, 1), (1, 0.2, 0.8), 0.5)
            for w, h in ((1280, 720), (1, 1), (1080, 1920)):
                for t in (0, 3.0, 99999.5):
                    sc.draw(pen()[1], w, h, t)
        scenes.still(pen()[1], "Off", (0, 0.9, 1), (1, 0.2, 0.8), 640, 360)

    def test_edge_and_filters(self):
        for style, _ in effects.EDGES:
            for mirror in (False, True):
                fx = store.clean_fx({"Edge": {"Style": style, "Mirror": mirror, "MirrorGap": 4, "Width": 30}, "Filter": {"Tint": True, "Scanlines": True, "Vignette": True}})
                for size in ((1920, 1080), (30, 20)):
                    effects.draw_edge(pen()[1], fx, *size, 12.5)
                    effects.draw_filters(pen()[1], fx, *size)
        self.assertFalse(effects.filters_on(store.DEFAULT_FX))

    def test_particles_fade_away(self):
        for trail, _ in effects.TRAILS[1:]:
            for click, _ in effects.CLICKS[1:]:
                fx = store.clean_fx({"Trail": {"Style": trail}, "Click": {"Style": click}})
                p = effects.Particles(1)
                p.trail(fx, 50, 60, 1.0)
                p.click(fx, 50, 60)
                self.assertTrue(p.items)
                p.draw(pen()[1], 0, 0)
                self.assertTrue(all(w > 0 and h > 0 for _, _, w, h in p.boxes(0, 0)))
                for _ in range(600):
                    p.step(0.1)
                self.assertFalse(p.items, (trail, click))

    def test_every_widget_in_every_size_and_look(self):
        r = sysinfo.Readings(tempfile.gettempdir())
        now = dt.datetime(2026, 12, 31, 23, 59, tzinfo=dt.timezone.utc)
        for kind in widgets.KINDS:
            for size in widgets.SIZES:
                item = store.clean_widgets([{"Kind": kind, "Size": size, "Text": "a long note " * 40, "Target": "2027-02-30", "Zone": "No/Where", "List": [["tea", False]]}])[0]
                w = widgets.Widget(item, r, False, random.Random(1))
                for skin, _ in store.SKINS:
                    w.draw(pen()[1], dict(store.DEFAULT_FX, Skin=skin), now, 5.0)
                for x in range(5, w.size[0], 25):
                    for y in range(5, w.size[1], 25):
                        w.click(x, y, 6.0)
                w.draw(pen()[1], store.DEFAULT_FX, now, 7.0)

    def test_focus_timer_rings_once(self):
        w = widgets.Widget(store.clean_widgets([{"Kind": "Focus", "Minutes": 1}])[0], sysinfo.Readings(tempfile.gettempdir()))
        self.assertFalse(w.finished(0))
        w.running = 0.0
        self.assertFalse(w.finished(59))
        self.assertTrue(w.finished(61))
        self.assertFalse(w.finished(62))


class Readings(unittest.TestCase):
    def test_parsers(self):
        self.assertTrue(sysinfo.parse_mem("MemTotal: 1000 kB\nMemAvailable: 250 kB\n"))
        down_up = sysinfo.parse_net("h\nh\n lo: 5 0 0 0 0 0 0 0 5 0\n eth0: 100 0 0 0 0 0 0 0 40 0\n")
        self.assertEqual(tuple(down_up), (100, 40))
        self.assertIn("Test Linux", sysinfo.distro('NAME=x\nPRETTY_NAME="Test Linux 1"\n'))
        for bad in ("", "garbage", "cpu x y"):
            sysinfo.parse_cpu(bad), sysinfo.parse_mem(bad), sysinfo.parse_net(bad), sysinfo.distro(bad)

    def test_battery(self):
        d = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, d)
        self.assertIsNone(sysinfo.battery(d))
        os.mkdir(d + "/BAT0")
        for k, v in (("type", "Battery"), ("capacity", "77"), ("status", "Discharging")):
            with open("%s/BAT0/%s" % (d, k), "w") as f:
                f.write(v + "\n")
        self.assertEqual(tuple(sysinfo.battery(d)), (77, False))


if __name__ == "__main__":
    unittest.main()
