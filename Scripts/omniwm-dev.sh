#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEV_APP_NAME="${OMNIWM_DEV_APP_NAME:-OmniPages}"
DEV_BUNDLE_ID="com.hanswug.omnipages"
OTHER_EXECUTABLES='OmniHW|OmniWM'
DEV_IDENTITY="${OMNIWM_SIGNING_IDENTITY:-OmniWM Extension Self-Signed}"
INSTALL_DIR="${OMNIWM_DEV_INSTALL_DIR:-$HOME/Applications}"
DEV_APP="$INSTALL_DIR/$DEV_APP_NAME.app"

fail() {
  echo "omniwm-dev: $*" >&2
  exit 1
}

usage() {
  echo "Usage: $0 install" >&2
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

is_running() {
  local status
  if pgrep -x "$1" >/dev/null; then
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

  quit_apps "$DEV_BUNDLE_ID"
  wait_for_exit "$DEV_APP_NAME" "$DEV_APP_NAME"
  mkdir -p "$INSTALL_DIR"
  rm -rf "$DEV_APP"
  mv "$ROOT_DIR/dist/$DEV_APP_NAME.app" "$DEV_APP"
  echo "omniwm-dev: installed $DEV_APP"
  if is_running "$OTHER_EXECUTABLES"; then
    echo "omniwm-dev: not started, because OmniHW or OmniWM is running; quit it first"
  else
    open_copy "$DEV_APP"
  fi
}

case "${1:-}" in
  install) install_dev ;;
  *) usage ;;
esac
