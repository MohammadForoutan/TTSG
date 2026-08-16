#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(awk '/^version:/ {print $2}' "$ROOT_DIR/pubspec.yaml" | cut -d+ -f1)"
APP_ID="ttsg-flutter"
APP_NAME="TTSG Flutter Reader"
PACKAGE_NAME="ttsg-flutter-linux-x64-${VERSION:-1.0.0}"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$DIST_DIR/$PACKAGE_NAME"
APP_DIR="$STAGE_DIR/app"
ARCHIVE="$DIST_DIR/$PACKAGE_NAME.tar.gz"
DEB_ROOT="$DIST_DIR/deb-root"
RPM_ROOT="$DIST_DIR/rpm-root"
RPM_TOPDIR="$DIST_DIR/rpmbuild"
DEB_FILE="$DIST_DIR/${APP_ID}_${VERSION:-1.0.0}_amd64.deb"
RPM_FILE="$DIST_DIR/${APP_ID}-${VERSION:-1.0.0}-1.x86_64.rpm"

build_tarball=false
build_deb=false
build_rpm=false

if [[ "$#" -eq 0 ]]; then
  build_tarball=true
else
  for target in "$@"; do
    case "$target" in
      tar|tar.gz) build_tarball=true ;;
      deb) build_deb=true ;;
      rpm) build_rpm=true ;;
      all) build_tarball=true; build_deb=true; build_rpm=true ;;
      *)
        echo "Unknown target: $target" >&2
        echo "Usage: $0 [tar|deb|rpm|all]" >&2
        exit 2
        ;;
    esac
  done
fi

cd "$ROOT_DIR"

flutter pub get --offline
flutter build linux --release --no-pub

if [[ -e "$STAGE_DIR" ]]; then
  echo "Removing previous package staging directory: $STAGE_DIR"
  rm -rf "$STAGE_DIR"
fi

mkdir -p "$APP_DIR"
cp -a "$ROOT_DIR/build/linux/x64/release/bundle/." "$APP_DIR/"
cp "$ROOT_DIR/tts_worker.py" "$APP_DIR/"
cp "$ROOT_DIR/requirements.txt" "$APP_DIR/"
cp "$ROOT_DIR/assets/ttsg-flutter.svg" "$APP_DIR/"
cp "$ROOT_DIR/packaging/linux/install.sh" "$STAGE_DIR/install.sh"
cp "$ROOT_DIR/packaging/linux/uninstall.sh" "$STAGE_DIR/uninstall.sh"
cp "$ROOT_DIR/packaging/linux/README.md" "$STAGE_DIR/README.md"
chmod +x "$STAGE_DIR/install.sh" "$STAGE_DIR/uninstall.sh" "$APP_DIR/ttsg"

write_desktop_file() {
  local path="$1"
  local app_dir="$2"
  local icon_path="$3"
  cat > "$path" <<EOF
[Desktop Entry]
Type=Application
Name=$APP_NAME
Comment=Cross-platform text-to-speech reader
Exec=/bin/sh -c "cd '$app_dir' && exec './ttsg'"
Path=$app_dir
Icon=$icon_path
Terminal=false
Categories=AudioVideo;Audio;
StartupNotify=true
StartupWMClass=ttsg
EOF
}

