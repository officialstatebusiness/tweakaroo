"""Starting up, the command line, and keeping one copy running."""
import argparse
import os
import signal
import sys

from . import APP_ID, __version__, detect


def parser():
    p = argparse.ArgumentParser(prog="tweakaroo", description="Themes, live effects and widgets for your desktop, with one switch that restores everything.")
    p.add_argument("--restore", action="store_true", help="put everything back to normal (also works after a crash, and without a screen)")
    p.add_argument("--quit", action="store_true", help="close the running Tweakaroo")
    p.add_argument("--background", action="store_true", help="start without opening the panel")
    p.add_argument("--theme", metavar="ID", help="use a theme, for example arcade")
    p.add_argument("--page", metavar="NAME", help="open the panel at a page, for example Widgets")
    p.add_argument("--themes", action="store_true", help="list the themes")
    p.add_argument("--check", action="store_true", help="say what works on this desktop")
    p.add_argument("--version", action="version", version="Tweakaroo " + __version__)
    return p


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    args = parser().parse_args(argv)
    from . import store
    if args.themes:
        for t in store.THEMES:
            print("%-14s %s: %s" % (t["id"], t["name"], t["blurb"]))
        return 0
    if args.theme and args.theme not in store.THEME:
        print("There is no theme called %s. Use --themes to see them." % args.theme, file=sys.stderr)
        return 2
    try:
        import gi
    except ImportError:
        print("Tweakaroo needs Python's GTK 3 support. On Debian and Ubuntu: python3-gi python3-gi-cairo gir1.2-gtk-3.0. "
              "On Fedora: python3-gobject python3-cairo gtk3. On Arch: python-gobject python-cairo gtk3.", file=sys.stderr)
        return 3
    layer = True
    try:
        gi.require_version("GtkLayerShell", "0.1")
    except ValueError:
        layer = False
    env = dict(os.environ)
    mode = detect.mode(env, layer)
    if mode == "none" and not (args.restore or args.quit):
        print("There is no graphical desktop here. \"tweakaroo --restore\" still works.", file=sys.stderr)
        return 3
    backend = detect.gdk_backend(mode)
    if backend:
        os.environ["GDK_BACKEND"] = backend
    from .backends import Desktop
    from .core import Core
    core = Core(Desktop.real(detect.desktop(env)))
    if args.restore or args.quit:
        return _without_window(core, argv, args)
    return _with_window(core, env, mode, layer, argv, args)


def _run(app, argv):
    from gi.repository import Gio, GLib
    try:
        app.register(None)
    except GLib.Error:      # no session bus: work alone
        app.set_flags(app.get_flags() | Gio.ApplicationFlags.NON_UNIQUE)
    return app.run(["tweakaroo"] + argv)


def _without_window(core, argv, args):
    """--restore and --quit. A running Tweakaroo does the work itself; otherwise it is done here."""
    from gi.repository import Gio

    class Remote(Gio.Application):
        def do_command_line(self, line):
            if not args.restore:
                print("Tweakaroo is not running.")
                return 0
            core.end()      # a crash has been dealt with: effects need not wait next time
            return restore_and_tell(core, line)
    return _run(Remote(application_id=APP_ID, flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE), argv)


def restore_and_tell(core, line=None):
    from .core import restore_text
    done, problems = core.restore_everything()
    text = restore_text(done, problems)
    if line is not None and line.get_is_remote():
        line.print_literal(text + "\n")
    else:
        print(text)
    return 1 if problems else 0


