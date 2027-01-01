"""The desktop settings Tweakaroo may change, and how to read, write and reset each one.

Everything is an ordinary per-user setting: nothing here needs root. Every value is a string."""
import json
import os
import shutil
import subprocess
from urllib.parse import quote

from .colour import nearest_accent
from .journal import SettingError

BG, IFACE = "org.gnome.desktop.background", "org.gnome.desktop.interface"


class GSettings:
    """Settings of GNOME, Cinnamon, MATE and desktops built on them. Keys are "schema:key"."""

    def __init__(self, gio):
        self.Gio = gio

    def schema(self, schema):
        src = self.Gio.SettingsSchemaSource.get_default()
        return src.lookup(schema, True) if src else None

    def has(self, key):
        schema, _, name = key.partition(":")
        s = self.schema(schema)
        return bool(s and s.has_key(name) and s.get_key(name).get_value_type().dup_string() == "s")

    def _open(self, key):
        if not self.has(key):       # asking for a missing schema would end the whole program
            raise SettingError("The setting %s does not exist here" % key)
        schema, _, name = key.partition(":")
        return self.Gio.Settings.new(schema), name

    def get(self, key):
        s, name = self._open(key)
        v = s.get_user_value(name)
        return None if v is None else v.get_string()

    def set(self, key, value):
        s, name = self._open(key)
        if not s.is_writable(name):
            raise SettingError("The setting %s is locked on this computer" % name)
        k = s.props.settings_schema.get_key(name)
        from gi.repository import GLib
        if not k.range_check(GLib.Variant("s", value)):
            raise SettingError("%s does not accept %s" % (name, value))
        s.set_string(name, value)
        self.Gio.Settings.sync()

    def reset(self, key):
        s, name = self._open(key)
        s.reset(name)
        self.Gio.Settings.sync()

    def accepts(self, key, value):
        from gi.repository import GLib
        if not self.has(key):
            return False
        schema, _, name = key.partition(":")
        return self.schema(schema).get_key(name).range_check(GLib.Variant("s", value))


def run(args):
    try:
        p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise SettingError("%s did not answer (%s)" % (args[0], type(e).__name__))
    return p.returncode, p.stdout, p.stderr


class Xfconf:
    """Xfce's wallpaper settings. Keys are xfce4-desktop properties."""

    def __init__(self, run=run):
        self.run = run

    def _call(self, *args):
        return self.run(["xfconf-query", "-c", "xfce4-desktop"] + list(args))

    def wallpaper_keys(self):
        code, out, _ = self._call("-l")
        return sorted(p for p in out.split("\n") if p.startswith("/backdrop/") and p.endswith("/last-image")) if code == 0 else []

    def get(self, key):
        code, out, err = self._call("-p", key)
        if code == 0:
            return out.rstrip("\n")
        # Only "it does not exist" means unset. Any other failure must not be mistaken for it.
        if "does not exist" in err or key not in self.wallpaper_keys_strict():
            return None
        raise SettingError("Xfce did not give its wallpaper setting: %s" % err.strip())

    def wallpaper_keys_strict(self):
        code, out, err = self._call("-l")
        if code != 0:
            raise SettingError("Xfce's settings could not be read: %s" % err.strip())
        return out.split("\n")

    def set(self, key, value):
        code, _, err = self._call("-p", key, "-n", "-t", "string", "-s", value)
        if code != 0:
            raise SettingError("Xfce did not accept the wallpaper: %s" % err.strip())

    def reset(self, key):
        if self.get(key) is not None:
            code, _, err = self._call("-p", key, "-r")
            if code != 0:
                raise SettingError("Xfce did not reset the wallpaper: %s" % err.strip())


