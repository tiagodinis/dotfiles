#!/usr/bin/env bash
# Omarchy (Linux/Arch + Hyprland) lane — per-target save/restore for:
#   hypr    ~/.config/hypr/{hyprland,envs,bindings,input,monitors,workspaces}.lua
#   fcitx5  ~/.config/fcitx5/conf/quickphrase.conf
#   keyd    /etc/keyd/{default,magic}.conf (restore needs sudo)
#   shell   ~/.config/omarchy/{shell.json,plugins,bin,fonts,defaults/agent} — bar layout,
#           user plugins, bin wrappers, screensaver font, default coding agent
#   defaults ~/.config/mimeapps.list + ~/.local/state/omarchy/defaults/editor —
#           file-type defaults (text/code → VS Code) and default editor
#   voxtype prune-only: remove the unwanted Voxtype dictation leftovers
# Prune removes unwanted stock/optional software — see omarchy/README.md.
# A full restore also prunes it.
#
# Usage: bash scripts/omarchy.sh save|restore|prune [hypr|fcitx5|keyd|shell|defaults|voxtype|all]
# Called by scripts/dotfiles.sh; safe to run directly too.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ACTION="${1:-}"
TARGET="${2:-all}"

if [ "$(uname -s)" != "Linux" ]; then
  echo "ℹ️  omarchy lane is Linux-only — skipping ($ACTION)."
  exit 0
fi

HYPR_SRC="$HOME/.config/hypr"
SHELL_SRC="$HOME/.config/omarchy"
FCITX_SRC="$HOME/.config/fcitx5/conf"
MIMEAPPS_SRC="$HOME/.config/mimeapps.list"
EDITOR_DEFAULT_SRC="$HOME/.local/state/omarchy/defaults/editor"

# True when sudo is available now: cached/passwordless, or granted on the spot
# via /dev/tty. Lets root steps run without bailing out to manual instructions.
ensure_sudo() {
  if sudo -n true 2>/dev/null; then
    return 0
  fi
  [ -r /dev/tty ] || return 1
  sudo -v < /dev/tty 2>/dev/null || return 1
  sudo -n true 2>/dev/null
}

# ---- save ------------------------------------------------------------------
save_hypr() {
  mkdir -p "$REPO_DIR/omarchy/hypr"
  for f in hyprland.lua envs.lua bindings.lua input.lua monitors.lua workspaces.lua; do
    if [ -f "$HYPR_SRC/$f" ]; then
      cp "$HYPR_SRC/$f" "$REPO_DIR/omarchy/hypr/$f"
    fi
  done
  if [ -d "$HYPR_SRC/icc" ]; then
    rm -rf "$REPO_DIR/omarchy/hypr/icc"
    cp -r "$HYPR_SRC/icc" "$REPO_DIR/omarchy/hypr/icc"
  fi
}

save_shell() {
  mkdir -p "$REPO_DIR/omarchy/shell"
  if [ -f "$SHELL_SRC/shell.json" ]; then
    cp "$SHELL_SRC/shell.json" "$REPO_DIR/omarchy/shell/shell.json"
  fi
  if [ -d "$SHELL_SRC/plugins" ]; then
    rm -rf "$REPO_DIR/omarchy/shell/plugins"
    cp -r "$SHELL_SRC/plugins" "$REPO_DIR/omarchy/shell/plugins"
  fi
  # User bin wrappers (e.g. ttfx pins the screensaver effect); PATH-prefixed
  # via hypr/envs.lua, so they live with the shell target.
  if [ -d "$SHELL_SRC/bin" ]; then
    rm -rf "$REPO_DIR/omarchy/shell/bin"
    cp -r "$SHELL_SRC/bin" "$REPO_DIR/omarchy/shell/bin"
  fi
  # Screensaver patched JetBrains Mono font (+ OFL notices) swapped in by the wrapper.
  if [ -d "$SHELL_SRC/fonts" ]; then
    rm -rf "$REPO_DIR/omarchy/shell/fonts"
    cp -r "$SHELL_SRC/fonts" "$REPO_DIR/omarchy/shell/fonts"
  fi
  # Default coding agent — ALT+C runs omarchy-agent, which launches this one.
  if [ -f "$SHELL_SRC/defaults/agent" ]; then
    mkdir -p "$REPO_DIR/omarchy/shell/defaults"
    cp "$SHELL_SRC/defaults/agent" "$REPO_DIR/omarchy/shell/defaults/agent"
  fi
}

