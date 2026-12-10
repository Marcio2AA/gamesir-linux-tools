#!/usr/bin/env bash
# Build Deadband release packages from this checkout:
#
#   AppImage  - self-contained (packaging/appimage/build-appimage.sh)
#   .deb/.rpm - the same self-contained bundle installed in /opt/deadband
#               (works regardless of the distro's PySide6 version)
#   Arch      - native .pkg.tar.zst using the system python + pyside6, laid
#               out like packaging/PKGBUILD
#
#   ./packaging/build-packages.sh            # -> dist/
#   OUT_DIR=~/out ./packaging/build-packages.sh
#
# Needs: the AppImage build prerequisites, and nfpm (https://nfpm.goreleaser.com).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${OUT_DIR:-$HERE/dist}"
BUILD_DIR="${BUILD_DIR:-$HERE/build/appimage}"
PKG_BUILD="$HERE/build/packages"
BASE_VERSION="$(sed -n "s/^__version__ = '\(.*\)'/\1/p" "$HERE/version.py")"
VERSION="${VERSION:-$BASE_VERSION}"
RELEASE="${RELEASE:-1}"
APPDIR="$BUILD_DIR/Deadband.AppDir"
command -v nfpm >/dev/null || { echo "nfpm is required" >&2; exit 1; }
mkdir -p "$OUT_DIR"

# 1. AppImage (also produces the AppDir reused for deb/rpm) ------------------
if [ ! -d "$APPDIR" ] || [ "${REBUILD_APPIMAGE:-0}" = 1 ]; then
  OUT_DIR="$OUT_DIR" BUILD_DIR="$BUILD_DIR" "$HERE/packaging/appimage/build-appimage.sh"
fi

# Files shared by every package -------------------------------------------
common() {   # $1 = staging root
  local root="$1" x="$HERE/packaging/extras/g7pro-fw255"
  install -Dm644 "$HERE/packaging/deadband.desktop" "$root/usr/share/applications/deadband.desktop"
  for sz in 48 64 128; do
    install -Dm644 "$HERE/assets/icon-$sz.png" "$root/usr/share/icons/hicolor/${sz}x${sz}/apps/deadband.png"
  done
  install -Dm644 "$HERE/assets/icon.png" "$root/usr/share/icons/hicolor/256x256/apps/deadband.png"
  install -Dm644 "$HERE/70-gamesir.rules" "$root/usr/lib/udev/rules.d/70-gamesir.rules"
  install -Dm644 "$HERE/packaging/udev/70-deadband-g502x.rules" \
    "$root/usr/lib/udev/rules.d/70-deadband-g502x.rules"
  install -Dm644 "$HERE/completions/bash/deadband" "$root/usr/share/bash-completion/completions/deadband"
  install -Dm644 "$HERE/completions/zsh/_deadband" "$root/usr/share/zsh/site-functions/_deadband"
  install -Dm644 "$HERE/completions/fish/deadband.fish" \
    "$root/usr/share/fish/vendor_completions.d/deadband.fish"
  install -Dm644 "$HERE/LICENSE" "$root/usr/share/licenses/deadband/LICENSE"
  # opt-in G7 Pro firmware 2.55 extras: shipped, NOT enabled (see their README)
  install -Dm755 "$x/g7-game-mode" "$root/usr/lib/deadband/g7-game-mode"
  install -Dm644 -t "$root/usr/share/deadband/extras/g7pro-fw255" \
    "$x/README.md" "$x/71-gamesir-g7-game-mode.rules" "$x/81-gamesir-no-xpad.rules"
}

cat > "$PKG_BUILD.postinst" <<'EOF'
#!/bin/sh
if command -v udevadm >/dev/null 2>&1; then
  udevadm control --reload-rules 2>/dev/null || true
  udevadm trigger --subsystem-match=usb --subsystem-match=hidraw --subsystem-match=input 2>/dev/null || true
fi
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q 2>/dev/null || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t /usr/share/icons/hicolor 2>/dev/null || true
exit 0
EOF
mkdir -p "$PKG_BUILD"