build_deb_package() {
  if ! command -v dpkg-deb >/dev/null 2>&1; then
    echo "dpkg-deb is not installed; skipping .deb" >&2
    return 1
  fi

  rm -rf "$DEB_ROOT" "$DEB_FILE"
  mkdir -p \
    "$DEB_ROOT/DEBIAN" \
    "$DEB_ROOT/opt/$APP_ID" \
    "$DEB_ROOT/usr/share/applications" \
    "$DEB_ROOT/usr/share/icons/hicolor/scalable/apps"

  cp -a "$APP_DIR/." "$DEB_ROOT/opt/$APP_ID/"
  install -m 0644 "$ROOT_DIR/assets/ttsg-flutter.svg" \
    "$DEB_ROOT/usr/share/icons/hicolor/scalable/apps/$APP_ID.svg"
  write_desktop_file \
    "$DEB_ROOT/usr/share/applications/$APP_ID.desktop" \
    "/opt/$APP_ID" \
    "$APP_ID"

  cat > "$DEB_ROOT/DEBIAN/control" <<EOF
Package: $APP_ID
Version: ${VERSION:-1.0.0}
Section: sound
Priority: optional
Architecture: amd64
Maintainer: TTSG Maintainers <local@example.invalid>
Depends: python3, libgtk-3-0, libgstreamer1.0-0, gstreamer1.0-plugins-base, gstreamer1.0-plugins-good, gstreamer1.0-plugins-bad
Description: Cross-platform text-to-speech reader
 TTSG is a Flutter text-to-speech reader using edge-tts for synthesis.
EOF

  dpkg-deb --root-owner-group --build "$DEB_ROOT" "$DEB_FILE"
  echo "$DEB_FILE"
}

build_rpm_package() {
  if ! command -v rpmbuild >/dev/null 2>&1; then
    echo "rpmbuild is not installed; skipping .rpm" >&2
    return 1
  fi

  rm -rf "$RPM_ROOT" "$RPM_TOPDIR" "$RPM_FILE"
  mkdir -p \
    "$RPM_ROOT/opt/$APP_ID" \
    "$RPM_ROOT/usr/share/applications" \
    "$RPM_ROOT/usr/share/icons/hicolor/scalable/apps" \
    "$RPM_TOPDIR/BUILD" \
    "$RPM_TOPDIR/BUILDROOT" \
    "$RPM_TOPDIR/RPMS" \
    "$RPM_TOPDIR/SOURCES" \
    "$RPM_TOPDIR/SPECS" \
    "$RPM_TOPDIR/SRPMS"

  cp -a "$APP_DIR/." "$RPM_ROOT/opt/$APP_ID/"
  install -m 0644 "$ROOT_DIR/assets/ttsg-flutter.svg" \
    "$RPM_ROOT/usr/share/icons/hicolor/scalable/apps/$APP_ID.svg"
  write_desktop_file \
    "$RPM_ROOT/usr/share/applications/$APP_ID.desktop" \
    "/opt/$APP_ID" \
    "$APP_ID"

  tar -C "$RPM_ROOT" -czf "$RPM_TOPDIR/SOURCES/$APP_ID-${VERSION:-1.0.0}.tar.gz" .

  cat > "$RPM_TOPDIR/SPECS/$APP_ID.spec" <<EOF
%global debug_package %{nil}

Name:           $APP_ID
Version:        ${VERSION:-1.0.0}
Release:        1%{?dist}
Summary:        Cross-platform text-to-speech reader
License:        Proprietary
BuildArch:      x86_64
Source0:        %{name}-%{version}.tar.gz
Requires:       python3
Requires:       gtk3
Requires:       gstreamer1
Requires:       gstreamer1-plugins-base
Requires:       gstreamer1-plugins-good
Requires:       gstreamer1-plugins-bad-free

%description
TTSG is a Flutter text-to-speech reader using edge-tts for synthesis.

%prep
%setup -q -c

%install
mkdir -p %{buildroot}
cp -a . %{buildroot}/

%files
/opt/$APP_ID
/usr/share/applications/$APP_ID.desktop
/usr/share/icons/hicolor/scalable/apps/$APP_ID.svg
EOF

  rpmbuild --define "_topdir $RPM_TOPDIR" -bb "$RPM_TOPDIR/SPECS/$APP_ID.spec"
  local built_rpm
  built_rpm="$(find "$RPM_TOPDIR/RPMS" -type f -name '*.rpm' | head -n 1)"
  cp "$built_rpm" "$RPM_FILE"
  echo "$RPM_FILE"
}

if [[ "$build_tarball" == true ]]; then
  tar -C "$DIST_DIR" -czf "$ARCHIVE" "$PACKAGE_NAME"
  echo "$ARCHIVE"
fi

if [[ "$build_deb" == true ]]; then
  build_deb_package
fi

if [[ "$build_rpm" == true ]]; then
  build_rpm_package
fi
