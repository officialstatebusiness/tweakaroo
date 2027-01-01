#!/bin/sh
# Installs Tweakaroo for you only, in your home folder. Never needs root and changes no settings.
set -eu

main() {
  [ "$(id -u)" != 0 ] || { echo "Please run this as yourself, not as root."; exit 1; }
  here=$(cd "$(dirname "$0")" && pwd)
  lib="$HOME/.local/lib/tweakaroo"
  bin="$HOME/.local/bin"
  share="${XDG_DATA_HOME:-$HOME/.local/share}"
  id=local.tweakaroo.Tweakaroo

  if [ -e "$bin/tweakaroo" ] || [ -L "$bin/tweakaroo" ]; then
    [ "$(readlink "$bin/tweakaroo" || true)" = "$lib/bin/tweakaroo" ] ||
      { echo "There is already another program at $bin/tweakaroo, so nothing was installed."; exit 1; }
  fi

  # The new copy is made complete beside the old one, then swapped in.
  mkdir -p "$bin" "$HOME/.local/lib" "$share/applications" "$share/icons/hicolor/scalable/apps"
  rm -rf "$lib.new"
  mkdir -p "$lib.new/bin"
  cp -R "$here/tweakaroo" "$lib.new/tweakaroo"
  rm -rf "$lib.new/tweakaroo/__pycache__"
  cp "$here/bin/tweakaroo" "$lib.new/bin/tweakaroo"
  cp "$here/uninstall.sh" "$lib.new/uninstall.sh"
  chmod 755 "$lib.new/bin/tweakaroo" "$lib.new/uninstall.sh"
  rm -rf "$lib"
  mv "$lib.new" "$lib"
  ln -sf "$lib/bin/tweakaroo" "$bin/tweakaroo"

  cp "$here/share/$id.svg" "$share/icons/hicolor/scalable/apps/$id.svg"
  # The menu entry gets the full path, because ~/.local/bin is not searched on every system.
  command=$(printf '%s' "$lib/bin/tweakaroo" | sed 's/[\\"`$]/\\\\&/g; s/%/%%/g' | sed 's/[\\&|]/\\&/g')
  sed "s|@COMMAND@|\"$command\"|" "$here/share/$id.desktop" > "$share/applications/$id.desktop"
  if command -v update-desktop-database >/dev/null 2>&1; then update-desktop-database -q "$share/applications" || true; fi

  echo "Tweakaroo is installed. Open it from your apps menu, or run: $bin/tweakaroo"
  echo "To remove it: $lib/uninstall.sh"
  python=${TWEAKAROO_PYTHON:-/usr/bin/python3}
  if ! "$python" -c 'import gi, cairo; gi.require_version("Gtk", "3.0")' >/dev/null 2>&1; then
    echo
    echo "One thing is missing: GTK 3 for Python. Install it with your package manager:"
    echo "  Debian, Ubuntu, Mint:  python3-gi python3-gi-cairo gir1.2-gtk-3.0"
    echo "  Fedora:                python3-gobject python3-cairo gtk3"
    echo "  Arch:                  python-gobject python-cairo gtk3"
    echo "  openSUSE:              python3-gobject python3-gobject-Gdk python3-cairo typelib-1_0-Gtk-3_0"
  fi
  echo "On Sway, Hyprland, KDE Plasma and other Wayland desktops, effects and widgets also need gtk-layer-shell"
  echo "(Debian and Ubuntu: gir1.2-gtklayershell-0.1, others: gtk-layer-shell). GNOME does not use it."
}

main "$@"