# nfpm config writer: $1 = staging root, $2 = yaml, then name/arch/deps blocks
write_yaml() {
  local root="$1" yaml="$2" arch="$3" deps="$4"
  {
    cat <<EOF
name: deadband
arch: $arch
platform: linux
version: $VERSION
release: $RELEASE
maintainer: Marcio2AA <48092276+Marcio2AA@users.noreply.github.com>
description: |
  Configure GameSir controllers and Logitech mice on Linux (Deadband).
  Fork with GameSir G7 Pro firmware 2.55 fixes.
vendor: Deadband (broroeror) - fork by Marcio2AA
homepage: https://github.com/Marcio2AA/gamesir-linux-tools
license: MIT
provides:
  - deadband
conflicts:
  - deadband-git
$deps
scripts:
  postinstall: $PKG_BUILD.postinst
contents:
EOF
    # one entry per top-level owned tree, files for everything else
    (cd "$root" && find . -type f -o -type l) | sed 's|^\./|/|' | sort | while read -r f; do
      case "$f" in
        /opt/deadband/*|/usr/share/deadband/*) continue ;;
      esac
      printf -- '  - src: %s\n    dst: %s\n' "$root$f" "$f"
      [ -x "$root$f" ] && printf '    file_info:\n      mode: 0755\n' || true
    done
    for tree in /opt/deadband /usr/share/deadband; do
      [ -d "$root$tree" ] && printf -- '  - src: %s\n    dst: %s\n    type: tree\n' "$root$tree" "$tree"
    done
  } > "$yaml"
}

# 2. deb + rpm: bundled ----------------------------------------------------
B="$PKG_BUILD/bundle"
rm -rf "$B"
mkdir -p "$B/opt"
cp -a "$APPDIR" "$B/opt/deadband"
rm -f "$B/opt/deadband/.DirIcon"
install -dm755 "$B/usr/bin"
printf '#!/bin/sh\nexec /opt/deadband/AppRun "$@"\n' > "$B/usr/bin/deadband"
chmod 755 "$B/usr/bin/deadband"
common "$B"

write_yaml "$B" "$PKG_BUILD/deb.yaml" amd64 'depends:
  - libc6 (>= 2.28)
  - libgl1
  - libegl1
  - libfontconfig1
  - libxkbcommon0
  - libdbus-1-3
  - python3
recommends:
  - libusb-1.0-0'
nfpm package -f "$PKG_BUILD/deb.yaml" -p deb -t "$OUT_DIR/"

write_yaml "$B" "$PKG_BUILD/rpm.yaml" x86_64 'depends:
  - glibc >= 2.28
  - libglvnd-egl
  - libglvnd-glx
  - fontconfig
  - libxkbcommon
  - dbus-libs
  - python3
recommends:
  - libusb1'
nfpm package -f "$PKG_BUILD/rpm.yaml" -p rpm -t "$OUT_DIR/"

# 3. Arch: native ------------------------------------------------------------
N="$PKG_BUILD/native"
rm -rf "$N"
S="$N/usr/share/deadband"
install -d "$S/assets"
git -C "$HERE" ls-files -z -- ':(glob)*.py' ':(exclude,glob)smoke_test.py' \
  ':(exclude,glob)continuous_trigger_tests.py' ':(exclude,glob)continuous_trigger_ui_test.py' \
  ':(exclude,glob)macro_page_ui_test.py' | xargs -0 -I{} install -Dm644 "$HERE/{}" "$S/{}"
cp -r "$HERE/vendors" "$HERE/qml" "$HERE/translations" "$S/"
install -Dm644 -t "$S/hid-bpf" "$HERE"/packaging/hid-bpf/*.bpf.o
install -Dm644 -t "$S/assets" "$HERE"/assets/icon.png "$HERE"/assets/icon-64.png \
  "$HERE"/assets/icon-48.png "$HERE"/assets/glyph-pad.png "$HERE"/assets/glyph-pad-dark.png
install -Dm644 "$HERE/70-gamesir.rules" "$S/70-gamesir.rules"
install -Dm644 "$HERE/packaging/udev/70-deadband-g502x.rules" "$S/packaging/udev/70-deadband-g502x.rules"
find "$S" -name '__pycache__' -type d -prune -exec rm -rf {} +
install -dm755 "$N/usr/bin"
printf '#!/usr/bin/env bash\nexec python3 /usr/share/deadband/deadband.py "$@"\n' > "$N/usr/bin/deadband"
chmod 755 "$N/usr/bin/deadband"
common "$N"
write_yaml "$N" "$PKG_BUILD/arch.yaml" all 'depends:
  - python
  - pyside6
  - python-hidapi
  - libusb'
sed -i 's/^arch: all$/arch: any/' "$PKG_BUILD/arch.yaml"
# pacman's pkgver can't carry '+' (nfpm drops it as build metadata): use '.'
sed -i "s/^version: .*/version: ${VERSION//+/.}/" "$PKG_BUILD/arch.yaml"
nfpm package -f "$PKG_BUILD/arch.yaml" -p archlinux -t "$OUT_DIR/"

echo
ls -la "$OUT_DIR"
