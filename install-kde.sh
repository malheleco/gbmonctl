#!/bin/sh
# Builds gbmonctl, installs the Plasma tray widget and registers global
# shortcut actions (no default keys) under System Settings > Shortcuts.
set -eu
cd "$(dirname "$0")"

bin="$HOME/.local/bin/gbmonctl"
mkdir -p "$(dirname "$bin")"
go build -o "$bin" .

kpackagetool6 -t Plasma/Applet -u plasmoid 2>/dev/null || kpackagetool6 -t Plasma/Applet -i plasmoid

dir="${XDG_DATA_HOME:-$HOME/.local/share}/kglobalaccel"
mkdir -p "$dir"
cat > "$dir/de.malheleco.gbmonkvm.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Monitor KVM
Icon=video-display
Actions=KvmDevice0;KvmDevice1
StartupNotify=false
X-KDE-GlobalShortcutType=Service

[Desktop Action KvmDevice0]
Name=Switch monitor to KVM device 1
Exec=$bin -prop kvm-switch -val 0

[Desktop Action KvmDevice1]
Name=Switch monitor to KVM device 2
Exec=$bin -prop kvm-switch -val 1
DESKTOP

echo "Installed. Restart Plasma (systemctl --user restart plasma-plasmashell) to load the widget,"
echo "and log out and in again if the shortcuts don't show up under System Settings > Shortcuts."
