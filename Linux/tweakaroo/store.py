"""Where things are kept, and the settings files. Nothing here touches the desktop."""
import copy
import json
import os
import uuid


def _dir(var, fallback):
    base = os.environ.get(var)
    if not base or not os.path.isabs(base):
        base = os.path.join(os.path.expanduser("~"), fallback)
    return base


def config_dir():
    return os.path.join(_dir("XDG_CONFIG_HOME", ".config"), "tweakaroo")


def data_dir():
    return os.path.join(_dir("XDG_DATA_HOME", ".local/share"), "tweakaroo")


def autostart_file():
    return os.path.join(_dir("XDG_CONFIG_HOME", ".config"), "autostart", "local.tweakaroo.Tweakaroo.desktop")


def write_atomic(path, text):
    """Writes the whole file or leaves the old one, and is on the disk when this returns."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = "%s.%d.tmp" % (path, os.getpid())
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    fd = os.open(os.path.dirname(path), os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


# ---------- effects ----------

DEFAULT_FX = {
    "Master": True, "Theme": "stock", "ColorA": [0.0, 0.9, 1.0], "ColorB": [1.0, 0.2, 0.8], "Skin": "Glass",
    "Trail": {"Style": "Off", "Size": 1.0, "Life": 0.6},
    "Click": {"Style": "Off", "Size": 1.0},
    "Edge": {"Style": "Off", "Width": 5.0, "Speed": 1.0, "Mirror": False, "MirrorGap": 0.0, "MirrorFade": 0.6, "MirrorTwist": 0.45},
    "Wall": {"Style": "Off", "Opacity": 0.85, "Speed": 1.0},
    "Filter": {"Tint": False, "TintStrength": 0.12, "Scanlines": False, "Vignette": False, "VignetteStrength": 0.45},
    "Perf": {"Quality": "Medium", "BatterySaver": True},
}

# lines = height scenes are drawn at, hz = frames a second, particles = how many
QUALITY = {
    "Low": {"lines": 540, "hz": 20, "particles": 0.45},
    "Medium": {"lines": 720, "hz": 30, "particles": 0.8},
    "High": {"lines": 1080, "hz": 60, "particles": 1.0},
}

SKINS = [("Glass", "Glass"), ("Neon", "Neon"), ("Phosphor", "Phosphor CRT"), ("Y2K", "Y2K chrome"), ("Hive", "Hive"),
         ("Tactical", "Tactical"), ("RetroPC", "Retro PC"), ("Paper", "Paper")]

DEFAULT_PREFS = {
    "AgeOK": False, "ThemeWallpaper": True, "ThemeAccent": False, "DarkStyle": "Leave alone",
    "WidgetsHidden": False, "Widgets": [], "Clock24": True,
}


def merged(default, saved):
    """Saved values over defaults, field by field: a broken or unknown field never costs you the rest."""
    out = copy.deepcopy(default)
    if not isinstance(saved, dict):
        return out
    for k, d in default.items():
        v = saved.get(k)
        if isinstance(d, dict):
            out[k] = merged(d, v)
        elif isinstance(d, bool):
            if isinstance(v, bool):
                out[k] = v
        elif isinstance(d, float):
            if isinstance(v, (int, float)) and not isinstance(v, bool) and abs(v) < 1e6:    # also refuses NaN
                out[k] = float(v)
        elif isinstance(d, list):
            if isinstance(v, list):
                out[k] = copy.deepcopy(v)
        elif type(v) is type(d):
            out[k] = v
    return out


def clean_fx(saved):
    from . import effects, scenes
    fx = merged(DEFAULT_FX, saved)
    for k in ("ColorA", "ColorB"):
        c = fx[k]
        ok = len(c) == 3 and all(isinstance(v, (int, float)) and not isinstance(v, bool) and 0 <= v <= 1 for v in c)
        fx[k] = [float(v) for v in c] if ok else list(DEFAULT_FX[k])
    for group, options in (("Trail", effects.TRAILS), ("Click", effects.CLICKS), ("Edge", effects.EDGES), ("Wall", scenes.STYLES)):
        if fx[group]["Style"] not in dict(options):
            fx[group]["Style"] = "Off"
    if fx["Skin"] not in dict(SKINS):
        fx["Skin"] = "Glass"
    if fx["Perf"]["Quality"] not in QUALITY:
        fx["Perf"]["Quality"] = "Medium"
    limits = {("Trail", "Size"): (0.3, 3), ("Trail", "Life"): (0.1, 2), ("Click", "Size"): (0.3, 3), ("Edge", "Width"): (1, 30),
              ("Edge", "Speed"): (0.1, 4), ("Edge", "MirrorGap"): (0, 4), ("Edge", "MirrorFade"): (0, 1), ("Edge", "MirrorTwist"): (0, 2),
              ("Wall", "Opacity"): (0.05, 1), ("Wall", "Speed"): (0.1, 3), ("Filter", "TintStrength"): (0, 0.6),
              ("Filter", "VignetteStrength"): (0, 0.95)}
    for (g, k), (lo, hi) in limits.items():
        fx[g][k] = min(hi, max(lo, fx[g][k]))
    return fx


def clean_widgets(items):
    from . import widgets
    out = []
    for i in items if isinstance(items, list) else []:
        if not isinstance(i, dict) or i.get("Kind") not in widgets.KINDS:
            continue
        w = merged(widgets.NEW, i)
        w["Kind"] = i["Kind"]
        w["Id"] = i["Id"] if isinstance(i.get("Id"), str) and i["Id"] else uuid.uuid4().hex
        w["Size"] = w["Size"] if w["Size"] in widgets.SIZES else "Small"
        w["List"] = [[str(r[0]), bool(r[1])] for r in w["List"] if isinstance(r, list) and len(r) == 2]
        out.append(w)
    return out


class Store:
    """effects.json and prefs.json in the config folder."""

    def __init__(self, folder=None):
        self.folder = folder or config_dir()
        self.error = None
        self.fx = clean_fx(read_json(self._p("effects.json")))
        self.prefs = merged(DEFAULT_PREFS, read_json(self._p("prefs.json")))
        self.prefs["Widgets"] = clean_widgets(self.prefs["Widgets"])

    def _p(self, name):
        return os.path.join(self.folder, name)

    def save(self):
        try:
            write_atomic(self._p("effects.json"), json.dumps(self.fx, indent=1))
            write_atomic(self._p("prefs.json"), json.dumps(self.prefs, indent=1, ensure_ascii=False))
            self.error = None
        except OSError as e:
            self.error = "Your choices could not be saved: %s" % e.strerror


# ---------- themes ----------

def _here(name):
    return read_json(os.path.join(os.path.dirname(os.path.abspath(__file__)), name))


THEMES = _here("themes.json")
LINES = _here("lines.json")
THEME = {t["id"]: t for t in THEMES}


def apply_theme(old, theme):
    """A theme's whole look. Parts Linux does not have (own taskbar, window border) are skipped.
    As on Windows, your quality and infinity-mirror choices are kept."""
    fx = copy.deepcopy(DEFAULT_FX)
    fx["Theme"], fx["ColorA"], fx["ColorB"] = theme["id"], list(theme["a"]), list(theme["b"])
    for path, v in theme["set"].items():
        group, _, key = path.partition(".")
        if not key and group in fx:
            fx[group] = v
        elif key and isinstance(fx.get(group), dict) and key in fx[group]:
            fx[group][key] = v
    fx["Perf"] = copy.deepcopy(old["Perf"])
    for k in ("Mirror", "MirrorGap", "MirrorFade", "MirrorTwist"):
        fx["Edge"][k] = old["Edge"][k]
    if fx["Edge"]["Mirror"] and fx["Edge"]["Style"] == "Off":
        fx["Edge"]["Style"] = "Chase"
    return clean_fx(fx)
