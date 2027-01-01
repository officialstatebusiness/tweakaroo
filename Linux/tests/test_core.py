"""The record of your settings, Restore everything, and what each desktop supports. Everything here is pretend."""
import json
import os
import shutil
import tempfile
import unittest
from unittest import mock

from tests.fakedesktop import Files
from tweakaroo import backends, core, detect, journal, store

GS = "gsettings|"


class Crash(BaseException):
    """The program is killed at this moment."""


class Case(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)
        p = mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": self.dir + "/config", "XDG_DATA_HOME": self.dir + "/data", "HOME": self.dir})
        p.start()
        self.addCleanup(p.stop)
        self.desk = Files(self.dir + "/desk.json")


class JournalTests(Case):
    def setUp(self):
        super().setUp()
        self.j = self.again()

    def again(self):
        return journal.Journal(self.dir + "/restore.json", {"d": self.desk})

    def test_value_and_unset_come_back(self):
        self.desk.set("a", "mine")
        self.j.change("d|a", "x")
        self.j.change("d|a", "y")
        self.j.change("d|b", "z")
        self.assertEqual((self.desk.get("a"), self.desk.get("b")), ("y", "z"))
        self.assertEqual(self.again().restore(), (2, []))
        self.assertEqual(self.desk._all(), {"a": "mine"})
        self.assertFalse(os.path.exists(self.j.path))

    def test_killed_before_during_and_after_the_change(self):
        for moment in ("before", "after"):
            self.desk.set("a", "mine")
            real = self.desk.set

            def dying(k, v):
                if moment == "after":
                    real(k, v)
                raise Crash()
            with mock.patch.object(self.desk, "set", dying), self.assertRaises(Crash):
                self.j.change("d|a", "x")
            self.assertEqual(self.again().entries()["d|a"]["before"], "mine")
            self.assertEqual(self.again().restore()[1], [])
            self.assertEqual(self.desk.get("a"), "mine", moment)

    def test_killed_during_restore(self):
        for k in "abc":
            self.desk.set(k, "mine " + k)
            self.j.change("d|" + k, "x")
        real, n = self.desk.set, []

        def dying(k, v):
            n.append(k)
            if len(n) == 2:
                raise Crash()
            real(k, v)
        with mock.patch.object(self.desk, "set", dying), self.assertRaises(Crash):
            self.j.restore()
        self.assertEqual(self.again().restore()[1], [])
        self.assertEqual(self.desk._all(), {k: "mine " + k for k in "abc"})

    def test_nothing_changes_when_the_record_cannot_be_written(self):
        self.desk.set("a", "mine")
        with mock.patch.object(journal, "write_atomic", side_effect=OSError(28, "No space left")):
            with self.assertRaises(journal.RecordError):
                self.j.change("d|a", "x")
        self.assertEqual(self.desk.get("a"), "mine")

    def test_damaged_record_blocks_changes_and_is_kept(self):
        for text in ("{broken", "[]", '{"d|a": 5}'):
            with open(self.j.path, "w") as f:
                f.write(text)
            with self.assertRaises(journal.RecordError):
                self.j.change("d|a", "x")
            with self.assertRaises(journal.RecordError):
                self.j.restore()
            with open(self.j.path) as f:
                self.assertEqual(f.read(), text)
        self.assertEqual(self.desk._all(), {})

    def test_your_own_later_change_is_kept(self):
        self.desk.set("a", "mine")
        self.j.change("d|a", "x")
        self.desk.set("a", "new mine")
        self.j.restore()
        self.assertEqual(self.desk.get("a"), "new mine")
        self.j.change("d|a", "x")
        self.desk.set("a", "newer")
        self.j.change("d|a", "y")       # a theme after your change: your change is now what comes back
        self.j.restore()
        self.assertEqual(self.desk.get("a"), "newer")

    def test_one_failure_does_not_stop_the_rest(self):
        for k in "abc":
            self.desk.set(k, "mine")
            self.j.change("d|" + k, "x")
        real = self.desk.set

        def bad(k, v):
            if k == "a":
                raise journal.SettingError("a is locked")
            real(k, v)
        with mock.patch.object(self.desk, "set", bad):
            self.assertEqual(self.j.restore(), (2, ["a is locked"]))
        self.assertEqual(list(self.j.entries()), ["d|a"])
        self.assertEqual(self.j.restore(), (1, []))
        self.assertEqual(self.desk.get("a"), "mine")


