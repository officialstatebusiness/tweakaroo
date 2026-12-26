# Tweakaroo

[![CI](https://github.com/officialstatebusiness/tweakaroo/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/officialstatebusiness/tweakaroo/actions/workflows/ci.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey.svg)
![Windows 10/11 (untested)](https://img.shields.io/badge/Windows-10%2F11%20(untested)-lightgrey.svg)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange.svg)
![C# / .NET 9](https://img.shields.io/badge/C%23-.NET%209-purple.svg)
![Status: alpha](https://img.shields.io/badge/status-alpha-yellow.svg)

Tweakaroo changes how your computer looks and adds a few tools on top: one-click themes, pointer and
screen-edge effects, animated desktops, desktop widgets, a stash for loose files, a camera-and-chat
studio, a screen recorder, a small video editor and a dashboard for your own social accounts. It does
all of it with overlay windows and your own user settings, never by patching the system, and it can
put everything back with one click. The Mac app is one Swift package with no outside libraries; the
Windows app is a C#/WPF port. It is a personal project in an early (alpha) state. The Mac version is
the one that gets used and tested. The Windows version builds and passes its checks in CI, but **it has
never been run on a real PC**.

Tweakaroo is made for adults. It is intended for people 18 and older and is not directed at children.

You must be at least 18 years old to use the App. By using it, you confirm that you are.

The first time the app opens it shows these sentences with a box to tick, "I am 18 or older". Nothing
in the app starts before the box is ticked.

## Screenshots

> **Placeholders.** These need the real Mac screen and have not been taken yet. The exact list of shots
> is in [`docs/screenshots/README.md`](docs/screenshots/README.md).

| | |
|---|---|
| *Screenshot to come: the Themes page* (`docs/screenshots/panel-themes.png`) | *Screenshot to come: a themed desktop* (`docs/screenshots/desktop-theme.png`) |
| *Screenshot to come: widgets, characters and a stash* (`docs/screenshots/widgets.png`) | *Screenshot to come: Studio* (`docs/screenshots/studio.png`) |
| *Screenshot to come: the Lumina editor* (`docs/screenshots/lumina.png`) | *Screenshot to come: Kristal Command with sample data* (`docs/screenshots/kristal-overview.png`) |

## Features

**Looks**

- **Themes:** 28 one-click looks (27 plus the stock look), with your own colours, an accent colour, dark
  mode and a wallpaper drawn to match.
- **Skins:** 9 styles that restyle widgets, the taskbar, window frames and the chat overlay together.
- **Pointer effects:** 5 trails and 4 click effects.
- **Screen effects:** 4 glowing screen-edge styles, an "infinity mirror", a border that follows the
  front window, a tinted menu bar, a glow under the Dock, tint, scanlines and vignette.
- **Desktop:** 15 animated backgrounds, a still wallpaper and 6 taskbar styles.
- **App animations:** 4 launch effects, a name tag when you switch apps, and 6 startup screens.

**On the desktop**

- **Widgets:** 41 kinds in 5 sizes: clocks, system meters, notes, a to-do list, habits, a calculator,
  pictures, web and video, clipboard history, a screenshot shelf and more.
- **Characters:** 8 small dancers with 8 dances, or a party mix that changes move every
  four beats.
- **Stash:** a folder drawn as one of 6 objects; drop files on it and they move in. "Tidy now" groups the
  files on your desktop into stashes.
- **Takeover:** hides the Dock, the menu bar and the desktop icons, adds Tweakaroo's own taskbar, and
  gives them all back when you turn it off.

**Tools**

- **Studio:** your camera on screen with shapes, backgrounds and 14 distortions; a read-only live chat
  overlay; 5 templates and saved layouts; a screen tile; 3 full-screen scenes ("Be right back" and
  others); a stream frame. Studio lays out the screen; it does not send video anywhere itself.
- **Screen recorder:** system sound and microphone, up to the screen's own resolution, 30 or 60 frames
  a second, two video formats. Recordings go to `Movies/Tweakaroo Recordings`.
- **Lumina:** a small multi-lane video editor with split, trim, slip and ripple delete, 14 distortions,
  editing proxies for big files, and 5 export presets up to 4K.
- **Kristal Command:** a dashboard for your own social media accounts in 8 sections (overview, content,
  insights, planner, inbox, audience, accounts, sync and import). It reads a video site, a short-video
  app and a photo app through their official APIs with your own keys, and imports files for everything
  else. It reminds you to post but never posts for you.
- **Graphics:** quality presets, frame-rate and resolution caps, a game guard that pauses effects while
  a full-screen app or game is in front, and a battery saver.
- **Mac settings:** 41 switches for hidden system preferences (Dock, Finder, windows and motion,
  screenshots), Dock spacers and start at login.
- **Quick panel** from the menu bar icon, and **settings search** with Command + F.

**A way out is always there.** Control + Option + Command + 0 turns every effect off (and back on), Esc
closes any overlay, and the System page has "Restore my Mac", which puts back every system setting
Tweakaroo has changed. On Windows the global switch is Ctrl + Alt + T.

The voice changer from the personal version is not part of this copy.

## Build

### Mac

You need a Mac with macOS 14 or later and Xcode or Apple's Command Line Tools. Nothing else: the Mac
app uses only what comes with macOS, and the build downloads nothing.

```bash
./build.sh
```

The app appears at `build/Tweakaroo.app`. `./build.sh run` builds and opens it.

Run the unit tests:

```bash
swift test
```

Run the app's own checks with no window and no settings changed:

```bash
./build.sh check
```

That builds the release binary, runs `--selftest` (every effect in invisible windows), and writes a
picture of every effect and every panel page to a temporary folder.

Good to know:

- The app is signed for your own Mac only (ad hoc) and is not notarized. To sign with a code-signing
  certificate from your own keychain instead, so macOS keeps the camera and microphone permissions
  between rebuilds, name it: `TWEAKAROO_SIGN_ID="Your Certificate Name" ./build.sh`.
- Some toolchains put a library search path inside your home folder into what they build. The script
  takes it out of the app, so the built app does not carry your user name.

### Windows

**Never tested on a real PC.** CI builds it and runs its tests on a Windows runner, but nobody has run
the app on Windows yet, so expect problems.

On Windows, with the .NET 9 SDK installed:

```bash
dotnet publish Windows/src/Tweakaroo.csproj -c Release -o Windows/publish
dotnet test Windows/tests/Tweakaroo.Tests -c Release
dotnet run --project Windows/kristal-tests -c Release
```

The result is `Windows/publish/Tweakaroo.exe`, one self-contained 64-bit file. The tests and the
Kristal engine checks run on any system with the .NET 9 SDK.

To cross-build it on a Mac instead:

```bash
cd Windows
./build.sh
```

The first run downloads the .NET 9 SDK into `Windows/tools` (about 600 MB) and the packages the app
needs. `./build.sh kit` also lays out a folder to carry to a PC, with the read-me and `BUILD.bat` from
`Windows/kit`.

### Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on every push and pull request:

| Job | Runner | What it does |
|---|---|---|
| Mac (Swift) | macOS | `./build.sh` (ad hoc, no signing certificate), then `swift test`. Uploads the `.app`. |
| Windows (C#) | Windows | `dotnet publish` of the exe, the unit tests, and the Kristal engine checks. Uploads the `.exe`. |

The unit tests cover the logic that can be checked without a screen: reading saved settings (and
falling back to defaults when a file is missing or broken), theme and colour maths, file-safety rules,
and the Kristal parsers.

## Architecture

```
Sources/Tweakaroo/            Mac app (Swift, one executable target)
  App.swift                   entry point; picks a mode from command-line flags
  Model.swift                 settings models, themes, colour maths
  Engine.swift, Effects.swift overlay windows and Core Animation effects
  Skins.swift, Shell.swift    skins, animated desktops, taskbar
  Widgets*.swift, Chibi.swift widgets, stash, characters
  Takeover.swift, SystemTweaks.swift   hide and restore system pieces; preference switches
  Studio.swift, Templates.swift, ScreenTile.swift   camera, chat, scenes, recorder
  Panel.swift, QuickPanel.swift, Search.swift       the settings window and menu bar panel
  Lumina/                     video editor: model, desk (state, undo), media, render, UI
  Kristal/                    social dashboard: core logic (K*.swift) and views (KUI*.swift)
Tests/TweakarooTests/         Mac unit tests
Windows/src/                  Windows app (C#, WPF, .NET 9)
  Kristal/Core/               portable dashboard engine (no WPF)
  Kristal/UI/                 its WPF windows
Windows/tests/                Windows unit tests (xUnit)
Windows/kristal-tests/        console runner for the Kristal engine checks
```

**One process, many overlay windows.** Every effect is a borderless, click-through window above or
below your other windows, one per display. Effects are Core Animation layers and particle emitters
drawn in code: there are no image, sound or font files in the repository. Overlays pause when they are
covered or the screen sleeps, and the graphics page caps their frame rate and resolution.

**Settings are plain JSON.** On the Mac each area (effects, widgets, studio, and the originals of any
system setting Tweakaroo changed) is a JSON blob in the app's own preferences. On Windows the same
areas are JSON files in `%APPDATA%\Tweakaroo`, written to a temporary file first and then moved into
place. Decoding tolerates missing fields, so an older settings file still opens.

**Changes are reversible by design.** Tweakaroo only touches per-user settings. The first time it
changes one it records the original value; "Restore my Mac" writes every original back, removes Dock
spacers and restores the wallpaper. It never needs administrator rights.

**Kristal keeps logic and screens apart.** The engine (storage on the system's built-in SQLite, sync,
connectors, insights, planner, import, vault) has no UI code, which is why the Windows engine checks
run as a plain console program. Account secrets are sealed with AES-GCM; the key lives in the Mac
keychain (this device only) or behind the Windows user data-protection API. Sign-in goes through your
browser with PKCE and a loopback port.

**Check modes.** The Mac binary takes flags that run it without touching your settings, for tests and
pictures: `--selftest`, `--snapshot DIR`, `--render-fx DIR`, `--kristal-test`, `--kristal-show DIR`,
`--lumina-test DIR`, `--escape-test`, `--widget-test`, `--measure` and others (see `App.swift`). Each
uses throwaway settings and a temporary Kristal folder.

## Limits

- **Alpha.** Expect rough edges.
- **Windows has never been run on a real PC.** CI proves it compiles and that its logic tests pass, not
  that the app works.
- **Not notarized or signed for distribution.** The Mac build is signed ad hoc for your own Mac; the
  Windows exe is unsigned, so both systems will warn before the first launch.
- **Needs macOS 14 or later**, or 64-bit Windows 10 or 11.
- **Windows has less.** No Lumina editor, no Mac-settings pages, no built-in recorder (it switches on
  the system's own), no camera backgrounds or distortions. It has a "Windows look" page instead.
- **Some Mac settings may be ignored** by newer versions of macOS (a few Dock and preview timings).
- **The taskbar is on the main display only.**
- **No direct streaming.** Studio lays out the screen for streaming software; it doesn't send video.
- **The Studio chat key is not in protected storage.** Kristal's account keys are sealed, but the
  optional key for the live chat overlay is kept in ordinary settings.
- **Kristal sign-ins expire:** test-mode sign-ins for the video site last 7 days and others 60 or 180
  days; suggestions need at least 8 scored posts; reminders need the built `.app`.
- **Screenshots in this README are placeholders** until they are taken on a real Mac.

## What is in this folder

| Folder or file | What it is |
|---|---|
| `Sources/` | The Mac app (Swift). |
| `Tests/` | Mac unit tests. |
| `Package.swift`, `build.sh` | Build the Mac app. |
| `Windows/src/` | The Windows app (C#, WPF). Never tested on a real PC. |
| `Windows/tests/` | Windows unit tests. |
| `Windows/kristal-tests/` | Runs the Windows Kristal engine checks. |
| `Windows/build.sh` | Cross-builds the Windows app on a Mac. |
| `Windows/kit/` | The read-me and the build file that go into the packaged Windows folder. |
| `.github/workflows/` | CI for both apps. |
| `docs/screenshots/` | Where the screenshots go, and the list of shots to take. |
| `ASSETS.md` | Every sound, picture, font and code library, with its source and licence. |

Not in this folder: anything already built, build tools, keys, tokens, saved settings and personal
data. Kristal asks you for your own keys when you connect an account and keeps them in your system's
protected storage.

## Licence

MIT licence: see the LICENSE file. What comes from outside this project is listed in `ASSETS.md`.
