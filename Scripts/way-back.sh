#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# The way back from OmniPages to OmniHW, also when OmniPages hangs.
# It runs on its own (a macOS Shortcut calls it with a bare environment) and
# must keep going when a step fails.
#
#   omnipages-way-back          go back to OmniHW now
#   omnipages-way-back trial    watch a fresh switch; go back unless it is kept
#   omnipages-way-back guard    what OmniPages runs as it starts: a trial,
#                               unless it was kept or there is no OmniHW
#   omnipages-way-back keep     stay on OmniPages
set -u
unset OMNIWM_SOCKET OMNIPAGES_SOCKET

PAGES_PROCESS="${WAYBACK_PAGES_PROCESS:-OmniPages}"
PAGES_BUNDLE_ID="${WAYBACK_PAGES_BUNDLE_ID:-com.hanswug.omnipages}"
PAGES_STATE="${WAYBACK_PAGES_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/omnipages}"
HOME_PROCESS="${WAYBACK_HOME_PROCESS:-OmniHW}"
HOME_APP="${WAYBACK_HOME_APP:-$HOME/Applications/OmniHW.app}"
HOME_CLI="${WAYBACK_HOME_CLI:-$HOME_APP/Contents/MacOS/omnihwctl}"
LOG="${WAYBACK_LOG:-$HOME/Library/Logs/omnipages-way-back.log}"
ARMED="${WAYBACK_ARMED:-$HOME/.local/state/omnipages-way-back/armed}"
# Present once OmniPages may stay; going back removes it.
KEPT="${ARMED%/*}/kept"
PGREP="${WAYBACK_PGREP:-/usr/bin/pgrep}"
OSASCRIPT="${WAYBACK_OSASCRIPT:-/usr/bin/osascript}"
NOTIFIER="${WAYBACK_NOTIFIER:-$OSASCRIPT}"
DEFAULTS="${WAYBACK_DEFAULTS:-/usr/bin/defaults}"
OPEN="${WAYBACK_OPEN:-/usr/bin/open}"
# Counted in steps of a fifth of a second.
QUIT_STEPS="${WAYBACK_QUIT_STEPS:-25}"
KILL_STEPS=25
START_STEPS="${WAYBACK_START_STEPS:-50}"
IPC_STEPS="${WAYBACK_IPC_STEPS:-75}"
RESCUE_PAUSES="${WAYBACK_RESCUE_PAUSES:-1 2 3}"
# Seconds. Granting two permissions takes a person a while, and macOS may quit
# and reopen the app while they do.
APPEAR_SECONDS="${WAYBACK_APPEAR_SECONDS:-60}"
GONE_SECONDS="${WAYBACK_GONE_SECONDS:-30}"
ASK_SECONDS="${WAYBACK_ASK_SECONDS:-480}"
ANSWER_SECONDS="${WAYBACK_ANSWER_SECONDS:-120}"

SELF="${BASH_SOURCE[0]}"
mode="${1:-now}"
failed=0

case "$mode" in
  now | trial | guard | watch | keep) ;;
  *)
    echo "Usage: omnipages-way-back [trial|guard|keep]" >&2
    exit 64
    ;;
esac

# Started from a terminal inside the app it quits, this script would die with it,
# so the work moves to its own session while the caller only waits.
if [ "$mode" = now ] && [ "${WAYBACK_DETACHED:-}" != 1 ]; then
  export WAYBACK_DETACHED=1
  exec /usr/bin/perl -MPOSIX=setsid -e '
    my $pid = fork() // die "fork: $!";
    if (!$pid) { setsid(); $SIG{HUP} = $SIG{PIPE} = "IGNORE"; exec { $ARGV[0] } @ARGV; die "exec: $!" }
    waitpid($pid, 0);
    exit($? & 127 ? 1 : $? >> 8);
  ' -- /bin/bash "$SELF" "$@"
fi