def _with_window(core, env, mode, layer, argv, args):
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    gi.require_foreign("cairo")
    from gi.repository import Gdk, Gio, GLib, Gtk
    if Gdk.Display.get_default() is None:
        print("The screen could not be opened.", file=sys.stderr)
        return 3
    shell = None
    if mode == "layer":
        from gi.repository import GtkLayerShell
        if GtkLayerShell.is_supported():
            shell = GtkLayerShell
        else:
            mode = "panel"
    from . import scenes
    from .host import Host
    from .panel import Panel
    core.paint = scenes.wallpaper_png

    class App(Gtk.Application):
        def __init__(self):
            super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)
            self.core, self.env, self.mode, self.panel, self.host, self.waiting = core, env, mode, None, None, None
            self.command = env.get("TWEAKAROO_COMMAND") or "tweakaroo"
            self.held = False

        def caps(self, feature):
            """None when the feature works here, otherwise the plain reason why not."""
            return detect.capabilities(env, mode, layer, self.host.composited() if self.host else True,
                                       core.can["wallpaper"], core.can["accent"], core.can["dark"])[feature]

        def do_startup(self):
            Gtk.Application.do_startup(self)
            crashed = core.begin()
            self.host = Host(core, mode, shell, self.caps, self.save_soon, self.alert)
            self.host.paused = crashed
            GLib.timeout_add_seconds(60, lambda: core.settled() and False)
            for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
                GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, s, self.quit_clean)
            self.host.sync()
            self.keep()

        def do_command_line(self, line):
            try:
                a = parser().parse_args(line.get_arguments()[1:])
            except SystemExit:
                return 2
            if a.restore:
                code = restore_and_tell(core, line)
                self.refresh()
                return code
            if a.quit:
                GLib.idle_add(self.quit_clean)
                return 0
            if a.check:
                out = self.check_text()
                line.print_literal(out) if line.get_is_remote() else print(out, end="")
                if not line.get_is_remote():
                    GLib.idle_add(self.quit_clean)
                return 0
            if a.theme and not core.prefs["AgeOK"]:
                print("Please answer the question in the window first.", file=sys.stderr)
            elif a.theme:
                for p in core.use_theme(a.theme, self.host.picture_size()):
                    print(p, file=sys.stderr)
                self.changed()
                if self.panel:
                    self.panel.fill()
            if not a.background or self.host.paused:
                self.show(a.page)
            elif not self.panel and not self.held:
                GLib.idle_add(self.quit_clean)      # started in the background with nothing to show
            return 0

        def do_activate(self):
            self.show(None)

        def show(self, page):
            if not self.panel:
                self.panel = Panel(self)
                self.panel.connect("destroy", self.closed)
            if page:
                self.panel.show_page(page.capitalize())
            self.panel.present()

        def closed(self, *_):
            self.panel = None
            self.keep()

        def keep(self):
            """Stays running without the panel while there is something on the desktop."""
            busy = bool(self.host.backdrops or self.host.overlays or self.host.cards)
            if busy and not self.held:
                self.hold()
            elif self.held and not busy:
                self.release()
            self.held = busy

        def changed(self):
            self.host.sync()
            self.keep()
            self.save_soon()

        def save_soon(self):
            if self.waiting:
                GLib.source_remove(self.waiting)

            def go():
                self.waiting = None
                core.store.save()
                if core.store.error and self.panel:
                    self.panel.say(core.store.error)
                return False
            self.waiting = GLib.timeout_add(400, go)

        def resume(self):
            self.host.paused = False
            self.changed()
            self.refresh()

        def refresh(self):
            self.host.sync()
            self.keep()
            if self.panel:
                self.panel.fill()

        def restore_now(self):
            from .core import restore_text
            result = restore_text(*core.restore_everything())
            self.refresh()
            return result

        def alert(self, title, body):
            n = Gio.Notification.new(title)
            n.set_body(body)
            self.send_notification("focus", n)

        def check_text(self):
            from .core import describe
            reasons = detect.capabilities(env, mode, layer, self.host.composited(), core.can["wallpaper"], core.can["accent"], core.can["dark"])
            return describe(env, mode) + "\n" + "".join("%-10s %s\n" % (k, "works" if v is None else "not available: " + v) for k, v in reasons.items())

        def quit_clean(self, *_):
            self.quit()
            return False

        def do_shutdown(self):
            core.store.save()
            core.end()
            Gtk.Application.do_shutdown(self)
    return _run(App(), argv)
