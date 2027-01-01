# Assets and code libraries

Everything in this folder that is not plain program code written for Tweakaroo, with where it came from
and its licence. Last checked on 31 December 2026 against the files themselves. This is a record, not
legal advice.

Short version: this folder holds program code, two icon files and screenshots of the app. It has no
sound files, no photos or textures, no font files, no AI model files and no copies of other people's
code libraries.

## Sounds

There are no sound files in this folder. The apps play two of the computer's own alert sounds by name
(on a Mac "Glass" and "Pop"; on Windows a system sound when a timer widget ends).

## Pictures

| File | Source | Licence |
|---|---|---|
| `Windows/src/Tweakaroo.ico` | Tweakaroo's own icon: a lightning bolt on a rounded square | Part of this project |
| `Linux/share/local.tweakaroo.Tweakaroo.svg` | The same lightning bolt, drawn for this project as a vector picture | Part of this project |
| `docs/screenshots/*.jpg` | Screenshots of Tweakaroo, drawn by the app itself in CI (`--snapshot`, `--render-fx`, `--kristal-show`) with sample data | Part of this project |

- Every other picture the apps show (themes, widgets, characters, effects, the Mac icon) is drawn by
  code when the app runs. The Mac build makes the app icon by running the app with `--icon`.
- Small symbols on the Mac (for example the icons beside the page names) are the system's built-in
  symbols, asked for by name. On Windows the small marks beside labels are plain shape characters
  (squares, circles, diamonds, arrows), which the computer's own fonts draw. No symbol or emoji
  pictures are in this folder.
- Emoji are not used as labels. They appear only as data: the lists Kristal uses to read the mood of
  comments, and a few made-up sample and test captions.

## Fonts

There are no font files in this folder. The code asks the computer for fonts by name: the system font
in its normal, rounded, serif and monospace designs on a Mac; Segoe UI, Segoe UI Black, Consolas, Tahoma
and Georgia on Windows; the desktop's own sans-serif, serif and monospace fonts on Linux.

## Voices and AI models

- There are no voice recordings, voice models or machine-learning model files in this folder.
- The Mac app uses text and picture features that are built into macOS (Apple's own frameworks,
  through public APIs). Nothing is downloaded for them.
- The widget word lists and "Daily line" texts (`Sources/Tweakaroo/WidgetsMore.swift`,
  `Windows/src/Words.cs`, and `Linux/tweakaroo/lines.json`, which is a copy of the daily lines) were written for this project. No outside source is recorded for them. A few
  lines are common sayings.
- Kristal's sample accounts and posts are made up by code (`KSample`), and its tests use made-up
  addresses ending in `.test`.

## Code libraries

No outside code library is copied into this folder.

| Library | Where it comes in | Licence | In this folder? |
|---|---|---|---|
| Apple system frameworks and the system's SQLite | Used by the Mac app through public APIs | Part of macOS | No |
| .NET 9 and WPF | The Windows app is built with them; a built `.exe` carries the .NET runtime inside | MIT (the SDK's `LICENSE.txt`), with its own third-party notices | No. `Windows/build.sh` downloads the SDK. |
| Microsoft.Web.WebView2 1.0.2903.40 | NuGet package named in `Windows/src/Tweakaroo.csproj` | A BSD-style licence from its maker (the package's `LICENSE.txt`) | No. Fetched when the Windows app is built. |
| GTK 3 | The Linux app's windows, through the copy on the computer | LGPL 2.1 or later | No |
| PyGObject | Lets the Linux app's Python code use GTK | LGPL 2.1 or later | No |
| Cairo and pycairo | The Linux app's drawing | LGPL 2.1 or MPL 1.1 | No |
| Pango | The Linux app's text | LGPL 2 or later | No |
| gtk-layer-shell (optional) | Effects and widgets on some Wayland desktops | LGPL 3 or later, with parts under MIT | No |
| Python 3 | Runs the Linux app | Python Software Foundation licence | No |

The Linux package holds only this project's own files; the libraries come from the computer's package
manager.

## Services the apps talk to when you use them

These are not assets, but they are other people's services:

- Kristal Command and the Studio chat overlay talk to a video site, a short-video app, a photo app and a
  live-stream site through their public APIs, with keys you enter yourself. No key is in this folder.
- The online video and web page widgets show the address you give them. Links from two video sites play
  through those sites' own embedded players.

## Left out of this folder

| What | Why |
|---|---|
| The voice changer (the `AlienVox` code, its Mac bridge and its Windows DLL build) | Left out of the public copy on purpose. |
| What the voice changer used: its sound library, its MP3 reader, sample textures, sprites and sounds, its icon and its preview pictures | They belonged to the voice changer and left with it. None of them is used by anything that remains. |
| Built programs (`Tweakaroo.app`, `Tweakaroo.exe`, `Tweakaroo-linux.tar.gz`) | Build output. |
| Build tools (`Windows/tools`) | Downloads, not part of the project. |
| Work folders, backups and measurements | Not part of the project. |
| Saved settings, keys and personal data | Private. None were in the source. |

Nothing was left out because its source was unknown.

## Names of other companies and products

The words a person sees in the apps use plain descriptions ("a video site", "a chat app") instead of
other companies' names. Real names remain only where they are needed:

- Operating system names and build requirements (for example "macOS 14", "Windows 10 or 11").
- The licence and source records in this file.
- Inside the program code, only where it cannot work otherwise: the web addresses and permission names
  of the public APIs and sign-in pages it talks to, the field names those services send, the column
  names of their export files, the web addresses it recognises in a link you paste, and the words a
  person may type into Kristal's "Ask" box. The code's own names, its comments and what it saves use
  plain descriptions. None of this text is shown on screen by the apps.
