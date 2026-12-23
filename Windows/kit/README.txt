TWEAKAROO for Windows  (Alpha 2.0, first Windows pass)
=====================================================

NOT TESTED ON A REAL PC. This Windows version has only been built on a Mac (cross-compiled).
It has never been run on Windows. Expect problems.

This read-me belongs in the packaged Windows folder (Tweakaroo.exe, BUILD.bat, Source).
"Windows/build.sh kit" lays that folder out in Windows/publish. In this repository, Source is Windows/src.
The voice changer is not part of this copy.

Tweakaroo changes how Windows looks: themes, pointer and click effects, glowing screen edges,
animated desktops, a themed taskbar, desktop widgets and streaming tools.
It only changes looks, never how things work, and it never needs administrator rights.

RUN IT
  Double-click Tweakaroo.exe (64-bit Windows 10 or 11).
  The first start shows a box to tick, "I am 18 or older". Nothing starts before it is ticked.
  It's one self-contained file: nothing to install. Put it anywhere, e.g. Documents\Tweakaroo.
  Windows SmartScreen may say "Windows protected your PC" because the exe isn't signed:
  click "More info" > "Run anyway".
  Closing the window keeps Tweakaroo running in the notification area (bottom-right, near the clock).
  Ctrl+Alt+T turns every effect on or off from anywhere.
  Esc closes whatever is open: the panel, dialogs, scenes, widget Peek and the Arrange modes.
  Scenes and Arrange modes also have an X in the top-right corner. It hides while Tweakaroo is
  recording, and screen capture never picks it up.

WHAT'S IN THIS FOLDER
  Tweakaroo.exe              the app, ready to run
  BUILD.bat                  rebuilds Tweakaroo.exe from Source (needs the free .NET 9 SDK)
  Source\                    Tweakaroo's C# source (WPF, .NET 9)

CHECKS (from a command prompt)
  Window-outline check:  Tweakaroo.exe --border-selftest  (prints how far the outline trails a dragged window)

GAME SAFETY
  Graphics > Game guard (on by default, set to Pause) stops every effect while a full-screen app or
  game is in front, and Tweakaroo's taskbar steps out of the way of full-screen apps.
  The Medium preset caps effects at 30 fps and draws them at 1080p.

PUTTING EVERYTHING BACK
  System > Restore everything turns every effect off and puts back every Windows setting Tweakaroo
  changed. Takeover (hidden taskbar, hidden desktop icons) is undone automatically when Tweakaroo
  quits. Tweakaroo's own settings are in %APPDATA%\Tweakaroo; delete that folder to start fresh.


KRISTAL COMMAND
The "Kristal" tab (and "Kristal Command" in the tray menu) opens a social media command center:
live sync for a video site, a short-video app and a photo app (official APIs, your own keys), file imports for everything else, insights, a posting
planner with reminders (it never posts for you), and one inbox. Data stays in %APPDATA%\Tweakaroo\Kristal;
sign-ins are sealed with Windows data protection for your user. Self-check: Tweakaroo.exe --kristal-test
