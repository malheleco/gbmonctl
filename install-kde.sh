#!/bin/sh
# Builds gbmonctl, installs the Plasma tray widget and registers global
# shortcut actions (no default keys) under System Settings > Shortcuts.
set -eu
cd "$(dirname "$0")"

bin="$HOME/.local/bin/gbmonctl"
mkdir -p "$(dirname "$bin")"
go build -o "$bin" .

# Update in place: kpackagetool6 -u removes the package first, which makes a
# running Plasma drop the widget from the tray together with its settings.
pkg="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/de.malheleco.gbmonkvm"
if [ -d "$pkg" ]; then
    cp -r plasmoid/. "$pkg/"
else
    kpackagetool6 -t Plasma/Applet -i plasmoid
fi

# The udev rule needs root, so only install it after asking; otherwise
# print what to do.
rule=70-gigabyte-monitor.rules
udev_cmds="sudo install -m644 $PWD/$rule /etc/udev/rules.d/ && sudo udevadm control --reload && sudo udevadm trigger --subsystem-match=hidraw"
if ! cmp -s "$rule" "/etc/udev/rules.d/$rule"; then
    echo "The udev rule that lets your user access the monitor is missing or outdated."
    if [ -t 0 ] && command -v sudo >/dev/null; then
        printf "Install it now with sudo? [y/N] "
        read -r answer
        case "$answer" in
            [yY]*) sh -c "$udev_cmds" && echo "udev rule installed." ;;
            *) echo "Skipped. To install it later, run:"; echo "  $udev_cmds" ;;
        esac
    else
        echo "To install it, run:"
        echo "  $udev_cmds"
    fi
fi
if [ -e /etc/udev/rules.d/99-gigabyte-monitor.rules ]; then
    echo "Note: the old /etc/udev/rules.d/99-gigabyte-monitor.rules can be removed (sudo rm it)."
fi

echo "Installed. Restart Plasma (systemctl --user restart plasma-plasmashell) to load the widget."
echo "The widget registers its global shortcuts under System Settings > Shortcuts > Monitor KVM"
echo "(log out and in once if they don't show up)."
