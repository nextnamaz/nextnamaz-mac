#!/bin/bash
# Installs NextNamaz in the Mac menu bar:
#   curl -fsSL https://raw.githubusercontent.com/nextnamaz/nextnamaz-mac/main/install.sh | bash
# It downloads the latest release, puts NextNamaz.app in Applications and opens it.
set -euo pipefail

ZIP_URL="${NEXTNAMAZ_ZIP:-https://github.com/nextnamaz/nextnamaz-mac/releases/latest/download/NextNamaz.zip}"

major="$(sw_vers -productVersion | cut -d. -f1)"
if [ "$major" -lt 13 ]; then
  echo "NextNamaz needs macOS 13 (Ventura) or newer." >&2
  exit 1
fi

DEST=/Applications
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading NextNamaz…"
curl -fsSL "$ZIP_URL" -o "$TMP/NextNamaz.zip"
ditto -x -k "$TMP/NextNamaz.zip" "$TMP"

# An update replaces the running app.
pkill -x NextNamaz 2>/dev/null || true
rm -rf "$DEST/NextNamaz.app"
mv "$TMP/NextNamaz.app" "$DEST/"
# curl does not quarantine what it downloads; this only makes sure.
xattr -dr com.apple.quarantine "$DEST/NextNamaz.app" 2>/dev/null || true

echo "Installed $DEST/NextNamaz.app"
if [ -z "${NEXTNAMAZ_NO_OPEN:-}" ]; then
  open "$DEST/NextNamaz.app"
  echo "NextNamaz is in your menu bar. The first time, it asks for your screen link."
fi