say() {
  printf '%s %s\n' "$(/bin/date '+%F %T')" "$*" >>"$LOG"
  [ "$mode" = watch ] || printf '%s\n' "$*" 2>/dev/null
}

problem() {
  failed=1
  say "PROBLEM: $*"
}

notify() {
  "$NOTIFIER" -e "display notification \"$1\" with title \"OmniPages way back\"" >/dev/null 2>&1 &
}

# For what must not be missed, since notifications can be silenced.
alert() {
  "$NOTIFIER" -e 'tell me to activate' \
    -e "display dialog \"$1\" with title \"OmniPages way back\" buttons {\"OK\"} default button 1 giving up after 120" \
    >/dev/null 2>&1 &
}

# -a: without it pgrep leaves out this script's ancestors, which is what
# OmniPages is when the script runs in its terminal.
pids_of() {
  "$PGREP" -a -x -U "$(/usr/bin/id -u)" "$1" 2>/dev/null
}

wait_for_exit() {
  local step
  for ((step = 0; step < $2; step++)); do
    [ -z "$(pids_of "$1")" ] && return 0
    /bin/sleep 0.2
  done
  [ -z "$(pids_of "$1")" ]
}

wait_for_start() {
  local step
  for ((step = 0; step < START_STEPS; step++)); do
    [ -n "$(pids_of "$1")" ] && return 0
    /bin/sleep 0.2
  done
  [ -n "$(pids_of "$1")" ]
}

# A healthy OmniPages puts its parked windows back when asked to quit. A hung
# one never answers, so it is killed after a few seconds.
stop_pages() {
  local pids
  pids="$(pids_of "$PAGES_PROCESS")"
  if [ -z "$pids" ]; then
    say "$PAGES_PROCESS is not running"
    return 0
  fi
  say "asking $PAGES_PROCESS to quit"
  "$OSASCRIPT" -l JavaScript -e '
ObjC.import("AppKit");
function run(args) {
    const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(args[0]);
    for (let index = 0; index < apps.count; index++) {
        apps.objectAtIndex(index).terminate;
    }
}' "$PAGES_BUNDLE_ID" >/dev/null 2>>"$LOG" &
  if wait_for_exit "$PAGES_PROCESS" "$QUIT_STEPS"; then
    say "$PAGES_PROCESS quit"
    return 0
  fi
  say "$PAGES_PROCESS did not quit, killing it"
  # shellcheck disable=SC2046
  kill -9 $(pids_of "$PAGES_PROCESS") 2>/dev/null
  wait_for_exit "$PAGES_PROCESS" "$KILL_STEPS"
}

apply_menu_bar_hiding() {
  "$OSASCRIPT" -l JavaScript -e '
ObjC.import("Foundation");
function run(args) {
    $.NSBundle.bundleWithPath("/System/Library/PrivateFrameworks/SkyLight.framework").load;
    ObjC.bindFunction("SLSMainConnectionID", ["int", []]);
    ObjC.bindFunction("SLSSetMenuBarAutohideEnabled", ["int", ["int", "bool"]]);
    const error = $.SLSSetMenuBarAutohideEnabled($.SLSMainConnectionID(), args[0] === "true");
    $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately(
        "AppleInterfaceMenuBarHidingChangedNotification", $(), $(), true);
    if (error !== 0) { throw new Error("SLSSetMenuBarAutohideEnabled returned " + error); }
}' "$1" >>"$LOG" 2>&1
}

hold_value() {
  /usr/bin/plutil -extract "menuBarHideHold.$1" raw -o - "$PAGES_STATE/runtime-state.json" 2>/dev/null
}

