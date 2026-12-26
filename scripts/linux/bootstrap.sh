#!/usr/bin/env bash
# Linux (Arch + Omarchy) lane bootstrap — invoked by the root bootstrap.sh.
# Mirrors omarchy/README.md: drop the Omarchy defaults this setup doesn't
# want, add what it does, then restore the omarchy lane.
# Idempotent: safe to re-run. Honours DRY_RUN=1 (preview) and ASSUME_YES=1.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=bootstrap-lib.sh
. "$REPO_DIR/scripts/bootstrap-lib.sh"

BOOTSTRAP_USAGE="$(cat <<'EOF'
Usage: scripts/linux/bootstrap.sh [--dry-run] [--yes]

  --dry-run, -n   print the steps without changing anything
  --yes, -y       apply the removals without asking
EOF
)"
bootstrap_parse_args "$@"

run() { bootstrap_run "$@"; }

if ! command -v pacman >/dev/null 2>&1; then
  echo "❌ pacman not found — this lane expects Arch/Omarchy." >&2
  exit 1
fi

have_omarchy=0
command -v omarchy >/dev/null 2>&1 && have_omarchy=1

echo "🚀 Omarchy bootstrap"
if [ "$have_omarchy" = 0 ]; then
  echo "⚠️  'omarchy' CLI not found — package add/drop steps will be skipped."
fi

# ---- 1. Remove the unwanted Omarchy defaults -------------------------------
# Base packages Omarchy ships that this setup drops (see omarchy/README.md).
DROP_PKGS="cliamp moonlight-qt obs-studio xournalpp"

# `pacman -Qtdq` is machine-wide (not just what these removals leave behind),
# so surface it in the summary before anything is uninstalled.
ORPHANS="$(pacman -Qtdq 2>/dev/null || true)"

echo
echo "🧹 Removals: webapp launchers, $DROP_PKGS, Voxtype."
if [ -n "$ORPHANS" ]; then
  echo "   Orphaned deps: $ORPHANS"
fi

if [ "${ASSUME_YES:-0}" = 1 ]; then
  :
elif [ -r /dev/tty ]; then
  # Read from the tty so this also works when the shim came in via `curl | bash`.
  printf "   Proceed with removals? [y/N] "
  read -r reply < /dev/tty || reply=""
  case "$reply" in
    [yY]|[yY][eE][sS]) ;;
    *) echo "   Skipped removals."; SKIP_REMOVALS=1 ;;
  esac
else
  echo "   Non-interactive shell — skipping removals (use --yes to apply)."
  SKIP_REMOVALS=1
fi

# Ask for sudo once up front so root steps (package removal, keyd, orphans)
# don't stop mid-run to ask again.
if [ "${DRY_RUN:-0}" != 1 ] && ! sudo -n true 2>/dev/null; then
  if [ -r /dev/tty ]; then
    echo
    echo "🔐 Bootstrap needs sudo for package/keyd changes — asking once."
    sudo -v < /dev/tty || true
  fi
fi

if [ "${SKIP_REMOVALS:-0}" != 1 ]; then
  if [ "$have_omarchy" = 1 ]; then
    run omarchy-webapp-remove-all
    # shellcheck disable=SC2086  # intentional word splitting of the package list
    run omarchy pkg drop $DROP_PKGS
  fi
  run rm -rf "$HOME/.config/xournalpp"

  # Voxtype + its custom wiring; scripted and idempotent (scripts/omarchy.sh).
  run bash "$REPO_DIR/scripts/omarchy.sh" prune voxtype

  # Dependencies orphaned on this machine (listed in the summary above).
  # shellcheck disable=SC2086  # intentional word splitting of the package list
  if [ -n "$ORPHANS" ]; then
    run sudo pacman -Rns --noconfirm $ORPHANS
  fi
fi

# ---- 2. Install what Omarchy doesn't ship ----------------------------------
echo
echo "📦 Installs: google-chrome (AUR), firefox (extra), github-cli (extra),"
echo "   keyd (extra), bubblewrap (extra), bitwarden (extra), megasync-bin (AUR),"
echo "   visual-studio-code-bin (Omarchy editor installer)."
if [ "$have_omarchy" = 1 ]; then
  run omarchy pkg aur add google-chrome megasync-bin
  # Bitwarden desktop only — the Omarchy menu's entry also installs
  # bitwarden-cli, whose nodejs-lts-jod dependency conflicts with nodejs
  # (required by yt-dlp and playwright-cli). Pine's AppImage uses fuse3,
  # already present from gvfs/xdg-desktop-portal.
  run omarchy pkg add firefox github-cli keyd bubblewrap bitwarden
  # Omarchy's own VS Code installer (the menu's Install → Editor → VS Code):
  # installs the package, writes ~/.vscode/argv.json (gnome-libsecret) and
  # launches VS Code once. Skip when already installed; dotfiles restore below
  # then overwrites its settings/keybindings and installs extensions.txt.
  if ! command -v code >/dev/null 2>&1; then
    run omarchy install editor vscode
  fi
