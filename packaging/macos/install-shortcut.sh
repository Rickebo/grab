#!/bin/sh
set -eu

label=io.github.rickebo.grab.shortcut
domain="gui/$(id -u)"
directory="$HOME/Library/LaunchAgents"
agent="$directory/$label.plist"
listener="$(cd "$(dirname "$0")/../MacOS" && pwd -P)/grab-shortcut"

if [ "${1-}" = "--remove" ]; then
    launchctl bootout "$domain/$label" 2>/dev/null || true
    rm -f "$agent"
    exit 0
fi
if [ "$#" -ne 0 ]; then
    echo "Usage: $0 [--remove]" >&2
    exit 2
fi
test -x "$listener"
mkdir -p "$directory"
temp=$(mktemp "$directory/$label.XXXXXX")
trap 'rm -f "$temp"' EXIT
plutil -create xml1 -o "$temp"
plutil -insert Label -string "$label" "$temp"
plutil -insert RunAtLoad -bool true "$temp"
plutil -insert ProgramArguments -xml '<array/>' "$temp"
plutil -insert ProgramArguments.0 -string "$listener" "$temp"
launchctl bootout "$domain/$label" 2>/dev/null || true
mv -f "$temp" "$agent"
launchctl enable "$domain/$label"
launchctl bootstrap "$domain" "$agent"