save_fcitx5() {
  mkdir -p "$REPO_DIR/omarchy/fcitx5/conf"
  if [ -f "$FCITX_SRC/quickphrase.conf" ]; then
    cp "$FCITX_SRC/quickphrase.conf" "$REPO_DIR/omarchy/fcitx5/conf/quickphrase.conf"
  fi
}

save_defaults() {
  mkdir -p "$REPO_DIR/omarchy/defaults"
  # MIME associations edited by `omarchy default editor …` and `xdg-mime default …`.
  if [ -f "$MIMEAPPS_SRC" ]; then
    cp "$MIMEAPPS_SRC" "$REPO_DIR/omarchy/defaults/mimeapps.list"
  fi
  # `omarchy default editor` records the editor in state, not config.
  if [ -f "$EDITOR_DEFAULT_SRC" ]; then
    cp "$EDITOR_DEFAULT_SRC" "$REPO_DIR/omarchy/defaults/editor"
  fi
}

save_keyd() {
  # /etc/keyd/*.conf are root-owned but world-readable (0644), so no sudo to save.
  mkdir -p "$REPO_DIR/omarchy/etc/keyd"
  for f in default.conf magic.conf; do
    if [ -r "/etc/keyd/$f" ]; then
      cp "/etc/keyd/$f" "$REPO_DIR/omarchy/etc/keyd/$f"
    fi
  done
}

# Remove Voxtype (dictation) and every leftover it leaves behind: the custom
# autostart unit, the post-update install-nag hook, user config/models, the
# package itself, and the system config. Idempotent — safe to run repeatedly.
remove_voxtype() {
  systemctl --user disable --now voxtype.service 2>/dev/null || true
  rm -f "$HOME/.config/systemd/user/voxtype.service"
  systemctl --user daemon-reload 2>/dev/null || true
  rm -f "$HOME/.config/omarchy/hooks/post-update.d/install-voxtype.hook"
  rm -f "$HOME/.local/state/omarchy/done/voxtype-install-invitation"
  rm -rf "$HOME/.config/voxtype" "$HOME/.local/share/voxtype" "$HOME/.cache/voxtype"

  if pacman -Qq voxtype-bin >/dev/null 2>&1; then
    if ensure_sudo; then
      sudo pacman -Rns --noconfirm voxtype-bin
      sudo rm -rf /etc/voxtype
      echo "🧹 Voxtype removed."
    else
      echo "⚠️  Voxtype package removal needs sudo — run:"
      echo "    sudo pacman -Rns --noconfirm voxtype-bin"
      echo "    sudo rm -rf /etc/voxtype"
    fi
  fi
}

# ---- restore ---------------------------------------------------------------
restore_hypr() {
  mkdir -p "$HYPR_SRC"
  for f in hyprland.lua envs.lua bindings.lua input.lua monitors.lua workspaces.lua; do
    if [ -f "$REPO_DIR/omarchy/hypr/$f" ]; then
      cp "$REPO_DIR/omarchy/hypr/$f" "$HYPR_SRC/$f"
    fi
  done
  if [ -d "$REPO_DIR/omarchy/hypr/icc" ]; then
    mkdir -p "$HYPR_SRC/icc"
    cp -r "$REPO_DIR/omarchy/hypr/icc/." "$HYPR_SRC/icc/"
  fi
  if command -v hyprctl >/dev/null 2>&1; then
    hyprctl reload >/dev/null 2>&1 || true
  fi
}