elif command -v yay >/dev/null 2>&1; then
  run yay -S --noconfirm --needed google-chrome megasync-bin
  run sudo pacman -S --noconfirm --needed firefox github-cli keyd bubblewrap bitwarden
  if ! command -v code >/dev/null 2>&1; then
    run yay -S --noconfirm --needed visual-studio-code-bin
  fi
else
  echo "⚠️  neither 'omarchy' nor 'yay' is available — install manually:"
  echo "    yay -S google-chrome megasync-bin visual-studio-code-bin"
  echo "    sudo pacman -S firefox github-cli keyd bubblewrap bitwarden"
fi

# ---- 3. Pine desktop app ---------------------------------------------------
echo
echo "🌲 Pine: latest GitHub Release AppImage + desktop launcher."
if [ "${DRY_RUN:-0}" = 1 ]; then
  bash "$REPO_DIR/scripts/linux/install-pine.sh" --dry-run
else
  bash "$REPO_DIR/scripts/linux/install-pine.sh"
fi

# ---- 4. Configs ------------------------------------------------------------
echo
echo "🔄 Restoring the omarchy lane (repo → live; overwrites the files it manages)…"
run bash "$REPO_DIR/scripts/dotfiles.sh" restore omarchy

# ---- 5. Post-restore validation --------------------------------------------
# Read-only checks; warnings only so a headless run doesn't fail the bootstrap.
echo
echo "🔎 Validating restored keyd + Hyprland configs…"
if [ "${DRY_RUN:-0}" = 1 ]; then
  echo "   [dry-run] keyd check"
  echo "   [dry-run] systemctl is-active keyd"
  echo "   [dry-run] hyprctl configerrors"
else
  if command -v keyd >/dev/null 2>&1; then
    if keyd_output="$(keyd check 2>&1)"; then
      echo "   ✅ keyd config: OK"
    else
      echo "   ⚠️  keyd config check failed:" >&2
      printf '%s\n' "$keyd_output" >&2
    fi
    if systemctl is-active --quiet keyd; then
      echo "   ✅ keyd service: active"
    else
      echo "   ⚠️  keyd service is not active — check: systemctl status keyd" >&2
    fi
  else
    echo "   ⚠️  keyd is not installed — keyboard remaps are inactive." >&2
  fi

  if command -v hyprctl >/dev/null 2>&1; then
    if hypr_output="$(hyprctl configerrors 2>&1)"; then
      if [ -n "$hypr_output" ]; then
        echo "   ⚠️  Hyprland config errors:" >&2
        printf '%s\n' "$hypr_output" >&2
      else
        echo "   ✅ Hyprland config: OK"
      fi
    else
      echo "   ⚠️  Could not query Hyprland config errors (is Hyprland running?):" >&2
      printf '%s\n' "$hypr_output" >&2
    fi
  else
    echo "   ⚠️  hyprctl not found — skipped Hyprland configerrors." >&2
  fi
fi

# MegaSync needs a one-time interactive sign-in (and MFA) on every new machine.
# Open it once so the login / sync wizard is ready after the script finishes.
if command -v megasync >/dev/null 2>&1 || [ "${DRY_RUN:-0}" = 1 ]; then
  if [ "${DRY_RUN:-0}" = 1 ]; then
    echo "   [dry-run] open MegaSync for the one-time sign-in / sync setup"
  elif [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ] && ! { command -v pgrep >/dev/null 2>&1 && pgrep -x megasync >/dev/null 2>&1; }; then
    echo "🚀 Opening MegaSync for the one-time sign-in / sync setup…"
    setsid megasync >/dev/null 2>&1 &
  fi
fi

cat <<'EOF'

✨ Omarchy bootstrap complete. Manual steps left:
   1. keyd: check the [ids] blocks in omarchy/etc/keyd/*.conf match this
      hardware (sudo keyd monitor); the bootstrap already checked config
      syntax, the keyd service, and Hyprland config errors.
   2. MegaSync: log in once (MFA) and sync your `zettelkasten` Mega folder to
      ~/MEGAsync/zettelkasten. Obsidian's config is already restored there;
      open Obsidian after the sync finishes.
   3. Pine: launch it from the app menu and finish the first-run onboarding
      (model login/setup; it runs `pine init` and downloads its browser).

The webapp keybindings are already unbound by omarchy/hypr/bindings.lua, which
the restore above installed — no manual hl.unbind() edits needed.
EOF
