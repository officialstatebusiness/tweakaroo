#!/bin/sh
# Puts your desktop settings back, then removes Tweakaroo.
#   --purge   also delete Tweakaroo's own settings and your widget list
#   --force   remove it even if some settings could not be put back
set -eu

main() {
  purge=no force=no
  for a in "$@"; do
    case $a in
      --purge) purge=yes ;;
      --force) force=yes ;;
      *) echo "Options: --purge, --force"; exit 2 ;;
    esac
  done
  [ "$(id -u)" != 0 ] || { echo "Please run this as yourself, not as root."; exit 1; }
  lib="$HOME/.local/lib/tweakaroo"
  share="${XDG_DATA_HOME:-$HOME/.local/share}"
  config="${XDG_CONFIG_HOME:-$HOME/.config}"
  id=local.tweakaroo.Tweakaroo

  if [ -x "$lib/bin/tweakaroo" ]; then
    # With nothing on record there is nothing to put back, so a missing GTK must not block the way out.
    if ! "$lib/bin/tweakaroo" --restore && [ -e "$config/tweakaroo/restore.json" ] && [ "$force" = no ]; then
      echo "Your settings could not all be put back, so Tweakaroo was not removed. The record is $config/tweakaroo/restore.json"
      echo "Try again from inside your desktop session, or use --force to remove it anyway (the record is kept)."
      exit 1
    fi
    "$lib/bin/tweakaroo" --quit >/dev/null 2>&1 || true
  fi

  if [ "$(readlink "$HOME/.local/bin/tweakaroo" 2>/dev/null || true)" = "$lib/bin/tweakaroo" ]; then rm -f "$HOME/.local/bin/tweakaroo"; fi
  rm -rf "$lib"
  rm -f "$share/applications/$id.desktop" "$share/icons/hicolor/scalable/apps/$id.svg" "$config/autostart/$id.desktop"
  if command -v update-desktop-database >/dev/null 2>&1; then update-desktop-database -q "$share/applications" || true; fi
  if [ -e "$config/tweakaroo/restore.json" ]; then
    echo "Tweakaroo is removed. The record of your old settings is kept in $config/tweakaroo, and its pictures in $share/tweakaroo."
  elif [ "$purge" = yes ]; then
    rm -rf "$config/tweakaroo" "$share/tweakaroo"
    echo "Tweakaroo and its settings are removed."
  else
    rm -rf "$share/tweakaroo"
    echo "Tweakaroo is removed. Its own settings are kept in $config/tweakaroo (use --purge to delete them too)."
  fi
}

main "$@"