restore_shell() {
  mkdir -p "$SHELL_SRC"
  if [ -f "$REPO_DIR/omarchy/shell/shell.json" ]; then
    cp "$REPO_DIR/omarchy/shell/shell.json" "$SHELL_SRC/shell.json"
  fi
  if [ -d "$REPO_DIR/omarchy/shell/plugins" ]; then
    rm -rf "$SHELL_SRC/plugins"
    cp -r "$REPO_DIR/omarchy/shell/plugins" "$SHELL_SRC/plugins"
  fi
  if [ -d "$REPO_DIR/omarchy/shell/bin" ]; then
    rm -rf "$SHELL_SRC/bin"
    cp -r "$REPO_DIR/omarchy/shell/bin" "$SHELL_SRC/bin"
    chmod +x "$SHELL_SRC"/bin/* 2>/dev/null || true
  fi
  if [ -d "$REPO_DIR/omarchy/shell/fonts" ]; then
    rm -rf "$SHELL_SRC/fonts"
    cp -r "$REPO_DIR/omarchy/shell/fonts" "$SHELL_SRC/fonts"
  fi
  if [ -f "$REPO_DIR/omarchy/shell/defaults/agent" ]; then
    mkdir -p "$SHELL_SRC/defaults"
    cp "$REPO_DIR/omarchy/shell/defaults/agent" "$SHELL_SRC/defaults/agent"
  fi
  if command -v omarchy >/dev/null 2>&1; then
    omarchy restart shell >/dev/null 2>&1 || true
  fi
}

restore_fcitx5() {
  mkdir -p "$FCITX_SRC"
  if [ -f "$REPO_DIR/omarchy/fcitx5/conf/quickphrase.conf" ]; then
    cp "$REPO_DIR/omarchy/fcitx5/conf/quickphrase.conf" "$FCITX_SRC/quickphrase.conf"
  fi
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user restart omarchy-fcitx5.service 2>/dev/null || true
  fi
}

restore_defaults() {
  if [ -f "$REPO_DIR/omarchy/defaults/editor" ]; then
    mkdir -p "$(dirname "$EDITOR_DEFAULT_SRC")"
    cp "$REPO_DIR/omarchy/defaults/editor" "$EDITOR_DEFAULT_SRC"
  fi
  if [ -f "$REPO_DIR/omarchy/defaults/mimeapps.list" ]; then
    mkdir -p "$(dirname "$MIMEAPPS_SRC")"
    cp "$REPO_DIR/omarchy/defaults/mimeapps.list" "$MIMEAPPS_SRC"
  fi
}

restore_keyd() {
  # keyd configs live in /etc (root) — needs sudo (or passwordless sudo).
  if ! ls "$REPO_DIR"/omarchy/etc/keyd/*.conf >/dev/null 2>&1; then
    echo "ℹ️  keyd: no saved configs in omarchy/etc/keyd — skipped."
    return 0
  fi
  if ! ensure_sudo; then
    echo "⚠️  keyd restore needs sudo — run:"
    echo "    sudo pacman -S --noconfirm keyd"
    for f in "$REPO_DIR"/omarchy/etc/keyd/*.conf; do
      echo "    sudo install -Dm644 $f /etc/keyd/$(basename "$f")"
    done
    echo "    sudo systemctl enable --now keyd"
    return 0
  fi
  if ! command -v keyd >/dev/null 2>&1; then
    echo "   keyd not installed — installing package…"
    sudo pacman -S --noconfirm keyd
  fi
  sudo mkdir -p /etc/keyd
  for f in "$REPO_DIR"/omarchy/etc/keyd/*.conf; do
    sudo install -m 644 "$f" /etc/keyd/"$(basename "$f")"
  done
  sudo systemctl enable keyd >/dev/null 2>&1 || true
  sudo systemctl restart keyd >/dev/null 2>&1 || true
  echo "   keyd configs restored."
}

case "$ACTION" in
  save)
    case "$TARGET" in
      all) for t in hypr shell fcitx5 keyd defaults; do "save_$t"; done ;;
      hypr|shell|fcitx5|keyd|defaults) "save_$TARGET" ;;
      *) echo "❌ omarchy: cannot save '$TARGET'" >&2; exit 1 ;;
    esac
    echo "💾 omarchy config saved ($TARGET)."
    ;;
  restore)
    case "$TARGET" in
      all)
        for t in hypr shell fcitx5 keyd defaults; do "restore_$t"; done
        remove_voxtype
        ;;
      hypr|shell|fcitx5|keyd|defaults) "restore_$TARGET" ;;
      *) echo "❌ omarchy: cannot restore '$TARGET'" >&2; exit 1 ;;
    esac
    echo "🔄 omarchy config restored ($TARGET)."
    ;;
  prune)
    case "$TARGET" in
      all|voxtype) remove_voxtype ;;
      *) echo "❌ omarchy: cannot prune '$TARGET'" >&2; exit 1 ;;
    esac
    echo "🧹 Pruned unwanted Omarchy software."
    ;;
  *)
    echo "usage: bash scripts/omarchy.sh save|restore|prune [hypr|shell|fcitx5|keyd|defaults|voxtype|all]" >&2
    exit 1
    ;;
esac
