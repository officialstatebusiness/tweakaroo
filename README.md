# Tweakaroo

Tweakaroo changes how your computer looks and adds a few tools on top. It is a personal project in an
early (alpha) state. The Mac version is the one that gets used and tested. A Windows version is in the
`Windows` folder, and **it has never been tested on a real PC**.

Tweakaroo is made for adults. It is intended for people 18 and older and is not directed at children.

You must be at least 18 years old to use the App. By using it, you confirm that you are.

The first time the app opens it shows these sentences with a box to tick, "I am 18 or older". Nothing
in the app starts before the box is ticked.

## What it does

- **Looks:** themes, pointer and click effects, glowing screen edges, animated desktops, app animations.
  It only uses overlay windows and your own user settings. It never patches the system.
- **Desktop items:** widgets, small dancing characters, folders for your files.
- **Takeover:** hides the Dock, the menu bar and the desktop icons, and puts them back.
- **Studio:** camera on screen, a read-only live chat overlay, scenes, a screen recorder.
- **Lumina:** a small video editor.
- **Kristal Command:** a social media dashboard for your own accounts. It reads a video site, a
  short-video app and a photo app through their official APIs with your own keys, and imports files for
  everything else. It never posts for you.

A way out is always there: **Control + Option + Command + 0** turns every effect off (and back on), and
the System page has "Restore my Mac".

The voice changer from the personal version is not part of this copy.

## What is in this folder

| Folder or file | What it is |
|---|---|
| `Sources/` | The Mac app (Swift). |
| `Package.swift`, `build.sh` | Build the Mac app. |
| `Windows/src/` | The Windows app (C#, WPF). Never tested on a real PC. |
| `Windows/build.sh` | Cross-builds the Windows app on a Mac. |
| `Windows/kristal-tests/` | Runs the Windows Kristal engine checks on a Mac. |
| `Windows/kit/` | The read-me and the build file that go into the packaged Windows folder. |
| `ASSETS.md` | Every sound, picture, font and code library, with its source and licence. |

## What is not in this folder

- Anything already built (apps, `.exe` files) and build tools.
- Keys, tokens, saved settings and personal data. Kristal asks you for your own keys when you connect
  an account and keeps them in your system's protected storage.

## Build the Mac app

You need a Mac with macOS 14 or later and Xcode or Apple's Command Line Tools. Nothing else: the Mac
app uses only what comes with macOS, and the build downloads nothing.

```bash
./build.sh
```

The app appears at `build/Tweakaroo.app`.

Good to know:

- The app is signed for your own Mac only (ad hoc) and is not notarized. To sign with a code-signing
  certificate from your own keychain instead, so macOS keeps the camera and microphone permissions
  between rebuilds, name it: `TWEAKAROO_SIGN_ID="Your Certificate Name" ./build.sh`.
- Some toolchains put a library search path inside your home folder into what they build. The script
  takes it out of the app, so the built app does not carry your user name.
- `./build.sh run` builds and opens the app.

### Check it without opening it

This runs with no window and changes no settings:

```bash
BIN="$(swift build -c release --scratch-path .build --show-bin-path)/Tweakaroo"
"$BIN" --selftest
```

`./build.sh check` runs more checks and writes pictures to a temporary folder.

Last checked on 22 December 2026 (macOS 27.3.1, Xcode 27.3, Swift 6.4.4, Apple silicon): the build and
the self-test passed from a fresh copy of this folder.

## Windows

**Never tested on a real PC.** The Windows version has only been cross-built on a Mac. Nobody has run
it on Windows yet, so expect problems.

To cross-build it on a Mac:

```bash
cd Windows
./build.sh
```

The first run downloads Microsoft's .NET 9 SDK into `Windows/tools` (about 600 MB) and the packages the
app needs. The result is `Windows/publish/Tweakaroo.exe`. `./build.sh kit` also lays out a folder to
carry to a PC, with the read-me and `BUILD.bat` from `Windows/kit`. Those have never been run on a PC
either.

Last checked on 22 December 2026: the cross-build finished on a Mac. The result was not run.

## Licence

No licence has been chosen yet, so there is no licence file here. What comes from outside this project
is listed in `ASSETS.md`.
