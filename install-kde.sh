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

echo "Installed. Restart Plasma (systemctl --user restart plasma-plasmashell) to load the widget."
echo "The widget registers its global shortcuts under System Settings > Shortcuts > Monitor KVM"
echo "(log out and in once if they don't show up)."
