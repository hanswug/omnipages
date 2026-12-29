# SPDX-License-Identifier: GPL-2.0-only
"""Puts the window manager that was running back after a comparison, however the comparison ended.

It is the only thing that does so. It runs in its own session, and its stdin is a pipe the comparison
holds open: "done" or the end of that pipe, also after SIGKILL, starts the restore, and so does the
deadline, which first kills a comparison that hangs. It does not use or touch the way back.
"""

import json
import os
from pathlib import Path
import select
import signal
import sys
import time

import machine

RESCUE_PAUSES = [float(pause) for pause in os.environ.get("COMPARE_RESCUE_PAUSES", "1 2 3").split()]


def say(plan, text):
    with open(plan["log"], "a") as log:
        log.write(f"{time.strftime('%F %T')} {text}\n")


def wait_for_the_end(plan):
    deadline = time.monotonic() + plan["seconds"]
    heard = b""
    while b"done" not in heard:
        ready, _, _ = select.select([0], [], [], max(0, deadline - time.monotonic()))
        if not ready:
            say(plan, "the comparison did not finish in time, killing it")
            # Only while it is still our parent, so that a reused pid is never signalled.
            if os.getppid() == plan["harness"]:
                os.kill(plan["harness"], signal.SIGKILL)
            return "the comparison hung"
        chunk = os.read(0, 64)
        if not chunk:
            return "the comparison died"
        heard += chunk
    return "the comparison finished"


def restore(plan):
    """Returns what it found worth telling; a first line starting with NOT means somebody has to act."""
    notes = []
    kept = Path(plan["kept"])
    # The way back removes "kept". If it was used meanwhile, OmniHW was chosen.
    went_home = plan["kept_existed"] and not kept.exists()
    original = plan["original"]
    home = machine.App(plan["home"]) if Path(plan["home"]).is_dir() else None
    target = home if went_home else original and machine.App(original["path"])
    if went_home:
        notes.append("The way back was used during the run, so you are on OmniHW.")

    launching = Path(plan["launching"])
    if launching.exists():
        # The comparison died between asking for an app and seeing it; let it arrive, so that it can be stopped.
        name = launching.read_text()
        machine.wait_for(lambda: machine.pids(name), machine.START_PATIENCE)

    if not went_home and original and machine.running() == {target.name: [original["pid"]]}:
        return notes

    ours = Path(plan["pids"]).read_text().split() if Path(plan["pids"]).exists() else []
    # Also when the comparison had to kill one: its windows may still be parked.
    killed = Path(plan["killed"]).exists()
    for name, found in machine.running().items():
        if went_home and target and name == target.name and not any(str(pid) in ours for pid in found):
            continue
        gone, forced = machine.stop(name)
        killed |= forced
        if not gone:
            return ["NOT RESTORED: " + name + " survived SIGKILL; nothing was started beside it. Restart the Mac.", *notes]

    if target is None:
        return notes
    if not come_up(target):
        notes.append(f"{target.name} at {target.path} did not come back.")
        if home is None or home.path == target.path:
            return ["NOT RESTORED: open " + str(target.path) + " by hand.", *notes]
        gone, forced = machine.stop(target.name)
        killed |= forced
        target = home
        if not gone or not come_up(target):
            return ["NOT RESTORED: no window manager answers. Open " + str(home.path) + " by hand.", *notes]
        notes.append("Started OmniHW instead.")

    if killed or went_home:
        for pause in RESCUE_PAUSES:
            time.sleep(pause)
            machine.ctl(target, "command", "rescue-offscreen-windows")
        notes.append("A window manager had to be killed or replaced; asked for off-screen windows to be rescued.")
    if original and target.path == Path(original["path"]):
        put_back_view(plan, target)
    return notes


def come_up(app):
    if not machine.pids(app.name) and machine.start(app) is None:
        return False
    return machine.answers(app)


def wait_until_adopted(app):
    """Answering comes before every window is taken up again, and taking one up can move the view."""
    previous, same = None, 0
    deadline = time.monotonic() + machine.START_PATIENCE
    while same < 5 and time.monotonic() < deadline:
        windows = machine.query(app, "windows")
        same = same + 1 if windows is not None and windows == previous else 0
        previous = windows
        time.sleep(0.2)


def put_back_view(plan, app):
    wait_until_adopted(app)
    # A restart keeps a scratchpad an app rule fills, not one filled by hand.
    for window in machine.query(app, "windows") or []:
        slot = plan["scratchpads"].get(str(window["windowId"]))
        if slot and not window["isScratchpad"]:
            machine.ctl(app, "window", "assign-to-scratchpad", window["id"], str(slot))
    now = {
        entry["display"]["id"]: entry["number"]
        for entry in machine.query(app, "workspaces") or []
        if entry["isVisible"]
    }
    # The current display last, so that it keeps the focus.
    for display, number, _ in sorted(plan["visible"], key=lambda entry: entry[2]):
        if now.get(display) != number:
            machine.ctl(app, "command", "switch-workspace", "anywhere", str(number))
    for window in machine.query(app, "windows") or []:
        if window["windowId"] == plan["focused"]:
            machine.ctl(app, "window", "focus", window["id"])


def main(path):
    for number in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM, signal.SIGPIPE):
        signal.signal(number, signal.SIG_IGN)
    plan = json.loads(Path(path).read_text())
    say(plan, "armed")
    reason = wait_for_the_end(plan)
    say(plan, reason)
    try:
        notes = restore(plan)
    except Exception as error:  # Whatever broke, the last resort is still worth trying.
        notes = [f"NOT RESTORED: the guardian failed: {error!r}"]
        try:
            for name in machine.running():
                machine.stop(name)
            if machine.start(machine.App(plan["home"])):
                notes.append("Started OmniHW.")
        except Exception as second:
            notes.append(f"OmniHW did not start either: {second!r}")
    for note in notes:
        say(plan, note)
    failed = bool(notes) and notes[0].startswith("NOT")
    Path(plan["result"]).write_text(json.dumps({"ok": not failed, "notes": notes}))
    if failed:
        text = notes[0].replace('"', "'")
        machine.tool("alert", f'display dialog "{text}" with title "OmniPages comparison" giving up after 120')
    say(plan, "done")


if __name__ == "__main__":
    main(sys.argv[1])
