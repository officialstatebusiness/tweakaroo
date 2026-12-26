# Screenshots

## Already here (drawn by the app in CI)

The Mac CI job runs the app's picture modes on every pull request and keeps the results as the
`Tweakaroo-mac-pictures` artifact: every panel page (`--snapshot`), every effect, wallpaper, skin and
scene (`--render-fx`) and every Kristal section with sample data (`--kristal-show`). These six were
picked from it, resized to 1200 px wide and saved as JPEG:

| File | What it shows |
|---|---|
| `panel-themes.jpg` | The Themes page (README hero) |
| `desktop-synth-grid.jpg` | The synth-grid animated background |
| `effect-infinity-mirror.jpg` | The edge light with the infinity mirror |
| `kristal-overview.jpg` | Kristal Command's overview, sample data |
| `scene-starting-soon.jpg` | The "Starting soon" scene in the Neon theme |
| `panel-studio.jpg` | The Studio page (spare) |

To refresh them, download the artifact from a green CI run and replace the files.

## Still to take on a real Mac

CI can't show a whole desktop: real windows, the taskbar over other apps, widgets with real files,
the camera. These shots need a real Mac screen.

## Before you start

- Build a fresh copy: `./build.sh run`.
- Use a clean user account, or at least a clean desktop: no personal files, names, mail, chats or
  browser tabs anywhere on screen. The clipboard history widget, the screenshot shelf, the stash and
  the Studio screen tile all show real content, so fill them with neutral demo files first.
- Hide or crop the menu bar clock and anything with an account name.
- No other company's logos, products or people on screen (including in wallpapers, web widgets or
  video clips).
- Size: capture at the Mac's native resolution, then save as JPEG 1200 px wide (about 100-200 KB),
  like the pictures already here.

## The shots

Save each one with exactly this name in this folder (`docs/screenshots/`), as JPEG, 1200 px wide.

| # | File name | What to show | How to get there |
|---|---|---|---|
| 1 | `desktop-theme.jpg` | The whole desktop in a vivid theme: animated background, Tweakaroo's taskbar, screen-edge glow, a front-window border and two or three widgets. | Pick a theme, turn on Takeover, add a few widgets. A neutral window in front. |
| 2 | `widgets.jpg` | About six widgets of different kinds and sizes, two dancing characters and one stash drawn as an object. | Panel › Widgets. Use demo notes, a demo to-do list and a stash of demo files. |
| 3 | `studio-live.jpg` | A Studio template on screen: camera shape, sample chat lines and the stream frame. Point the camera at an object, or use a camera background; no face. | Panel › Studio › Templates. |
| 4 | `lumina.jpg` | The Lumina editor with two clips on the timeline and a distortion applied. | Run the app binary with `--lumina-show <folder>`: it opens the editor on built-in test clips. |

The app binary is at `$(swift build -c release --scratch-path .build --show-bin-path)/Tweakaroo`.

## After taking them

Shots 1 and 2 belong in the README's picture table (a full desktop sells the app better than any
single page); 3 and 4 can go under Features. Use `![What it shows](docs/screenshots/desktop-theme.jpg)`.
