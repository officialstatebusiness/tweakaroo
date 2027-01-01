"""What Tweakaroo does, without any windows: themes, the settings it changes, and Restore everything."""
import glob
import hashlib
import os

from . import detect, store
from .journal import Journal, RecordError, SettingError

DARK = ["Leave alone", "Dark", "Light"]


def desktop_quote(path):
    """A program path for the Exec line of a desktop entry, also with spaces and odd characters in it."""
    for c in "\\\"`$":
        path = path.replace(c, "\\" + c)
    return '"%s"' % path.replace("\\", "\\\\").replace("%", "%%")


class Core:
    def __init__(self, desktop, folder=None, data=None, paint=None):
        self.store = store.Store(folder)
        self.desktop = desktop
        self.data = data or store.data_dir()
        self.journal = Journal(os.path.join(self.store.folder, "restore.json"), desktop.backends)
        self.paint = paint          # paint(path, style, a, b, w, h) makes the wallpaper picture
        self.can = {"wallpaper": desktop.can_wallpaper(), "accent": desktop.can_accent(), "dark": desktop.can_dark()}
        self.marker = os.path.join(self.store.folder, "running")

    @property
    def fx(self):
        return self.store.fx

    @property
    def prefs(self):
        return self.store.prefs

    # ---------- crash check ----------

    def begin(self):
        """Marks the start. Returns True when the last run ended badly within its first minute, so effects should wait."""
        crashed = (self._marker_text() == "starting")
        self._mark("starting")
        return crashed

    def settled(self):
        self._mark("running")

    def end(self):
        try:
            os.unlink(self.marker)
        except OSError:
            pass

    def _marker_text(self):
        try:
            with open(self.marker, encoding="utf-8") as f:
                return f.read().strip()
        except OSError:
            return ""

    def _mark(self, text):
        try:
            os.makedirs(self.store.folder, exist_ok=True)
            with open(self.marker, "w", encoding="utf-8") as f:
                f.write(text)
        except OSError:
            pass

    # ---------- themes and the desktop's own settings ----------

    def use_theme(self, theme_id, size=(1920, 1080)):
        """Returns a list of problems in plain words (empty when all went well)."""
        self.store.fx = store.apply_theme(self.fx, store.THEME[theme_id])
        return self.apply_look(self.follows(), size)

    def follows(self):
        """The desktop settings you want to change along with the theme."""
        return [part for part, pref in (("wallpaper", "ThemeWallpaper"), ("accent", "ThemeAccent")) if self.prefs[pref]]

    def _change(self, pairs):
        for sid, value in pairs:
            self.journal.change(sid, value)

    def apply_look(self, parts, size=(1920, 1080), still=False):
        """Changes wallpaper, accent or dark style, or puts that one back when it is switched off or the theme is the plain one.
        Parts that are not named are left alone. still: use the scene as wallpaper even without a theme."""
        problems, p, themed = [], self.prefs, self.fx["Theme"] != "stock"
        work = {
            "wallpaper": (still or (p["ThemeWallpaper"] and themed), lambda: self._wallpaper(size),
                          lambda s: ":picture-" in s or s.startswith(("xfconf|", "plasma|"))),
            "accent": (p["ThemeAccent"] and themed, lambda: self._change(self.desktop.accent(tuple(self.fx["ColorA"]))),
                       lambda s: s.endswith(":accent-color")),
            "dark": (p["DarkStyle"] in DARK[1:], lambda: self._change(self.desktop.dark(p["DarkStyle"] == "Dark")),
                     lambda s: s.endswith(":color-scheme")),
        }
        for part in parts:
            on, change, mine = work[part]
            if not self.can[part]:
                continue
            try:
                if on:
                    change()
                else:
                    problems += self.journal.restore(mine)[1]
            except SettingError as e:
                problems.append(str(e))
            except OSError as e:
                problems.append("The wallpaper picture could not be saved: %s" % e.strerror)
        return problems

    def _wallpaper(self, size):
        fx, folder = self.fx, os.path.join(self.data, "wallpapers")
        look = (fx["Wall"]["Style"], tuple(fx["ColorA"]), tuple(fx["ColorB"]), tuple(size))
        # A new name for every look: desktops do not notice when a file with the same name changes.
        path = os.path.join(folder, "tweakaroo-%s.png" % hashlib.sha256(repr(look).encode()).hexdigest()[:12])
        self.journal.entries()      # an unreadable record stops us before anything is made
        if not os.path.exists(path):
            os.makedirs(folder, exist_ok=True)
            self.paint(path, *look[:3], *size)
        self._change(self.desktop.wallpaper(path))
        self._tidy(keep=path)

    def _tidy(self, keep=None):
        for f in glob.glob(os.path.join(glob.escape(self.data), "wallpapers", "tweakaroo-*.png")):
            if f != keep:
                try:
                    os.unlink(f)
                except OSError:
                    pass

    # ---------- start at login ----------

    def autostart(self):
        return os.path.exists(store.autostart_file())

    def set_autostart(self, on, command="tweakaroo"):
        path = store.autostart_file()
        if on:
            store.write_atomic(path, "[Desktop Entry]\nType=Application\nName=Tweakaroo\nComment=Desktop customizer\n"
                               "Exec=%s --background\nIcon=local.tweakaroo.Tweakaroo\nX-GNOME-Autostart-enabled=true\n" % desktop_quote(command))
        elif os.path.exists(path):
            os.unlink(path)

    # ---------- restore ----------

    def recorded(self):
        try:
            return len(self.journal.entries())
        except RecordError:
            return -1

    def restore_everything(self):
        """Effects off, widgets hidden (your list is kept), start at login off, every recorded setting put back.
        Returns (settings put back, problems)."""
        self.store.fx = store.apply_theme(self.fx, store.THEME["stock"])
        self.fx["Edge"].update(Style="Off", Mirror=False)
        self.prefs.update(WidgetsHidden=True, ThemeAccent=False, DarkStyle="Leave alone")
        problems, done = [], 0
        try:
            self.set_autostart(False)
        except OSError as e:
            problems.append("Start at login could not be switched off: %s" % e.strerror)
        try:
            done, bad = self.journal.restore()
            problems += bad
            if not self.journal.entries():
                self._tidy()
        except SettingError as e:
            problems.append(str(e))
        self.store.save()
        if self.store.error:
            problems.append(self.store.error)
        return done, problems


def restore_text(done, problems):
    if problems:
        return "Some things could not be put back. They stay on record, so you can try again.\n" + "\n".join(problems)
    if done:
        return "Everything is back to normal. %d setting%s put back." % (done, "" if done == 1 else "s")
    return "Everything is back to normal. No desktop settings needed changing."


def describe(env, mode):
    name = detect.NAMES.get(detect.desktop(env), "an unrecognised desktop")
    return "%s, %s" % (name, {"x11": "X11", "layer": "Wayland", "xwayland": "Wayland, using XWayland (not yet tried on a real desktop)", "panel": "Wayland, panel only",
                              "none": "no display"}[mode])
