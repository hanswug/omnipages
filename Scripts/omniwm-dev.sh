#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEV_APP_NAME="${OMNIWM_DEV_APP_NAME:-OmniPages}"
DEV_BUNDLE_ID="com.hanswug.omnipages"
OTHER_BUNDLE_IDS=("com.hanswug.OmniHW" "com.barut.OmniWM" "com.barut.OmniWM.dev")
OTHER_EXECUTABLES='OmniHW|OmniWM'
DEV_IDENTITY="${OMNIWM_SIGNING_IDENTITY:-OmniWM Extension Self-Signed}"
INSTALL_DIR="${OMNIWM_DEV_INSTALL_DIR:-$HOME/Applications}"
WAY_BACK="${OMNIPAGES_WAY_BACK:-$HOME/.local/bin/omnipages-way-back}"
DEV_APP="$INSTALL_DIR/$DEV_APP_NAME.app"

fail() {
  echo "omniwm-dev: $*" >&2
  exit 1
}

usage() {
  echo "Usage: $0 install | switch" >&2
  exit 64
}

validate_destination() {
  case "$DEV_APP_NAME" in
    ''|.|..|*/*) fail "the development app name must be a single directory name" ;;
  esac
  case "$INSTALL_DIR" in
    /*) ;;
    *) fail "OMNIWM_DEV_INSTALL_DIR must be an absolute path" ;;
  esac
}

quit_apps() {
  osascript -l JavaScript - "$@" <<'JAVASCRIPT'
ObjC.import("AppKit");
function run(args) {
    for (const identifier of args) {
        const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(identifier);
        for (let index = 0; index < apps.count; index++) {
            if (!apps.objectAtIndex(index).terminate) {
                throw new Error("Could not quit " + identifier + "; quit it manually and try again.");
            }
        }
    }
}
JAVASCRIPT
}

# Run from a terminal inside the app it quits, this script would die
# halfway with that terminal, so the rest moves to its own session.
detach() {
  exec /usr/bin/perl -MPOSIX=setsid -e '
    my $pid = fork() // die "fork: $!";
    if (!$pid) { setsid(); $SIG{HUP} = $SIG{PIPE} = "IGNORE"; exec { $ARGV[0] } @ARGV; die "exec: $!" }
    waitpid($pid, 0);
    exit($? & 127 ? 1 : $? >> 8);
  ' -- /bin/bash "${BASH_SOURCE[0]}" "$@"
}

# -a: without it pgrep leaves out this script's ancestors, which is what the
# app is when the script runs in its terminal.
is_running() {
  local status
  if pgrep -a -x "$1" >/dev/null; then
    return 0
  else
    status=$?
    [ "$status" -eq 1 ] || fail "could not inspect running processes"
    return 1
  fi
}

wait_for_exit() {
  local attempt
  for ((attempt = 0; attempt < 40; attempt++)); do
    is_running "$1" || return 0
    sleep 0.25
  done
  fail "$2 is still running; quit it manually and try again"
}

config_base() {
  local base="${XDG_CONFIG_HOME:-$HOME/.config}"
  case "$base" in
    /*) ;;
    *) base="$HOME/.config" ;;
  esac
  printf '%s\n' "$base"
}

seed_settings() {
  local base source destination
  base="$(config_base)"
  source="$base/omnihw"
  destination="$base/omnipages"
  if [ ! -e "$destination/settings.luau" ]; then
    mkdir -p "$destination"
    if [ -d "$source" ]; then
      cp -RL "$source/." "$destination/"
      echo "omniwm-dev: copied $source to $destination"
    fi
  fi
}

open_copy() {
  local command=(open) key value
  for key in XDG_CONFIG_HOME XDG_STATE_HOME OMNIPAGES_SOCKET; do
    if value="$(printenv "$key")"; then
      command+=(--env "$key=$value")
    fi
  done
  "${command[@]}" "$1"
}

install_dev() {
  validate_destination
  OMNIWM_APP_NAME="$DEV_APP_NAME" \
  OMNIWM_BUNDLE_ID="$DEV_BUNDLE_ID" \
  OMNIWM_SIGNING_IDENTITY="$DEV_IDENTITY" \
    "$ROOT_DIR/Scripts/package-app.sh" debug dev

  detach finish-install
}

finish_install() {
  validate_destination
  quit_apps "$DEV_BUNDLE_ID"
  wait_for_exit "$DEV_APP_NAME" "$DEV_APP_NAME"
  seed_settings
  mkdir -p "$INSTALL_DIR"
  rm -rf "$DEV_APP"
  mv "$ROOT_DIR/dist/$DEV_APP_NAME.app" "$DEV_APP"
  echo "omniwm-dev: installed $DEV_APP"
  if is_running "$OTHER_EXECUTABLES"; then
    echo "omniwm-dev: not started, because OmniHW or OmniWM is running; 'make switch' changes over"
  else
    open_copy "$DEV_APP"
  fi
}

switch_to_dev() {
  validate_destination
  [ -d "$DEV_APP" ] || fail "$DEV_APP is missing; run 'make run' first"
  cmp -s "$ROOT_DIR/Scripts/way-back.sh" "$WAY_BACK" && [ -x "$WAY_BACK" ] ||
    fail "the way back at $WAY_BACK is missing or outdated; run 'make way-back' first"
  detach finish-switch
}

# The trial is armed before anything quits, so every failure from here on ends
# on OmniHW without anyone doing anything.
finish_switch() {
  validate_destination
  "$WAY_BACK" trial || fail "could not arm the way back; nothing was changed"
  quit_apps "${OTHER_BUNDLE_IDS[@]}"
  wait_for_exit "$OTHER_EXECUTABLES" "OmniHW or OmniWM"
  open_copy "$DEV_APP" || {
    "$WAY_BACK"
    fail "could not open $DEV_APP; went back to OmniHW"
  }
}

case "${1:-}" in
  install) install_dev ;;
  finish-install) finish_install ;;
  switch) switch_to_dev ;;
  finish-switch) finish_switch ;;
  *) usage ;;
esac
