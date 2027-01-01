"""Works out which desktop this is and what can work on it, with a plain reason for anything that cannot.

Pure functions of what they are given, so every kind of desktop can be tested on any computer."""

NAMES = {"gnome": "GNOME", "kde": "KDE Plasma", "xfce": "Xfce", "x-cinnamon": "Cinnamon", "cinnamon": "Cinnamon", "mate": "MATE",
         "sway": "Sway", "hyprland": "Hyprland", "river": "River", "wayfire": "Wayfire", "niri": "niri", "labwc": "labwc",
         "cosmic": "COSMIC", "lxqt": "LXQt", "lxde": "LXDE", "budgie": "Budgie", "unity": "Unity", "pantheon": "Pantheon", "i3": "i3"}


def desktop(env):
    for part in env.get("XDG_CURRENT_DESKTOP", "").lower().split(":"):
        if part in NAMES:
            # GNOME-based sessions say things like "ubuntu:GNOME", "Budgie:GNOME": the first known name wins.
            return "cinnamon" if part == "x-cinnamon" else part
    return ""


def session(env):
    """wayland, x11 or none."""
    if env.get("WAYLAND_DISPLAY") or (env.get("XDG_SESSION_TYPE") == "wayland" and not env.get("DISPLAY")):
        return "wayland"
    return "x11" if env.get("DISPLAY") else "none"


def mode(env, layer_shell):
    """How Tweakaroo's desktop windows are made:
    x11       ordinary X11 windows
    layer     Wayland's layer-shell (through the gtk-layer-shell library)
    xwayland  X11 windows inside a Wayland session, which is how it works on GNOME
    panel     none are possible: only the control panel, wallpaper and settings
    none      there is no display at all"""
    s = session(env)
    if s != "wayland":
        return s
    if desktop(env) in ("gnome", "budgie", "unity", "pantheon"):
        return "xwayland" if env.get("DISPLAY") else "panel"
    return "layer" if layer_shell else "panel"


def gdk_backend(m):
    """The GDK_BACKEND to ask for before GTK starts, or None to leave it alone."""
    return {"x11": "x11", "xwayland": "x11", "layer": "wayland"}.get(m)


def capabilities(env, m, layer_shell=False, composited=True, wallpaper=None, accent=False, dark=False):
    """{feature: reason it is unavailable, or None when it works}"""
    d = NAMES.get(desktop(env), "This desktop")
    if m == "panel" and not layer_shell and desktop(env) != "gnome":
        windows = "Needs the gtk-layer-shell library on this Wayland desktop. Your package manager has it, and Tweakaroo will use it after a restart."
    elif m == "panel":
        windows = "%s gives apps no way to draw behind or over your windows in this session." % d
    else:
        windows = None
    see = windows or (None if composited else "Needs screen compositing, which is switched off. Without it a see-through window would be solid black.")
    pointer = see
    if not pointer and m != "x11":
        pointer = "Wayland does not tell apps where the pointer is, so nothing can follow it. It works in an X11 session."
    only = "%s has no setting for this that Tweakaroo can change and put back."
    return {
        "backdrop": windows, "widgets": windows, "edge": see, "filters": see, "trails": pointer, "clicks": pointer,
        "wallpaper": None if wallpaper else "Tweakaroo can only change a wallpaper it can read first and put back later, and it does not know how to on %s."
        % (d if d != "This desktop" else "this desktop"),
        "accent": None if accent else only % d, "dark": None if dark else only % d,
    }


# In the Windows and Mac versions, and honestly missing here.
NOT_ON_LINUX = [
    ("Window border, launch animations and app-switch flash", "Wayland does not tell apps about other windows; not built for X11 yet."),
    ("Tweakaroo's own taskbar and takeover mode", "Your desktop's own panel cannot be replaced safely on every system."),
    ("Panic shortcut and tray icon", "There is no way to add them that works on every desktop. Bind a key to \"tweakaroo --restore\" in your keyboard settings."),
    ("Studio, recorder, chat, camera, Chibi and Kristal", "Not built for Linux yet."),
    ("Game guard", "Not built yet. Use the main switch before a game."),
]
