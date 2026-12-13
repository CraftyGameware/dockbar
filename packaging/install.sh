#!/bin/bash
# Installs the prebuilt dockbar from this folder into ~/bin and starts it at login.
set -e
cd "$(dirname "$0")"
mkdir -p "$HOME/bin"
cp dockbar "$HOME/bin/dockbar"
# Files downloaded in a browser carry a quarantine flag that makes macOS block them.
xattr -d com.apple.quarantine "$HOME/bin/dockbar" 2>/dev/null || true
codesign --force --sign - --identifier dev.dockbar "$HOME/bin/dockbar"
echo "Installed to $HOME/bin/dockbar"
echo
echo "Next:"
echo "  1. Run:  ~/bin/dockbar install --hide-dock    (leave off --hide-dock to keep the Dock visible)"
echo "  2. In System Settings > Privacy & Security, add ~/bin/dockbar to Accessibility"
echo "     (called 'Device Control and Data Access' on macOS 27 betas) and to"
echo "     Screen & System Audio Recording. Use +, then Cmd+Shift+G and type ~/bin."
echo "  3. Run:  launchctl kickstart -k gui/$(id -u)/dev.dockbar.agent"
