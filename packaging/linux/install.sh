#!/usr/bin/env bash
set -euo pipefail

APP_ID="ttsg-flutter"
APP_NAME="TTSG Flutter Reader"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_APP_DIR="$ROOT_DIR/app"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APP_DIR="$DATA_HOME/$APP_ID"
APPLICATIONS_DIR="$DATA_HOME/applications"
DESKTOP_FILE="$APPLICATIONS_DIR/$APP_ID.desktop"

if [[ ! -x "$SOURCE_APP_DIR/ttsg" ]]; then
  echo "Could not find packaged app executable: $SOURCE_APP_DIR/ttsg" >&2
  exit 1
fi

mkdir -p "$APP_DIR" "$APPLICATIONS_DIR"
cp -a "$SOURCE_APP_DIR/." "$APP_DIR/"
chmod +x "$APP_DIR/ttsg"

cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=$APP_NAME
Comment=Cross-platform text-to-speech reader
Exec=/bin/sh -c "cd '$APP_DIR' && exec './ttsg'"
Path=$APP_DIR
Icon=$APP_DIR/ttsg-flutter.svg
Terminal=false
Categories=AudioVideo;Audio;
StartupNotify=true
StartupWMClass=ttsg
EOF

chmod +x "$DESKTOP_FILE"

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APPLICATIONS_DIR" >/dev/null 2>&1 || true
fi

echo "Installed $APP_NAME"
echo "Launcher: $DESKTOP_FILE"
echo "App files: $APP_DIR"
