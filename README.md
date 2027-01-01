# Tweakaroo

[![CI](https://github.com/officialstatebusiness/tweakaroo/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/officialstatebusiness/tweakaroo/actions/workflows/ci.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey.svg)
![Windows 10/11: first version](https://img.shields.io/badge/Windows-10%2F11%20first%20version-lightgrey.svg)
![Linux: first version](https://img.shields.io/badge/Linux-first%20version-lightgrey.svg)
![Status: alpha](https://img.shields.io/badge/status-alpha-yellow.svg)

**Make your desktop yours: one-click themes, live effects, widgets and a streaming studio, with a single
switch that puts everything back.**

Tweakaroo is a desktop customizer for the Mac (Swift, no outside libraries) with a Windows port
(C#, WPF) and a smaller, first Linux version (Python, GTK 3). Everything it draws lives in overlay windows, and the only things it changes are your own
user settings, which it records first so it can restore them. It is an alpha and a personal project.

![The Themes page: 28 one-click looks](docs/screenshots/panel-themes.jpg)

| | |
|---|---|
| ![An animated desktop background: a sunset over a glowing grid](docs/screenshots/desktop-synth-grid.jpg) | ![The infinity mirror: the screen-edge light repeated inwards](docs/screenshots/effect-infinity-mirror.jpg) |
| ![Kristal Command's overview, with sample data](docs/screenshots/kristal-overview.jpg) | ![A full-screen "Starting soon" scene with a countdown](docs/screenshots/scene-starting-soon.jpg) |

<sub>Every picture here is drawn by the app itself in CI (`--snapshot`, `--render-fx`, `--kristal-show`)
with throwaway settings and sample data. Shots of a full desktop still need a real Mac; see
[the shot list](docs/screenshots/README.md).</sub>

## Try it

Downloads of this alpha: **[Windows](https://github.com/officialstatebusiness/tweakaroo/releases/download/windows-linux-2.0.0-alpha.1/Tweakaroo-windows-x64.exe)** and
**[Linux](https://github.com/officialstatebusiness/tweakaroo/releases/download/windows-linux-2.0.0-alpha.1/Tweakaroo-linux.tar.gz)**. There is no Mac download yet:
[build it from source](#build-from-source) (one command). If you are signed in to GitHub, every
[CI run](https://github.com/officialstatebusiness/tweakaroo/actions/workflows/ci.yml) also keeps the builds for 14 days under **Artifacts**.

- **Mac:** unzip `Tweakaroo-mac.zip` and open `Tweakaroo.app` (a CI artifact is a zip around that zip).
  It isn't notarized, so the first time macOS blocks it: open **System Settings › Privacy & Security**
  and click **Open Anyway**.
- **Windows:** run `Tweakaroo-windows-x64.exe` (`Tweakaroo.exe` in a CI artifact). It is unsigned, so
  Windows warns first: click **More info › Run anyway**. CI starts it on a virtual Windows machine, but
  nobody has used it on a real PC yet, so expect problems.
- **Linux:** unpack `Tweakaroo-linux.tar.gz` and run `./install.sh` inside it. It installs into your home
  folder, never asks for root, changes no settings, and tells you which packages are missing, if any
  (on Ubuntu and Debian: `python3-gi python3-gi-cairo gir1.2-gtk-3.0`). Then open Tweakaroo from your apps
  menu. `~/.local/lib/tweakaroo/uninstall.sh` removes it. CI starts it on two virtual desktops, but it has
  not been used on a real PC yet either.

**The way out:** Control + Option + Command + 0 turns every effect off and on again (Ctrl + Alt + T on
Windows), Esc closes any overlay, and **Restore my Mac** (**Restore everything** on Windows and Linux)
puts back every system setting Tweakaroo has changed. On Linux there is no built-in shortcut: the command
`tweakaroo --restore` does it too, even after a crash or from a text console, and you can bind it to a key
in your desktop's keyboard settings.

## What works where

"Yes" means it is built and passes the checks described under
[Continuous integration](#continuous-integration). Only the Mac version has been used on a real computer.

| | Mac | Windows | Linux |
|---|---|---|---|
| Control panel | Yes | Yes | Yes, 6 pages |
| 28 themes with matching colours | Yes | Yes | Yes |
| Matching wallpaper | Yes | No, animated desktop only | GNOME, Cinnamon, MATE, Xfce and KDE Plasma |
| System accent colour and dark mode | Yes | Dark mode | GNOME (accent colour from GNOME 47) |
| Desktop backgrounds | 15 | 15 | 15 |
| Screen-edge light, tint, scanlines, vignette | Yes | Yes | Yes, with compositing on |
| Pointer trails and click effects | Yes | Yes | X11 sessions only |
| Widgets | 40 kinds | Yes | 20 kinds |
| Skins | 9 | 8 | 8, on widgets |
| Restore everything, also after a crash | Yes | Yes | Yes |
| Border on the front window, app animations | Yes | Yes | No |
| Own taskbar and takeover | Yes | Yes | No |
| Panic shortcut, menu bar or tray icon | Yes | Yes | No |
| Studio, characters, Kristal Command | Yes | Yes, with less in Studio | No |
| Screen recorder | Yes | Switches on the system's | No |
| Lumina video editor, Mac settings | Yes | No | No |

On Linux, what is possible depends on the desktop. Tweakaroo finds out when it starts, and anything that
can't work there is shown greyed out with the reason (`tweakaroo --check` prints the same list):

| Linux session | Backgrounds, widgets, edge light | Trails and clicks |
|---|---|---|
| X11, any desktop | Yes (the edge light needs compositing) | Yes |
| Wayland on Sway, Hyprland, KDE Plasma, COSMIC and similar | Yes, with the `gtk-layer-shell` package | No: Wayland doesn't tell apps where the pointer is |
| Wayland on GNOME | Through XWayland; **not tried yet** | No, same reason |

## Features

This is the full list, on the Mac. See the table above for Windows and Linux.

**Looks**

- **Themes:** 28 one-click looks (27 plus the stock look), with your own colours, an accent colour, dark
  mode and a wallpaper drawn to match.
- **Skins:** 9 styles that restyle widgets, the taskbar, window frames and the chat overlay together.
- **Pointer:** 5 trails and 4 click effects.
- **Screen:** 4 glowing screen-edge styles, an "infinity mirror", a border that follows the front
  window, a tinted menu bar, a glow under the Dock, tint, scanlines and vignette.
- **Desktop:** 15 backgrounds (13 of them animated), a still wallpaper and 6 taskbar styles.
- **App animations:** 4 launch effects, a name tag when you switch apps, and 6 startup screens.

**On the desktop**

- **Widgets:** 40 kinds in 5 sizes: clocks, system meters, notes, a to-do list, habits, a calculator,
  pictures, web and video, clipboard history, a screenshot shelf and more.
- **Characters:** 8 small dancers with 8 dances, or a party mix that changes move every four beats.
- **Stash:** a folder drawn as one of 6 objects. Drop files on it and they move in; it never overwrites
  a file. "Tidy now" groups the files on your desktop into stashes.
- **Takeover:** hides the Dock, the menu bar and the desktop icons, adds Tweakaroo's own taskbar, and
  gives them all back when you turn it off.

**Tools**

- **Studio:** your camera on screen with shapes, backgrounds and 14 distortions; a read-only live chat
  overlay that can hide people or words, slow down or delay messages, show only subscribers and
  moderators, show your chat rules and a live status card, and fold to a small bar; 5 templates and
  saved layouts; a screen tile; 3 full-screen scenes such as "Be right back"; a stream frame. Studio lays out the screen for streaming software; it doesn't send video itself.
- **Screen recorder:** system sound and microphone, up to the screen's own resolution, 30 or 60 frames
  a second, H.264 or HEVC. Recordings go to `Movies/Tweakaroo Recordings`.
- **Lumina:** a small multi-lane video editor with split, trim, slip and ripple delete, 14 distortions,
  editing proxies for big files, and 5 export presets up to 4K.
- **Kristal Command:** a dashboard for your own social media accounts, in 8 sections: Overview, Content,
  Insights, Planner, Inbox, Audience, Accounts, and Sync & import. It reads a video site, a short-video
  app and a photo app through their official APIs with your own keys, and imports export files for
  everything else. It reminds you to post but never posts for you.
- **Graphics:** quality presets, frame-rate and resolution caps, a game guard that pauses effects while
  a full-screen app or game is in front, and a battery saver.
- **Mac settings:** 41 switches for hidden system preferences (Dock, Finder, windows and motion,
  screenshots), Dock spacers and start at login.
- **Quick panel** from the menu bar icon, and **settings search** with Command + F.

## Build from source

### Mac

You need macOS 14 or later and Xcode or Apple's Command Line Tools. Nothing else: the app uses only
what comes with macOS, and the build downloads nothing.

```bash
./build.sh          # builds build/Tweakaroo.app (signed ad hoc for this Mac)
./build.sh run      # builds and opens it
swift test          # unit tests
./build.sh check    # the app's own checks: every effect, every page, no window, no settings changed
```

- To sign with a code-signing certificate from your own keychain, so macOS keeps the camera and
  microphone permissions between rebuilds: `TWEAKAROO_SIGN_ID="Your Certificate Name" ./build.sh`.
- Some toolchains put a library search path inside your home folder into what they build. The script
  takes it out, so the built app does not carry your user name.

### Windows

With the .NET 9 SDK, on Windows or any other system:

```bash
dotnet publish Windows/src/Tweakaroo.csproj -c Release -o Windows/publish
dotnet test Windows/tests/Tweakaroo.Tests -c Release
dotnet run --project Windows/kristal-tests -c Release
```

The result is `Windows/publish/Tweakaroo.exe`, one self-contained 64-bit file. The unit tests and the
Kristal engine checks run on any system. On a Mac, `Windows/build.sh` does the same build and downloads
the SDK into `Windows/tools` first if you don't have it; `Windows/build.sh kit` also lays out a folder
to carry to a PC.

### Linux

There is nothing to compile. Run it from the source folder, or make the package:

```bash
Linux/bin/tweakaroo                                          # run without installing
python3 Linux/package.py                                     # makes Linux/build/Tweakaroo-linux.tar.gz
cd Linux && python3 -m unittest discover -s tests -t .       # unit tests, on any system, without GTK
```

It needs Python 3.9 or later, GTK 3 and PyGObject, which most desktops already have. The unit tests use
throwaway folders and a pretend desktop. `Linux/tests/display_check.py` starts the real app on a virtual
screen; its first lines say how.

### Continuous integration

[`ci.yml`](.github/workflows/ci.yml) runs on every pull request and every push to `main` (Markdown-only
changes skip it):

| Job | Runner | Steps |
|---|---|---|
| Mac (Swift) | macOS | `./build.sh`, `swift test`, the app's self-test and Kristal checks, pictures of every page and effect; uploads the zipped app and the pictures |
| Windows (C#) | Windows | `dotnet publish`, the Kristal engine checks, `dotnet test`; then starts the exe with `--smoke-test`, which opens every page, turns effects and widgets on, flips each Windows setting it knows, restores them and compares; uploads the exe and the pictures |
| Linux (Python, GTK 3) | Ubuntu | unit tests; package, install and uninstall; starts the app on a virtual X11 screen and a virtual Wayland desktop (Sway) and checks the panel, effects, widgets, clicks passing through, and restore after a crash; uploads the package and the pictures |

[`release.yml`](.github/workflows/release.yml) tests and builds the three apps and publishes a pre-release with
checksums when a `v*` tag is pushed.

The unit tests cover what can be checked without a screen, and each bug they found has a regression
test: reading saved settings (a missing, unreadable or unknown value costs only that one setting, never
the whole file or the widget layout), theme and colour maths, file safety (the stash never overwrites,
a damaged key vault opens empty, importing the same file twice changes nothing) and the Kristal parsers
(impossible dates are rejected, not rolled over or thrown).

## Architecture

```
Sources/Tweakaroo/              Mac app: one Swift executable, no outside libraries
  App.swift                     entry point; picks a mode from command-line flags
  Model.swift                   settings, themes, colour maths
  Engine.swift, Effects.swift   overlay windows and the effects drawn in them
  Skins.swift, Shell.swift      skins, animated desktops, taskbar
  Widgets*.swift, Chibi.swift   widgets, stash, characters
  Takeover.swift                hides and restores the Dock, menu bar and desktop icons
  SystemTweaks.swift            the system preference switches and "Restore my Mac"
  Studio.swift, Templates.swift, ScreenTile.swift    camera, chat, scenes, recorder
  Panel.swift, QuickPanel.swift, Search.swift        the settings window and menu bar panel
  Lumina/                       video editor: model, desk (state, undo), media, render, UI
  Kristal/                      social dashboard: engine (K*.swift) and views (KUI*.swift)
Tests/TweakarooTests/           Mac unit tests (XCTest)
Windows/src/                    Windows app (C#, WPF, .NET 9)
  Kristal/Core/                 the dashboard engine, with no UI code
  Kristal/UI/                   its windows
Windows/tests/                  Windows unit tests (xUnit; run on any system)
Windows/kristal-tests/          console runner for the Kristal engine checks
Windows/kit/                    read-me and build file for the folder carried to a PC
Linux/tweakaroo/                Linux app (Python, GTK 3, Cairo)
  detect.py                     which desktop this is, and why something can't work on it
  core.py, journal.py           themes and settings; records each setting before changing it
  backends.py                   the settings of GNOME, KDE Plasma, Xfce, Cinnamon and MATE
  scenes.py, effects.py, widgets.py    the drawing
  host.py, panel.py, app.py     the windows, the control panel, starting up
Linux/tests/                    Linux unit tests, and the check on a virtual screen
docs/screenshots/               screenshots, and the list of shots to take
ASSETS.md                       every outside sound, picture, font and library, with its licence
```

**One process, many overlay windows.** Every effect is a borderless, click-through window above or below
your other windows, one per display. Effects are animation layers and particle emitters drawn in code:
the apps ship no sound, font or image files apart from the Windows app icon (the pictures in `docs/` are
screenshots). Overlays pause when they are covered or the screen sleeps, and the Graphics page caps
their frame rate and resolution.

**Settings are plain JSON, read field by field.** On the Mac each area (effects, widgets, studio, stream
layouts) is a JSON value in the app's own preferences; the originals of changed system settings are a
property list beside them. On Windows the areas are JSON files in `%APPDATA%\Tweakaroo`, written to a
temporary file and then moved into place; on Linux they are in `~/.config/tweakaroo`, written the same way. A value that is missing, unreadable or from a newer version
falls back to its default on its own, and one unreadable widget or saved layout is skipped, so older
and newer settings files still open.

**Changes are reversible by design.** Tweakaroo only touches per-user settings. The first time it
changes one, it records the original value; "Restore my Mac" writes every original back, removes Dock
spacers and restores the wallpaper. It never needs administrator rights.

**Kristal keeps logic and screens apart.** The engine (storage on the system's built-in database
library, sync, connectors, insights, planner, import, key vault) has no UI code, which is why the
Windows engine checks run as a plain console program. Account keys are sealed with AES-GCM. The sealing
key stays in the system's protected key storage: on the Mac it never leaves this device, and on
Windows it is protected by your user account. Sign-in goes through your browser with PKCE and a
loopback address.

**Check modes.** The Mac binary takes flags that run it with throwaway settings, for tests and
pictures: `--selftest`, `--snapshot DIR`, `--render-fx DIR`, `--kristal-test`, `--kristal-show DIR`,
`--lumina-test DIR`, `--escape-test`, `--widget-test`, `--measure` and others (see `App.swift`).

## Limits

- **Alpha.** Expect rough edges.
- **Windows and Linux have never been used on a real PC.** CI starts both on virtual machines and checks
  the panel, effects and restore there. That says nothing about real graphics cards, several screens,
  high-resolution scaling or other programs running beside them.
- **Linux is a first version.** It has fewer features (see [the table](#what-works-where)). KDE Plasma,
  Xfce, Cinnamon and MATE wallpaper settings are only tested against pretend ones, and GNOME on Wayland has
  not been tried. Full-screen games don't pause the effects there; use the main switch first.
- **Not notarized or signed for distribution.** The Mac build is signed ad hoc and the Windows exe is
  unsigned, so both systems warn before the first launch.
- **Needs macOS 14 or later**, 64-bit Windows 10 or 11, or a Linux desktop with GTK 3 and Python 3.9.
- **Windows has less:** 8 skins instead of 9, no Lumina editor, no Mac-settings pages, no recorder of
  its own (it switches on the system's), and no camera backgrounds or distortions. It has a "Windows
  look" page instead.
- **Some Mac settings may be ignored** by newer versions of macOS (a few Dock and preview timings).
- **The taskbar is on the main display only.**
- **No direct streaming.** Studio lays out the screen; streaming software sends the video.
- **The Studio chat key is not in protected storage.** Kristal's account keys are sealed, but the
  optional key for the live chat overlay is kept in ordinary settings.
- **Kristal sign-ins expire:** test-mode sign-ins for the video site last 7 days and others 60 or 180
  days. Suggestions need at least 8 scored posts, and reminders need the built `.app`.
- **An unknown widget is dropped.** A widget kind from a newer version is skipped rather than costing
  the whole layout, and the next save leaves it out.

## Age requirement

The app asks for this before anything starts, so the README says it word for word:

Tweakaroo is made for adults. It is intended for people 18 and older and is not directed at children.

You must be at least 18 years old to use the App. By using it, you confirm that you are.

The first time the app opens it shows these sentences with a box to tick, "I am 18 or older". Nothing
in the app starts before the box is ticked.

## Licence

MIT licence: see [LICENSE](LICENSE). What comes from outside this project is listed in
[ASSETS.md](ASSETS.md).