# Mirrors MenuBarAutohideHold: restore only while the setting is still the one
# OmniPages applied, so a later choice of the user's stays.
restore_menu_bar() {
  local state="$PAGES_STATE/runtime-state.json" previous temporary applied=1 current wanted
  [ -f "$state" ] || return 0
  /usr/bin/plutil -extract menuBarHideHold json -o /dev/null "$state" >/dev/null 2>&1 || return 0
  previous="$(hold_value previous)" || previous=unset
  temporary="$(hold_value temporarilyVisible)" || temporary=false
  [ "$temporary" = true ] && applied=0
  current="$("$DEFAULTS" read -g _HIHideMenuBar 2>/dev/null)" || current=unset
  if [ "$current" = "$applied" ]; then
    case "$previous" in
      true | false)
        wanted="$previous"
        "$DEFAULTS" write -g _HIHideMenuBar -bool "$previous" || {
          problem "could not restore the menu bar setting"
          return 0
        }
        ;;
      *)
        wanted=false
        "$DEFAULTS" delete -g _HIHideMenuBar || {
          problem "could not restore the menu bar setting"
          return 0
        }
        ;;
    esac
    if apply_menu_bar_hiding "$wanted"; then
      say "restored the macOS menu bar setting (hiding: $wanted)"
    else
      problem "the menu bar setting is restored but macOS did not apply it; toggle it in System Settings > Menu Bar"
    fi
  else
    say "the menu bar setting changed since OmniPages held it, leaving it"
  fi
  /usr/bin/plutil -remove menuBarHideHold "$state" || problem "could not clear the held menu bar setting"
}

check_hidden_bar() {
  local journal="$PAGES_STATE/hidden-bar-visibility.json"
  [ -f "$journal" ] || return 0
  [ "$(/usr/bin/tr -d '[:space:]' <"$journal")" = "{}" ] && return 0
  problem "OmniPages' Hidden Bar still hides some menu bar icons; turn them on in System Settings > Menu Bar"
}

start_home() {
  local attempt
  # Opening a running OmniHW would bring up its Settings window.
  if [ -n "$(pids_of "$HOME_PROCESS")" ]; then
    say "$HOME_PROCESS is already running"
    return 0
  fi
  for attempt in 1 2; do
    say "starting $HOME_APP (attempt $attempt)"
    "$OPEN" "$HOME_APP" >>"$LOG" 2>&1
    wait_for_start "$HOME_PROCESS" && return 0
  done
  return 1
}

# Killing OmniPages leaves windows parked at the screen edge. OmniHW retiles the
# tiled ones as it adopts them; floating ones need its rescue command, repeated
# because adoption finishes after the socket answers.
rescue_windows() {
  local step pause
  for ((step = 0; step < IPC_STEPS; step++)); do
    "$HOME_CLI" ping >/dev/null 2>&1 && break
    /bin/sleep 0.2
  done
  if ! "$HOME_CLI" ping >/dev/null 2>&1; then
    problem "OmniHW is running but did not answer; if a floating window is missing, run Rescue Off-Screen Floating Windows"
    return 0
  fi
  for pause in $RESCUE_PAUSES; do
    /bin/sleep "$pause"
    say "rescue: $("$HOME_CLI" command rescue-offscreen-windows 2>&1)"
  done
}

go_back() {
  say "--- way back"
  /bin/rm -f "$ARMED" "$KEPT"
  if ! stop_pages; then
    problem "$PAGES_PROCESS survived SIGKILL; not starting OmniHW beside it. Restart the Mac."
    alert "OmniPages could not be stopped. Restart the Mac."
    exit 1
  fi
  restore_menu_bar
  check_hidden_bar
  if ! start_home; then
    problem "OmniHW is NOT running. Open it from the Applications folder in your home folder, or type: open ~/Applications/OmniHW.app"
    alert "OmniHW did not start. Open it from the Applications folder in your home folder, or restart the Mac."
    exit 1
  fi
  rescue_windows
  if [ "$failed" -eq 0 ]; then
    say "done"
    notify "Back on OmniHW."
  else
    say "done, with problems"
    notify "Back on OmniHW, with problems. See Library/Logs/omnipages-way-back.log."
  fi
  exit "$failed"
}

