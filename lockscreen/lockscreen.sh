#!/bin/bash
# Per-monitor lock screen pictures, by cloning Omarchy's lock screen and
# applying lock.patch to the clone. Omarchy's own files are never edited.
#
#   lockscreen.sh install    clone, patch, restart the shell, verify (also updates)
#   lockscreen.sh uninstall  go back to Omarchy's lock screen
#   lockscreen.sh status     is the patched screen loaded and up to date?
#   lockscreen.sh rescue     from a text console, if the lock screen misbehaves
set -euo pipefail

here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
source_dir="${OMARCHY_PATH:-/usr/share/omarchy}/shell/plugins/lock"
plugins="$HOME/.config/omarchy/plugins"
id="${USER:-$(id -un)}.lock"
clone="$plugins/$id"
marker="$clone/.wallpaper-patch"
config="$HOME/.config/omarchy/shell.json"
hook="$HOME/.config/omarchy/hooks/post-update.d/wallpaper-lockscreen"

fail() {
  echo "lockscreen: $*" >&2
  exit 1
}

upstream_sum() {
  (cd "$source_dir" && sha256sum -- * | sha256sum | cut -d ' ' -f 1)
}

lock_status() {
  omarchy-shell lock status 2>/dev/null || true
}

patched_running() {
  [[ $(lock_status | jq -r '.wallpaperPatch == true and .passwordPam == true' 2>/dev/null) == true ]]
}

builtin_running() {
  [[ $(lock_status | jq -r '.wallpaperPatch != true and .passwordPam == true' 2>/dev/null) == true ]]
}

wait_for() {
  local attempt
  for attempt in $(seq 1 40); do
    "$1" && return 0
    sleep 0.5
  done
  return 1
}

require_unlocked() {
  [[ $(omarchy-shell lock isLocked 2>/dev/null) == false ]] ||
    fail "the session is locked, or the lock service is not answering"
}

# Refuse to remove a clone this script did not make.
require_ours() {
  [[ ! -e $clone ]] || [[ -f $marker ]] ||
    fail "$clone exists but was not made by this script; leaving it alone"
}

remove_clone() {
  rm -f "$hook"
  [[ -e $clone ]] || return 0
  omarchy plugin remove "$id" --yes >/dev/null
  omarchy restart shell
  wait_for builtin_running ||
    fail "Omarchy's lock screen did not come back. Run: omarchy restart shell"
}

# Apply the patch to a scratch copy first, so a changed Omarchy fails here
# with nothing touched.
check_patch_applies() {
  local scratch
  scratch=$(mktemp -d)
  cp "$source_dir"/*.qml "$scratch/"
  if ! patch -p1 --fuzz=0 --quiet -d "$scratch" <"$here/lock.patch" >/dev/null; then
    rm -rf "$scratch"
    fail "lock.patch does not fit this Omarchy version. Nothing was changed."
  fi
  rm -rf "$scratch"
}

install() {
  require_unlocked
  require_ours
  check_patch_applies
  remove_clone

  cp "$config" "$config.bak.$(date +%s)"
  omarchy plugin clone omarchy.lock >/dev/null
  # From here on, any failure puts Omarchy's lock screen back.
  touch "$marker"
  trap 'echo "lockscreen: install failed, restoring Omarchy lock screen" >&2; remove_clone' EXIT
  patch -p1 --fuzz=0 --quiet -d "$clone" <"$here/lock.patch"
  # The patched LockView uses the same crossfade as the desktop, and the
  # service reads lock.json through the panel's own model.js.
  cp "$here/../Crossfade.qml" "$here/../model.js" "$clone/"
  upstream_sum >"$marker"
  omarchy restart shell
  wait_for patched_running || fail "the patched lock screen did not load"
  trap - EXIT

  mkdir -p "$(dirname "$hook")"
  cat >"$hook" <<HOOK
#!/bin/bash
# Warns when an Omarchy update changed the lock screen this copy came from.
"$here/lockscreen.sh" status >/dev/null || omarchy-notification-send "Lock screen copy needs updating" "Run: $here/lockscreen.sh install"
HOOK
  chmod 755 "$hook"
  echo "Installed. Check it with: omarchy-shell lock preview (click to close)"
}

status() {
  if [[ ! -f $marker ]]; then
    echo "not installed"
    return 1
  fi
  if [[ $(<"$marker") != "$(upstream_sum)" ]]; then
    echo "outdated: Omarchy's lock screen changed. Run: $here/lockscreen.sh install"
    return 1
  fi
  if ! patched_running; then
    echo "installed, but the patched lock screen is not running"
    return 1
  fi
  echo "installed and up to date"
}

# Works without a graphical terminal. Moves the clone aside, restores the
# built-in in shell.json and restarts the shell, which re-locks a locked
# session with Omarchy's own screen.
rescue() {
  require_ours
  export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
  local edited
  edited=$(mktemp)
  jq --arg id "$id" '
    .plugins = [(.plugins // [])[] | select(.id != $id)]
    | .disabledPlugins = [(.disabledPlugins // [])[] | select(. != "omarchy.lock")]
  ' "$config" >"$edited"
  mv "$edited" "$config"
  [[ ! -e $clone ]] || mv "$clone" "$plugins/.$id.rescued.$(date +%s)"
  rm -f "$hook"
  quickshell kill -p "$OMARCHY_PATH/shell" --any-display || true
  "$OMARCHY_PATH/bin/omarchy-restart-shell"
  echo "Omarchy's lock screen is back."
}

case "${1:-}" in
install) install ;;
uninstall)
  require_unlocked
  require_ours
  remove_clone
  echo "Uninstalled. Omarchy's lock screen is back."
  ;;
status) status ;;
rescue) rescue ;;
*) fail "usage: lockscreen.sh install|uninstall|status|rescue" ;;
esac