class CoreTests(Case):
    def setUp(self):
        super().setUp()
        self.painted = []
        self.desk.set(backends.BG + ":picture-uri", "file:///my.jpg")
        self.desk.set(backends.IFACE + ":accent-color", "green")
        self.mine = self.desk._all()

    def make(self):
        def paint(path, *look):
            self.painted.append(look)
            with open(path, "w") as f:
                f.write("picture")
        return core.Core(backends.Desktop("gnome", {"gsettings": self.desk}), paint=paint)

    def test_theme_then_restore(self):
        c = self.make()
        c.prefs.update(AgeOK=True, ThemeAccent=True, DarkStyle="Dark", Widgets=store.clean_widgets([{"Kind": "Clock"}]))
        c.set_autostart(True, "/opt/a b/tweakaroo")
        self.assertEqual(c.use_theme("arcade", (640, 360)) + c.apply_look(["dark"]), [])
        now = self.desk._all()
        self.assertTrue(now[backends.BG + ":picture-uri"].startswith("file://" + self.dir))
        self.assertEqual(now[backends.BG + ":picture-uri"], now[backends.BG + ":picture-uri-dark"])
        self.assertEqual(now[backends.IFACE + ":color-scheme"], "prefer-dark")
        self.assertEqual(self.painted[0][3:], (640, 360))
        c.store.save()
        done, problems = self.make().restore_everything()       # a new start, as after a crash
        self.assertEqual(problems, [])
        self.assertGreaterEqual(done, 4)
        self.assertEqual(self.desk._all(), self.mine)
        again = self.make()
        self.assertEqual((again.fx["Theme"], again.fx["Edge"]["Style"], again.fx["Wall"]["Style"]), ("stock", "Off", "Off"))
        self.assertTrue(again.prefs["WidgetsHidden"])
        self.assertEqual(len(again.prefs["Widgets"]), 1, "the widget list is kept")
        self.assertFalse(again.autostart())
        self.assertEqual(os.listdir(self.dir + "/data/tweakaroo/wallpapers"), [])
        self.assertEqual(again.restore_everything(), (0, []))

    def test_every_theme_then_restore(self):
        c = self.make()
        c.prefs["ThemeAccent"] = True
        for t in store.THEMES:
            self.assertEqual(c.use_theme(t["id"]), [], t["id"])
        c.restore_everything()
        self.assertEqual(self.desk._all(), self.mine)

    def test_wallpaper_and_dark_style_are_separate(self):
        c = self.make()
        c.fx["Wall"]["Style"] = "Aurora"
        c.apply_look(["wallpaper"], still=True)
        c.prefs["DarkStyle"] = "Light"
        c.apply_look(["dark"])
        self.assertIn("tweakaroo", self.desk.get(backends.BG + ":picture-uri"))
        c.prefs["DarkStyle"] = "Leave alone"
        c.apply_look(["dark"])
        self.assertIsNone(self.desk.get(backends.IFACE + ":color-scheme"))
        self.assertIn("tweakaroo", self.desk.get(backends.BG + ":picture-uri"))

    def test_bad_start_is_noticed(self):
        c = self.make()
        self.assertFalse(c.begin())
        self.assertTrue(self.make().begin())
        c.settled()
        self.assertFalse(self.make().begin())
        c.end()
        self.assertFalse(self.make().begin())

    def test_desktop_quote(self):
        self.assertEqual(core.desktop_quote("/a b/t"), '"/a b/t"')
        self.assertEqual(core.desktop_quote("/50%/$x"), '"/50%%/\\\\$x"')