# The dead-man switch. Whatever goes wrong after a switch ends on OmniHW:
# OmniPages not starting, stopping again, or nobody saying it may stay.
arm_trial() {
  local token="$$-$RANDOM"
  if ! { /bin/mkdir -p "$(/usr/bin/dirname "$ARMED")" && echo "$token" >"$ARMED"; }; then
    problem "could not arm the trial"
    exit 1
  fi
  if ! /usr/bin/perl -MPOSIX=setsid -e '
    my $pid = fork() // die "fork: $!";
    exit 0 if $pid;
    setsid();
    $SIG{HUP} = $SIG{PIPE} = "IGNORE";
    exec { $ARGV[0] } @ARGV;
    die "exec: $!";
  ' -- /bin/bash "$SELF" watch "$token" </dev/null >>"$LOG" 2>&1; then
    /bin/rm -f "$ARMED"
    problem "could not start the watcher"
    exit 1
  fi
  say "trial armed: OmniHW returns unless OmniPages is kept (omnipages-way-back keep)"
}

# A keep, a way back or a newer trial ends this watcher.
is_armed() {
  [ "$(/bin/cat "$ARMED" 2>/dev/null)" = "$1" ]
}

still_armed() {
  is_armed "$1" || exit 0
}

keep_pages() {
  if ! { /bin/mkdir -p "$(/usr/bin/dirname "$KEPT")" && : >"$KEPT"; }; then
    problem "could not remember that OmniPages is kept"
  fi
  /bin/rm -f "$ARMED"
}

watch_trial() {
  local token="$1" start="$SECONDS" seen answer dialog reply="$ARMED.$1"
  while [ -z "$(pids_of "$PAGES_PROCESS")" ]; do
    still_armed "$token"
    if [ $((SECONDS - start)) -ge "$APPEAR_SECONDS" ]; then
      say "trial: $PAGES_PROCESS never started"
      go_back
    fi
    /bin/sleep 0.2
  done
  seen="$SECONDS"
  while [ $((SECONDS - start)) -lt "$ASK_SECONDS" ]; do
    still_armed "$token"
    [ -n "$(pids_of "$PAGES_PROCESS")" ] && seen="$SECONDS"
    if [ $((SECONDS - seen)) -ge "$GONE_SECONDS" ]; then
      say "trial: $PAGES_PROCESS stopped"
      go_back
    fi
    /bin/sleep 0.2
  done
  still_armed "$token"
  # Asked in the background, so that a keep or a way back takes the question
  # down instead of leaving buttons that do nothing.
  "$OSASCRIPT" -e 'tell me to activate' \
    -e "display dialog \"Keep OmniPages? Choose Keep only if your windows tile. Without an answer you go back to OmniHW.\" with title \"OmniPages trial\" buttons {\"Back to OmniHW\", \"Keep OmniPages\"} default button 1 giving up after $ANSWER_SECONDS" >"$reply" 2>>"$LOG" &
  dialog=$!
  while kill -0 "$dialog" 2>/dev/null; do
    if ! is_armed "$token"; then
      kill "$dialog" 2>/dev/null
      /bin/rm -f "$reply"
      exit 0
    fi
    /bin/sleep 0.2
  done
  answer="$(/bin/cat "$reply")"
  /bin/rm -f "$reply"
  still_armed "$token"
  case "$answer" in
    *"returned:Keep OmniPages"*)
      keep_pages
      say "trial: kept"
      exit 0
      ;;
  esac
  say "trial: not kept"
  go_back
}

/bin/mkdir -p "$(/usr/bin/dirname "$LOG")"
case "$mode" in
  now) go_back ;;
  trial) arm_trial ;;
  guard)
    if [ ! -e "$KEPT" ] && [ -d "$HOME_APP" ]; then
      arm_trial
    fi
    ;;
  watch) watch_trial "${2:?}" ;;
  keep)
    keep_pages
    say "keeping OmniPages; it is not on trial again until you go back"
    ;;
esac
