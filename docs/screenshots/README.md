# Screenshots to take on the Mac

The main README shows placeholders until these exist. They need a real Mac screen: CI runners have no
display worth showing, and several shots need the camera, real windows or live effects.

## Before you start

- Build a fresh copy: `./build.sh run`.
- Use a clean user account, or at least a clean desktop: no personal files, names, mail, chats or
  browser tabs anywhere on screen. The clipboard history widget, the screenshot shelf, the stash and
  the Studio screen tile all show real content, so fill them with neutral demo files first.
- Hide or crop the menu bar clock and anything with an account name.
- No other company's logos, products or people on screen (including in wallpapers, web widgets or
  video clips).
- Size: full-resolution PNG at the Mac's native resolution (Retina is fine), then save at most
  2560 px wide. Keep each file under 1.5 MB if you can.
- Light and dark: one look is enough; the station (default) look reads best on the page.

## The shots

Save each one with exactly this name in this folder (`docs/screenshots/`).

| # | File name | What to show | How to get there |
|---|---|---|---|
| 1 | `panel-themes.png` | The settings window on **Themes**, with one vivid theme marked active. | Menu bar icon › Open panel › Themes. |
| 2 | `desktop-theme.png` | The whole desktop in that theme: animated background, Tweakaroo's taskbar, screen-edge glow, a front-window border and two or three widgets. | Pick a theme, turn on Takeover, add a few widgets. Window of your choice in front. |
| 3 | `screen-fx.png` | The **Screen FX** page with the infinity mirror on, so the effect shows around the panel itself. | Panel › Screen FX › Infinity mirror on. |
| 4 | `widgets.png` | The desktop with about six widgets of different kinds and sizes, two dancing characters and one stash (drawn as an object, not a plain folder). | Panel › Widgets. Use demo notes and a demo to-do list. |
| 5 | `studio.png` | A Studio template on screen: camera shape, sample chat lines and the stream frame. Point the camera at an object or turn it off and use a camera background, not a face. | Panel › Studio › Templates. Use the read-only chat with sample lines. |
| 6 | `lumina.png` | The Lumina editor with two clips on the timeline and a distortion applied. | Run the binary with `--lumina-show <folder>` (it opens the editor on built-in test clips). |
| 7 | `kristal-overview.png` | Kristal Command's **Overview** with the sample workspace only. No real accounts. | Run the binary with `--kristal-show <folder>`; it writes a picture of each section. Use the Overview one. |
| 8 | `mac-settings.png` | The **Dock** page of the Mac settings, with a couple of switches changed. | Panel › Dock. |
| 9 | `quick-panel.png` | The quick panel open under the menu bar icon. | Click the menu bar icon. |
| 10 | `system-restore.png` | The **System** page showing "Restore my Mac" and the keyboard shortcuts. | Panel › System. |

The binary for shots 6 and 7 is `$(swift build -c release --scratch-path .build --show-bin-path)/Tweakaroo`.

## After taking them

Shots 1, 2, 4, 5, 6 and 7 go in the README's screenshot table, replacing the placeholder text with
`![Themes page](docs/screenshots/panel-themes.png)` and so on. The others are spares for the feature
list or a future page.