class DesktopTests(unittest.TestCase):
    def test_modes(self):
        for env, layer, want in (
                ({}, True, "none"), ({"DISPLAY": ":0"}, True, "x11"),
                ({"WAYLAND_DISPLAY": "w", "DISPLAY": ":0", "XDG_CURRENT_DESKTOP": "ubuntu:GNOME"}, True, "xwayland"),
                ({"WAYLAND_DISPLAY": "w", "XDG_CURRENT_DESKTOP": "GNOME"}, True, "panel"),
                ({"WAYLAND_DISPLAY": "w", "DISPLAY": ":0", "XDG_CURRENT_DESKTOP": "KDE"}, True, "layer"),
                ({"WAYLAND_DISPLAY": "w", "DISPLAY": ":0", "XDG_CURRENT_DESKTOP": "sway"}, False, "panel")):
            self.assertEqual(detect.mode(env, layer), want, env)

    def test_reasons(self):
        x = {"DISPLAY": ":0", "XDG_CURRENT_DESKTOP": "GNOME"}
        self.assertEqual(set(detect.capabilities(x, "x11", True, True, True, True, True).values()), {None})
        dull = detect.capabilities(x, "x11", True, False, True, True, True)
        self.assertEqual([k for k, v in dull.items() if v], ["edge", "filters", "trails", "clicks"])
        way = detect.capabilities({"XDG_CURRENT_DESKTOP": "sway"}, "layer", True)
        self.assertEqual([k for k, v in way.items() if v], ["trails", "clicks", "wallpaper", "accent", "dark"])
        self.assertIn("gtk-layer-shell", detect.capabilities({"XDG_CURRENT_DESKTOP": "sway"}, "panel", False)["widgets"])

    def test_xfce(self):
        state, key = {"/backdrop/s/m/w/last-image": "/mine.jpg", "/other": "1"}, "/backdrop/s/m/w/last-image"

        def run(a):
            a = a[3:]
            if a == ["-l"]:
                return 0, "\n".join(state) + "\n", ""
            if "-s" in a:
                state[a[1]] = a[-1]
            elif "-r" in a:
                state.pop(a[1])
            elif a[1] not in state:
                return 1, "", 'Property "x" does not exist on channel'
            return 0, state.get(a[1], "") + "\n", ""
        x = backends.Xfconf(run)
        self.assertEqual(x.wallpaper_keys(), [key])
        x.set(key, "/b.png")
        self.assertEqual(x.get(key), "/b.png")
        x.reset(key)
        self.assertIsNone(x.get(key))
        with self.assertRaises(journal.SettingError):       # a service that is down is not "never set"
            backends.Xfconf(lambda a: (1, "", "no bus")).get(key)

    def test_plasma_screens(self):
        rows = [{"id": 1, "plugin": "org.kde.slideshow", "image": ""}, {"id": 2, "plugin": "org.kde.image", "image": "file:///two.jpg"}]
        before = [dict(r) for r in rows]

        def evaluate(script):
            if script == backends.Plasma.READ:
                return json.dumps(rows)
            for w in json.loads(script[len("var want="):script.index(";var all")]):
                for r in rows:
                    if r["id"] == w["id"]:
                        r.update(w)
            return ""
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder)
        b = {"plasma": backends.Plasma(evaluate)}
        d, j = backends.Desktop("kde", b), journal.Journal(folder + "/r.json", b)
        self.assertTrue(d.can_wallpaper())
        for name in ("/a.png", "/b.png"):
            for pair in d.wallpaper(name):
                j.change(*pair)
        self.assertEqual({r["image"] for r in rows}, {"file:///b.png"})
        rows[1]["image"] = "file:///changed-by-you.jpg"
        self.assertEqual(j.restore()[1], [])
        self.assertEqual(rows, [before[0], {"id": 2, "plugin": "org.kde.image", "image": "file:///changed-by-you.jpg"}])


if __name__ == "__main__":
    unittest.main()
