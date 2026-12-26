#!/usr/bin/env bash
# Install or update the Pine desktop app from its latest GitHub Release
# AppImage. Installs the AppImage under ~/.local/share/pine, its icon under
# ~/.local/share/icons/hicolor, and a launcher at
# ~/.local/share/applications/pine.desktop. Uses the system FUSE mount
# helper (fuse3/fusermount3 on Omarchy; fuse2 also works).
#
# Usage: bash scripts/linux/install-pine.sh [--dry-run]
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=bootstrap-lib.sh
. "$REPO_DIR/scripts/bootstrap-lib.sh"

BOOTSTRAP_USAGE="$(cat <<'EOF'
Usage: scripts/linux/install-pine.sh [--dry-run]

  --dry-run, -n   print the steps without changing anything
EOF
)"
bootstrap_parse_args "$@"
run() { bootstrap_run "$@"; }

PINE_REPO="https://github.com/pmndre/pine"
RELEASE_API="https://api.github.com/repos/pmndre/pine/releases/latest"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APP_DIR="$DATA_HOME/pine"
APPIMAGE="$APP_DIR/Pine.AppImage"
VERSION_FILE="$APP_DIR/version"
DESKTOP_DIR="$DATA_HOME/applications"
DESKTOP_FILE="$DESKTOP_DIR/pine.desktop"
ICON_DIR="$DATA_HOME/icons/hicolor"

case "$(uname -m)" in
  x86_64|amd64)  arch="x86_64"; sums_name="SHA256SUMS-linux-x64" ;;
  aarch64|arm64) arch="arm64";  sums_name="SHA256SUMS-linux-arm64" ;;
  *) echo "❌ Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac

if ! command -v fusermount3 >/dev/null 2>&1 && ! command -v fusermount >/dev/null 2>&1; then
  echo "⚠️  no FUSE mount helper found — the Pine AppImage needs fuse3 or fuse2 to run."
  echo "    sudo pacman -S --needed fuse3"
fi

if [ "${DRY_RUN:-0}" = 1 ]; then
  echo "   [dry-run] fetch the latest Pine GitHub Release metadata"
  echo "   [dry-run] download Pine-<version>-${arch}.AppImage to $APPIMAGE (verify $sums_name)"
  echo "   [dry-run] extract its pine-desktop icon into $ICON_DIR"
  echo "   [dry-run] write $DESKTOP_FILE"
  exit 0
fi

for dep in curl jq sha256sum; do
  if ! command -v "$dep" >/dev/null 2>&1; then
    echo "❌ $dep is required to install Pine." >&2
    exit 1
  fi
done

release_json="$(curl -fsSL --retry 3 --retry-all-errors "$RELEASE_API")"
tag="$(jq -r '.tag_name // empty' <<<"$release_json")"
if [ -z "$tag" ]; then
  echo "❌ Could not read the latest Pine release tag." >&2
  exit 1
fi
version="${tag#v}"
asset_name="Pine-${version}-${arch}.AppImage"
download_url="$(jq -r --arg name "$asset_name" '.assets[]? | select(.name == $name) | .browser_download_url' <<<"$release_json")"
if [ -z "$download_url" ]; then
  echo "❌ Pine $tag has no $asset_name asset." >&2
  exit 1
fi

work="$(mktemp -d)"
download=""
cleanup() { rm -rf "$work"; [ -z "$download" ] || rm -f "$download"; }
trap cleanup EXIT

installed_version="$(cat "$VERSION_FILE" 2>/dev/null || true)"
if [ "$installed_version" = "$version" ] && [ -x "$APPIMAGE" ]; then
  echo "✅ Pine $version is already installed at $APPIMAGE."
else
  echo "⬇️  Downloading Pine $version ($arch)…"
  mkdir -p "$APP_DIR"
  download="$APP_DIR/.Pine.AppImage.download"
  curl -fsSL --retry 3 --retry-all-errors "$PINE_REPO/releases/download/$tag/$sums_name" -o "$work/$sums_name"
  curl -fL --retry 3 --retry-all-errors --progress-bar "$download_url" -o "$download"

  expected="$(awk -v f="$asset_name" '$2 == f || $2 == "*" f { print $1; exit }' "$work/$sums_name")"
  actual="$(sha256sum "$download" | awk '{print $1}')"
  if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
    echo "❌ Checksum verification failed for $asset_name." >&2
    exit 1
  fi

  chmod 755 "$download"
  mv -f "$download" "$APPIMAGE"
  download=""
  printf '%s\n' "$version" > "$VERSION_FILE"
  echo "📦 Installed Pine $version at $APPIMAGE."
fi

# Refresh the launcher icon from the installed AppImage.
if (cd "$work" && "$APPIMAGE" --appimage-extract 'usr/share/icons/hicolor/*/apps/pine-desktop.png' >/dev/null 2>&1); then
  for icon in "$work"/squashfs-root/usr/share/icons/hicolor/*/apps/pine-desktop.png; do
    [ -f "$icon" ] || continue
    size="${icon#"$work/squashfs-root/usr/share/icons/hicolor/"}"
    run install -Dm644 "$icon" "$ICON_DIR/${size%%/*}/apps/pine-desktop.png"
  done
  run gtk-update-icon-cache -q -t "$ICON_DIR" || true
else
  echo "⚠️  Could not extract Pine's icon from $APPIMAGE." >&2
fi

mkdir -p "$DESKTOP_DIR"
exec_path=${APPIMAGE//%/%%}
cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Name=Pine
Comment=The desktop app for pine: conversations, code and settings in one window
Exec="$exec_path" --no-sandbox %U
TryExec=$APPIMAGE
Terminal=false
Type=Application
Icon=pine-desktop
StartupWMClass=pine-desktop
MimeType=x-scheme-handler/pine;
Categories=Development;
EOF
chmod 644 "$DESKTOP_FILE"
run update-desktop-database "$DESKTOP_DIR" >/dev/null 2>&1 || true
echo "🖥️  Launcher ready: $DESKTOP_FILE"