class Plasma:
    """KDE Plasma's wallpaper, one per screen and activity, through Plasma's own scripting service.
    The single key "wallpaper" holds a JSON list of {id, plugin, image}."""
    READ = ('var out=[];var all=desktops();for(var i=0;i<all.length;i++){var d=all[i];'
            'd.currentConfigGroup=["Wallpaper","org.kde.image","General"];'
            'out.push({id:d.id,plugin:String(d.wallpaperPlugin),image:String(d.readConfig("Image",""))});}print(JSON.stringify(out));')
    WRITE = ('var want=%s;var all=desktops();for(var i=0;i<all.length;i++){var d=all[i];for(var j=0;j<want.length;j++){'
             'if(want[j].id!=d.id)continue;d.currentConfigGroup=["Wallpaper","org.kde.image","General"];'
             'd.writeConfig("Image",want[j].image);d.wallpaperPlugin=want[j].plugin;d.reloadConfig();}}')

    def __init__(self, evaluate):
        self.evaluate = evaluate

    @staticmethod
    def over_dbus(gio, glib):
        def evaluate(script):
            try:
                bus = gio.bus_get_sync(gio.BusType.SESSION, None)
                r = bus.call_sync("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "evaluateScript",
                                  glib.Variant("(s)", (script,)), None, gio.DBusCallFlags.NO_AUTO_START, 5000, None)
                return r.unpack()[0] if r.n_children() else ""
            except glib.Error as e:
                raise SettingError("KDE Plasma did not answer: %s" % e.message)
        return evaluate

    @staticmethod
    def _canon(rows):
        return json.dumps(sorted(rows, key=lambda r: r["id"]), sort_keys=True)

    def _rows(self):
        try:
            rows = json.loads(self.evaluate(self.READ))
            return [{"id": r["id"], "plugin": r["plugin"], "image": r["image"]} for r in rows]
        except (ValueError, KeyError, TypeError):
            raise SettingError("KDE Plasma gave an answer Tweakaroo does not understand")

    def get(self, key):
        return self._canon(self._rows())

    def set(self, key, value):
        self.evaluate(self.WRITE % json.dumps(json.loads(value)))

    def reset(self, key):
        raise SettingError("KDE Plasma's old wallpaper was not recorded")      # get() never returns None, so this cannot be needed

    def original(self, now, before, wrote):
        """Screen by screen, so adding or removing a screen never loses what the others showed."""
        ours = {r["image"] for w in wrote for r in json.loads(w)}
        old = {r["id"]: r for r in json.loads(before)}
        rows = []
        for r in json.loads(now):
            if r["image"] in ours and r["plugin"] == "org.kde.image":
                # A screen that is new since then gets what the first recorded screen had.
                was = old.get(r["id"]) or (list(old.values()) or [r])[0]
                r = dict(r, plugin=was["plugin"], image=was["image"])
            rows.append(r)
        return self._canon(rows)

    def with_image(self, uri):
        return self._canon([{"id": r["id"], "plugin": "org.kde.image", "image": uri} for r in self._rows()])


class Desktop:
    """What this desktop lets Tweakaroo change, as journal setting ids."""

    def __init__(self, name, backends):
        self.name, self.backends = name, backends

    @classmethod
    def real(cls, name):
        from gi.repository import Gio, GLib
        return cls(name, {"gsettings": GSettings(Gio), "xfconf": Xfconf(), "plasma": Plasma(Plasma.over_dbus(Gio, GLib))})

    def _gs(self, *keys):
        g = self.backends["gsettings"]
        return all(g.has(k) for k in keys)

    def can_wallpaper(self):
        n = self.name
        if n in ("gnome", "budgie", "unity", "pantheon"):
            return self._gs(BG + ":picture-uri", BG + ":picture-options")
        if n == "cinnamon":
            return self._gs("org.cinnamon.desktop.background:picture-uri", "org.cinnamon.desktop.background:picture-options")
        if n == "mate":
            return self._gs("org.mate.background:picture-filename", "org.mate.background:picture-options")
        if n == "xfce":
            return bool(shutil.which("xfconf-query")) and bool(self.backends["xfconf"].wallpaper_keys())
        if n == "kde":
            try:
                return bool(json.loads(self.backends["plasma"].get("wallpaper")))
            except SettingError:
                return False
        return False

    def wallpaper(self, path):
        """[(setting id, value)] that show the picture at path."""
        uri, n = "file://" + quote(path), self.name
        if n == "kde":
            return [("plasma|wallpaper", self.backends["plasma"].with_image(uri))]
        if n == "xfce":
            return [("xfconf|" + k, path) for k in self.backends["xfconf"].wallpaper_keys()]
        if n == "mate":
            return [("gsettings|org.mate.background:picture-filename", path), ("gsettings|org.mate.background:picture-options", "zoom")]
        schema = "org.cinnamon.desktop.background" if n == "cinnamon" else BG
        out = [("gsettings|%s:picture-uri" % schema, uri)]
        if self._gs(schema + ":picture-uri-dark"):
            out.append(("gsettings|%s:picture-uri-dark" % schema, uri))
        return out + [("gsettings|%s:picture-options" % schema, "zoom")]

    def _gnomeish(self):
        return self.name in ("gnome", "budgie", "unity", "pantheon")

    def can_accent(self):
        return self._gnomeish() and self._gs(IFACE + ":accent-color")

    def accent(self, colour):
        return [("gsettings|%s:accent-color" % IFACE, nearest_accent(colour))]

    def can_dark(self):
        return self._gnomeish() and self._gs(IFACE + ":color-scheme")

    def dark(self, on):
        return [("gsettings|%s:color-scheme" % IFACE, "prefer-dark" if on else "prefer-light")]
